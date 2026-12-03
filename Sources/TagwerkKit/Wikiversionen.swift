import Foundation

/// S-079: eine aufgehobene Fassung einer Wiki-Seite: wann und warum.
public struct Wikiversion: Equatable, Hashable, Sendable, Identifiable {
    public enum Anlass: String, CaseIterable, Sendable {
        case tippen, umbenennen, zusammenfuehren, loeschen, andereFassung = "andere-fassung", vonAussen = "von-aussen"
        case wiederherstellen
        /// S-088: vor dem Übernehmen eines Vorschlags.
        case vorschlag
        /// S-089: vor dem Beheben eines Funds der Prüfung.
        case beheben
        /// Mothership hat geändert (sonst jemand anderes: Claude Code, Syncthing, neXt).
        public var vonMothership: Bool { self != .vonAussen }
    }

    public let datum: Date
    public let anlass: Anlass
    public var id: String { dateiname }

    public init(datum: Date, anlass: Anlass) {
        // Auf Millisekunden, wie der Dateiname: zwei Versionen in derselben Sekunde behalten ihre Reihenfolge.
        self.datum = Date(timeIntervalSince1970: Self.millisekunden(datum) / 1000)
        self.anlass = anlass
    }

    /// Ganze Millisekunden seit 1970 (gerundet, damit hin und zurück dieselbe Zahl bleibt).
    static func millisekunden(_ datum: Date) -> Double { (datum.timeIntervalSince1970 * 1000).rounded() }

    private static func formatierer(_ muster: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = muster
        return f
    }
    private static let format = formatierer("yyyy-MM-dd'T'HH-mm-ss.SSS'Z'")
    /// Die ersten Namen kannten nur ganze Sekunden.
    private static let formatSekunden = formatierer("yyyy-MM-dd'T'HH-mm-ss'Z'")

    /// `2026-12-02T10-15-00.250Z_tippen.md`: sortiert nach Zeit, ohne Doppelpunkte (der Finder zeigt sie als Schrägstrich).
    public var dateiname: String { "\(Self.format.string(from: datum))_\(anlass.rawValue).md" }

    public init?(dateiname: String) {
        guard dateiname.hasSuffix(".md") else { return nil }
        let teile = dateiname.dropLast(3).split(separator: "_", maxSplits: 1)
        guard teile.count == 2, let datum = Self.format.date(from: String(teile[0])) ?? Self.formatSekunden.date(from: String(teile[0])),
              let anlass = Anlass(rawValue: String(teile[1])) else { return nil }
        self.init(datum: datum, anlass: anlass)
    }
}

public enum Wikiversionen {
    /// Beim Tippen höchstens eine Version je zehn Minuten Arbeit; vor Aktionen und bei Änderungen von außen immer.
    public static func sichern(anlass: Wikiversion.Anlass, letzte: Date?, jetzt: Date) -> Bool {
        guard anlass == .tippen, let letzte else { return true }
        return jetzt.timeIntervalSince(letzte) >= 10 * 60
    }

    /// Versionen älter als 30 Tage.
    public static func abgelaufen(_ versionen: [Wikiversion], jetzt: Date) -> [Wikiversion] {
        versionen.filter { jetzt.timeIntervalSince($0.datum) > 30 * 86_400 }
    }
}

/// S-079: der Unterschied zweier Fassungen, Zeile für Zeile (längste gemeinsame Folge).
public enum Zeilendiff {
    public enum Zeile: Equatable, Sendable {
        case gleich(String), weg(String), neu(String)
    }

    public static func vergleichen(_ alt: String, _ neu: String) -> [Zeile] {
        let a = zeilen(alt), b = zeilen(neu)
        // Gemeinsamer Anfang und gemeinsames Ende vorweg: die Tabelle bleibt klein, auch bei langen Seiten.
        var vorne = 0
        while vorne < a.count, vorne < b.count, a[vorne] == b[vorne] { vorne += 1 }
        var hinten = 0
        while hinten < a.count - vorne, hinten < b.count - vorne, a[a.count - 1 - hinten] == b[b.count - 1 - hinten] { hinten += 1 }
        let mitteA = Array(a[vorne..<(a.count - hinten)]), mitteB = Array(b[vorne..<(b.count - hinten)])
        var tabelle = [[Int]](repeating: [Int](repeating: 0, count: mitteB.count + 1), count: mitteA.count + 1)
        for i in stride(from: mitteA.count - 1, through: 0, by: -1) {
            for j in stride(from: mitteB.count - 1, through: 0, by: -1) {
                tabelle[i][j] = mitteA[i] == mitteB[j] ? tabelle[i + 1][j + 1] + 1 : max(tabelle[i + 1][j], tabelle[i][j + 1])
            }
        }
        var ergebnis = a[0..<vorne].map { Zeile.gleich($0) }
        var i = 0, j = 0
        while i < mitteA.count || j < mitteB.count {
            if i < mitteA.count, j < mitteB.count, mitteA[i] == mitteB[j] {
                ergebnis.append(.gleich(mitteA[i])); i += 1; j += 1
            } else if j == mitteB.count || (i < mitteA.count && tabelle[i + 1][j] >= tabelle[i][j + 1]) {
                ergebnis.append(.weg(mitteA[i])); i += 1
            } else {
                ergebnis.append(.neu(mitteB[j])); j += 1
            }
        }
        ergebnis += a[(a.count - hinten)...].map { Zeile.gleich($0) }
        return ergebnis
    }
}

/// S-079: die Versionen eines Wikis auf der Platte: je Seite ein Ordner mit einer Datei je Version.
/// Liegt in Motherships Datenordner, nie im Wiki (Syncthing soll sie nicht verteilen).
public struct Versionsablage: Sendable {
    public let ordner: URL

    public init(ordner: URL) { self.ordner = ordner }

    private func seitenordner(_ pfad: String) -> URL { ordner.appendingPathComponent(pfad, isDirectory: true) }

    /// Die Versionen einer Seite, die neueste zuerst.
    public func liste(_ pfad: String) -> [Wikiversion] {
        let namen = (try? FileManager.default.contentsOfDirectory(atPath: seitenordner(pfad).path)) ?? []
        return namen.compactMap(Wikiversion.init(dateiname:)).sorted { $0.datum > $1.datum }
    }

    public func text(_ version: Wikiversion, von pfad: String) -> String? {
        try? String(contentsOf: seitenordner(pfad).appendingPathComponent(version.dateiname), encoding: .utf8)
    }

    /// Hebt `text` als Version auf, wenn der Takt es will und er sich von der neuesten Version unterscheidet.
    @discardableResult
    public func sichern(_ text: String, von pfad: String, anlass: Wikiversion.Anlass, jetzt: Date = .now) -> Wikiversion? {
        let bisher = liste(pfad)
        // Der Takt zählt nur, solange zuletzt beim Sichern eine Version entstand. Kam seitdem eine aus anderem Anlass dazu
        // (von außen, andere Fassung, Umbenennen), steht jetzt ein Text auf der Platte, den noch keine Version hält.
        let letzteBeimSichern = bisher.first?.anlass == .tippen ? bisher.first?.datum : nil
        guard Wikiversionen.sichern(anlass: anlass, letzte: letzteBeimSichern, jetzt: jetzt) else { return nil }
        if let neueste = bisher.first, self.text(neueste, von: pfad) == text { return nil }
        // Nie vor oder auf die neueste: eine Millisekunde danach (zwei Versionen kurz hintereinander, eine verstellte Uhr).
        var ms = Wikiversion.millisekunden(jetzt)
        if let neueste = bisher.first.map({ Wikiversion.millisekunden($0.datum) }), ms <= neueste { ms = neueste + 1 }
        let version = Wikiversion(datum: Date(timeIntervalSince1970: ms / 1000), anlass: anlass)
        do {
            let datei = seitenordner(pfad).appendingPathComponent(version.dateiname)
            try FileManager.default.createDirectory(at: seitenordner(pfad), withIntermediateDirectories: true)
            // Räumt das Aufräumen den leeren Ordner gerade weg, noch einmal anlegen.
            if (try? Data(text.utf8).write(to: datei, options: .atomic)) == nil {
                try FileManager.default.createDirectory(at: seitenordner(pfad), withIntermediateDirectories: true)
                try Data(text.utf8).write(to: datei, options: .atomic)
            }
            return version
        } catch {
            return nil
        }
    }

    /// Eine umbenannte oder verschobene Seite nimmt ihre Versionen mit (gibt es am Ziel schon welche, kommen sie dazu).
    public func umziehen(_ umzuege: [String: String]) {
        let fm = FileManager.default
        for (von, nach) in umzuege {
            let a = seitenordner(von), b = seitenordner(nach)
            guard let namen = try? fm.contentsOfDirectory(atPath: a.path), !namen.isEmpty else { continue }
            try? fm.createDirectory(at: b, withIntermediateDirectories: true)
            for name in namen {
                let ziel = b.appendingPathComponent(name)
                try? fm.removeItem(at: ziel)
                try? fm.moveItem(at: a.appendingPathComponent(name), to: ziel)
            }
            try? fm.removeItem(at: a)
        }
    }

    /// Versionen älter als 30 Tage löschen (leere Seitenordner gleich mit).
    public func aufraeumen(jetzt: Date = .now) {
        let fm = FileManager.default
        guard let alle = fm.enumerator(at: ordner, includingPropertiesForKeys: nil) else { return }
        var ordnerListe: [URL] = []
        for case let url as URL in alle {
            if let version = Wikiversion(dateiname: url.lastPathComponent) {
                if !Wikiversionen.abgelaufen([version], jetzt: jetzt).isEmpty { try? fm.removeItem(at: url) }
            } else if url.hasDirectoryPath {
                ordnerListe.append(url)
            }
        }
        for url in ordnerListe.reversed() where (try? fm.contentsOfDirectory(atPath: url.path))?.isEmpty == true {
            try? fm.removeItem(at: url)
        }
    }
}
