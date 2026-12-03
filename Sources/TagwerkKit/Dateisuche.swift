import AppKit
import Foundation
import PDFKit
import SQLite3

// S-082: Dateien im Wiki-Ordner außerhalb von `wiki/` durchsuchen (Eingang, Dateilager), mit Text aus PDF und Word.
// Der Index liegt in Motherships Datenordner, nie im Wiki. Der private Ordner wird nie gelesen, nicht einmal aufgelistet.

/// Welche Dateien die Suche liest.
public enum Dateiart: String, CaseIterable, Codable, Sendable {
    case text, pdf, word

    public var endungen: Set<String> {
        switch self {
        case .text: ["md", "txt", "markdown", "csv", "json", "yaml", "yml", "html", "htm", "xml", "log", "swift", "py", "js", "ts", "sh"]
        case .pdf: ["pdf"]
        case .word: ["docx", "doc", "rtf", "odt"]
        }
    }

    public static func von(_ pfad: String) -> Dateiart? {
        let endung = (pfad as NSString).pathExtension.lowercased()
        return allCases.first { $0.endungen.contains(endung) }
    }
}

public struct Dateisucheinstellungen: Codable, Equatable, Sendable {
    public var arten: Set<Dateiart> = Set(Dateiart.allCases)
    /// Größte Datei in MB; größere werden nur mit Namen gefunden.
    public var groessteMB: Int = 50
    /// Ordner (relativ zum Wiki-Ordner), die nie durchsucht werden.
    public var ausnahmen: [String] = []
    public init(arten: Set<Dateiart> = Set(Dateiart.allCases), groessteMB: Int = 50, ausnahmen: [String] = []) {
        self.arten = arten
        self.groessteMB = groessteMB
        self.ausnahmen = ausnahmen
    }
}

public struct Dateistand: Equatable, Sendable {
    public let geaendert: Double
    public let groesse: Int
    public init(geaendert: Double, groesse: Int) {
        self.geaendert = geaendert
        self.groesse = groesse
    }
}

public enum Dateiregeln {
    /// Der private Ordner des Wikis (aus der Wiki-Anweisung): nie lesen, nie auflisten.
    public static let privat = "files/privat"

    /// Ob ein Ordner oder eine Datei (relativ zum Wiki-Ordner) draußen bleibt: privater Ordner, Wiki-Seiten (die findet die
    /// Wiki-Suche), Versionen von Syncthing, Versteckte, ausgenommene Ordner. Groß und klein zählen gleich.
    public static func ausgenommen(_ pfad: String, ausnahmen: [String] = []) -> Bool {
        let klein = pfad.lowercased()
        let teile = klein.split(separator: "/")
        guard let erstes = teile.first else { return true }
        if teile.contains(where: { $0.hasPrefix(".") }) || erstes == "wiki" || erstes == ".stversions" { return true }
        for gesperrt in [privat] + ausnahmen {
            let g = gesperrt.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if !g.isEmpty, klein == g || klein.hasPrefix(g + "/") { return true }
        }
        return false
    }
}

extension Dateiregeln {
    /// Ob eine Datei jetzt (unmittelbar vor dem Lesen oder Öffnen) gelesen werden darf: keine Verknüpfung, und auch über
    /// verknüpfte Ordner aufgelöst liegt sie im Wiki-Ordner und nicht in einem ausgenommenen (privaten) Ordner.
    public static func sicher(_ pfad: String, ordner: URL, ausnahmen: [String] = []) -> Bool {
        guard !ausgenommen(pfad, ausnahmen: ausnahmen) else { return false }
        let url = ordner.appendingPathComponent(pfad)
        guard (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == false else { return false }
        let basis = ordner.resolvingSymlinksInPath().standardizedFileURL.path
        let echt = url.resolvingSymlinksInPath().standardizedFileURL.path
        guard echt.hasPrefix(basis + "/") else { return false }
        return !ausgenommen(String(echt.dropFirst(basis.count + 1)), ausnahmen: ausnahmen)
    }
}

public enum Dateisammler {
    /// Alle Dateien, die die Suche lesen darf, mit Änderungsdatum und Größe. Ausgenommene Ordner werden nicht betreten.
    public static func sammeln(ordner: URL, einstellungen: Dateisucheinstellungen) -> [String: Dateistand] {
        let basis = ordner.resolvingSymlinksInPath().standardizedFileURL
        let schluessel: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey, .isSymbolicLinkKey]
        guard let liste = FileManager.default.enumerator(at: basis, includingPropertiesForKeys: schluessel,
                                                         options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                                         errorHandler: { _, _ in true }) else { return [:] }
        var ergebnis: [String: Dateistand] = [:]
        let praefix = basis.path.hasSuffix("/") ? basis.path : basis.path + "/"
        for case let url as URL in liste {
            let voll = url.standardizedFileURL.path
            // Nicht unter dem Ordner (anders geschriebener Pfad): nicht hinein, statt im Zweifel weiterzulaufen.
            guard voll.hasPrefix(praefix) else {
                liste.skipDescendants()
                continue
            }
            let pfad = String(voll.dropFirst(praefix.count))
            let werte = try? url.resourceValues(forKeys: Set(schluessel))
            if werte?.isDirectory == true {
                if Dateiregeln.ausgenommen(pfad + "/x", ausnahmen: einstellungen.ausnahmen) { liste.skipDescendants() }
                continue
            }
            // Verknüpfungen nicht folgen (sie könnten aus dem Wiki hinaus oder in den privaten Ordner führen).
            guard werte?.isSymbolicLink != true, !Dateiregeln.ausgenommen(pfad, ausnahmen: einstellungen.ausnahmen),
                  let art = Dateiart.von(pfad), einstellungen.arten.contains(art) else { continue }
            ergebnis[pfad] = Dateistand(geaendert: werte?.contentModificationDate?.timeIntervalSince1970 ?? 0,
                                        groesse: werte?.fileSize ?? 0)
        }
        return ergebnis
    }
}

public enum Dateitext {
    /// Der Text einer Datei: Textdateien direkt, PDF über PDFKit, Word, RTF und OpenDocument über das Textsystem des Mac.
    public static func lesen(_ url: URL) -> String? {
        switch Dateiart.von(url.path) {
        case .text?:
            return (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1))
        case .pdf?:
            return PDFDocument(url: url)?.string
        case .word?:
            let art: NSAttributedString.DocumentType = switch url.pathExtension.lowercased() {
            case "docx": .officeOpenXML
            case "doc": .docFormat
            case "odt": .openDocument
            default: .rtf
            }
            return try? NSAttributedString(url: url, options: [.documentType: art], documentAttributes: nil).string
        case nil:
            return nil
        }
    }
}

/// Was der Index von einer Datei weiß: ihr Stand beim Lesen und ob sie zu groß war (dann steht nur ihr Name drin).
public struct Indexeintrag: Equatable, Sendable {
    public let stand: Dateistand
    public let zuGross: Bool
    public init(stand: Dateistand, zuGross: Bool) {
        self.stand = stand
        self.zuGross = zuGross
    }
}

public enum Indexabgleich {
    /// Was neu zu lesen ist (neu, geändert, oder die größte Datei trifft sie jetzt anders) und was aus dem Index fällt
    /// (nicht mehr da oder jetzt ausgenommen). `grenze` in Bytes.
    public static func plan(platte: [String: Dateistand], index: [String: Indexeintrag], grenze: Int) -> (lesen: [String], weg: [String]) {
        let lesen = platte.filter { pfad, stand in
            guard let eintrag = index[pfad] else { return true }
            return eintrag.stand != stand || eintrag.zuGross != (stand.groesse > grenze)
        }
        return (lesen.keys.sorted(), index.keys.filter { platte[$0] == nil }.sorted())
    }
}

public struct Dateitreffer: Equatable, Sendable, Identifiable {
    public let pfad: String
    public let stelle: String?
    public var id: String { pfad }
    public var name: String { (pfad as NSString).lastPathComponent }
    public var ordner: String { (pfad as NSString).deletingLastPathComponent }
}

/// Der Volltext-Index (SQLite FTS5). Gesucht wird im vereinfachten Text (Umlaute, Umschreibung, Groß und klein),
/// gezeigt wird ein Stück Originaltext. Der Stand jeder Datei steht in einer eigenen kleinen Tabelle (schnell zu lesen,
/// nach Pfad gefunden), der Text in der Volltext-Tabelle mit derselben Nummer. Nicht für mehrere Threads gleichzeitig.
public final class Suchindex: @unchecked Sendable {
    private var db: OpaquePointer?
    /// So viel Text je Datei wird durchsuchbar (Zeichen); mehr bringt der Suche nichts und kostet Platz.
    public static let hoechstensText = 2_000_000
    /// So viel Originaltext je Datei bleibt für die Fundstelle.
    public static let hoechstensVorschau = 20_000

    public init(datei: URL) throws {
        try FileManager.default.createDirectory(at: datei.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard sqlite3_open(datei.path, &db) == SQLITE_OK else { throw CocoaError(.fileReadCorruptFile) }
        ausfuehren("PRAGMA journal_mode=WAL")
        ausfuehren("""
            CREATE TABLE IF NOT EXISTS stand (nummer INTEGER PRIMARY KEY, pfad TEXT UNIQUE NOT NULL, geaendert REAL,
            groesse INTEGER, zugross INTEGER)
            """)
        ausfuehren("""
            CREATE VIRTUAL TABLE IF NOT EXISTS text USING fts5(name, inhalt, vorschau UNINDEXED,
            tokenize = 'unicode61 remove_diacritics 2')
            """)
    }

    deinit { sqlite3_close(db) }

    @discardableResult
    private func ausfuehren(_ sql: String) -> Bool { sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private func vorbereiten(_ sql: String, _ werte: [Any]) -> OpaquePointer? {
        var anweisung: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &anweisung, nil) == SQLITE_OK else { return nil }
        for (i, wert) in werte.enumerated() {
            switch wert {
            case let s as String: sqlite3_bind_text(anweisung, Int32(i + 1), s, -1, Self.transient)
            case let d as Double: sqlite3_bind_double(anweisung, Int32(i + 1), d)
            case let n as Int: sqlite3_bind_int64(anweisung, Int32(i + 1), Int64(n))
            default: break
            }
        }
        return anweisung
    }

    private func schritt(_ sql: String, _ werte: [Any]) {
        let a = vorbereiten(sql, werte)
        sqlite3_step(a)
        sqlite3_finalize(a)
    }

    /// Was im Index steht, mit Stand (für den Abgleich).
    public func stand() -> [String: Indexeintrag] {
        guard let a = vorbereiten("SELECT pfad, geaendert, groesse, zugross FROM stand", []) else { return [:] }
        defer { sqlite3_finalize(a) }
        var ergebnis: [String: Indexeintrag] = [:]
        while sqlite3_step(a) == SQLITE_ROW {
            ergebnis[String(cString: sqlite3_column_text(a, 0))] = Indexeintrag(
                stand: Dateistand(geaendert: sqlite3_column_double(a, 1), groesse: Int(sqlite3_column_int64(a, 2))),
                zuGross: sqlite3_column_int(a, 3) != 0)
        }
        return ergebnis
    }

    public func anzahl() -> Int {
        guard let a = vorbereiten("SELECT count(*) FROM stand", []) else { return 0 }
        defer { sqlite3_finalize(a) }
        return sqlite3_step(a) == SQLITE_ROW ? Int(sqlite3_column_int64(a, 0)) : 0
    }

    /// Eine Datei (neu) eintragen; ohne Text (zu groß, nicht lesbar) nur mit Namen.
    public func setzen(_ pfad: String, text: String?, stand: Dateistand, zuGross: Bool = false) {
        entfernen(pfad)
        schritt("INSERT INTO stand (pfad, geaendert, groesse, zugross) VALUES (?, ?, ?, ?)",
                [pfad, stand.geaendert, stand.groesse, zuGross ? 1 : 0])
        let nummer = Int(sqlite3_last_insert_rowid(db))
        let name = (pfad as NSString).lastPathComponent
        let original = text.map { String($0.prefix(Self.hoechstensText)) } ?? ""
        schritt("INSERT INTO text (rowid, name, inhalt, vorschau) VALUES (?, ?, ?, ?)",
                [nummer, Suche.einfach(name), Suche.einfach(original), String(original.prefix(Self.hoechstensVorschau))])
    }

    public func entfernen(_ pfad: String) {
        schritt("DELETE FROM text WHERE rowid = (SELECT nummer FROM stand WHERE pfad = ?)", [pfad])
        schritt("DELETE FROM stand WHERE pfad = ?", [pfad])
    }

    public func leeren() {
        ausfuehren("DELETE FROM text")
        ausfuehren("DELETE FROM stand")
    }

    public func anfangen() { ausfuehren("BEGIN") }
    public func beenden() { ausfuehren("COMMIT") }

    /// Alle Wörter müssen vorkommen, jedes als Wortanfang (in Name oder Text); Treffer im Namen zuerst.
    public func suchen(_ text: String, hoechstens: Int = 50) -> [Dateitreffer] {
        let woerter = Suche.einfach(text).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard !woerter.isEmpty else { return [] }
        let ausdruck = woerter.map { "\"\($0)\"*" }.joined(separator: " ")
        guard let a = vorbereiten("""
            SELECT stand.pfad, text.vorschau FROM text JOIN stand ON stand.nummer = text.rowid
            WHERE text MATCH ? ORDER BY bm25(text, 10, 1) LIMIT ?
            """, [ausdruck, hoechstens]) else { return [] }
        defer { sqlite3_finalize(a) }
        var ergebnis: [Dateitreffer] = []
        while sqlite3_step(a) == SQLITE_ROW {
            let pfad = String(cString: sqlite3_column_text(a, 0))
            let vorschau = sqlite3_column_text(a, 1).map { String(cString: $0) } ?? ""
            let stelle = woerter.lazy.compactMap { Suche.stelle($0, in: vorschau, umfeld: 4) }.first
            ergebnis.append(Dateitreffer(pfad: pfad, stelle: stelle))
        }
        return ergebnis
    }
}
