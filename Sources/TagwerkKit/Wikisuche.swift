import Foundation

/// S-081: eine Wiki-Seite, wie die Suche sie braucht; das Vereinfachte wird einmal gerechnet, nicht bei jeder Taste.
public struct WikiSuchseite: Sendable {
    public let pfad: String
    public let titel: String
    /// Eigene Tags (ohne die Thema-Tags, die jede Seite eines Ordners hat).
    public let tags: [String]
    public let text: String
    let einfachTitel: String
    let einfachTags: [String]
    let originalZeilen: [String]
    let einfachZeilen: [String]
    /// Wie viele Zeilen vorn die Kopfzeile belegt (mit den Leerzeilen danach).
    let kopfZeilen: Int

    public init(pfad: String, titel: String, tags: [String], text: String) {
        self.pfad = pfad
        self.titel = titel
        self.tags = tags.filter { !Wikitags.istThema($0, pfad: pfad) }
        self.text = text
        einfachTitel = Suche.einfach(titel)
        einfachTags = self.tags.map(Suche.einfach)
        originalZeilen = zeilen(text)
        einfachZeilen = originalZeilen.map(Suche.einfach)
        kopfZeilen = originalZeilen.count - zeilen(Kopfzeile.ohneKopf(text)).count
    }
}

/// Ein Wiki-Treffer: wo das Gesuchte steht (Titel, Tag oder Text), die Stelle mit Umfeld und die Zeile im ganzen Text
/// (nil: oben anfangen, etwa bei einem Treffer im Titel oder in der Kopfzeile). Den Block rechnet erst das Öffnen.
public struct WikiTreffer: Sendable, Equatable, Identifiable {
    public enum Art: Int, Sendable, Comparable {
        case titel, tag, text
        public static func < (a: Art, b: Art) -> Bool { a.rawValue < b.rawValue }
    }

    public let pfad: String
    public let titel: String
    public let art: Art
    public let stelle: String?
    public let zeile: Int?
    public var id: String { pfad }
}

public enum Wikisuche {
    /// Titel vor Tags vor Text, innerhalb gleicher Art nach Titel. Code zählt als Text; die Kopfzeile nur, wenn das Gesuchte
    /// sonst nirgends steht.
    public static func treffer(_ text: String, seiten: [WikiSuchseite]) -> [WikiTreffer] {
        let suche = Suche.einfach(text)
        guard !suche.isEmpty else { return [] }
        return seiten.compactMap { seite -> WikiTreffer? in
            if seite.einfachTitel.contains(suche) {
                return WikiTreffer(pfad: seite.pfad, titel: seite.titel, art: .titel, stelle: nil, zeile: nil)
            }
            if let i = seite.einfachTags.firstIndex(where: { $0.contains(suche) }) {
                return WikiTreffer(pfad: seite.pfad, titel: seite.titel, art: .tag, stelle: seite.tags[i], zeile: nil)
            }
            let rumpf = seite.einfachZeilen.indices.dropFirst(seite.kopfZeilen)
            guard let zeile = rumpf.first(where: { seite.einfachZeilen[$0].contains(suche) })
                    ?? seite.einfachZeilen.indices.prefix(seite.kopfZeilen).first(where: { seite.einfachZeilen[$0].contains(suche) })
            else { return nil }
            let original = lesbar(seite.originalZeilen[zeile])
            let stelle = Suche.stelle(text, in: original, umfeld: 4) ?? original.trimmingCharacters(in: .whitespaces)
            return WikiTreffer(pfad: seite.pfad, titel: seite.titel, art: .text, stelle: stelle,
                               zeile: zeile >= seite.kopfZeilen ? zeile : nil)
        }
        .sorted { a, b in
            a.art != b.art ? a.art < b.art : a.titel.localizedStandardCompare(b.titel) == .orderedAscending
        }
    }

    /// Eine Zeile, wie sie sich liest: Wikilinks als ihr Text, ohne Fett- und Kursivzeichen und Überschriften-Rauten.
    static func lesbar(_ zeile: String) -> String {
        var s = zeile
        s = s.replacingOccurrences(of: #"!?\[\[[^\]|]*\|([^\]]*)\]\]"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"!?\[\[([^\]|#]*)(#[^\]]*)?\]\]"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(\*\*|__)"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"^#{1,6} "#, with: "", options: .regularExpression)
        return s
    }

    /// Der Block (wie das Lesen ihn zählt), in dem eine Zeile des ganzen Texts steht; nil in der Kopfzeile.
    public static func block(_ zeile: Int, in text: String) -> Int? {
        let ohne = Kopfzeile.ohneKopf(text)
        let versatz = zeilen(text).count - zeilen(ohne).count
        guard zeile >= versatz else { return nil }
        let bloecke = Markdown.bloeckeMitZeilen(ohne)
        return bloecke.lastIndex { $0.zeile <= zeile - versatz }
    }

    /// Wo in `text` das Gesuchte steht, auch über Umschreibungen („groesse“ in „Größe“); für die Markierung.
    public static func fundstelle(_ gesucht: String, in text: String) -> Range<String.Index>? {
        let ziel = Suche.einfach(gesucht)
        guard !ziel.isEmpty else { return nil }
        var anfang = text.startIndex
        while anfang < text.endIndex {
            var ende = anfang
            while ende < text.endIndex {
                ende = text.index(after: ende)
                let teil = Suche.einfach(String(text[anfang..<ende]))
                if teil == ziel { return anfang..<ende }
                if teil.count > ziel.count + 2 || !ziel.hasPrefix(teil) && !teil.isEmpty { break }
            }
            anfang = text.index(after: anfang)
        }
        return nil
    }
}
