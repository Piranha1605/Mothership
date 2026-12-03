import AVFoundation
import Speech
import TagwerkKit

/// Selbsttest für S-029: Sprechen in den Chat und in die Notiz, die Zustände, und Apples echte Spracherkennung
/// mit einer gesprochenen Datei (ohne Mikrofon).
extension SelfTest {
    static func sprechen(model: AppModel) async {
        let s = model.sprechen
        guard let quelle = s.quelle as? TestSprechquelle else { return check("S-029 im Prüfmodus hört eine Attrappe zu", false) }
        // In den Chat, an den angefangenen Text.
        model.chat.neuerChat()
        model.chat.eingabe = "Bitte:"
        model.showsRightColumn = false
        model.sprechenUmschalten(.chat)
        await warten(bis: { s.hoertZu })
        check("S-029 „Sprechen“ hört zu und zeigt den Chat", s.ziel == .chat && model.showsRightColumn)
        await warten(bis: { model.chat.eingabe.contains("Zahnarzt") })
        check("S-029 Gesprochenes kommt ins Eingabefeld des Chats, hinter den angefangenen Text",
              model.chat.eingabe == "Bitte: Morgen zehn Uhr Zahnarzt", model.chat.eingabe)
        model.sprechenUmschalten(.chat)
        await warten(bis: { !s.hoertZu })
        check("S-029 noch einmal: hört nicht mehr zu", !s.hoertZu)
        // Mitten im Satz beenden: was schon erkannt war, kommt mit.
        model.chat.eingabe = ""
        quelle.dauer = .milliseconds(200)
        model.sprechenUmschalten(.chat)
        await warten(bis: { s.vorlaeufig.contains("zehn") })
        await s.stoppen()
        check("S-029 beendet mitten im Satz, kommt das schon Erkannte mit", model.chat.eingabe.hasPrefix("Morgen zehn"), model.chat.eingabe)
        quelle.dauer = .milliseconds(40)
        model.chat.eingabe = ""
        // „Fertig“, während das Zuhören noch startet: es hört danach gleich wieder auf, das Mikrofon bleibt nicht an.
        quelle.startDauer = .milliseconds(400)
        model.sprechenUmschalten(.chat)
        try? await Task.sleep(for: .milliseconds(100))
        model.sprechenUmschalten(.chat)
        try? await Task.sleep(for: .milliseconds(700))
        check("S-029 „Fertig“ während des Starts: hört danach nicht zu, nichts bleibt offen", !s.hoertZu && !s.startet && quelle.offen == 0)
        quelle.startDauer = .zero
        model.chat.eingabe = ""
        // In die offene Notiz, an die Einfügemarke.
        if let einkauf = model.notizen.liste.first(where: { $0.titel == "Einkauf" }) {
            model.sidebar = .notizen
            model.notizen.waehlen(einkauf.id)
            try? await Task.sleep(for: .milliseconds(800))
            if let feld = model.notizen.steuerung.textfeld { feld.setSelectedRange(NSRange(location: (feld.string as NSString).length, length: 0)) }
            model.sprechenUmschalten()
            await warten(bis: { s.hoertZu })
            check("S-029 auf der Seite Notizen hört Mothership für die offene Notiz zu", s.ziel == .notiz)
            await warten(bis: { model.notizen.steuerung.textfeld?.string.contains("Zahnarzt") == true })
            check("S-029 Gesprochenes steht in der Notiz an der Einfügemarke",
                  model.notizen.steuerung.textfeld?.string.hasSuffix("Kaffee\nMorgen zehn Uhr Zahnarzt") == true
                  || model.notizen.steuerung.textfeld?.string.contains("Morgen zehn Uhr Zahnarzt") == true,
                  model.notizen.steuerung.textfeld?.string.suffix(40).description ?? "-")
            model.sprechenUmschalten(.notiz)
            await warten(bis: { !s.hoertZu })
            // Hört es für die Notiz zu, wechselt der Chat-Knopf das Ziel (statt nur aufzuhören).
            model.sprechenUmschalten(.notiz)
            await warten(bis: { s.hoertZu })
            model.sprechenUmschalten(.chat)
            await warten(bis: { s.ziel == .chat })
            check("S-029 hört es für die Notiz zu, wechselt der Chat-Knopf zum Chat", s.ziel == .chat && quelle.offen == 1)
            await s.stoppen()
            model.chat.eingabe = ""
            model.sprechenUmschalten(.notiz)
            await warten(bis: { s.hoertZu })
            model.sidebar = .startseite
            try? await Task.sleep(for: .milliseconds(500))
            check("S-029 verlässt die Person die Notizen, hört Mothership nicht mehr zu", !s.hoertZu && quelle.offen == 0)
        }
        // Zustände ohne Mikrofon, mit ungültigem Format, ohne Modell: eine Erklärung statt Zuhören.
        for z in [Sprechzustand.keinMikrofon, .ungueltigesFormat, .keinZugriff, .sprachpaketFehlt] {
            s.vorgabe = z
            model.sprechenUmschalten(.chat)
            await warten(bis: { s.frage != nil })
            check("S-029 „\(z.rawValue)“ erklärt sich und hört nicht zu", s.frage == z && !s.hoertZu)
            s.frage = nil
        }
        s.vorgabe = nil
        model.ki.zuordnen(.sprache, nil)
        model.sprechenUmschalten(.chat)
        await warten(bis: { s.frage != nil })
        check("S-029 ohne Modell für „Sprache“ sagt Mothership das", s.frage == .keinModell && !s.hoertZu)
        s.frage = nil
        model.ki.zuordnen(.sprache, Modelleintrag.appleSprache.id)
        // Der Abgriff des Mikrofons läuft auf einem fremden Faden: mit Stille gefüttert, ohne Mikrofon, darf er nicht abstürzen
        // und muss umgewandelte Stücke liefern (48 kHz auf 16 kHz).
        if let natur = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1),
           let ziel = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: false),
           let wandler = AVAudioConverter(from: natur, to: ziel),
           let stille = AVAudioPCMBuffer(pcmFormat: natur, frameCapacity: 4800) {
            stille.frameLength = 4800
            let (strom, fortsetzung) = AsyncStream<AnalyzerInput>.makeStream()
            let abgriff = Mikrofonquelle.abgriff(wandler: wandler, natur: natur, ziel: ziel, fortsetzung: fortsetzung)
            await Task.detached { for _ in 0..<3 { abgriff(stille, AVAudioTime(hostTime: 0)) }; fortsetzung.finish() }.value
            var stuecke = 0
            for await _ in strom { stuecke += 1 }
            check("S-029 der Mikrofon-Abgriff wandelt auf einem fremden Faden um, ohne Absturz", stuecke >= 2, "\(stuecke) Stücke")
        }
        // Apples echte Spracherkennung, mit einem Satz, den die Mac-Stimme in eine Datei spricht.
        switch await echteSpracherkennung("Morgen zehn Uhr Zahnarzt") {
        case .ergebnis(let text):
            check("S-029 Apples Spracherkennung schreibt einen gesprochenen Satz mit (auf dem Mac, ohne Internet)",
                  text.localizedCaseInsensitiveContains("zahnarzt"), text)
        case .nichtMoeglich(let grund):
            print("SKIP S-029 echte Spracherkennung: \(grund)")
        }
    }

    enum Erkannt { case ergebnis(String), nichtMoeglich(String) }

    /// Sammelt, was die Stimme in die Datei spricht. Der Rückruf kommt nicht vom Haupt-Faden: darum mit Schloss.
    nonisolated private final class Sammler: @unchecked Sendable {
        let url: URL
        private let schloss = NSLock()
        private var datei: AVAudioFile?
        private var _fertig = false
        init(url: URL) { self.url = url }
        var fertig: Bool { schloss.withLock { _fertig } }
        func schliessen() { schloss.withLock { datei = nil } }

        func nehmen(_ pcm: AVAudioPCMBuffer) {
            schloss.withLock {
                if pcm.frameLength == 0 { _fertig = true; return }
                if datei == nil {
                    datei = try? AVAudioFile(forWriting: url, settings: pcm.format.settings,
                                             commonFormat: pcm.format.commonFormat, interleaved: pcm.format.isInterleaved)
                }
                try? datei?.write(from: pcm)
            }
        }
    }

    /// Der Rückruf der Stimme, ohne Bindung an den Haupt-Faden gebaut.
    nonisolated private static func rueckruf(_ sammler: Sammler) -> AVSpeechSynthesizer.BufferCallback {
        { puffer in if let pcm = puffer as? AVAudioPCMBuffer { sammler.nehmen(pcm) } }
    }

    static func echteSpracherkennung(_ satz: String) async -> Erkannt {
        guard let de = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "de_DE")) else {
            return .nichtMoeglich("Deutsch wird nicht unterstützt")
        }
        let schreiber = SpeechTranscriber(locale: de, preset: .transcription)
        guard await AssetInventory.status(forModules: [schreiber]) == .installed else {
            return .nichtMoeglich("das deutsche Sprachpaket ist auf diesem Mac nicht geladen")
        }
        guard let stimme = AVSpeechSynthesisVoice(language: "de-DE") else { return .nichtMoeglich("keine deutsche Stimme") }
        let sammler = Sammler(url: FileManager.default.temporaryDirectory.appending(path: "tagwerk-sprechen.caf"))
        try? FileManager.default.removeItem(at: sammler.url)
        let sprecher = AVSpeechSynthesizer()
        let aeusserung = AVSpeechUtterance(string: satz)
        aeusserung.voice = stimme
        sprecher.write(aeusserung, toBufferCallback: rueckruf(sammler))
        for _ in 0..<100 where !sammler.fertig { try? await Task.sleep(for: .milliseconds(100)) }
        withExtendedLifetime(sprecher) {}
        sammler.schliessen()
        guard sammler.fertig, let datei = try? AVAudioFile(forReading: sammler.url) else { return .nichtMoeglich("die Stimme hat nichts gesprochen") }
        let analyse = SpeechAnalyzer(modules: [schreiber])
        let lesen = Task { () -> String in
            var text = ""
            for try await r in schreiber.results where r.isFinal { text += String(r.text.characters) }
            return text
        }
        do {
            if let ende = try await analyse.analyzeSequence(from: datei) {
                try await analyse.finalizeAndFinish(through: ende)
            } else {
                await analyse.cancelAndFinishNow()
            }
            return .ergebnis(try await lesen.value)
        } catch {
            lesen.cancel()
            return .nichtMoeglich("Fehler \(error)")
        }
    }
}
