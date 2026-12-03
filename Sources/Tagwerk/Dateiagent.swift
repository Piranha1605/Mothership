import AppKit
import SwiftUI
import TagwerkKit

/// Eine geplante Verschiebung zum Abhaken (S-033).
struct Planzeile: Identifiable, Equatable {
    var verschiebung: Verschiebung
    var gewaehlt = true
    var id: URL { verschiebung.id }
}

/// Ordner, die die Person einem Agenten freigibt: als Lesezeichen des Mac, damit Mothership sie in der Sandbox später
/// wieder öffnen darf. Nur diese Ordner, nichts darüber hinaus.
enum Ordnerfreigabe {
    /// Warum ein Ordner nicht freigegeben werden kann; nil, wenn er geht. Nie die ganze Platte, der Benutzerordner,
    /// die Library oder ein ganzes Laufwerk: dort liegt, was kein Agent ordnen soll.
    static func zuWeit(_ url: URL) -> String? {
        let pfad = url.standardizedFileURL.resolvingSymlinksInPath().path
        let heim = getpwuid(getuid()).flatMap { String(validatingCString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        let laufwerk = (try? url.resourceValues(forKeys: [.isVolumeKey]).isVolume) == true
        if pfad == "/" || pfad == heim || laufwerk || pfad.hasPrefix(heim + "/Library") || pfad.hasPrefix("/System") || pfad.hasPrefix("/Library")
            // Ohne Sandbox (seit Version 5) schützt nur diese Regel die Orte des Systems und anderer Benutzer.
            || pfad == "/Users" || pfad == "/Volumes" || ["/Applications", "/private", "/usr", "/bin", "/sbin", "/opt", "/cores"].contains(where: { pfad == $0 || pfad.hasPrefix($0 + "/") }) {
            return String(localized: "„\(url.lastPathComponent)“ ist zu weit gefasst. Gib einen bestimmten Ordner frei, zum Beispiel Downloads.")
        }
        return nil
    }

    /// „Ordner freigeben…“: ein Ordner aus dem Öffnen-Fenster; nil, wenn die Person abbricht, sonst das Lesezeichen
    /// oder warum es nicht geht.
    static func waehlen() -> Result<Data, FreigabeFehler>? {
        let fenster = NSOpenPanel()
        fenster.canChooseDirectories = true
        fenster.canChooseFiles = false
        fenster.allowsMultipleSelection = false
        fenster.prompt = String(localized: "Freigeben")
        fenster.message = String(localized: "Wähle einen Ordner, den der Agent ordnen darf. Er sieht nur die Dateinamen darin, nicht den Inhalt.")
        guard fenster.runModal() == .OK, let url = fenster.url else { return nil }
        if let grund = zuWeit(url) { return .failure(FreigabeFehler(satz: grund)) }
        if let zeichen = Dateiplan.projekt(url) { return .failure(FreigabeFehler(satz: projektSatz(url, zeichen))) }
        guard let daten = lesezeichen(url) else { return .failure(FreigabeFehler(satz: String(localized: "Diesen Ordner konnte Mothership sich nicht merken."))) }
        return .success(daten)
    }

    struct FreigabeFehler: Error { let satz: String }

    /// Warum Mothership in einem Projekt- oder Wiki-Ordner nichts verschiebt.
    static func projektSatz(_ url: URL, _ zeichen: String) -> String {
        String(localized: "„\(url.lastPathComponent)“ ist ein Projekt- oder Wiki-Ordner (darin liegt „\(zeichen)“). Dort verschiebt Mothership nichts, damit nichts kaputtgeht.")
    }

    /// Ein Lesezeichen, das einen Neustart und ein Umbenennen des Ordners übersteht; mit Sicherheitsbereich, wo der
    /// Mac es kann, sonst ein schlichtes (ohne Sandbox seit Version 5, S-042).
    static func lesezeichen(_ url: URL) -> Data? {
        if let daten = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) { return daten }
        return try? url.bookmarkData()
    }

    /// Der Ordner zu einem Lesezeichen; `veraltet`, wenn er umbenannt oder verschoben wurde (dann neu merken).
    static func aufloesen(_ daten: Data) -> (url: URL, veraltet: Bool)? {
        var veraltet = false
        if let url = try? URL(resolvingBookmarkData: daten, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &veraltet) {
            return (url, veraltet)
        }
        // Auch Lesezeichen aus Tagwerk (mit Sicherheitsbereich der alten App) lassen sich so noch auflösen.
        guard let url = try? URL(resolvingBookmarkData: daten, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &veraltet)
        else { return nil }
        // Ein Lesezeichen aus Tagwerk wird gleich als eigenes neu gemerkt.
        return (url, true)
    }

    static func ordner(_ daten: Data) -> URL? { aufloesen(daten)?.url }

    /// Arbeitet mit Zugriff auf die freigegebenen Ordner (und gibt ihn danach zurück).
    static func mitZugriff<T>(_ ordner: [URL], _ arbeit: () throws -> T) rethrows -> T {
        let offen = ordner.map { $0.startAccessingSecurityScopedResource() }
        defer { for (url, ok) in zip(ordner, offen) where ok { url.stopAccessingSecurityScopedResource() } }
        return try arbeit()
    }
}

extension AppModel {
    /// Ein Dateien-Agent: für jeden freigegebenen Ordner ein Plan, mit KI nach dem Sinn, ohne KI nach der Art der Datei.
    /// Geprüft wird jeder Schritt: nichts außerhalb der Freigaben. Verschoben wird erst mit „Verschieben“.
    func dateienOrdnen(_ agent: Agent, modell: Modelleintrag?) async throws -> Agentenantwort {
        guard !agent.ordner.isEmpty else {
            agenten.plaene[agent.id] = nil
            return Agentenantwort(text: String(localized: "Dieser Agent hat noch keinen Ordner. Gib ihm unter „Erlaubnisse“ einen Ordner frei."))
        }
        // Lesezeichen auflösen; umbenannte Ordner neu merken; nicht erreichbare beim Namen nennen.
        var ordner: [URL] = []
        var weg: [String] = []
        var neu = agent
        for (i, daten) in agent.ordner.enumerated() {
            guard let (url, veraltet) = Ordnerfreigabe.aufloesen(daten) else { weg.append(String(localized: "ein Ordner")); continue }
            let da = Ordnerfreigabe.mitZugriff([url]) {
                var istOrdner: ObjCBool = false
                return FileManager.default.fileExists(atPath: url.path, isDirectory: &istOrdner) && istOrdner.boolValue
            }
            guard da else { weg.append(String(localized: "„\(url.lastPathComponent)“")); continue }
            if veraltet, let frisch = Ordnerfreigabe.mitZugriff([url], { Ordnerfreigabe.lesezeichen(url) }) { neu.ordner[i] = frisch }
            ordner.append(url)
        }
        if neu.ordner != agent.ordner { agenten.aendern(neu) }
        var nichtErreichbar = weg.isEmpty ? "" : String(localized: "\(weg.joined(separator: ", ")) ist nicht erreichbar. Gib ihn unter „Erlaubnisse“ neu frei. ")
        guard !ordner.isEmpty else {
            agenten.plaene[agent.id] = nil
            return Agentenantwort(text: nichtErreichbar)
        }
        let anbieter = try? agentenAnbieter(modell)
        var plan: [Verschiebung] = []
        var mitKI = false
        var kiFehler = false
        var projekte: [String] = []
        for o in ordner {
            // Ein Projekt- oder Wiki-Ordner (auch einer, der vor 1.5.1 freigegeben wurde) bleibt, wie er ist.
            if let zeichen = Ordnerfreigabe.mitZugriff([o], { Dateiplan.projekt(o) }) {
                projekte.append(Ordnerfreigabe.projektSatz(o, zeichen))
                continue
            }
            let namen = Ordnerfreigabe.mitZugriff([o]) { ((try? Dateiplan.dateien(in: o)) ?? []).map(\.lastPathComponent) }
            guard !namen.isEmpty else { continue }
            var vorschlag: [String: String] = [:]
            if let anbieter {
                var antwort = ""
                let auftrag = agent.auftrag.isEmpty ? "Ordne diese Dateien." : agent.auftrag
                let strom = anbieter.antworten(frage: auftrag, anweisungen: Dateiplan.anweisungen(namen), neuerChat: true)
                do {
                    for try await teil in strom { antwort = teil }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    kiFehler = true
                }
                vorschlag = Dateiplan.vorschlag(aus: antwort)
                mitKI = mitKI || !vorschlag.isEmpty
            }
            let teil = Ordnerfreigabe.mitZugriff([o]) {
                vorschlag.isEmpty ? ((try? Dateiplan.ohneKI(ordner: o)) ?? []) : ((try? Dateiplan.ausVorschlag(vorschlag, ordner: o)) ?? [])
            }
            plan += Ordnerfreigabe.mitZugriff(ordner) { Dateiplan.pruefen(teil, freigaben: ordner) }
        }
        plan = Array(plan.prefix(Dateiplan.grenze))
        // Ein gleicher Plan behält, was die Person abgewählt hat.
        let bisher = agenten.plaene[agent.id] ?? []
        agenten.plaene[agent.id] = plan.map { v in Planzeile(verschiebung: v, gewaehlt: bisher.first { $0.verschiebung == v }?.gewaehlt ?? true) }
        nichtErreichbar += projekte.map { $0 + " " }.joined()
        if plan.isEmpty {
            let rest = projekte.isEmpty ? String(localized: "Alles ist schon ordentlich: nichts zu verschieben.") : String(localized: "Nichts zu verschieben.")
            return Agentenantwort(text: nichtErreichbar + rest)
        }
        let anzahl = plan.count
        AccessibilityNotification.Announcement(anzahl == 1 ? String(localized: "Vorschlag für 1 Datei")
                                               : String(localized: "Vorschlag für \(anzahl) Dateien")).post()
        // Die einzelnen Dateien stehen darunter zum Abhaken; hier nur der Satz.
        let satz: String
        if mitKI {
            satz = anzahl == 1
                ? String(localized: "Vorschlag für \(anzahl) Datei. Verschoben wird erst, wenn du auf „Dateien verschieben“ klickst.")
                : String(localized: "Vorschlag für \(anzahl) Dateien. Verschoben wird erst, wenn du auf „Dateien verschieben“ klickst.")
        } else if kiFehler {
            satz = anzahl == 1
                ? String(localized: "Vorschlag (ohne KI, weil sie nicht antworten konnte; nach Art der Datei) für \(anzahl) Datei. Verschoben wird erst, wenn du auf „Dateien verschieben“ klickst.")
                : String(localized: "Vorschlag (ohne KI, weil sie nicht antworten konnte; nach Art der Datei) für \(anzahl) Dateien. Verschoben wird erst, wenn du auf „Dateien verschieben“ klickst.")
        } else {
            satz = anzahl == 1
                ? String(localized: "Vorschlag (ohne KI, nach Art der Datei) für \(anzahl) Datei. Verschoben wird erst, wenn du auf „Dateien verschieben“ klickst.")
                : String(localized: "Vorschlag (ohne KI, nach Art der Datei) für \(anzahl) Dateien. Verschoben wird erst, wenn du auf „Dateien verschieben“ klickst.")
        }
        return Agentenantwort(text: nichtErreichbar + satz)
    }

    /// „Verschieben“: nur die gewählten, nur innerhalb der Freigaben (noch einmal geprüft); ⌘Z legt alles zurück.
    @discardableResult
    func planAusfuehren(_ agentID: UUID, undo: UndoManager? = Hauptfenster.undo) -> Int {
        guard let agent = agenten.agent(agentID), let zeilen = agenten.plaene[agentID] else { return 0 }
        let ordner = agent.ordner.compactMap(Ordnerfreigabe.ordner)
        let gewaehlt = zeilen.filter(\.gewaehlt).map(\.verschiebung)
        let (erledigt, neueOrdner) = Self.verschieben(gewaehlt, ordner: ordner)
        agenten.plaene[agentID] = nil
        hinweis = erledigt.isEmpty ? String(localized: "Nichts verschoben: die Dateien sind nicht mehr da, wo sie waren.")
            : erledigt.count == 1 ? String(localized: "\(erledigt.count) Datei verschoben. ⌘Z legt sie zurück.")
            : String(localized: "\(erledigt.count) Dateien verschoben. ⌘Z legt sie zurück.")
        guard !erledigt.isEmpty else { return 0 }
        merkeVerschieben(erledigt, neueOrdner: neueOrdner, ordner: ordner, undo: undo)
        return erledigt.count
    }

    /// Verschiebt, was die Prüfung (jetzt, beim Klick) erlaubt; gibt zurück, was ging und welche Ordner dabei neu entstanden.
    private static func verschieben(_ plan: [Verschiebung], ordner: [URL]) -> ([Verschiebung], [URL]) {
        Ordnerfreigabe.mitZugriff(ordner) {
            var neu: [URL] = []
            let erledigt = Dateiplan.pruefen(plan, freigaben: ordner).filter { v in
                let ziel = v.nach.deletingLastPathComponent()
                if !FileManager.default.fileExists(atPath: ziel.path) {
                    guard (try? FileManager.default.createDirectory(at: ziel, withIntermediateDirectories: true)) != nil else { return false }
                    neu.append(ziel)
                }
                return (try? FileManager.default.moveItem(at: v.von, to: v.nach)) != nil
            }
            return (erledigt, neu)
        }
    }

    /// ⌘Z legt zurück (und räumt leere Ordner weg, die das Verschieben angelegt hat); ⌘⇧Z verschiebt wieder.
    private func merkeVerschieben(_ erledigt: [Verschiebung], neueOrdner: [URL], ordner: [URL], undo: UndoManager?) {
        undo?.registerUndo(withTarget: self) { [weak undo] model in
            let zurueck: [Verschiebung] = Ordnerfreigabe.mitZugriff(ordner) {
                let ok = erledigt.reversed().filter { v in
                    !FileManager.default.fileExists(atPath: v.von.path) && (try? FileManager.default.moveItem(at: v.nach, to: v.von)) != nil
                }
                for o in neueOrdner where ((try? FileManager.default.contentsOfDirectory(atPath: o.path)) ?? ["x"]).isEmpty {
                    try? FileManager.default.removeItem(at: o)
                }
                return ok
            }
            model.hinweis = zurueck.count == erledigt.count ? String(localized: "Die Dateien liegen wieder am alten Ort.")
                : String(localized: "\(zurueck.count) von \(erledigt.count) Dateien liegen wieder am alten Ort; die anderen wurden inzwischen bewegt.")
            let wieder = zurueck.map { Verschiebung(von: $0.von, nach: $0.nach) }
            undo?.registerUndo(withTarget: model) { [weak undo] m in
                let (nochmal, neu) = Self.verschieben(wieder, ordner: ordner)
                m.hinweis = nochmal.count == 1 ? String(localized: "\(nochmal.count) Datei wieder verschoben.")
                    : String(localized: "\(nochmal.count) Dateien wieder verschoben.")
                m.merkeVerschieben(nochmal, neueOrdner: neu, ordner: ordner, undo: undo)
            }
            undo?.setActionName(String(localized: "Dateien verschieben"))
        }
        undo?.setActionName(String(localized: "Dateien verschieben"))
    }

    /// Menü Darstellung > „Dateien verschieben“ (⇧⌘↩): der Vorschlag des gewählten Agenten.
    func planAusfuehrenGewaehlt() {
        guard sidebar == .agenten, let id = agenten.gewaehlt, agenten.plaene[id]?.contains(where: \.gewaehlt) == true else {
            hinweis = String(localized: "Kein Vorschlag zum Verschieben: wähle einen Dateien-Agenten mit Vorschlag.")
            return
        }
        planAusfuehren(id)
    }
}

/// Die freigegebenen Ordner eines Agenten, mit „Ordner freigeben…“ und Entfernen.
struct FreigabenListe: View {
    let bindung: Binding<Agent>
    @State private var fehler: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(Array(bindung.wrappedValue.ordner.enumerated()), id: \.offset) { i, daten in
                let url = Ordnerfreigabe.ordner(daten)
                let name = url?.lastPathComponent ?? String(localized: "Ordner nicht mehr da")
                HStack(spacing: Space.sm) {
                    Image(systemName: "folder").foregroundStyle(.secondary).accessibilityHidden(true)
                    Text(name).help(url?.path ?? "")
                    Spacer()
                    Button("Freigabe von „\(name)“ entfernen", systemImage: "minus.circle") { bindung.wrappedValue.ordner.remove(at: i) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("„\(name)“ nicht mehr freigeben")
                }
            }
            Button("Ordner freigeben…") {
                switch Ordnerfreigabe.waehlen() {
                case .success(let neu)?: bindung.wrappedValue.ordner.append(neu); fehler = nil
                case .failure(let f)?: fehler = f.satz
                case nil: break
                }
            }
            if let fehler { Text(fehler).font(.callout).foregroundStyle(.red) }
        }
    }
}

/// Der Plan eines Dateien-Agenten zum Abhaken, mit „Verschieben“.
struct PlanAnsicht: View {
    @Environment(AppModel.self) private var model
    let agentID: UUID

    var body: some View {
        let agenten = model.agenten
        let zeilen = agenten.plaene[agentID] ?? []
        let mehrereOrdner = Set(zeilen.map { $0.verschiebung.von.deletingLastPathComponent() }).count > 1
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(zeilen) { z in
                let datei = z.verschiebung.von.lastPathComponent
                let ziel = z.verschiebung.nach.deletingLastPathComponent().lastPathComponent
                let aus = z.verschiebung.von.deletingLastPathComponent().lastPathComponent
                Toggle(isOn: Binding(get: { agenten.plaene[agentID]?.first { $0.id == z.id }?.gewaehlt ?? false }, set: { an in
                    if let i = agenten.plaene[agentID]?.firstIndex(where: { $0.id == z.id }) { agenten.plaene[agentID]?[i].gewaehlt = an }
                })) {
                    Text(mehrereOrdner ? "\(aus): \(datei) → \(ziel)" : "\(datei) → \(ziel)")
                }
                .toggleStyle(.checkbox)
                .accessibilityLabel("\(datei) aus \(aus) nach \(ziel)")
            }
            let n = zeilen.filter(\.gewaehlt).count
            Button(n == 1 ? String(localized: "1 Datei verschieben") : String(localized: "\(n) Dateien verschieben")) { model.planAusfuehren(agentID) }
                .buttonStyle(.borderedProminent)
                .disabled(n == 0)
                .help("Verschiebt die gewählten Dateien in ihre Ordner (⇧⌘↩); ⌘Z legt sie zurück")
        }
        .padding(.top, Space.xs)
    }
}
