import Foundation
import UniformTypeIdentifiers

// S-066: Die Liste der Seite Wiki und das Finden eines Wiki-Ordners, ohne Oberfläche.

/// Eine Seite in der Liste: Pfad (relativ zum Wiki-Ordner) und Titel aus der Kopfzeile.
public struct WikiEintrag: Equatable, Identifiable, Sendable {
    public let pfad: String
    public let titel: String
    public var id: String { pfad }
    public init(pfad: String, titel: String) {
        self.pfad = pfad
        self.titel = titel
    }
}

/// Ein Abschnitt der Liste: ein Thema mit seinen Seiten; `thema == nil` sind Seiten außerhalb der Themenordner.
public struct WikiGruppe: Equatable, Identifiable, Sendable {
    public let thema: WikiThema?
    public let eintraege: [WikiEintrag]
    public var id: String { thema?.ordner ?? "" }
    public init(thema: WikiThema?, eintraege: [WikiEintrag]) {
        self.thema = thema
        self.eintraege = eintraege
    }
}

public enum Wikiliste {
    /// Die Seiten je Thema in der Reihenfolge der Themen, je Thema nach Titel; Themen ohne (passende) Seite fehlen.
    /// Der Filter sucht im Titel, Groß und klein und Umlaute egal. S-076: mit `tag` nur die Seiten mit diesem Tag.
    public static func gruppen(_ wiki: Wiki, filter: String = "", tag: String? = nil) -> [WikiGruppe] {
        let gesucht = Suche.einfach(filter)
        var jeOrdner: [String: [WikiEintrag]] = [:]
        var lose: [WikiEintrag] = []
        let themen = Set(wiki.themen.map(\.ordner))
        for pfad in wiki.seiten {
            let titel = wiki.texte[pfad].flatMap { Kopfzeile.lesen($0)?.titel }.flatMap { $0.isEmpty ? nil : $0 }
                ?? String((pfad as NSString).lastPathComponent.dropLast(3))
            guard gesucht.isEmpty || Suche.einfach(titel).contains(gesucht) else { continue }
            if let tag, !Wikitags.tags(wiki, pfad).contains(where: { $0.lowercased() == tag.lowercased() }) { continue }
            let eintrag = WikiEintrag(pfad: pfad, titel: titel)
            let teile = pfad.split(separator: "/")
            if teile.count >= 3, themen.contains(String(teile[1])) {
                jeOrdner[String(teile[1]), default: []].append(eintrag)
            } else {
                lose.append(eintrag)
            }
        }
        let sortiert = { (e: [WikiEintrag]) in e.sorted { $0.titel.localizedStandardCompare($1.titel) == .orderedAscending } }
        var gruppen = wiki.themen.compactMap { thema in
            jeOrdner[thema.ordner].map { WikiGruppe(thema: thema, eintraege: sortiert($0)) }
        }
        if !lose.isEmpty { gruppen.append(WikiGruppe(thema: nil, eintraege: sortiert(lose))) }
        return gruppen
    }
}

/// S-076: ein Tag aus den Kopfzeilen und auf wie vielen Seiten es steht.
public struct WikiTag: Equatable, Identifiable, Sendable {
    public let name: String
    public let anzahl: Int
    public var id: String { name.lowercased() }
}

public enum Wikitags {
    /// Die Tags einer Seite aus ihrer Kopfzeile.
    public static func tags(_ wiki: Wiki, _ pfad: String) -> [String] {
        wiki.texte[pfad].flatMap { Kopfzeile.lesen($0)?.tags } ?? []
    }

    /// Ein Tag, das nur einen Ordner der Seite wiederholt (das Thema, wie die Wiki-Regel „Tags folgen dem Ordnerbaum“ es will).
    public static func istThema(_ tag: String, pfad: String) -> Bool {
        // Ordnernamen sind Wikinamen („Geräte“ liegt in `geraete`).
        let ordner = pfad.split(separator: "/").dropFirst().dropLast().map { $0.lowercased() }
        return ordner.contains(tag.lowercased()) || ordner.contains(Wikiname.aus(tag))
    }

    /// Alle Tags des Wikis ohne die Thema-Tags, nach Namen; Groß und klein zählen als ein Tag
    /// (gezeigt in der häufigsten Schreibweise, bei Gleichstand klein geschrieben).
    public static func alle(_ wiki: Wiki) -> [WikiTag] {
        var seiten: [String: Set<String>] = [:]
        var schreibweisen: [String: [String: Int]] = [:]
        for pfad in wiki.seiten {
            for tag in tags(wiki, pfad) where !tag.isEmpty && !istThema(tag, pfad: pfad) {
                seiten[tag.lowercased(), default: []].insert(pfad)
                schreibweisen[tag.lowercased(), default: [:]][tag, default: 0] += 1
            }
        }
        return seiten.map { klein, pfade in
            let name = schreibweisen[klein]?.max { a, b in
                a.value != b.value ? a.value < b.value : (a.key == klein ? false : b.key == klein || a.key > b.key)
            }?.key ?? klein
            return WikiTag(name: name, anzahl: pfade.count)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

public enum Wikiordner {
    /// Ein Ordner ist ein Wiki, wenn er `wiki/` hat und eine Wiki-Anweisung (`AGENTS.md`) oder ein Inhaltsverzeichnis.
    public static func istWiki(_ ordner: URL) -> Bool {
        let fm = FileManager.default
        var istOrdner: ObjCBool = false
        guard fm.fileExists(atPath: ordner.appendingPathComponent("wiki").path, isDirectory: &istOrdner), istOrdner.boolValue
        else { return false }
        return ["AGENTS.md", "index.md"].contains { fm.fileExists(atPath: ordner.appendingPathComponent($0).path) }
    }

    /// Der erste Ordner direkt im Benutzerordner, der ein Wiki ist (nach Namen sortiert); schaut nicht tiefer.
    /// Schreibtisch, Dokumente und Downloads bleiben außen vor: macOS fragt für sie eigens um Erlaubnis, und ein
    /// Vorschlag soll keine Frage auslösen. Ein Wiki dort wählt die Person selbst.
    public static func vorschlag(in benutzerordner: URL) -> URL? {
        let geschuetzt: Set<String> = ["Desktop", "Documents", "Downloads", "Library"]
        let inhalt = (try? FileManager.default.contentsOfDirectory(at: benutzerordner, includingPropertiesForKeys: nil,
                                                                   options: .skipsHiddenFiles)) ?? []
        return inhalt.filter { !geschuetzt.contains($0.lastPathComponent) }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .first(where: istWiki)
    }
}

/// S-068: ein Eintrag unter `sources:` der Kopfzeile: ein Wikilink, eine Adresse im Internet oder ein Pfad im Wiki-Ordner.
public enum WikiQuelle: Equatable, Sendable {
    case wikilink(String)
    case adresse(URL)
    case pfad(String)
    case text(String)

    public static func lesen(_ eintrag: String) -> WikiQuelle {
        var rein = eintrag.trimmingCharacters(in: .whitespaces)
        if rein.count >= 2, rein.hasPrefix("`"), rein.hasSuffix("`") { rein = String(rein.dropFirst().dropLast()) }
        if let link = Verlinkung.finden(rein).first, rein.hasPrefix("[["), rein.hasSuffix("]]") { return .wikilink(link.ziel) }
        if let url = URL(string: rein), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil {
            return .adresse(url)
        }
        // Ein Pfad im Wiki-Ordner: mit Dateiendung, mit Ordner oder ohne Leerzeichen, ohne Weg hinaus.
        let endung = (rein as NSString).pathExtension
        if !endung.isEmpty, endung.allSatisfy({ $0.isLetter || $0.isNumber }), rein.contains("/") || !rein.contains(" "),
           !rein.hasPrefix("/"), !rein.contains("..") {
            return .pfad(rein)
        }
        return .text(rein)
    }
}

/// S-068: Was Mothership aus dem Wiki im passenden Programm öffnen darf: nur Dateien, die im Wiki liegen, und nur Dokumente
/// (Bilder, PDF, Text, Office, Ton, Film), nie Programme oder Skripte (`.command`, `.app`, `.sh` …) – ein Klick auf eine
/// Quelle oder einen Link soll nie etwas ausführen.
public enum Wikidatei {
    public static func darfOeffnen(_ pfad: String, dateien: [String]) -> Bool {
        guard dateien.contains(pfad), !pfad.split(separator: "/").dropLast().contains(where: { $0.lowercased().hasSuffix(".app") }),
              let art = UTType(filenameExtension: (pfad as NSString).pathExtension) else { return false }
        let verboten: [UTType] = [.executable, .script, .application, .bundle, .package, .unixExecutable]
        guard !verboten.contains(where: art.conforms(to:)) else { return false }
        // S-085: nur bekannte Dokumente. Im Eingang liegen Downloads; HTML (läuft im Browser), Webloc, Terminal-Dateien
        // und Ähnliches könnten beim Öffnen etwas starten.
        return dokumente.contains((pfad as NSString).pathExtension.lowercased())
    }

    /// Die Endungen, die Mothership im passenden Programm öffnet.
    public static let dokumente: Set<String> = [
        "pdf", "png", "jpg", "jpeg", "gif", "heic", "heif", "tif", "tiff", "webp", "bmp",
        "txt", "md", "markdown", "rtf", "csv", "tsv", "json", "xml", "yaml", "yml", "log",
        "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "odt", "ods", "odp", "epub",
        "mp3", "m4a", "aac", "wav", "aif", "aiff", "flac", "mp4", "m4v", "mov",
    ]
}

extension Wiki {
    /// S-068: je Wiki-Seite die Seiten, die auf sie verlinken (ohne sich selbst), einmal für das ganze Wiki berechnet.
    public func backlinkVerzeichnis() -> [String: [String]] {
        var verzeichnis: [String: Set<String>] = [:]
        for quelle in seiten {
            for link in Verlinkung.finden(texte[quelle] ?? "") {
                guard let ziel = Verlinkung.aufloesen(link.ziel, von: quelle, dateien: dateien), ziel != quelle else { continue }
                verzeichnis[ziel, default: []].insert(quelle)
            }
        }
        return verzeichnis.mapValues { $0.sorted() }
    }
}

/// S-070: Konfliktfassungen von Syncthing (`seite.sync-conflict-20261201-101500-ABCDEFG.md`) entstehen, wenn zwei Macs
/// dieselbe Seite ändern. Sie sind keine eigenen Seiten; die Seite nennt sie.
public enum Syncthing {
    public static func istKonfliktfassung(_ pfad: String) -> Bool {
        (pfad as NSString).lastPathComponent.contains(".sync-conflict-")
    }

    /// Die Konfliktfassungen einer Seite (im selben Ordner, gleicher Name davor).
    public static func konfliktfassungen(von seite: String, dateien: [String]) -> [String] {
        let ordner = (seite as NSString).deletingLastPathComponent
        let name = ((seite as NSString).lastPathComponent as NSString).deletingPathExtension
        return dateien.filter {
            ($0 as NSString).deletingLastPathComponent == ordner && ($0 as NSString).lastPathComponent.hasPrefix(name + ".sync-conflict-")
        }.sorted()
    }
}
