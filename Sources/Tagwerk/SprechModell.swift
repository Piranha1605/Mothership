import AppKit
import AVFoundation
import Speech
import SwiftUI
import TagwerkKit

/// Wohin Gesprochenes geht.
enum Sprechziel: Equatable {
    case chat
    case notiz
}

/// Hört zu und liefert Text: echt über das Mikrofon und Apples Spracherkennung auf dem Mac, im Prüfmodus ohne.
@MainActor
protocol Sprechquelle: AnyObject {
    /// Startet; `text` bekommt jedes fertige Stück, `vorlaeufig` das, was gerade erkannt wird, `abbruch` einen Zustand,
    /// wenn es während des Zuhörens nicht weitergeht (Mikrofon weg, Erkennung gestört).
    func starten(text: @escaping @MainActor (String) -> Void, vorlaeufig: @escaping @MainActor (String) -> Void,
                 abbruch: @escaping @MainActor (Sprechzustand) -> Void) async throws
    /// Hört auf; wartet, bis das letzte fertige Stück geliefert ist.
    func stoppen() async
}

enum SprechFehler: Error {
    case format
    case sprache
    case start
}

/// Der eine Weg zur Spracherkennung in der Sprache der App (S-037): gleiche Einstellungen beim Prüfen, Laden und Zuhören.
enum Sprachmodul {
    static func deutsch() async -> SpeechTranscriber? {
        guard SpeechTranscriber.isAvailable,
              let de = await SpeechTranscriber.supportedLocale(equivalentTo: Locale.tagwerk) else { return nil }
        return SpeechTranscriber(locale: de, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
    }

    static func stand(_ schreiber: SpeechTranscriber) async -> Sprachstand {
        switch await AssetInventory.status(forModules: [schreiber]) {
        case .installed: .bereit
        case .downloading: .wirdGeladen
        case .supported: .mussGeladenWerden
        default: .nichtMoeglich
        }
    }
}

/// Mikrofon und `SpeechTranscriber` (Deutsch, auf dem Mac, ohne Internet).
final class Mikrofonquelle: Sprechquelle {
    private var motor: AVAudioEngine?
    private var analyse: SpeechAnalyzer?
    private var eingabe: AsyncStream<AnalyzerInput>.Continuation?
    private var ergebnisse: Task<Void, Never>?
    private var beobachter: NSObjectProtocol?

    /// Der Abgriff läuft auf dem Echtzeit-Faden des Tons: er darf nichts vom Haupt-Faden berühren, darum hier ohne
    /// Bindung gebaut. Der Wandler gehört nur diesem Faden.
    nonisolated static func abgriff(wandler: AVAudioConverter, natur: AVAudioFormat, ziel: AVAudioFormat,
                                    fortsetzung: AsyncStream<AnalyzerInput>.Continuation) -> AVAudioNodeTapBlock {
        return { puffer, _ in
            let anteil = ziel.sampleRate / natur.sampleRate
            guard let aus = AVAudioPCMBuffer(pcmFormat: ziel, frameCapacity: AVAudioFrameCount(Double(puffer.frameLength) * anteil) + 1)
            else { return }
            var gegeben = false
            let status = wandler.convert(to: aus, error: nil) { _, eingang in
                if gegeben { eingang.pointee = .noDataNow; return nil }
                gegeben = true
                eingang.pointee = .haveData
                return puffer
            }
            guard status != .error, aus.frameLength > 0 else { return }
            fortsetzung.yield(AnalyzerInput(buffer: aus))
        }
    }

    func starten(text: @escaping @MainActor (String) -> Void, vorlaeufig: @escaping @MainActor (String) -> Void,
                 abbruch: @escaping @MainActor (Sprechzustand) -> Void) async throws {
        guard let schreiber = await Sprachmodul.deutsch() else { throw SprechFehler.sprache }
        let analyse = SpeechAnalyzer(modules: [schreiber])
        let motor = AVAudioEngine()
        let natur = motor.inputNode.outputFormat(forBus: 0)
        guard natur.sampleRate > 0, natur.channelCount > 0,
              let ziel = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [schreiber], considering: natur),
              let wandler = AVAudioConverter(from: natur, to: ziel) else { throw SprechFehler.format }
        let (strom, fortsetzung) = AsyncStream<AnalyzerInput>.makeStream()
        motor.inputNode.installTap(onBus: 0, bufferSize: 4096, format: natur,
                                   block: Self.abgriff(wandler: wandler, natur: natur, ziel: ziel, fortsetzung: fortsetzung))
        let ergebnisse = Task { @MainActor in
            do {
                for try await r in schreiber.results {
                    let s = String(r.text.characters)
                    if r.isFinal { text(s); vorlaeufig("") } else { vorlaeufig(s) }
                }
            } catch {
                if !Task.isCancelled { abbruch(.spracheNichtMoeglich) }
            }
        }
        do {
            try await analyse.prepareToAnalyze(in: ziel)
            motor.prepare()
            try motor.start()
            try await analyse.start(inputSequence: strom)
        } catch {
            // Aufräumen: kein Abgriff, kein offener Strom, keine Erkennung bleibt übrig.
            motor.inputNode.removeTap(onBus: 0)
            motor.stop()
            fortsetzung.finish()
            ergebnisse.cancel()
            await analyse.cancelAndFinishNow()
            throw SprechFehler.start
        }
        self.motor = motor
        self.analyse = analyse
        self.eingabe = fortsetzung
        self.ergebnisse = ergebnisse
        // Mikrofon abgezogen oder gewechselt: das Zuhören endet, mit Satz.
        beobachter = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: motor, queue: .main) { _ in
            MainActor.assumeIsolated { abbruch(.mikrofonBesetzt) }
        }
    }

    func stoppen() async {
        if let beobachter { NotificationCenter.default.removeObserver(beobachter) }
        beobachter = nil
        motor?.inputNode.removeTap(onBus: 0)
        motor?.stop()
        eingabe?.finish()
        if (try? await analyse?.finalizeAndFinishThroughEndOfInput()) == nil { ergebnisse?.cancel() }
        // Das letzte fertige Stück kommt noch, bevor das Ziel weg ist.
        await ergebnisse?.value
        ergebnisse = nil
        motor = nil
        analyse = nil
        eingabe = nil
    }
}

/// Im Prüfmodus: „hört“ einen festen Satz, Wort für Wort, ohne Mikrofon.
final class TestSprechquelle: Sprechquelle {
    var satz = "Morgen zehn Uhr Zahnarzt"
    var dauer: Duration = .milliseconds(40)
    /// So lange dauert der Start (für die Prüfung „Fertig während des Starts“).
    var startDauer: Duration = .zero
    private var laufend: Task<Void, Never>?
    private(set) var offen = 0

    func starten(text: @escaping @MainActor (String) -> Void, vorlaeufig: @escaping @MainActor (String) -> Void,
                 abbruch: @escaping @MainActor (Sprechzustand) -> Void) async throws {
        if startDauer > .zero { try? await Task.sleep(for: startDauer) }
        offen += 1
        let woerter = satz.split(separator: " ").map(String.init), dauer = dauer
        laufend = Task { @MainActor in
            var bisher: [String] = []
            for w in woerter {
                try? await Task.sleep(for: dauer)
                guard !Task.isCancelled else { return }
                bisher.append(w)
                vorlaeufig(bisher.joined(separator: " "))
            }
            vorlaeufig("")
            text(bisher.joined(separator: " "))
        }
    }

    func stoppen() async {
        laufend?.cancel()
        laufend = nil
        offen = max(0, offen - 1)
    }
}

/// Sprechen statt tippen (S-029): im Chat und im Notiz-Editor. Nur solange die Person es eingeschaltet hat.
@Observable
final class SprechModell {
    private(set) var zustand: Sprechzustand = .bereit
    /// Hört gerade zu, und wohin.
    private(set) var ziel: Sprechziel?
    /// Das Zuhören startet gerade (Mikrofon, Erkennung): Klicks warten, ein „Fertig“ gilt danach.
    private(set) var startet = false
    /// Was gerade erkannt wird (noch nicht fertig).
    private(set) var vorlaeufig = ""
    /// Ein Zustand, der eine Erklärung braucht (Alert); nil, wenn nichts offen ist.
    var frage: Sprechzustand?
    /// Eine Meldung nach dem Laden des Sprachpakets.
    var meldung: String?
    /// Fortschritt beim Laden des Sprachpakets (0…1); nil, wenn nichts lädt.
    private(set) var ladeFortschritt: Double?
    /// Bekommt jedes fertige Stück Text für das Ziel.
    @ObservationIgnored var liefern: (Sprechziel, String) -> Void = { _, _ in }
    /// Ob die Aufgabe „Sprache“ ein Modell hat (Einstellungen > KI).
    @ObservationIgnored var hatModell: () -> Bool = { true }
    @ObservationIgnored let quelle: Sprechquelle = Store.isOverridden ? TestSprechquelle() : Mikrofonquelle()
    /// Nur für Selbsttest und Bilder: ein Zustand statt des echten Mikrofons.
    @ObservationIgnored var vorgabe: Sprechzustand?
    @ObservationIgnored private var stoppWunsch = false
    /// Beim Stoppen ohne Liefern (andere Notiz gewählt): späte Stücke gehören nicht in die neue.
    @ObservationIgnored private var verwerfen = false

    var hoertZu: Bool { ziel != nil }

    /// Liest, ob Sprechen geht: Mikrofon da, Zugriff, Sprachpaket, Modell. Im Prüfmodus mit APP_MIKRO=… vorgegeben.
    func zustandLesen() async {
        if Store.isOverridden {
            zustand = vorgabe ?? Sprechzustand(rawValue: ProcessInfo.processInfo.environment["APP_MIKRO"] ?? "") ?? .bereit
            if zustand == .bereit, !hatModell() { zustand = .keinModell }
            return
        }
        let mikrofon = AVCaptureDevice.default(for: .audio) != nil
        let zugriff: Zugriff = switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .erlaubt
        case .denied: .abgelehnt
        case .restricted: .eingeschraenkt
        default: .nieGefragt
        }
        var sprache = Sprachstand.nichtMoeglich
        if let schreiber = await Sprachmodul.deutsch() { sprache = await Sprachmodul.stand(schreiber) }
        if ladeFortschritt != nil { sprache = .wirdGeladen }
        // Das Format kennt erst das laufende Mikrofon; hier zählt es als gültig, beim Start wird es geprüft.
        zustand = Sprechpruefung.zustand(mikrofon: mikrofon, zugriff: zugriff, format: Tonformat(abtastrate: 1, kanaele: 1),
                                         sprache: sprache, modell: hatModell())
    }

    /// Mikrofon-Knopf und Menü „Sprechen“: an oder aus. Hört es gerade für etwas anderes zu, wechselt es dorthin.
    func umschalten(_ ziel: Sprechziel) async {
        if startet { stoppWunsch = true; return }
        if let jetzt = self.ziel {
            await stoppen()
            if jetzt == ziel { return }
        }
        startet = true
        stoppWunsch = false
        defer { startet = false }
        await zustandLesen()
        guard zustand == .bereit else { frage = zustand; return }
        if !Store.isOverridden, AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            guard await AVCaptureDevice.requestAccess(for: .audio) else { zustand = .keinZugriff; frage = .keinZugriff; return }
        }
        guard !stoppWunsch else { return }
        verwerfen = false
        self.ziel = ziel
        do {
            try await quelle.starten(text: { [weak self] t in self?.fertig(t) },
                                     vorlaeufig: { [weak self] t in self?.vorlaeufig = t },
                                     abbruch: { [weak self] z in self?.abbrechen(z) })
        } catch {
            self.ziel = nil
            let z: Sprechzustand = switch error as? SprechFehler {
            case .format: .ungueltigesFormat
            case .sprache: .spracheNichtMoeglich
            default: .mikrofonBesetzt
            }
            zustand = z
            frage = z
            return
        }
        AccessibilityNotification.Announcement(String(localized: "Hört zu")).post()
        // „Fertig“ kam, während das Zuhören noch startete: jetzt gleich wieder aus.
        if stoppWunsch {
            startet = false
            await stoppen()
        }
    }

    private func fertig(_ text: String) {
        guard let ziel, !verwerfen, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        liefern(ziel, text)
        AccessibilityNotification.Announcement(String(localized: "Geschrieben: \(text)")).post()
    }

    /// Während des Zuhörens ging es nicht weiter: aufhören, behalten, was da ist, erklären.
    private func abbrechen(_ z: Sprechzustand) {
        Task {
            await stoppen()
            zustand = z
            frage = z
        }
    }

    /// Hört auf. `liefern: false`, wenn das Ziel schon gewechselt hat (eine andere Notiz): dann kommt nichts mehr an.
    func stoppen(liefern: Bool = true) async {
        guard hoertZu else { return }
        if !liefern { verwerfen = true }
        await quelle.stoppen()
        // Was bis zum Stopp halb erkannt war und nicht mehr fertig wurde, kommt noch mit.
        if !vorlaeufig.isEmpty { fertig(vorlaeufig) }
        vorlaeufig = ""
        ziel = nil
        verwerfen = false
        AccessibilityNotification.Announcement(String(localized: "Hört nicht mehr zu")).post()
    }

    /// „Sprachpaket laden“ in der Erklärung: Apple lädt Deutsch einmal auf den Mac (die Person hat es angestoßen);
    /// danach geht es ohne Internet. Mit Fortschritt, Fehler und Meldung.
    func sprachpaketLaden() async {
        guard !Store.isOverridden, ladeFortschritt == nil, let schreiber = await Sprachmodul.deutsch() else { return }
        do {
            guard let anfrage = try await AssetInventory.assetInstallationRequest(supporting: [schreiber]) else {
                await zustandLesen()
                return
            }
            ladeFortschritt = 0
            let beobachtung = anfrage.progress.observe(\.fractionCompleted) { [weak self] p, _ in
                let wert = p.fractionCompleted
                Task { @MainActor in self?.ladeFortschritt = wert }
            }
            try await anfrage.downloadAndInstall()
            beobachtung.invalidate()
            ladeFortschritt = nil
            meldung = String(localized: "Das Sprachpaket ist geladen. Sprechen geht jetzt, auch ohne Internet.")
        } catch {
            ladeFortschritt = nil
            meldung = String(localized: "Das Sprachpaket ließ sich nicht laden. Prüfe die Internetverbindung und versuch es noch einmal.")
        }
        await zustandLesen()
    }
}

extension AppModel {
    /// Mikrofon-Knopf und Bearbeiten > „Sprechen“: in die offene Notiz, wenn die Seite Notizen eine zeigt und der
    /// Chat nicht den Fokus hat; sonst in den Chat.
    func sprechenUmschalten(_ wunsch: Sprechziel? = nil) {
        let ziel = wunsch ?? (sidebar == .notizen && notizen.gewaehlt != nil && !chat.imFeld ? .notiz : .chat)
        if ziel == .chat, !sprechen.hoertZu { rechteSpalteZeigen(.chat) }
        Task { await sprechen.umschalten(ziel) }
    }

    /// Fertig Gesprochenes: in das Eingabefeld des Chats oder an die Einfügemarke der Notiz.
    func gesprochen(_ text: String, nach ziel: Sprechziel) {
        switch ziel {
        case .chat: chat.eingabe = Sprechpruefung.anhaengen(text, an: chat.eingabe)
        case .notiz: notizen.steuerung.einfuegen(text)
        }
    }
}

extension View {
    /// Die Erklärung, wenn Sprechen nicht geht, mit dem nächsten Schritt.
    func sprechenFrage(_ model: AppModel, einstellungen: @escaping () -> Void) -> some View {
        let s = model.sprechen
        return alert("Sprechen geht gerade nicht", isPresented: Binding(get: { s.frage != nil }, set: { if !$0 { s.frage = nil } }),
                     presenting: s.frage) { z in
            switch z {
            case .sprachpaketFehlt:
                Button("Sprachpaket laden") { Task { await s.sprachpaketLaden() } }
                Button("Abbrechen", role: .cancel) {}
            case .keinZugriff, .ungueltigesFormat:
                Button("Systemeinstellungen öffnen") {
                    let ziel = z == .keinZugriff ? "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
                                                 : "x-apple.systempreferences:com.apple.Sound-Settings.extension"
                    if let url = URL(string: ziel) { NSWorkspace.shared.open(url) }
                }
                Button("OK", role: .cancel) {}
            case .keinModell:
                Button("KI-Einstellungen…") { model.settingsTab = .ki; einstellungen() }
                Button("OK", role: .cancel) {}
            default:
                Button("OK", role: .cancel) {}
            }
        } message: { z in
            Text(Sprechpruefung.satz(z))
        }
        .alert(s.meldung ?? "", isPresented: Binding(get: { s.meldung != nil }, set: { if !$0 { s.meldung = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }
}

/// „Hört zu“: ein pulsierendes Mikrofon und was gerade erkannt wird. Mit „Bewegung reduzieren“ ruhig.
struct HoertZuAnzeige: View {
    @Environment(\.accessibilityReduceMotion) private var wenigBewegung
    let vorlaeufig: String
    let stoppen: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
            Image(systemName: "mic.fill")
                .foregroundStyle(.red)
                .symbolEffect(.pulse, options: .repeating, isActive: !wenigBewegung)
                .accessibilityHidden(true)
            Text(vorlaeufig.isEmpty ? String(localized: "Hört zu …") : vorlaeufig)
                .foregroundStyle(vorlaeufig.isEmpty ? .secondary : .primary)
                .lineLimit(2)
                .truncationMode(.head)
            Spacer()
            Button("Fertig", action: stoppen)
                .help("Nicht mehr zuhören (⌃⌥⌘S)")
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.sm)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(vorlaeufig.isEmpty ? "Hört zu" : "Hört zu: \(vorlaeufig)")
    }
}
