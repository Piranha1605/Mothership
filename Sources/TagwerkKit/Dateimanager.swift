import Foundation

// S-095: die Regeln der Seite Dateien, ohne SwiftUI: was in einem Ordner steht, wie es sortiert wird (wie im Finder),
// was als versteckt gilt und welche Ordner über einem Ordner liegen (die Pfadleiste).

public enum Dateimanager {
    /// Die Spalten der Liste, nach denen sortiert werden kann.
    public enum Spalte: String, CaseIterable, Sendable {
        case name, geaendert, groesse, art
    }

    /// Ein Objekt in einem Ordner: Datei, Ordner, Paket (eine App zählt als Datei) oder Verknüpfung.
    public struct Eintrag: Identifiable, Hashable, Sendable {
        public var id: URL { url }
        public let url: URL
        public let name: String
        /// Ein Ordner, in den man hineingeht (auch über eine Verknüpfung); Pakete wie Apps nicht.
        public let istOrdner: Bool
        /// Die Größe einer Datei in Byte; nil bei Ordnern (die rechnet Info im Hintergrund aus).
        public let groesse: Int64?
        public let geaendert: Date
        /// Die Art, wie der Finder sie nennt („PDF-Dokument“, „Ordner“).
        public let art: String

        public init(url: URL, name: String, istOrdner: Bool, groesse: Int64?, geaendert: Date, art: String) {
            self.url = url
            self.name = name
            self.istOrdner = istOrdner
            self.groesse = groesse
            self.geaendert = geaendert
            self.art = art
        }

        /// Für die Sortierung nach Größe: Ordner (ohne Größe) vor jeder Datei.
        public var sortGroesse: Int64 { groesse ?? -1 }
    }

    /// Versteckt wie im Finder: Name mit Punkt am Anfang oder das Merkmal „versteckt“ (etwa /usr, /bin).
    public static func versteckt(name: String, verstecktMerkmal: Bool) -> Bool {
        name.hasPrefix(".") || verstecktMerkmal
    }

    /// Namen wie im Finder vergleichen: Zahlen als Zahlen („Datei 2“ vor „Datei 10“), Umlaute bei ihrem Grundbuchstaben,
    /// groß und klein gleich.
    public static func vorher(_ a: String, _ b: String) -> Bool {
        a.localizedStandardCompare(b) == .orderedAscending
    }

    /// Sortiert wie die Liste im Finder: nach der Spalte, bei Gleichstand nach dem Namen. Mit `ordnerZuerst` stehen Ordner
    /// immer oben, auch absteigend (wie „Ordner oben behalten“ im Finder).
    public static func sortiert(_ eintraege: [Eintrag], nach spalte: Spalte, aufsteigend: Bool = true,
                                ordnerZuerst: Bool = false) -> [Eintrag] {
        eintraege.sorted { a, b in
            if ordnerZuerst, a.istOrdner != b.istOrdner { return a.istOrdner }
            let ordnung: ComparisonResult
            switch spalte {
            case .name: ordnung = a.name.localizedStandardCompare(b.name)
            case .geaendert: ordnung = a.geaendert == b.geaendert ? .orderedSame : (a.geaendert < b.geaendert ? .orderedAscending : .orderedDescending)
            case .groesse: ordnung = a.sortGroesse == b.sortGroesse ? .orderedSame : (a.sortGroesse < b.sortGroesse ? .orderedAscending : .orderedDescending)
            case .art: ordnung = a.art.localizedStandardCompare(b.art)
            }
            if ordnung == .orderedSame { return vorher(a.name, b.name) }
            return aufsteigend ? ordnung == .orderedAscending : ordnung == .orderedDescending
        }
    }

    /// Was `lesen` je Objekt abfragt.
    public static let schluessel: [URLResourceKey] = [
        .isDirectoryKey, .isPackageKey, .isHiddenKey, .isSymbolicLinkKey, .contentModificationDateKey, .fileSizeKey,
        .localizedTypeDescriptionKey, .localizedNameKey,
    ]

    /// Was in einem Ordner steht, ohne Versteckte (außer `versteckteZeigen`), sortiert nach Namen. Wirft, wenn der Ordner
    /// fehlt oder sich nicht lesen lässt (`ohneZugriff` sagt, ob macOS oder die Rechte den Zugriff verweigern).
    public static func lesen(_ ordner: URL, versteckteZeigen: Bool = false) throws -> [Eintrag] {
        let urls = try FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: schluessel, options: [])
        let eintraege = urls.compactMap { url -> Eintrag? in
            let werte = try? url.resourceValues(forKeys: Set(schluessel))
            let name = url.lastPathComponent
            guard versteckteZeigen || !versteckt(name: name, verstecktMerkmal: werte?.isHidden ?? false) else { return nil }
            return eintrag(url, werte: werte)
        }
        return sortiert(eintraege, nach: .name)
    }

    /// Ein einzelnes Objekt (etwa nach dem Umbenennen); nil, wenn es nicht mehr da ist.
    public static func eintrag(_ url: URL) -> Eintrag? {
        guard let werte = try? url.resourceValues(forKeys: Set(schluessel)) else { return nil }
        return eintrag(url, werte: werte)
    }

    static func eintrag(_ url: URL, werte: URLResourceValues?) -> Eintrag {
        var ordner = (werte?.isDirectory ?? false) && !(werte?.isPackage ?? false)
        // Eine Verknüpfung auf einen Ordner führt hinein wie im Finder.
        if werte?.isSymbolicLink == true {
            let ziel = try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            ordner = (ziel?.isDirectory ?? false) && !(ziel?.isPackage ?? false)
        }
        return Eintrag(url: url, name: url.lastPathComponent, istOrdner: ordner,
                       groesse: ordner || (werte?.isDirectory ?? false) ? nil : Int64(werte?.fileSize ?? 0),
                       geaendert: werte?.contentModificationDate ?? .distantPast,
                       art: werte?.localizedTypeDescription ?? "")
    }

    /// Ob ein Fehler beim Lesen heißt: kein Zugriff (macOS fragt einzeln oder die Rechte fehlen), nicht „fehlt“.
    public static func ohneZugriff(_ fehler: Error) -> Bool {
        let ns = fehler as NSError
        if ns.domain == NSCocoaErrorDomain, ns.code == NSFileReadNoPermissionError { return true }
        if let posix = ns.userInfo[NSUnderlyingErrorKey] as? NSError, posix.domain == NSPOSIXErrorDomain {
            return posix.code == Int(EPERM) || posix.code == Int(EACCES)
        }
        return ns.domain == NSPOSIXErrorDomain && (ns.code == Int(EPERM) || ns.code == Int(EACCES))
    }

    /// Die Ordner von oben bis `url` (für die Pfadleiste): „/“, dann jeder Ordner darunter, zuletzt `url` selbst.
    public static func pfadteile(_ url: URL) -> [URL] {
        var teile: [URL] = []
        var jetzt = url.standardizedFileURL
        while true {
            teile.append(jetzt)
            let oben = jetzt.deletingLastPathComponent().standardizedFileURL
            if oben.path == jetzt.path || jetzt.path == "/" { break }
            jetzt = oben
        }
        return teile.reversed()
    }
}

/// S-096: ein Speicher mit Obergrenze (etwa für Vorschaubilder): jeder Wert hat Kosten (Bytes); ist die Grenze erreicht,
/// fliegt heraus, was am längsten nicht gebraucht wurde. Ein Wert, der allein über der Grenze liegt, wird nicht behalten.
public struct Grenzspeicher<Schluessel: Hashable, Wert> {
    public let grenze: Int
    public private(set) var belegt = 0
    private var werte: [Schluessel: (wert: Wert, kosten: Int)] = [:]
    /// Die Schlüssel, zuletzt gebrauchte hinten.
    private var reihenfolge: [Schluessel] = []

    public init(grenze: Int) {
        self.grenze = grenze
    }

    public var anzahl: Int { werte.count }

    public mutating func holen(_ schluessel: Schluessel) -> Wert? {
        guard let eintrag = werte[schluessel] else { return nil }
        nachHinten(schluessel)
        return eintrag.wert
    }

    public mutating func ablegen(_ wert: Wert, unter schluessel: Schluessel, kosten: Int) {
        entfernen(schluessel)
        guard kosten <= grenze else { return }
        werte[schluessel] = (wert, kosten)
        reihenfolge.append(schluessel)
        belegt += kosten
        while belegt > grenze, let aeltester = reihenfolge.first { entfernen(aeltester) }
    }

    public mutating func entfernen(_ schluessel: Schluessel) {
        guard let alt = werte.removeValue(forKey: schluessel) else { return }
        belegt -= alt.kosten
        reihenfolge.removeAll { $0 == schluessel }
    }

    public mutating func leeren() {
        werte.removeAll()
        reihenfolge.removeAll()
        belegt = 0
    }

    private mutating func nachHinten(_ schluessel: Schluessel) {
        guard reihenfolge.last != schluessel else { return }
        reihenfolge.removeAll { $0 == schluessel }
        reihenfolge.append(schluessel)
    }
}

// S-104: die Suche der Seite Dateien ohne Spotlight (Prüfläufe, und als Regel, was ein Treffer ist).
extension Dateimanager {
    /// Ob `text` in `name` vorkommt, wie im Finder: groß und klein gleich, Akzente gleich („Ubersicht“ findet „Übersicht“).
    public static func passt(_ name: String, _ text: String) -> Bool {
        let suche = text.trimmingCharacters(in: .whitespaces)
        return !suche.isEmpty && name.range(of: suche, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    /// Alle Objekte unter `ordner`, deren Name passt oder deren Text (kleine Textdateien bis 1 MB) es enthält.
    /// Ohne Versteckte und ohne das Innere von Paketen (Apps); höchstens `grenze` Treffer, nach Namen sortiert.
    public static func ordnerSuche(_ text: String, in ordner: URL, grenze: Int = 1000) -> [URL] {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty,
              let alles = FileManager.default.enumerator(at: ordner, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
                                                         options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var treffer: [URL] = []
        for case let url as URL in alles {
            if treffer.count >= grenze { break }
            if passt(url.lastPathComponent, text) { treffer.append(url); continue }
            let werte = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard werte?.isRegularFile == true, (werte?.fileSize ?? .max) <= 1_000_000, Dateiart.von(url.path) == .text,
                  let inhalt = try? String(contentsOf: url, encoding: .utf8), passt(inhalt, text) else { continue }
            treffer.append(url)
        }
        return treffer.sorted { vorher($0.lastPathComponent, $1.lastPathComponent) }
    }
}

// S-105: Tags des Finders (macOS speichert sie an der Datei; der Finder liest dieselben).
extension Dateimanager {
    /// Die Tags eines Objekts, frisch gelesen (nicht aus dem Zwischenspeicher der URL).
    public static func tags(_ url: URL) -> [String] {
        var frisch = url
        frisch.removeAllCachedResourceValues()
        return (try? frisch.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
    }

    /// Setzt die Tags eines Objekts (leer entfernt alle).
    public static func tagsSetzen(_ tags: [String], an url: URL) throws {
        var ziel = url
        var werte = URLResourceValues()
        werte.tagNames = tags
        try ziel.setResourceValues(werte)
    }

    /// Ein Tag an- oder abschalten: haben es alle, geht es bei allen weg, sonst bekommen es alle. Die Reihenfolge der
    /// übrigen Tags bleibt.
    public static func tagUmgeschaltet(_ tag: String, vorher: [[String]]) -> [[String]] {
        let alleHaben = !vorher.isEmpty && vorher.allSatisfy { $0.contains(tag) }
        return vorher.map { alleHaben ? $0.filter { $0 != tag } : ($0.contains(tag) ? $0 : $0 + [tag]) }
    }

    /// Ohne Spotlight: alles unter `ordner` mit diesem Tag (Prüfläufe), nach Namen sortiert.
    public static func mitTag(_ tag: String, in ordner: URL, grenze: Int = 1000) -> [URL] {
        guard let alles = FileManager.default.enumerator(at: ordner, includingPropertiesForKeys: [.tagNamesKey],
                                                         options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var treffer: [URL] = []
        for case let url as URL in alles where treffer.count < grenze {
            if tags(url).contains(tag) { treffer.append(url) }
        }
        return treffer.sorted { vorher($0.lastPathComponent, $1.lastPathComponent) }
    }
}
