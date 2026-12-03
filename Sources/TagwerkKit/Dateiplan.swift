import Foundation

/// Eine Datei, die der Agent verschieben möchte (S-033).
public struct Verschiebung: Equatable, Sendable, Identifiable {
    public var von: URL
    public var nach: URL
    public var id: URL { von }
    public init(von: URL, nach: URL) { self.von = von; self.nach = nach }
}

/// Ordnen in freigegebenen Ordnern: ein Plan, den die Person bestätigt. Nichts außerhalb der Freigaben.
public enum Dateiplan {
    /// Ohne KI: Unterordner nach Art der Datei. Die Ordner entstehen wirklich auf dem Mac, darum in der Sprache von
    /// Mothership (S-037); einen vorhandenen Ordner gleichen Namens nimmt `ausVorschlag` in seiner Schreibweise.
    static var arten: [(ordner: String, endungen: Set<String>)] { [
        (String(localized: "Bilder"), ["jpg", "jpeg", "png", "heic", "gif", "tiff", "tif", "webp", "raw"]),
        (String(localized: "PDFs"), ["pdf"]),
        (String(localized: "Dokumente"), ["doc", "docx", "pages", "txt", "rtf", "rtfd", "md", "odt"]),
        (String(localized: "Tabellen"), ["xls", "xlsx", "numbers", "csv", "ods"]),
        (String(localized: "Präsentationen"), ["ppt", "pptx", "key", "odp"]),
        (String(localized: "Musik"), ["mp3", "m4a", "wav", "aiff", "flac"]),
        (String(localized: "Filme"), ["mov", "mp4", "m4v", "avi", "mkv"]),
        (String(localized: "Archive"), ["zip", "gz", "tar", "7z", "rar", "dmg"]),
    ] }
    /// Höchstens so viele Dateien in einem Plan.
    public static let grenze = 200

    /// Der Pfad ohne „..“ und Verknüpfungen, so wie das Dateisystem ihn auflöst (auch wenn das Ende noch nicht existiert).
    static func aufgeloest(_ url: URL) -> [String] {
        var teile = url.standardizedFileURL.pathComponents
        var rest: [String] = []
        // Den längsten existierenden Anfang auflösen (Verknüpfungen), den Rest anhängen.
        while teile.count > 1, !FileManager.default.fileExists(atPath: NSString.path(withComponents: teile)) {
            rest.insert(teile.removeLast(), at: 0)
        }
        let basis = URL(fileURLWithPath: NSString.path(withComponents: teile)).resolvingSymlinksInPath().standardizedFileURL
        return basis.pathComponents + rest
    }

    /// Liegt `url` (aufgelöst) in einem der freigegebenen Ordner (aufgelöst)?
    public static func innerhalb(_ url: URL, freigaben: [URL]) -> Bool {
        let pfad = aufgeloest(url)
        return freigaben.contains { f in
            let ordner = aufgeloest(f)
            return pfad.count > ordner.count && Array(pfad.prefix(ordner.count)) == ordner
        }
    }

    /// Geprüft wird hier und noch einmal beim Klick auf „Verschieben“. Wird zwischen Prüfen und Verschieben ein Ordner
    /// gegen eine Verknüpfung getauscht, bleibt ein kleines Fenster; `moveItem` überschreibt dabei nie eine Datei.
    /// Nur, was ganz in den Freigaben bleibt: Quelle und Ziel; keine Quelle, die eine Verknüpfung ist; kein Ziel,
    /// das es schon gibt.
    public static func pruefen(_ plan: [Verschiebung], freigaben: [URL]) -> [Verschiebung] {
        plan.filter { v in
            let istLink = (try? v.von.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
            return !istLink && innerhalb(v.von, freigaben: freigaben) && innerhalb(v.nach, freigaben: freigaben)
                && FileManager.default.fileExists(atPath: v.von.path) && !FileManager.default.fileExists(atPath: v.nach.path)
        }
        .prefix(grenze).map { $0 }
    }

    /// Woran Mothership einen Projekt- oder Wiki-Ordner erkennt: dort hängen Programme und KI-Helfer an festen Namen und
    /// Orten, ein Verschieben würde sie zerstören. Nur eindeutige Zeichen: eine einzelne heruntergeladene Datei wie
    /// „package.json“ sperrt nicht den ganzen Ordner Downloads.
    static let projektzeichen = [".git", ".obsidian", ".logseq", ".claude", "CLAUDE.md", "AGENTS.md"]

    /// Das erste Projektzeichen im Ordner selbst; nil, wenn keins da ist. Über den freigegebenen Ordner hinaus darf
    /// Mothership in der Sandbox nicht schauen: ein Unterordner eines Wikis ohne eigene Zeichen fällt nicht auf.
    public static func projekt(_ ordner: URL) -> String? {
        let namen = Set((try? FileManager.default.contentsOfDirectory(atPath: ordner.path)) ?? [])
        return projektzeichen.first(where: namen.contains)
    }

    /// Die Dateien direkt im Ordner, die ein Agent ordnen darf: keine versteckten, keine Ordner, keine Verknüpfungen.
    public static func dateien(in ordner: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                                                    options: [.skipsHiddenFiles])
            .filter { url in
                let w = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                return w?.isRegularFile == true && w?.isSymbolicLink != true
            }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// Ohne KI: jede Datei in den Unterordner ihrer Art; Dateien ohne bekannte Art bleiben.
    public static func ohneKI(ordner: URL) throws -> [Verschiebung] {
        var zuordnung: [String: String] = [:]
        let arten = arten
        for datei in try dateien(in: ordner) {
            let endung = datei.pathExtension.lowercased()
            if let art = arten.first(where: { $0.endungen.contains(endung) }) { zuordnung[datei.lastPathComponent] = art.ordner }
        }
        return try ausVorschlag(zuordnung, ordner: ordner)
    }

    /// Aus einem Vorschlag „Datei → Ordnername“ (von der KI oder ohne KI) ein Plan: nur vorhandene Dateien, saubere
    /// Ordnernamen (kein „/“, kein „..“), Namen, die es schon gibt, bekommen eine Nummer.
    public static func ausVorschlag(_ vorschlag: [String: String], ordner: URL) throws -> [Verschiebung] {
        // Groß und klein zählen gleich (wie auf dem Mac): der echte Name aus dem Ordner, nicht die Schreibweise der KI.
        var echt: [String: String] = [:]
        for n in try dateien(in: ordner).map(\.lastPathComponent) { echt[n.lowercased()] = n }
        let vorhandeneOrdner = ((try? FileManager.default.contentsOfDirectory(atPath: ordner.path)) ?? [])
        var belegt: [String: Set<String>] = [:]
        var plan: [Verschiebung] = []
        for schluessel in vorschlag.keys.sorted() {
            guard let name = echt[schluessel.lowercased()] else { continue }
            var unter = sauber(vorschlag[schluessel] ?? "")
            guard !unter.isEmpty else { continue }
            // Gibt es den Ordner schon in anderer Schreibweise, dann diesen.
            if let da = vorhandeneOrdner.first(where: { $0.lowercased() == unter.lowercased() }) { unter = da }
            let ziel = ordner.appending(path: unter, directoryHint: .isDirectory)
            var namen = belegt[unter.lowercased()]
                ?? Set(((try? FileManager.default.contentsOfDirectory(atPath: ziel.path)) ?? []).map { $0.lowercased() })
            let neu = freierName(name, belegt: namen)
            namen.insert(neu.lowercased())
            belegt[unter.lowercased()] = namen
            plan.append(Verschiebung(von: ordner.appending(path: name), nach: ziel.appending(path: neu)))
        }
        return plan
    }

    /// Die Antwort der KI: ein JSON-Objekt „Dateiname → Ordnername“ irgendwo im Text; sonst leer.
    public static func vorschlag(aus antwort: String) -> [String: String] {
        guard let a = antwort.firstIndex(of: "{"), let e = antwort.lastIndex(of: "}"), a < e,
              let daten = String(antwort[a...e]).data(using: .utf8),
              let gelesen = try? JSONDecoder().decode([String: String].self, from: daten) else { return [:] }
        return gelesen
    }

    /// Was die KI für einen Ordner bekommt: nur die Dateinamen (nicht der Inhalt).
    public static func anweisungen(_ dateien: [String]) -> String {
        """
        Du ordnest Dateien in Unterordner. Hier sind die Dateinamen eines Ordners, eine je Zeile:
        \(dateien.prefix(grenze).joined(separator: "\n"))

        Antworte nur mit einem JSON-Objekt, das jedem Dateinamen einen kurzen \(Textsprache.englisch ? "englischen" : "deutschen") Ordnernamen zuordnet, etwa
        {"Rechnung März.pdf": "Rechnungen"}. Lass Dateien weg, die bleiben sollen. Keine Pfade, keine Schrägstriche.
        \(Textsprache.antwortSprache)
        """
    }

    /// Ein Ordnername ohne Pfad: „../../Privat“ wird „Privat“, „Finanzen/2026“ wird „Finanzen 2026“.
    static func sauber(_ name: String) -> String {
        name.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != "." && $0 != ".." && !$0.hasPrefix(".") }
            .joined(separator: " ")
            .replacingOccurrences(of: ":", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// „Urlaub.jpg“, „Urlaub 2.jpg“, „Urlaub 3.jpg“ …
    /// `belegt` in Kleinbuchstaben.
    static func freierName(_ name: String, belegt: Set<String>) -> String {
        guard belegt.contains(name.lowercased()) else { return name }
        let url = URL(fileURLWithPath: name)
        let stamm = url.deletingPathExtension().lastPathComponent, endung = url.pathExtension
        var n = 2
        while true {
            let neu = endung.isEmpty ? "\(stamm) \(n)" : "\(stamm) \(n).\(endung)"
            if !belegt.contains(neu.lowercased()) { return neu }
            n += 1
        }
    }
}
