import Foundation

/// S-106: eine CSV-Datei als Tabelle (RFC 4180): Felder in Anführungszeichen mit "" und Zeilenumbrüchen darin,
/// Trennzeichen Komma, Semikolon oder Tab, Zeichensatz UTF-8 (mit oder ohne BOM), UTF-16 oder Windows-1252.
/// Beim Sichern bleiben Trennzeichen, Zeichensatz, Zeilenende und das letzte Zeilenende so, wie sie waren; ohne
/// Änderung ist die Datei Byte für Byte gleich. Kein Excel, keine Formeln: jede Zelle ist Text.
public struct CSVTabelle: Equatable, Sendable {
    /// Alle Zeilen, die erste ist die Kopfzeile (wenn `kopfzeile`). Zeilen können verschieden lang sein.
    public private(set) var zeilen: [[String]]
    public let trennzeichen: Character
    public let kodierung: String.Encoding
    public let bom: Bool
    /// "\r\n", "\n" oder "\r", wie in der Datei (die erste Zeile zählt).
    public let zeilenende: String
    /// Endete die Datei mit einem Zeilenende?
    public let endeMitUmbruch: Bool
    /// Die erste Zeile sind Spaltennamen (Standard; eine Datei mit nur einer Zeile hat trotzdem Kopf).
    public var kopfzeile = true

    /// So wurde die Datei gelesen; ohne Änderung wird genau das wieder geschrieben.
    private let gelesen: [[String]]
    private let original: Data?

    public enum Fehler: Error, Equatable {
        /// Kein Zeichensatz passt (etwa eine Binärdatei).
        case unlesbar
    }

    /// Eine neue, leere Tabelle (Komma, UTF-8, \n).
    public init(zeilen: [[String]] = [[""]], trennzeichen: Character = ",") {
        self.zeilen = zeilen
        self.trennzeichen = trennzeichen
        kodierung = .utf8
        bom = false
        zeilenende = "\n"
        endeMitUmbruch = true
        gelesen = []
        original = nil
    }

    /// Liest `daten`; Zeichensatz und Trennzeichen erkennt sie selbst.
    public init(daten: Data) throws {
        var bom = false
        let text: String
        var kodierung = String.Encoding.utf8
        if daten.starts(with: [0xEF, 0xBB, 0xBF]) {
            bom = true
            guard let t = String(data: daten.dropFirst(3), encoding: .utf8) else { throw Fehler.unlesbar }
            text = t
        } else if daten.starts(with: [0xFF, 0xFE]) || daten.starts(with: [0xFE, 0xFF]) {
            guard let t = String(data: daten, encoding: .utf16) else { throw Fehler.unlesbar }
            text = t
            kodierung = .utf16
        } else if let t = String(data: daten, encoding: .utf8) {
            text = t
        } else if !daten.contains(0), let t = String(data: daten, encoding: .windowsCP1252) {
            text = t
            kodierung = .windowsCP1252
        } else {
            throw Fehler.unlesbar
        }
        let trenner = Self.trennzeichen(in: text)
        let (zeilen, ende, schluss) = Self.zerlegen(text, trenner: trenner)
        self.zeilen = zeilen
        self.trennzeichen = trenner
        self.kodierung = kodierung
        self.bom = bom
        zeilenende = ende
        endeMitUmbruch = schluss
        gelesen = zeilen
        original = daten
        // Eine leere Datei hat keine Kopfzeile: sonst würde die erste neue Zeile zur Kopfzeile und verschwände.
        if zeilen.isEmpty { kopfzeile = false }
    }

    /// Wurde seit dem Lesen etwas geändert?
    public var geaendert: Bool { original == nil || zeilen != gelesen }

    /// Wie viele Spalten die breiteste Zeile hat.
    public var spalten: Int { zeilen.map(\.count).max() ?? 0 }

    /// Der Index der ersten Datenzeile.
    public var erste: Int { kopfzeile && !zeilen.isEmpty ? 1 : 0 }

    /// Der Name einer Spalte: aus der Kopfzeile, sonst „Spalte 3“-Art (wie Numbers: A, B, C …).
    public func spaltenname(_ spalte: Int) -> String {
        if kopfzeile, let kopf = zeilen.first, spalte < kopf.count, !kopf[spalte].isEmpty { return kopf[spalte] }
        return Self.buchstaben(spalte)
    }

    /// A, B, … Z, AA, AB …
    public static func buchstaben(_ spalte: Int) -> String {
        var n = spalte + 1
        var text = ""
        while n > 0 {
            let rest = (n - 1) % 26
            text = String(UnicodeScalar(65 + rest)!) + text
            n = (n - 1) / 26
        }
        return text
    }

    public func wert(_ zeile: Int, _ spalte: Int) -> String {
        guard zeilen.indices.contains(zeile), zeilen[zeile].indices.contains(spalte) else { return "" }
        return zeilen[zeile][spalte]
    }

    /// Setzt eine Zelle; eine zu kurze Zeile wird mit leeren Zellen aufgefüllt.
    public mutating func setzen(_ zeile: Int, _ spalte: Int, _ text: String) {
        guard zeilen.indices.contains(zeile), spalte >= 0 else { return }
        if wert(zeile, spalte) == text { return }
        while zeilen[zeile].count <= spalte { zeilen[zeile].append("") }
        zeilen[zeile][spalte] = text
    }

    /// Fügt eine leere Zeile ein (so breit wie die Tabelle) und gibt ihren Index zurück.
    @discardableResult
    public mutating func zeileEinfuegen(bei index: Int? = nil) -> Int {
        let ziel = min(max(index ?? zeilen.count, erste), zeilen.count)
        zeilen.insert(Array(repeating: "", count: max(spalten, 1)), at: ziel)
        return ziel
    }

    /// Setzt eine Zeile an `index` wieder ein (für ⌘Z).
    public mutating func zeileEinsetzen(_ zeile: [String], bei index: Int) {
        zeilen.insert(zeile, at: min(max(index, 0), zeilen.count))
    }

    /// Löscht die Zeilen; gibt sie mit ihrem Index zurück (für ⌘Z), aufsteigend.
    @discardableResult
    public mutating func zeilenLoeschen(_ indizes: Set<Int>) -> [(index: Int, zeile: [String])] {
        let weg = indizes.filter { zeilen.indices.contains($0) }.sorted()
        let entfernt = weg.map { (index: $0, zeile: zeilen[$0]) }
        for index in weg.reversed() { zeilen.remove(at: index) }
        return entfernt
    }

    /// Die Datenzeilen in der Reihenfolge nach `spalte`: Zahlen als Zahlen (auch „1.234,5“), Daten als Daten, sonst wie im Finder;
    /// leere Zellen zuletzt. Die Datei selbst ändert die Sortierung nicht.
    public func reihenfolge(nach spalte: Int, aufsteigend: Bool = true) -> [Int] {
        let daten = Array(erste..<zeilen.count)
        return daten.sorted { a, b in
            let x = wert(a, spalte), y = wert(b, spalte)
            if x.isEmpty != y.isEmpty { return !x.isEmpty }
            let vorher: Bool
            if let zx = Self.zahl(x, trenner: trennzeichen), let zy = Self.zahl(y, trenner: trennzeichen), zx != zy {
                vorher = zx < zy
            } else if let dx = Self.datum(x), let dy = Self.datum(y), dx != dy {
                vorher = dx < dy
            } else {
                let ergebnis = x.localizedStandardCompare(y)
                if ergebnis == .orderedSame { return a < b }
                vorher = ergebnis == .orderedAscending
            }
            return aufsteigend ? vorher : !vorher
        }
    }

    /// Ist die Zelle eine Zahl? (Zahlen stehen in der Tabelle rechtsbündig.)
    public static func istZahl(_ text: String, trenner: Character) -> Bool { zahl(text, trenner: trenner) != nil }

    /// Eine Zelle als Zahl. Bei Semikolon-Dateien (deutsches Excel) ist das Komma das Dezimalzeichen und der Punkt
    /// trennt Tausender („1.234,5“), sonst umgekehrt („1,234.5“). Ein Datum ist keine Zahl.
    static func zahl(_ text: String, trenner: Character) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces)
        let deutsch = trenner == ";"
        let gruppe = deutsch ? "\\." : ","
        let komma = deutsch ? "," : "\\."
        let muster = "^[+-]?([0-9]{1,3}(\(gruppe)[0-9]{3})+|[0-9]+)(\(komma)[0-9]+)?$"
        guard t.range(of: muster, options: .regularExpression) != nil else { return nil }
        let rein = deutsch ? t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
                           : t.replacingOccurrences(of: ",", with: "")
        return Double(rein)
    }

    /// Ein Datum wie „20.11.2026“ oder „2026-11-20“ als sortierbare Zahl (JJJJMMTT).
    static func datum(_ text: String) -> Int? {
        let t = text.trimmingCharacters(in: .whitespaces)
        let teile: [Int]
        if t.range(of: "^[0-9]{1,2}\\.[0-9]{1,2}\\.[0-9]{4}$", options: .regularExpression) != nil {
            let z = t.split(separator: ".").compactMap { Int($0) }
            guard z.count == 3 else { return nil }
            teile = [z[2], z[1], z[0]]
        } else if t.range(of: "^[0-9]{4}-[0-9]{1,2}-[0-9]{1,2}$", options: .regularExpression) != nil {
            teile = t.split(separator: "-").compactMap { Int($0) }
            guard teile.count == 3 else { return nil }
        } else {
            return nil
        }
        guard (1...12).contains(teile[1]), (1...31).contains(teile[2]) else { return nil }
        return teile[0] * 10_000 + teile[1] * 100 + teile[2]
    }

    /// Die Datei zum Sichern: ohne Änderung genau die gelesenen Bytes.
    public func daten() throws -> Data {
        if !geaendert, let original { return original }
        var text = zeilen.map { zeile in zeile.map(feld).joined(separator: String(trennzeichen)) }.joined(separator: zeilenende)
        if endeMitUmbruch && !zeilen.isEmpty { text += zeilenende }
        guard var daten = text.data(using: kodierung, allowLossyConversion: false) else {
            // Ein Zeichen passt nicht in den alten Zeichensatz (etwa ein Emoji in Windows-1252): dann UTF-8.
            return Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8)
        }
        if bom { daten = Data([0xEF, 0xBB, 0xBF]) + daten }
        return daten
    }

    /// Ein Feld mit Anführungszeichen, wenn es Trennzeichen, Anführungszeichen, Zeilenumbrüche oder Rand-Leerzeichen hat.
    private func feld(_ text: String) -> String {
        let braucht = text.contains(trennzeichen) || text.contains("\"") || text.contains("\n") || text.contains("\r")
            || text.first == " " || text.last == " "
        return braucht ? "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : text
    }

    /// Das häufigste Trennzeichen der ersten Zeile außerhalb von Anführungszeichen; bei Gleichstand das Komma.
    static func trennzeichen(in text: String) -> Character {
        var zaehler: [Character: Int] = [",": 0, ";": 0, "\t": 0]
        var inAnfuehrung = false
        for zeichen in text {
            if zeichen == "\"" { inAnfuehrung.toggle(); continue }
            if inAnfuehrung { continue }
            if zeichen == "\n" || zeichen == "\r\n" || zeichen == "\r" { break }
            if zaehler[zeichen] != nil { zaehler[zeichen]! += 1 }
        }
        let bester = zaehler.max { a, b in a.value == b.value ? a.key != "," && b.key == "," : a.value < b.value }
        return (bester?.value ?? 0) > 0 ? bester!.key : ","
    }

    /// Zerlegt den Text in Zeilen und Felder. In Swift ist "\r\n" ein einziges Zeichen.
    static func zerlegen(_ text: String, trenner: Character) -> (zeilen: [[String]], zeilenende: String, endeMitUmbruch: Bool) {
        var zeilen: [[String]] = []
        var zeile: [String] = []
        var feld = ""
        var inAnfuehrung = false
        var warAnfuehrung = false
        var ende: String?
        var zeichen = Array(text)
        let schluss = zeichen.last.map { $0 == "\n" || $0 == "\r\n" || $0 == "\r" } ?? false
        if schluss { zeichen.removeLast() }
        var i = 0
        while i < zeichen.count {
            let z = zeichen[i]
            if inAnfuehrung {
                if z == "\"" {
                    if i + 1 < zeichen.count, zeichen[i + 1] == "\"" { feld.append("\""); i += 1 } else { inAnfuehrung = false }
                } else {
                    feld.append(z)
                }
            } else if z == "\"" && feld.isEmpty && !warAnfuehrung {
                inAnfuehrung = true
                warAnfuehrung = true
            } else if z == trenner {
                zeile.append(feld)
                feld = ""
                warAnfuehrung = false
            } else if z == "\n" || z == "\r\n" || z == "\r" {
                if ende == nil { ende = String(z) }
                zeile.append(feld)
                zeilen.append(zeile)
                zeile = []
                feld = ""
                warAnfuehrung = false
            } else {
                feld.append(z)
            }
            i += 1
        }
        if !zeichen.isEmpty || schluss {
            zeile.append(feld)
            zeilen.append(zeile)
        }
        if schluss, ende == nil, let letztes = text.last { ende = String(letztes) }
        return (zeilen, ende ?? "\n", schluss)
    }
}
