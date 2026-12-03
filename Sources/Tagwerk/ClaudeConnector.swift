import AppKit
import Network
import Security
import SwiftUI
import TagwerkKit

/// S-039: Claude Code arbeitet über einen Connector mit Mothership. Der Anschluss ist nur auf diesem Mac erreichbar
/// (127.0.0.1), nur offen, solange „Claude Code darf mit Mothership arbeiten“ an ist, und nur mit dem geheimen Schlüssel.
/// An und aus ist die Erlaubnis des Zwecks „Claude Code“ in der Internet-Pforte: so steht jede Anfrage im Protokoll.
@MainActor
@Observable
final class ConnectorModell {
    @ObservationIgnored weak var app: AppModel?

    var rechte: ConnectorRechte {
        didSet { Preferences.saveJSON(rechte, for: .connectorRechte) }
    }
    private(set) var schluessel: String
    /// Der Anschluss, an dem Mothership gerade antwortet; nil, solange er zu ist.
    private(set) var port: Int?
    private(set) var fehler: String?

    @ObservationIgnored private var server: ConnectorServer?

    init() {
        rechte = Preferences.json(.connectorRechte) ?? ConnectorRechte()
        schluessel = ""
    }

    /// Holt den Schlüssel aus dem Schlüsselbund; nur wenn es noch keinen gibt, entsteht ein neuer.
    /// Lässt sich der Schlüsselbund nicht lesen (gesperrt, Zugriff verweigert), bleibt der alte dort unangetastet.
    private func schluesselBereit() -> Bool {
        guard schluessel.isEmpty else { return true }
        switch Schluesselbund.lesen() {
        case .gefunden(let wert):
            schluessel = wert
        case .keiner:
            let neu = Connector.neuerSchluessel()
            guard Schluesselbund.sichern(neu) else {
                fehler = String(localized: "Mothership konnte den Schlüssel nicht im Schlüsselbund ablegen.")
                return false
            }
            schluessel = neu
        case .gesperrt:
            fehler = String(localized: "Mothership kommt gerade nicht an den Schlüsselbund. Versuch es nach dem Entsperren des Mac noch einmal.")
            return false
        }
        return true
    }

    var an: Bool {
        get { app?.internet.pforte.erlaubnis(.claudeCode) == .erlaubt }
        set { app?.internet.pforte.setzen(.claudeCode, newValue ? .erlaubt : .verboten) }
    }

    /// Im Prüfmodus ein freier Anschluss, damit kein Prüflauf dem Mothership der Person den Anschluss wegnimmt.
    var gewuenschterPort: Int { Store.isOverridden ? 0 : Connector.standardPort }

    var befehl: String { Connector.befehl(port: port ?? Connector.standardPort, schluessel: schluessel) }
    /// Derselbe Befehl, der Schlüssel verdeckt (zum Anzeigen).
    var befehlVerdeckt: String { Connector.befehl(port: port ?? Connector.standardPort, schluessel: "••••••••") }

    /// Öffnet oder schließt den Anschluss passend zum Schalter.
    func aktualisieren() {
        if an {
            guard server == nil else { return }
            fehler = nil
            guard schluesselBereit() else { return }
            let neu = ConnectorServer { [weak self] anfrage in
                await self?.beantworten(anfrage) ?? ConnectorAntwort(status: 403)
            }
            neu.bereit = { [weak self] port in self?.port = port }
            neu.gescheitert = { [weak self] belegt in
                self?.fehler = belegt
                    ? String(localized: "Der Anschluss \(String(Connector.standardPort)) ist auf diesem Mac schon belegt, etwa von einem zweiten Mothership. Schalte Claude Code aus und wieder ein, wenn es beendet ist.")
                    : String(localized: "Der Anschluss ließ sich nicht öffnen. Schalte Claude Code aus und wieder ein.")
                self?.port = nil
                self?.server = nil
            }
            server = neu
            neu.starten(port: gewuenschterPort)
        } else {
            server?.stoppen()
            server = nil
            port = nil
        }
    }

    func beantworten(_ anfrage: HTTPAnfrage) async -> ConnectorAntwort {
        guard let app else { return ConnectorAntwort(status: 403) }
        let antwort = await Connector.beantworten(anfrage, an: an, schluessel: schluessel, rechte: rechte, quelle: app,
                                                  jetzt: .now, kalender: app.kalender)
        if let was = antwort.was {
            app.internet.pforte.eingang(.claudeCode, von: "Claude Code", adresse: "127.0.0.1:\(port ?? 0)\(Connector.pfad)", was: was)
        }
        return antwort
    }

    func befehlKopieren() {
        // Nur auf diesem Mac (nicht über die Zwischenablage aufs iPhone) und als vertraulich markiert,
        // damit Programme für den Verlauf der Zwischenablage den Schlüssel nicht aufheben.
        let ablage = NSPasteboard.general
        ablage.prepareForNewContents(with: .currentHostOnly)
        ablage.setString(befehl, forType: .string)
        ablage.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        AccessibilityNotification.Announcement(String(localized: "Befehl kopiert")).post()
    }

    /// Ein neuer Schlüssel: der alte Befehl gilt danach nicht mehr.
    func neuerSchluessel() {
        let neu = Connector.neuerSchluessel()
        guard Schluesselbund.sichern(neu) else {
            fehler = String(localized: "Mothership konnte den Schlüssel nicht im Schlüsselbund ablegen.")
            return
        }
        schluessel = neu
    }
}

/// Ein kleiner HTTP-Anschluss nur auf 127.0.0.1: eine Anfrage je Verbindung, dann zu.
final class ConnectorServer {
    private var listener: NWListener?
    private let antworten: @MainActor (HTTPAnfrage) async -> ConnectorAntwort
    var bereit: (Int) -> Void = { _ in }
    /// Wahr: der Anschluss ist von einem anderen Programm belegt.
    var gescheitert: (Bool) -> Void = { _ in }
    /// Mehr gleichzeitige Verbindungen braucht Claude Code nicht.
    private var offen = 0
    static let hoechstens = 8

    init(antworten: @escaping @MainActor (HTTPAnfrage) async -> ConnectorAntwort) {
        self.antworten = antworten
    }

    func starten(port: Int) {
        let parameter = NWParameters.tcp
        parameter.acceptLocalOnly = true
        parameter.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: UInt16(port)) ?? .any)
        parameter.allowLocalEndpointReuse = true
        guard let neu = try? NWListener(using: parameter) else { gescheitert(false); return }
        listener = neu
        neu.stateUpdateHandler = { [weak self] zustand in
            MainActor.assumeIsolated {
                switch zustand {
                case .ready: self?.bereit(Int(neu.port?.rawValue ?? 0))
                case .failed(let fehler):
                    self?.gescheitert(fehler == .posix(.EADDRINUSE))
                    neu.cancel()
                default: break
                }
            }
        }
        neu.newConnectionHandler = { [weak self] verbindung in
            MainActor.assumeIsolated { self?.annehmen(verbindung) }
        }
        neu.start(queue: .main)
    }

    func stoppen() {
        listener?.cancel()
        listener = nil
    }

    private func annehmen(_ verbindung: NWConnection) {
        guard offen < Self.hoechstens else { verbindung.cancel(); return }
        offen += 1
        verbindung.stateUpdateHandler = { [weak self] zustand in
            MainActor.assumeIsolated {
                if case .cancelled = zustand { self?.offen -= 1 }
            }
        }
        let puffer = Puffer()
        verbindung.start(queue: .main)
        // Wer nach zehn Sekunden nichts Ganzes geschickt hat, fliegt raus.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(10))
            if !puffer.fertig { verbindung.cancel() }
        }
        lesen(verbindung, puffer)
    }

    private func lesen(_ verbindung: NWConnection, _ puffer: Puffer) {
        verbindung.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] daten, _, ende, fehler in
            MainActor.assumeIsolated {
                guard let self else { verbindung.cancel(); return }
                if let daten { puffer.daten.append(daten) }
                switch HTTPAnfrage.lesen(puffer.daten) {
                case .fertig(let anfrage, _):
                    puffer.fertig = true
                    Task { @MainActor in
                        let antwort = await self.antworten(anfrage)
                        verbindung.send(content: antwort.http, completion: .contentProcessed { _ in verbindung.cancel() })
                    }
                case .kaputt:
                    puffer.fertig = true
                    verbindung.send(content: ConnectorAntwort(status: 400).http, completion: .contentProcessed { _ in verbindung.cancel() })
                case .unvollstaendig:
                    if ende || fehler != nil { verbindung.cancel() } else { self.lesen(verbindung, puffer) }
                }
            }
        }
    }

    private final class Puffer {
        var daten = Data()
        var fertig = false
    }
}

/// Mothership als Quelle des Connectors: dieselben Wege wie Formulare und Chat. Was Claude anlegt, steht im
/// Internet-Protokoll und lässt sich wie jeder Eintrag löschen; es landet nicht auf dem ⌘Z der Person.
extension AppModel: ConnectorQuelle {
    func termine(von: Date, bis: Date) throws -> [Termin] {
        do { return try speicher.termine(von: von, bis: bis) } catch {
            throw ConnectorFehler("Mothership may not read the calendar. The person can allow it in System Settings > Privacy & Security > Calendars.")
        }
    }

    func terminAnlegen(_ termin: Termin) throws -> Termin {
        if eintragsFehler(.kalender) != nil {
            throw ConnectorFehler("Mothership may not add events to the calendar. The person can allow it in System Settings > Privacy & Security > Calendars.")
        }
        var neu = termin
        // Die Liste beginnt mit dem Standardkalender des Mac.
        if let erster = kalenderListe.first { neu.kalenderID = erster.id; neu.kalender = erster.titel }
        // Ohne Rückgängig und ohne Auswahl: ⌘Z der Person soll nie Claudes Termin statt ihrer eigenen Änderung treffen.
        return try terminEintragen(neu, undo: nil, auswaehlen: false)
    }

    func aufgaben() async throws -> [Aufgabe] {
        do { return try await speicher.aufgaben() } catch {
            throw ConnectorFehler("Mothership may not read Reminders. The person can allow it in System Settings > Privacy & Security > Reminders.")
        }
    }

    func aufgabeAnlegen(_ aufgabe: Aufgabe) throws -> Aufgabe {
        if eintragsFehler(.erinnerungen) != nil {
            throw ConnectorFehler("Mothership may not add reminders. The person can allow it in System Settings > Privacy & Security > Reminders.")
        }
        var neu = aufgabe
        if let erste = erinnerungsListen.first { neu.listeID = erste.id; neu.liste = erste.titel }
        return try aufgabeEintragen(neu, undo: nil, auswaehlen: false)
    }

    func notizen(suche: String) -> [ConnectorNotiz] {
        notizen.liste
            .filter { suche.isEmpty || $0.titel.localizedStandardContains(suche) || $0.volltext.localizedStandardContains(suche) }
            .sorted { $1.geaendert < $0.geaendert }
            .map { ConnectorNotiz(id: $0.id.uuidString, titel: $0.titel, geaendert: $0.geaendert) }
    }

    func notiz(_ id: String) -> (titel: String, text: String)? {
        guard let uuid = UUID(uuidString: id), let info = notizen.liste.first(where: { $0.id == uuid }) else { return nil }
        // Bilder und Diagramme stehen im Text als Platzhalter; Claude bekommt nur den Text.
        let text = notizen.text(uuid).string.replacingOccurrences(of: "\u{FFFC}", with: "")
        return (info.titel, text)
    }

    func notizAnlegen(titel: String, text: String) throws -> String {
        guard let id = notizen.anlegen(titel: titel, text: text) else {
            throw ConnectorFehler("Mothership could not create the note.")
        }
        return id.uuidString
    }
}

extension NotizenModell {
    /// Eine Notiz mit Titel und Text, ohne sie zu öffnen (für Claude Code).
    func anlegen(titel: String, text: String) -> UUID? {
        let inhalt = NSMutableAttributedString()
        for (teil, stil) in [(titel, Absatzstil.titel)] + text.components(separatedBy: "\n").map({ ($0, Absatzstil.text) }) {
            inhalt.append(NSAttributedString(string: teil + "\n", attributes: [.font: stil.schrift]))
        }
        return neuMitText(inhalt)
    }
}

/// Einstellungen > Claude Code.
struct ClaudeCodeSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var connector = model.connector
        Section {
            Toggle(isOn: $connector.an) {
                Text("Claude Code darf mit Mothership arbeiten")
                Text("Claude Code ist ein Programm von Anthropic. Eingeschaltet liest und legt es über einen Anschluss auf diesem Mac an, was du unten erlaubst. Was Claude liest, geht an Claude im Internet; jede Anfrage steht im Internet-Protokoll.")
            }
        }
        Section("Claude Code darf") {
            Toggle("Termine lesen", isOn: $connector.rechte.termine)
            Toggle("Aufgaben lesen", isOn: $connector.rechte.aufgaben)
            Toggle("Notizen lesen", isOn: $connector.rechte.notizen)
            Toggle(isOn: $connector.rechte.anlegen) {
                Text("Auch anlegen")
                Text("Neue Termine, Aufgaben und Notizen; ändern und löschen kann Claude nichts.")
            }
        }
        .disabled(!connector.an)
        Section {
            LabeledContent("Befehl") {
                Text(connector.befehlVerdeckt)
                    .font(.caption.monospaced())
                    .lineLimit(3)
                    .multilineTextAlignment(.trailing)
                    .textSelection(.disabled)
            }
            HStack {
                Button("Befehl kopieren") { connector.befehlKopieren() }
                    .help("Mit dem geheimen Schlüssel in die Zwischenablage")
                Button("Neuer Schlüssel") { connector.neuerSchluessel() }
                    .help("Der alte Befehl gilt danach nicht mehr")
                Spacer()
                if let fehler = connector.fehler {
                    Label(fehler, systemImage: "exclamationmark.triangle").foregroundStyle(.red).font(.callout)
                } else if let port = connector.port {
                    Label("Bereit auf diesem Mac (Anschluss \(String(port)))", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary).font(.callout)
                }
            }
        } header: {
            Text("Einrichten")
        } footer: {
            Text("Gib den Befehl einmal im Terminal ein. Danach kann Claude Code Mothership in jedem Ordner nutzen, solange Mothership geöffnet und der Schalter oben an ist. Was Claude anlegt, löschst du bei Bedarf wie jeden anderen Eintrag.")
                .foregroundStyle(.secondary)
        }
        .disabled(!connector.an)
    }
}
