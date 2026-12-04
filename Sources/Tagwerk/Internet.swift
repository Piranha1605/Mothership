import SwiftUI
import TagwerkKit

/// Die Internet-Leuchte, das Internet-Protokoll und die Frage um Erlaubnis (S-014).
/// Alles, was Mothership ins Internet schickt, geht durch `pforte`; hier liegt nur, was die Oberfläche dazu braucht.
@Observable
final class InternetModell {
    let pforte: Internetpforte
    /// Die offene Frage „Darf Mothership für … ins Internet?“.
    private(set) var frage: Zweck?
    /// Das Protokoll-Fenster an der Leuchte.
    var protokollOffen = false
    /// In welchem Fenster die Frage erscheint: im Fenster vorne, wenn die Frage kommt.
    @ObservationIgnored private var antwort: CheckedContinuation<Bool, Never>?
    /// Nach jedem Umlegen eines Schalters (S-039: der Connector öffnet oder schließt sich).
    @ObservationIgnored var geaendert: () -> Void = {}
    /// Fragen für andere Zwecke, die warten, bis die offene beantwortet ist (sonst gälte die offene als „nein“).
    @ObservationIgnored private var warteschlange: [(Zweck, CheckedContinuation<Bool, Never>)] = []

    init(transport: Transport) {
        pforte = Internetpforte(transport: transport, erlaubnisse: Internetpforte.erlaubnisse(Preferences.string(.internet)))
        pforte.merken = { [weak self] erlaubnisse in
            Preferences.save(Internetpforte.text(erlaubnisse), for: .internet)
            self?.geaendert()
        }
        pforte.fragen = { [weak self] zweck in await self?.fragen(zweck) ?? false }
    }

    /// Die Pforte fragt je Zweck nur einmal gleichzeitig; hier wartet sie auf die Antwort im Hinweisfenster.
    private func fragen(_ zweck: Zweck) async -> Bool {
        await withCheckedContinuation { fortsetzung in
            if antwort != nil {
                warteschlange.append((zweck, fortsetzung))
            } else {
                zeigen(zweck, fortsetzung)
            }
        }
    }

    private func zeigen(_ zweck: Zweck, _ fortsetzung: CheckedContinuation<Bool, Never>) {
        antwort = fortsetzung
        frage = zweck
    }

    /// Antwort aus dem Hinweisfenster (Erlauben, Nicht erlauben oder Escape).
    func beantworten(_ ja: Bool) {
        frage = nil
        antwort?.resume(returning: ja)
        antwort = nil
        // Die nächste wartende Frage, kurz danach (das Hinweisfenster schließt erst).
        guard !warteschlange.isEmpty else { return }
        let (zweck, fortsetzung) = warteschlange.removeFirst()
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            self?.zeigen(zweck, fortsetzung)
        }
    }
}

/// Das echte Netz: ohne Cookies und Zwischenspeicher, damit nichts über die Person hängen bleibt.
/// Nur `Internetpforte` ruft es auf.
struct NetzTransport: Transport {
    func laden(_ url: URL) async throws -> Data {
        let sitzung = URLSession(configuration: .ephemeral)
        let (daten, antwort) = try await sitzung.data(from: url)
        guard let http = antwort as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return daten
    }

    /// S-057: Bilder in Mails. Eine Weiterleitung (3xx) wird nicht verfolgt und ist ein Fehler: sonst ginge die Anfrage an
    /// einen Rechner, den weder die Pforte geprüft noch das Protokoll gesehen hat. Mehr als 10 MB ist kein Bild in einer Mail.
    func ladenOhneWeiterleitung(_ url: URL) async throws -> Data {
        try await ladenOhneWeiterleitung(url, hoechstens: 10_000_000)
    }

    /// Ohne Weiterleitung, mit Grenze: bricht ab, sobald mehr als `hoechstens` Bytes kommen oder angekündigt sind
    /// (Archive für die Projektkopie bis 200 MB); höchstens zehn Minuten.
    func ladenOhneWeiterleitung(_ url: URL, hoechstens: Int) async throws -> Data {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.timeoutIntervalForResource = 600
        let sitzung = URLSession(configuration: c, delegate: KeineWeiterleitung(), delegateQueue: nil)
        // Über der Grenze bricht auch der Abruf ab, nicht nur das Lesen.
        defer { sitzung.invalidateAndCancel() }
        let (strom, antwort) = try await sitzung.bytes(from: url)
        guard let http = antwort as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        return try await gesammelt(strom, erwartet: http.expectedContentLength, grenze: hoechstens)
    }
}

extension NetzTransport {
    /// S-086: ein Artikel. Einer Weiterleitung folgt es nur, wenn `weiter` das neue Ziel erlaubt und der Name nicht ins
    /// eigene Netz zeigt; höchstens 5 MB, höchstens eine Minute.
    func laden(_ url: URL, weiter: @escaping @Sendable (URL) -> Bool) async throws -> Data {
        guard !Netzadresse.zeigtInsEigeneNetz(url.host() ?? "") else { throw URLError(.appTransportSecurityRequiresSecureConnection) }
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.timeoutIntervalForResource = 60
        let pruefen: @Sendable (URL) -> Bool = { !Netzadresse.zeigtInsEigeneNetz($0.host() ?? "") && weiter($0) }
        let sitzung = URLSession(configuration: c, delegate: GepruefteWeiterleitung(weiter: pruefen), delegateQueue: nil)
        defer { sitzung.finishTasksAndInvalidate() }
        let grenze = 5_000_000
        let (strom, antwort) = try await sitzung.bytes(from: url)
        guard let http = antwort as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        guard http.expectedContentLength <= Int64(grenze) else { throw URLError(.dataLengthExceedsMaximum) }
        var daten = Data()
        daten.reserveCapacity(min(Int(max(http.expectedContentLength, 0)), grenze))
        for try await byte in strom {
            daten.append(byte)
            if daten.count > grenze { throw URLError(.dataLengthExceedsMaximum) }
        }
        return daten
    }
}

/// Folgt einer Weiterleitung nur zu einem erlaubten Ziel; sonst kommt die Antwort 3xx zurück und gilt als Fehler.
private final class GepruefteWeiterleitung: NSObject, URLSessionTaskDelegate {
    let weiter: @Sendable (URL) -> Bool
    init(weiter: @escaping @Sendable (URL) -> Bool) { self.weiter = weiter }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        request.url.map(weiter) == true ? request : nil
    }
}

/// Folgt keiner Weiterleitung (die Antwort 3xx kommt zurück und gilt als Fehler).
private final class KeineWeiterleitung: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}

/// Die Worte zu einem Zweck, an einer Stelle.
struct ZweckWorte {
    let name: String
    /// Die Beschriftung des Schalters.
    var schalter: String { String(localized: "\(name): Darf ins Internet") }
    let frage: String
    let erklaerung: String
}

extension Zweck {
    var worte: ZweckWorte {
        switch self {
        case .wetter: ZweckWorte(name: String(localized: "Wetter"), frage: String(localized: "Darf Mothership für das Wetter ins Internet?"),
                                 erklaerung: String(localized: "Gesendet wird nur dein Ort, an den Wetterdienst Open-Meteo."))
        case .recherche: ZweckWorte(name: String(localized: "Recherche"), frage: String(localized: "Darf Mothership für eine Recherche ins Internet?"),
                                    erklaerung: String(localized: "Gesendet werden nur die Suchwörter deiner Frage, an die deutsche Wikipedia. Termine, Aufgaben und Notizen bleiben auf dem Mac."))
        case .claudeCode: ZweckWorte(name: "Claude Code", frage: String(localized: "Darf Claude Code mit Mothership arbeiten?"),
                                     erklaerung: String(localized: "Claude Code auf diesem Mac darf lesen und anlegen, was du unter Einstellungen > Claude Code erlaubst. Was Claude liest, geht an Claude im Internet."))
        case .mail: ZweckWorte(name: String(localized: "E-Mail"), frage: String(localized: "Darf Mothership deine E-Mails abrufen?"),
                               erklaerung: String(localized: "Mothership meldet sich bei deinem Postfach an und liest neue E-Mails. Es markiert, verschiebt und schickt nichts; den Text liest nur die KI auf diesem Mac."))
        case .modelleLaden: ZweckWorte(name: String(localized: "Modelle laden"), frage: String(localized: "Darf Mothership zum Laden von Modellen ins Internet?"),
                                       erklaerung: String(localized: "Gesendet werden nur deine Suchwörter und der Name des Modells, an ollama.com und huggingface.co; Hugging Face schickt die Dateien von seinen Servern (hf.co). Ollama auf diesem Mac lädt seine Modelle selbst."))
        case .claude: ZweckWorte(name: "Claude", frage: String(localized: "Darf Mothership Claude über dein Abo fragen?"),
                                 erklaerung: String(localized: "Gesendet wird, was du Claude fragst, und was die Aufgabe dazu braucht, über Claude Code an Anthropic. Nie der private Ordner, nie Schlüssel oder Passwörter, nie Wiki-Seiten mit „cloud: false“."))
        case .artikel: ZweckWorte(name: String(localized: "Artikel holen"), frage: String(localized: "Darf Mothership Artikel holen, die du aus dem Browser schickst?"),
                                  erklaerung: String(localized: "Mothership ruft nur die Adresse ab, die du schickst, und legt den Text in den Eingang deines Wikis. Ohne Cookies, ohne Anmeldung; nie Rechner in deinem eigenen Netz."))
        case .github: ZweckWorte(name: "GitHub", frage: String(localized: "Darf Mothership für den Agenten „Quellen beobachten“ Neuigkeiten von GitHub holen?"),
                                 erklaerung: String(localized: "Gesendet werden nur die Namen der beobachteten Projekte, an api.github.com und codeload.github.com. Ohne Anmeldung, ohne Weiterleitung."))
        }
    }
}

extension Ausgang {
    /// Nil, wenn alles ging.
    var text: String? {
        switch self {
        case .laeuft: String(localized: "läuft")
        case .fertig: nil
        case .keineVerbindung: String(localized: "keine Verbindung")
        case .fehlgeschlagen: String(localized: "fehlgeschlagen")
        case .abgebrochen: String(localized: "abgebrochen")
        }
    }
}

/// Die Leuchte in der Werkzeugleiste: grau, wenn nichts rausgeht; orange mit Funkwellen, solange gesendet wird
/// und zwei Sekunden danach.
struct InternetLeuchte: View {
    @Bindable var internet: InternetModell
    @State private var an = false

    var body: some View {
        let pforte = internet.pforte
        Button {
            internet.protokollOffen.toggle()
        } label: {
            Label("Internet-Leuchte", systemImage: an ? "antenna.radiowaves.left.and.right" : "network")
                .foregroundStyle(an ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
        }
        .help("Internet-Protokoll zeigen (⇧⌘I)")
        .accessibilityLabel("Internet-Leuchte")
        .accessibilityValue(an ? String(localized: "Daten werden gesendet") : String(localized: "nichts wird gesendet"))
        .popover(isPresented: $internet.protokollOffen, arrowEdge: .bottom) {
            InternetProtokoll(pforte: pforte)
        }
        // Jede neue Anfrage startet die Aufgabe neu; so löscht ein altes Nachleuchten kein neues.
        .task(id: [pforte.laufend, pforte.gesendet]) {
            if pforte.gesendet == 0 { return }
            an = true
            guard pforte.laufend == 0 else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { an = false }
        }
    }
}

/// Die Schalter je Zweck: im Protokoll-Fenster und in den Einstellungen.
struct ZweckSchalter: View {
    let pforte: Internetpforte

    var body: some View {
        ForEach(Zweck.allCases) { zweck in
            Toggle(isOn: Binding(get: { pforte.erlaubnis(zweck) == .erlaubt },
                                 set: { pforte.setzen(zweck, $0 ? .erlaubt : .verboten) })) {
                Text(zweck == .claudeCode ? String(localized: "Claude Code darf mit Mothership arbeiten") : zweck.worte.schalter)
                Text(zweck.worte.erklaerung)
            }
            .toggleStyle(.switch)
        }
    }
}

/// Das Fenster an der Leuchte: Schalter je Zweck, darunter das Protokoll.
struct InternetProtokoll: View {
    let pforte: Internetpforte

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Internet-Protokoll").font(.headline)
            ZweckSchalter(pforte: pforte)
            Divider()
            if pforte.protokoll.isEmpty {
                ContentUnavailableView("Mothership hat noch nichts ins Internet geschickt.", systemImage: "network")
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Space.sm) {
                        ForEach(pforte.protokoll) { eintrag in
                            ProtokollZeile(eintrag: eintrag)
                        }
                    }
                }
                .frame(maxHeight: 240)
            }
            Text(pforte.erlaubnis(.claudeCode) == .erlaubt
                 ? String(localized: "Kalender und Erinnerungen gleicht macOS selbst ab. Was Claude Code liest, geht an Claude im Internet.")
                 : String(localized: "Kalender und Erinnerungen gleicht macOS selbst ab; Mothership schickt sie nirgendwohin."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.lg)
        .frame(width: 360)
        .gridArea("internet-protokoll", inset: Space.lg)
    }
}

/// „Wetter · api.open-meteo.com          14:32“, darunter „Ort Hamburg“; die ganze Adresse als Tooltip.
private struct ProtokollZeile: View {
    let eintrag: Protokolleintrag

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.xs) {
                Text(eintrag.zweck.worte.name).fontWeight(.medium)
                Text("·").foregroundStyle(.secondary)
                Text(eintrag.ziel)
                Spacer(minLength: Space.xs)
                Text(eintrag.wann.uhrzeit).monospacedDigit().foregroundStyle(.secondary)
            }
            HStack(spacing: Space.xs) {
                Text(eintrag.was).foregroundStyle(.secondary)
                if let text = eintrag.ausgang.text {
                    Text("· \(text)").foregroundStyle(eintrag.ausgang == .laeuft ? AnyShapeStyle(.orange) : AnyShapeStyle(.red))
                }
            }
            .font(.callout)
        }
        .help(eintrag.adresse)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Die Frage um Erlaubnis, beim ersten Mal je Zweck. Nur die Knöpfe antworten (Escape drückt „Nicht erlauben“).
    /// Feintuning 10: die Einstellungen stehen im Hauptfenster, also fragt immer das Hauptfenster.
    func internetFrage(_ internet: InternetModell) -> some View {
        alert(internet.frage?.worte.frage ?? "",
              isPresented: Binding(get: { internet.frage != nil }, set: { _ in }),
              presenting: internet.frage) { _ in
            Button("Erlauben") { internet.beantworten(true) }
            Button("Nicht erlauben", role: .cancel) { internet.beantworten(false) }
        } message: { zweck in
            Text(zweck.worte.erklaerung)
        }
    }
}
