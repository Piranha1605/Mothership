import AppKit
import SwiftUI
import Synchronization
import TagwerkKit

/// S-087: Claude über das Abo der Person. Mothership sucht Claude Code auf diesem Mac, prüft die Anmeldung und ruft es
/// für eine Aufgabe auf (ohne Werkzeuge, in einem leeren Ordner, ohne Schlüssel aus der Umgebung). Aus, bis die Person
/// es unter Einstellungen > KI einschaltet und zustimmt.
@Observable
final class ClaudeModell {
    enum Stand: Equatable {
        case unbekannt, sucht, fehlt, nichtAngemeldet, ohneAbo, bereit
    }

    private(set) var stand: Stand = .unbekannt
    /// Wo Claude Code liegt; nil, solange es nicht gefunden ist.
    private(set) var ort: String?
    /// Das Fenster „Claude über dein Abo einschalten?“.
    var zustimmungOffen = false
    /// Im Prüflauf: das Schein-Claude (ein Skript in /tmp); ohne: „nicht gefunden“. Nie das echte.
    static var testOrt: String?
    /// Die laufende Prüfung; wer währenddessen fragt, wartet auf sie (statt „nicht bereit“ zu hören).
    @ObservationIgnored private var pruefLauf: Task<Void, Never>?

    /// Sucht Claude Code und fragt, ob es angemeldet ist (nur `loggedIn` und `authMethod`).
    func pruefen() async {
        if let laufend = pruefLauf { return await laufend.value }
        let lauf = Task { await self.pruefenJetzt() }
        pruefLauf = lauf
        await lauf.value
        pruefLauf = nil
    }

    private func pruefenJetzt() async {
        stand = .sucht
        let gefunden: String?
        if Store.isOverridden {
            gefunden = Self.testOrt
        } else {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let orte = ClaudeAbo.orte(home: home, pfad: ProcessInfo.processInfo.environment["PATH"])
            gefunden = ClaudeAbo.finden(orte) { FileManager.default.isExecutableFile(atPath: $0) }
        }
        ort = gefunden
        guard let gefunden else { stand = .fehlt; return }
        let daten = await ClaudeLauf.ausgabe(ort: gefunden, argumente: ["auth", "status", "--json"], zeit: .seconds(15))
        guard let anmeldung = daten.flatMap(ClaudeAbo.anmeldung(json:)), anmeldung.angemeldet else { stand = .nichtAngemeldet; return }
        stand = anmeldung.ueberAbo ? .bereit : .ohneAbo
    }

    /// Wo Claude Code liegt, nur wenn es mit dem Abo angemeldet ist; nach einem Neustart sieht es erst nach.
    func bereiterOrt() async -> String? {
        if stand == .unbekannt || stand == .sucht { await pruefen() }
        return stand == .bereit ? ort : nil
    }

    /// „Bei Claude anmelden …“: öffnet das Terminal mit der Anmeldung von Claude Code (`ClaudeAbo.anmeldeSkript`), damit
    /// die Person nichts eintippen muss. Im Prüflauf entsteht nur das Skript (kein Terminal); sein Pfad kommt zurück.
    @discardableResult
    func anmelden() -> URL? {
        guard let ort else { return nil }
        let ordner = FileManager.default.temporaryDirectory.appendingPathComponent("Mothership-Anmeldung", isDirectory: true)
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let skript = ordner.appendingPathComponent("Bei Claude anmelden.command")
        try? FileManager.default.removeItem(at: skript)
        guard FileManager.default.createFile(atPath: skript.path, contents: Data(ClaudeAbo.anmeldeSkript(ort: ort).utf8),
                                             attributes: [.posixPermissions: 0o700]) else { return nil }
        guard !Store.isOverridden,
              let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return skript }
        NSWorkspace.shared.open([skript], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
        return skript
    }

    /// Im Prüflauf: wieder wie nach dem Start (nichts gesucht).
    func zuruecksetzen() {
        stand = .unbekannt
        ort = nil
    }

    /// Der Satz unter dem Schalter.
    var satz: String {
        switch stand {
        case .unbekannt, .sucht: String(localized: "Mothership sucht Claude Code auf diesem Mac …")
        case .fehlt: String(localized: "Claude Code ist auf diesem Mac nicht installiert. Installiere es von claude.com/code und melde dich mit deinem Abo an. Alles andere geht ohne Claude.")
        case .nichtAngemeldet: String(localized: "Claude Code ist installiert, aber nicht angemeldet. Klick auf „Bei Claude anmelden …“ und melde dich im Terminal mit deinem Abo an.")
        case .ohneAbo: String(localized: "Claude Code ist nicht mit einem Claude-Abo angemeldet. Mothership nutzt nur das Abo, nie einen API-Schlüssel.")
        case .bereit: String(localized: "Claude Code ist da und mit deinem Abo angemeldet.")
        }
    }
}

/// Startet Claude Code und liest seine Ausgabe. Ein leerer Arbeitsordner je Lauf, der danach wieder geht, oder ein
/// gegebener (die Projektkopie), der bleibt; auf Wunsch in der Sperre des Betriebssystems (`Claudesperre`).
nonisolated enum ClaudeLauf {
    /// Ein laufendes Claude Code; beendet, wenn niemand mehr zuhört, die Zeit um ist oder Claude ausgeschaltet wird.
    private final class Prozess: @unchecked Sendable {
        let prozess = Process()
        let ordner: URL
        /// Der Arbeitsordner ist eigens für diesen Lauf angelegt und geht danach wieder.
        let eigenerOrdner: Bool
        /// Die Anweisungen in einer eigenen Datei neben dem Arbeitsordner (nur für die Person lesbar).
        let anweisungen: URL
        /// In der Sperre: ein eigener Temp-Ordner nur für diesen Lauf (`TMPDIR`); der einzige Ort außer `~/.claude`, an dem
        /// Claude Code schreiben darf. Geht nach dem Lauf.
        let laufTmp: URL?
        private let schloss = NSLock()
        private var _grund: KIFehler?
        private var _beendet = false
        private var _warter: CheckedContinuation<Void, Never>?
        /// Warum Mothership den Lauf beendet hat (Zeit um, Claude aus); nil, solange es ihn nicht beendet hat.
        var grund: KIFehler? { schloss.withLock { _grund } }

        /// `arbeitsordner`: wo Claude Code läuft; nil: ein leerer Ordner nur für diesen Lauf. `sperre`: ein Profil für
        /// `/usr/bin/sandbox-exec`, in dem Claude Code dann läuft.
        init(ort: String, argumente: [String], anweisungen text: String?, arbeitsordner: URL?, sperre: String?) throws {
            let kennung = UUID().uuidString
            let tmp = FileManager.default.temporaryDirectory
            ordner = arbeitsordner ?? tmp.appendingPathComponent("Mothership-Claude-\(kennung)", isDirectory: true)
            eigenerOrdner = arbeitsordner == nil
            anweisungen = tmp.appendingPathComponent("Mothership-Claude-\(kennung).txt")
            if eigenerOrdner { try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true) }
            var argumente = argumente
            if let text {
                guard FileManager.default.createFile(atPath: anweisungen.path, contents: Data(text.utf8),
                                                     attributes: [.posixPermissions: 0o600]) else { throw KIFehler.claudeAntwortetNicht }
                argumente += ClaudeAbo.anweisungen(datei: anweisungen.path)
            }
            var umgebung = ClaudeAbo.umgebung(ProcessInfo.processInfo.environment, ort: ort)
            if let sperre {
                let eigenerTmp = tmp.appendingPathComponent("Mothership-Claude-\(kennung)-tmp", isDirectory: true)
                try FileManager.default.createDirectory(at: eigenerTmp, withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
                laufTmp = eigenerTmp
                // Die Sperre prüft echte Pfade (/var → /private/var).
                let echt = Claudesperre.echterPfad(eigenerTmp.path)
                umgebung["TMPDIR"] = echt + "/"
                prozess.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
                prozess.arguments = ["-D", "\(Claudesperre.tmpParameter)=\(echt)", "-p", sperre, ort] + argumente
            } else {
                laufTmp = nil
                prozess.executableURL = URL(fileURLWithPath: ort)
                prozess.arguments = argumente
            }
            prozess.environment = umgebung
            prozess.currentDirectoryURL = ordner
            prozess.standardError = ClaudeLauf.fehlerAusgabe() ?? FileHandle.nullDevice
            prozess.terminationHandler = { [weak self] _ in self?.endeMelden() }
        }
        /// Wartet, bis der Prozess beendet ist. Nicht `waitUntilExit`: das wartet auf einem Faden des Swift-Pools
        /// manchmal ewig, wenn der Prozess sehr schnell endet (im Selbsttest `quellen` mit `nc -z` nachgestellt).
        func endeAbwarten() async {
            await withCheckedContinuation { (warter: CheckedContinuation<Void, Never>) in
                let schon = schloss.withLock { () -> Bool in
                    if _beendet { return true }
                    _warter = warter
                    return false
                }
                if schon { warter.resume() }
            }
        }
        private func endeMelden() {
            let warter = schloss.withLock { () -> CheckedContinuation<Void, Never>? in
                _beendet = true
                defer { _warter = nil }
                return _warter
            }
            warter?.resume()
        }
        func beenden(_ grund: KIFehler? = nil) {
            schloss.withLock { if _grund == nil { _grund = grund } }
            if prozess.isRunning { prozess.terminate() }
            if eigenerOrdner { try? FileManager.default.removeItem(at: ordner) }
            if let laufTmp { try? FileManager.default.removeItem(at: laufTmp) }
            try? FileManager.default.removeItem(at: anweisungen)
        }
    }

    /// Nur der Selbsttest setzt das: dann hängt jeder Lauf stderr von Claude Code an diese Datei an (das Schein-Claude
    /// meldet dort, welche Fragen es bekam; in der Sperre darf es ja nirgends sonst schreiben). Sonst geht stderr verloren.
    static let fehlerProtokoll = Mutex<URL?>(nil)

    private static func fehlerAusgabe() -> FileHandle? {
        guard let datei = fehlerProtokoll.withLock({ $0 }) else { return nil }
        let fd = open(datei.path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
        return fd >= 0 ? FileHandle(fileDescriptor: fd, closeOnDealloc: true) : nil
    }

    /// Die laufenden Claude Code, damit Ausschalten sie beenden kann.
    private final class Laufliste: @unchecked Sendable {
        private let schloss = NSLock()
        private var laeufe: [ObjectIdentifier: Prozess] = [:]
        func dazu(_ p: Prozess) { schloss.withLock { laeufe[ObjectIdentifier(p)] = p } }
        func weg(_ p: Prozess) { _ = schloss.withLock { laeufe.removeValue(forKey: ObjectIdentifier(p)) } }
        func alle() -> [Prozess] { schloss.withLock { Array(laeufe.values) } }
    }
    private static let laufende = Laufliste()

    /// Beendet jedes laufende Claude Code (beim Ausschalten); die Anfragen enden mit „Claude ist ausgeschaltet“.
    static func alleBeenden() {
        for lauf in laufende.alle() { lauf.beenden(.claudeAus) }
    }

    /// Die Ausgabe Zeile für Zeile; `eingabe` geht über stdin hinein, `anweisungen` über eine Datei. Endet Claude Code
    /// mit einem Fehler, läuft die Zeit ab oder wird Claude ausgeschaltet, endet der Strom mit einem Fehler.
    /// `arbeitsordner`: wo Claude Code läuft (wird weder angelegt noch gelöscht); ohne: ein leerer Ordner nur für diesen
    /// Lauf. `sperre`: Profil aus `Claudesperre.profil`, der Prozess startet dann als `/usr/bin/sandbox-exec -p <sperre> <ort> …`.
    static func zeilen(ort: String, argumente: [String], eingabe: String, anweisungen: String? = nil,
                       zeit: Duration = .seconds(300), arbeitsordner: URL? = nil,
                       sperre: String? = nil) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { fortsetzung in
            let lauf: Prozess
            do {
                lauf = try Prozess(ort: ort, argumente: argumente, anweisungen: anweisungen, arbeitsordner: arbeitsordner, sperre: sperre)
            } catch {
                return fortsetzung.finish(throwing: KIFehler.claudeAntwortetNicht)
            }
            let aus = Pipe(), ein = Pipe()
            lauf.prozess.standardOutput = aus
            lauf.prozess.standardInput = ein
            // Endet Claude Code, bevor es die Frage gelesen hat, darf das Schreiben Mothership nicht beenden (SIGPIPE).
            _ = fcntl(ein.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            let arbeit = Task.detached {
                laufende.dazu(lauf)
                defer { laufende.weg(lauf); lauf.beenden() }
                do {
                    try Task.checkCancellation()
                    try lauf.prozess.run()
                    // Abgebrochen zwischen Prüfen und Start: gleich wieder beenden.
                    if Task.isCancelled { lauf.beenden(); throw CancellationError() }
                    // Die Wache läuft schon beim Schreiben: liest Claude Code die Frage nie, hält sonst das Schreiben ewig an.
                    let wache = Task.detached { try? await Task.sleep(for: zeit); if !Task.isCancelled { lauf.beenden(.claudeAntwortetNicht) } }
                    defer { wache.cancel() }
                    try? ein.fileHandleForWriting.write(contentsOf: Data(eingabe.utf8))
                    try? ein.fileHandleForWriting.close()
                    for try await zeile in aus.fileHandleForReading.bytes.lines {
                        fortsetzung.yield(zeile)
                    }
                    await lauf.endeAbwarten()
                    try Task.checkCancellation()
                    if let grund = lauf.grund { throw grund }
                    if lauf.prozess.terminationStatus != 0 { throw KIFehler.claudeAntwortetNicht }
                    fortsetzung.finish()
                } catch {
                    fortsetzung.finish(throwing: Task.isCancelled ? CancellationError() : (lauf.grund ?? error as? KIFehler ?? .claudeAntwortetNicht))
                }
            }
            fortsetzung.onTermination = { _ in
                arbeit.cancel()
                lauf.beenden()
            }
        }
    }

    /// Die ganze Ausgabe eines kurzen Aufrufs (`auth status`); nil, wenn er scheitert oder zu lange braucht.
    static func ausgabe(ort: String, argumente: [String], zeit: Duration) async -> Data? {
        var daten = Data()
        do {
            for try await zeile in zeilen(ort: ort, argumente: argumente, eingabe: "", zeit: zeit) { daten.append(Data((zeile + "\n").utf8)) }
        } catch {
            return nil
        }
        return daten
    }
}

/// Claude über das Abo als Anbieter für eine Aufgabe (Chat, Recherche, Erkennen, Notiz, Diagramm). Jede Anfrage geht
/// erst durch die Sperrliste, dann durch die Internet-Pforte (Leuchte und Protokoll), dann an Claude Code.
final class ClaudeKI: KIAnbieter {
    /// Wo Claude Code liegt, wenn es bereit ist (mit dem Abo angemeldet); nil sonst. Darf erst nachsehen.
    private let ort: @MainActor () async -> String?
    private let pforte: Internetpforte
    /// Was im Protokoll steht („Claude: Frage im Chat“).
    private let was: String
    /// Der bisherige Chat; jede Anfrage ist eine neue Sitzung von Claude Code, der Verlauf reist im Text mit.
    private var verlauf: [(frage: String, antwort: String)] = []
    private var rahmen = ""
    static let verlaufGrenze = 10

    init(ort: @escaping @MainActor () async -> String?, pforte: Internetpforte, was: String) {
        self.ort = ort
        self.pforte = pforte
        self.was = was
    }

    /// Ein Strom aus Antworttext (jedes Mal der ganze bisherige), mit Eintrag im Protokoll von Anfang bis Ende.
    /// Fertig ist eine Antwort nur mit dem Schluss von Claude Code; abgebrochen, abgelaufen oder abgestürzt ist sie es nicht.
    private func strom(_ text: String, anweisungen: String, was: String) -> AsyncThrowingStream<String, Error> {
        let ortFinden = ort, pforte = pforte
        return antwortStrom { fortsetzung in
            if let grund = Cloudsperre.pruefen(text + "\n" + anweisungen) { throw KIFehler.nichtFuerClaude(grund.satz) }
            guard pforte.erlaubnis(.claude) == .erlaubt else { throw KIFehler.claudeAus }
            guard let ort = await ortFinden() else { throw KIFehler.claudeAntwortetNicht }
            let id: UUID
            do {
                id = try await pforte.verbindungBeginnen(.claude, ziel: ClaudeAbo.ziel, adresse: "Claude Code", was: was, fragen: false)
            } catch {
                throw KIFehler.claudeAus
            }
            var bisher = "", ende = "", fertig = false
            do {
                for try await zeile in ClaudeLauf.zeilen(ort: ort, argumente: ClaudeAbo.stromArgumente, eingabe: text,
                                                         anweisungen: anweisungen) {
                    switch ClaudeAbo.lesen(zeile: zeile) {
                    case .text(let stueck):
                        bisher += stueck
                        fortsetzung.yield(bisher)
                    case .ende(let ganz):
                        ende = ganz
                        fertig = true
                    case .fehler: throw KIFehler.claudeAntwortetNicht
                    case nil: continue
                    }
                }
                try Task.checkCancellation()
                guard fertig else { throw KIFehler.claudeAntwortetNicht }
                if bisher.isEmpty, !ende.isEmpty {
                    bisher = ende
                    fortsetzung.yield(bisher)
                }
                guard !bisher.isEmpty else { throw KIFehler.claudeAntwortetNicht }
                pforte.verbindungBeenden(id, .fertig)
            } catch is CancellationError {
                pforte.verbindungBeenden(id, .abgebrochen)
                throw CancellationError()
            } catch {
                pforte.verbindungBeenden(id, Task.isCancelled ? .abgebrochen : .fehlgeschlagen)
                throw Task.isCancelled ? CancellationError() : error
            }
        }
    }

    /// Die ganze Antwort auf eine einzelne Frage mit eigenen Anweisungen.
    private func fragen(_ text: String, anweisungen: String, was: String) async throws -> String {
        var letzte = ""
        for try await teil in strom(text, anweisungen: anweisungen, was: was) { letzte = teil }
        return letzte
    }

    func antworten(frage: String, anweisungen: String, neuerChat: Bool) -> AsyncThrowingStream<String, Error> {
        if neuerChat || rahmen.isEmpty {
            verlauf = []
            rahmen = anweisungen
        }
        let text = ClaudeAbo.gespraech(Array(verlauf.suffix(Self.verlaufGrenze)), frage: frage)
        let innen = strom(text, anweisungen: rahmen, was: was)
        return antwortStrom { [weak self] fortsetzung in
            var bisher = ""
            for try await teil in innen {
                bisher = teil
                fortsetzung.yield(teil)
            }
            // Abgebrochen: die halbe Antwort kommt nicht in den Verlauf.
            try Task.checkCancellation()
            self?.verlauf.append((frage: frage, antwort: bisher))
        }
    }

    func erkennen(_ satz: String, jetzt: Date) async throws -> Erkennung {
        let anweisungen = Erkennungsrahmen.anweisungen(jetzt: jetzt) + """

        Antworte nur mit einem JSON-Objekt mit den Feldern art („termin“, „aufgabe“ oder „keins“), titel, datum, uhrzeit,
        dauerMinuten und dringlichkeit („keine“, „niedrig“, „mittel“ oder „hoch“).
        """
        let antwort = try await fragen(satz, anweisungen: anweisungen, was: String(localized: "Claude: Eintrag im Chat erkennen"))
        return Programmantwort.erkennungen(antwort).first ?? Erkennung(art: "keins", titel: "")
    }

    func aufgabenLesen(_ notiz: String, jetzt: Date) async throws -> [Erkennung] {
        let anweisungen = Notizaufgaben.anweisungen(jetzt: jetzt) + """

        Antworte nur mit einer JSON-Liste von Objekten mit den Feldern titel, datum und dringlichkeit.
        """
        let antwort = try await fragen(notiz, anweisungen: anweisungen, was: String(localized: "Claude: Aufgaben aus einer Notiz"))
        return Programmantwort.erkennungen(antwort, art: "aufgabe")
    }

    func diagrammZeichnen(_ anfrage: String) async throws -> String {
        try await fragen(anfrage, anweisungen: DiagrammKI.anweisungen, was: String(localized: "Claude: Diagramm zeichnen"))
    }
}

extension AppModel {
    /// Nach der Zustimmung: „Claude“ darf hinaus, Claude steht unter den Modellen. Voreingestellt bleibt die KI auf dem Mac.
    func claudeEinschalten() {
        internet.pforte.setzen(.claude, .erlaubt)
        ki.verwaltung.claude(true)
    }

    /// Aus: „Claude“ darf nicht mehr hinaus; was Claude hatte, übernimmt wieder die Apple-KI.
    func claudeAusschalten() {
        internet.pforte.setzen(.claude, .verboten)
        ki.verwaltung.claude(false)
        // Was noch läuft, endet jetzt (die Anfrage sagt „Claude ist ausgeschaltet“).
        ClaudeLauf.alleBeenden()
    }

    /// E-Mails und Notizen liest nur die KI auf diesem Mac: hat Claude den Chat, nimmt Mothership dafür die Apple-KI.
    var anbieterAufDemMac: KIAnbieter? { chat.anbieter is ClaudeKI ? standardKI : chat.anbieter }

    /// Ein frischer Anbieter für Claude, wenn das Modell der Aufgabe Claude ist.
    func claudeAnbieter(fuer aufgabe: Modellaufgabe) -> ClaudeKI? {
        guard ki.verwaltung.modell(fuer: aufgabe)?.herkunft == .claude else { return nil }
        return ClaudeKI(ort: { [weak self] in await self?.claude.bereiterOrt() }, pforte: internet.pforte,
                        was: String(localized: "Claude: Frage im \(aufgabe.name)"))
    }
}

/// Einstellungen > KI: „Claude über dein Abo“.
struct ClaudeAboSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let claude = model.claude
        let an = model.ki.verwaltung.claudeAn
        Section {
            Toggle("Claude über dein Abo", isOn: Binding(get: { an }, set: { neu in
                if neu { claude.zustimmungOffen = true } else { model.claudeAusschalten() }
            }))
            .disabled(!an && claude.stand != .bereit)
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Label {
                    Text(claude.satz).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: claude.stand == .bereit ? "checkmark.circle.fill" : "info.circle")
                        .foregroundStyle(claude.stand == .bereit ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                }
                .font(.callout)
                Spacer()
                if claude.stand == .nichtAngemeldet {
                    Button("Bei Claude anmelden …") { claude.anmelden() }
                        .help("Öffnet das Terminal mit der Anmeldung von Claude Code; du musst nichts eintippen.")
                }
                Button("Erneut prüfen") { Task { await claude.pruefen() } }
                    .disabled(claude.stand == .sucht)
            }
        } header: {
            Text("Claude")
        } footer: {
            Text("Claude antwortet aus dem Internet, über Claude Code auf diesem Mac und dein Claude-Abo. Eingeschaltet wählst du Claude oben je Aufgabe; voreingestellt bleibt die KI auf dem Mac. Jede Anfrage steht in der Internet-Leuchte.")
                .foregroundStyle(.secondary)
        }
        .task { if claude.stand == .unbekannt { await claude.pruefen() } }
        // Zurück aus dem Terminal: nach der Anmeldung gleich wieder nachsehen.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if claude.stand == .nichtAngemeldet { Task { await claude.pruefen() } }
        }
        .sheet(isPresented: Binding(get: { claude.zustimmungOffen }, set: { claude.zustimmungOffen = $0 })) {
            ClaudeZustimmung()
        }
    }
}

/// Das Fenster vor dem Einschalten: was hinausgeht, was nie, und wo es steht.
struct ClaudeZustimmung: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("Claude über dein Abo einschalten?").font(.headline)
            VStack(alignment: .leading, spacing: Space.md) {
                Label("Was du Claude fragst, geht über Claude Code an Anthropic, mit deinem Abo. Dazu kommt, was die Aufgabe braucht: im Chat deine Termine der nächsten Woche und deine offenen Aufgaben.",
                      systemImage: "arrow.up.forward.circle")
                Label("Nie hinaus gehen der private Ordner, Schlüssel und Passwörter und Wiki-Seiten mit „cloud: false“. E-Mails und Notizen liest weiter nur die KI auf diesem Mac.",
                      systemImage: "lock")
                Label("Claude ist danach für keine Aufgabe voreingestellt. Du wählst es unter Aufgaben; jede Anfrage steht in der Internet-Leuchte und im Protokoll.",
                      systemImage: "list.bullet.rectangle")
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Abbrechen") { model.claude.zustimmungOffen = false }
                    .keyboardShortcut(.cancelAction)
                Button("Einschalten") {
                    model.claudeEinschalten()
                    model.claude.zustimmungOffen = false
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Space.xl)
        .frame(width: 440)
        .fitsContent()
        .noInitialFocus()
    }
}
