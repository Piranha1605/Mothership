import Foundation

/// Welche Dateien eines GitHub-Archivs in die private Projektkopie kommen (rein, ohne Dateizugriff).
public enum Projektkopie {
    /// Größer als das ist keine Datei für die Kopie.
    public static let dateiGrenze = 1_000_000
    /// Mehr als das nimmt eine Kopie insgesamt nicht auf.
    public static let gesamtGrenze = 30_000_000
    /// Größer lädt Mothership kein Archiv (gepackt). Ein Projekt mit Videos (wie HATS, rund 75 MB) passt hinein.
    public static let archivGrenze = 200_000_000

    /// Grenzen fürs Entpacken, geprüft an der Liste des Archivs, bevor etwas auf die Platte kommt: die Summe der
    /// ausgepackten Größen und die Zahl der Einträge (gegen Archive, die ausgepackt die Platte füllen).
    public struct Entpackgrenzen: Equatable, Sendable {
        public var bytes: Int
        public var eintraege: Int
        public init(bytes: Int, eintraege: Int) { self.bytes = bytes; self.eintraege = eintraege }
        public static let standard = Entpackgrenzen(bytes: 1_000_000_000, eintraege: 50_000)
    }

    /// Zählt die Liste eines Archivs mit, Zeile für Zeile, wie `tar -tv --numeric-owner` sie schreibt
    /// (`-rw-r--r--  0 0  0  1234 Dec  3 10:00 repo-main/a.js`: Art und Rechte, Links, Besitzer, Gruppe, Größe, Datum, Name).
    public struct Archivliste: Equatable, Sendable {
        public let grenzen: Entpackgrenzen
        public private(set) var eintraege = 0
        public private(set) var bytes = 0
        /// Eine Zeile ließ sich nicht lesen (bei einer Datei keine Größe): dann gilt das Archiv als zu groß.
        public private(set) var unlesbar = false
        public init(grenzen: Entpackgrenzen) { self.grenzen = grenzen }

        /// Über einer Grenze oder unlesbar: nicht entpacken.
        public var abgelehnt: Bool { unlesbar || eintraege > grenzen.eintraege || bytes > grenzen.bytes }

        /// Nimmt eine Zeile der Liste; false, sobald das Archiv abgelehnt ist (dann kann das Lesen aufhören).
        @discardableResult
        public mutating func dazu(_ zeile: String) -> Bool {
            let teile = zeile.split(separator: " ", omittingEmptySubsequences: true)
            guard !teile.isEmpty else { return !abgelehnt }
            eintraege += 1
            // Nur gewöhnliche Dateien („-“) kommen mit ihrer Größe auf die Platte; Ordner, Links und Geräte nicht.
            if teile[0].hasPrefix("-") {
                if teile.count >= 9, let groesse = Int(teile[4]), groesse >= 0 {
                    let (summe, ueber) = bytes.addingReportingOverflow(groesse)
                    bytes = ueber ? Int.max : summe
                } else {
                    unlesbar = true
                }
            }
            return !abgelehnt
        }
    }

    private static let binaerEndungen: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "mp4", "mov", "mp3", "wav", "m4a", "zip", "gz", "ico", "pdf", "woff", "woff2", "ttf",
    ]

    /// Text, wenn die Endung nicht binär ist, in den ersten 8192 Bytes kein NUL steht und sie als UTF-8 lesbar sind.
    public static func istText(name: String, anfang: Data) -> Bool {
        let endung = (name as NSString).pathExtension.lowercased()
        if binaerEndungen.contains(endung) { return false }
        var kopf = anfang.prefix(8192)
        if kopf.contains(0) { return false }
        // Ein mitten im Zeichen abgeschnittenes Ende ist kein Binärfund: höchstens drei Bytes zurücknehmen.
        for _ in 0..<4 {
            if String(data: kopf, encoding: .utf8) != nil { return true }
            if anfang.count <= 8192 || kopf.isEmpty { return false }
            kopf = kopf.dropLast()
        }
        return false
    }

    /// Der Pfad ohne den ersten Teil (den Ordner „repo-zweig/“ im Archiv); nil bei leerem Rest, „..“ oder führendem „/“.
    public static func sichererPfad(_ eintrag: String) -> String? {
        if eintrag.hasPrefix("/") { return nil }
        let teile = eintrag.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if teile.contains("..") { return nil }
        let rest = teile.dropFirst().filter { !$0.isEmpty && $0 != "." }
        guard !rest.isEmpty else { return nil }
        return rest.joined(separator: "/")
    }
}
