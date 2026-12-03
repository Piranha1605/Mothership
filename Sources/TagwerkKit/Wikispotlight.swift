import Foundation

// S-083: Wiki-Seiten in der Suche des Mac (Spotlight). Nur Seiten unter `wiki/`, nie Dateien und nie der private Ordner.

/// Was Spotlight von einer Wiki-Seite bekommt.
public struct Spotlighteintrag: Equatable, Sendable {
    public let id: String
    public let pfad: String
    public let titel: String
    public let tags: [String]
    /// Der lesbare Text ohne Kopfzeile (Links und Fett ohne Zeichen).
    public let text: String
    /// Der Anfang des Textes für die Vorschau in Spotlight.
    public let beschreibung: String

}

/// Eine Wiki-Seite, wie Spotlight sie braucht, noch unbearbeitet (billig zu bauen, billig zu vergleichen).
public struct Spotlightseite: Sendable {
    public let pfad: String
    public let titel: String
    public let text: String
    public init(pfad: String, titel: String, text: String) {
        self.pfad = pfad
        self.titel = titel
        self.text = text
    }

    /// Für den Abgleich: ändert sich Titel oder Text, wird der Eintrag neu geschrieben.
    public var fingerabdruck: Int {
        var h = Hasher()
        h.combine(titel)
        h.combine(text)
        return h.finalize()
    }
}

public enum Wikispotlight {
    /// Die Kennung eines Eintrags: Wiki-Ordner und Pfad, damit zwei Wikis sich nie mischen.
    public static func id(ordner: String, pfad: String) -> String { ordner + "|" + pfad }

    /// Der Pfad aus einer Kennung, nur wenn sie zu diesem Wiki-Ordner gehört und eine Wiki-Seite meint.
    public static func pfad(aus id: String, ordner: String) -> String? {
        guard id.hasPrefix(ordner + "|") else { return nil }
        let pfad = String(id.dropFirst(ordner.count + 1))
        return erlaubt(pfad) ? pfad : nil
    }

    /// Nur Markdown-Seiten unter `wiki/`, ohne Versteckte und ohne Pfade, die aus dem Ordner führen. (Verknüpfungen liest
    /// das Wiki gar nicht erst, `Wiki.lesen`.)
    public static func erlaubt(_ pfad: String) -> Bool {
        let teile = pfad.split(separator: "/")
        return teile.first == "wiki" && pfad.lowercased().hasSuffix(".md") && !teile.contains { $0.hasPrefix(".") || $0 == ".." }
    }

    /// Die Seiten eines gelesenen Wikis (Titel aus der Liste des Wikis).
    public static func seiten(_ wiki: Wiki, titel: [String: String]) -> [Spotlightseite] {
        wiki.seiten.filter(erlaubt).map { pfad in
            Spotlightseite(pfad: pfad, titel: titel[pfad] ?? (pfad as NSString).lastPathComponent, text: wiki.texte[pfad] ?? "")
        }
    }

    public static func eintraege(ordner: String, seiten: [WikiSuchseite]) -> [Spotlighteintrag] {
        eintraege(ordner: ordner, seiten: seiten.map { Spotlightseite(pfad: $0.pfad, titel: $0.titel, text: $0.text) })
    }

    public static func eintraege(ordner: String, seiten: [Spotlightseite]) -> [Spotlighteintrag] {
        seiten.filter { erlaubt($0.pfad) }.map { seite in
            let tags = (Kopfzeile.lesen(seite.text)?.tags ?? []).filter { !Wikitags.istThema($0, pfad: seite.pfad) }
            let roh = Kopfzeile.ohneKopf(seite.text).components(separatedBy: "\n")
            let text = roh.map { Wikisuche.lesbar($0) }.joined(separator: "\n")
            // Die erste Überschrift wiederholt meist den Titel: für die Vorschau weglassen.
            let ohneTitel = roh.drop { $0.trimmingCharacters(in: .whitespaces).isEmpty || $0.hasPrefix("# ") }
            let kurz = ohneTitel.map { Wikisuche.lesbar($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                .joined(separator: " ")
            return Spotlighteintrag(id: id(ordner: ordner, pfad: seite.pfad), pfad: seite.pfad, titel: seite.titel,
                                    tags: tags, text: text, beschreibung: String(kurz.prefix(240)))
        }
    }

    /// Was neu oder geändert einzutragen ist (nur diese Seiten werden aufbereitet), welche Kennungen wegfallen, und der
    /// Stand danach (`bisher` und `stand`: Kennung → Fingerabdruck).
    public static func plan(_ seiten: [Spotlightseite], ordner: String, bisher: [String: Int])
        -> (eintragen: [Spotlighteintrag], entfernen: [String], stand: [String: Int]) {
        let erlaubte = seiten.filter { erlaubt($0.pfad) }
        let stand = Dictionary(erlaubte.map { (id(ordner: ordner, pfad: $0.pfad), $0.fingerabdruck) }, uniquingKeysWith: { a, _ in a })
        let geaendert = erlaubte.filter { bisher[id(ordner: ordner, pfad: $0.pfad)] != $0.fingerabdruck }
        return (eintraege(ordner: ordner, seiten: geaendert), bisher.keys.filter { stand[$0] == nil }.sorted(), stand)
    }
}
