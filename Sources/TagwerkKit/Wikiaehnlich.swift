import Foundation

// S-093: „Ähnliche Seiten“ in Info, ganz auf dem Mac und ohne KI-Modell: Wörter der Seiten (vereinfacht, ohne Füllwörter,
// mit einfacher Stammform) nach TF-IDF verglichen, dazu gemeinsame Tags und gemeinsame Links. Satz-Einbettungen von Apple
// gibt es nicht auf jedem Mac für jede Sprache; das hier rechnet überall gleich.

public enum Wikiaehnlich {
    public static let hoechstens = 5
    /// Darunter gilt eine Seite nicht als ähnlich.
    public static let schwelle = 0.08

    public struct Index: Sendable {
        let gewichte: [String: [String: Double]]
        let laengen: [String: Double]
        let tags: [String: Set<String>]
        let links: [String: Set<String>]
        public let seiten: [String]
    }

    /// Rechnet die Wörter, Tags und Links aller Wiki-Seiten einmal (im Hintergrund, nach jeder Änderung neu).
    public static func index(_ texte: [String: String]) -> Index {
        let seiten = texte.keys.filter { $0.hasPrefix("wiki/") && $0.hasSuffix(".md") }.sorted()
        var zaehler: [String: [String: Int]] = [:]
        var df: [String: Int] = [:]
        var tags: [String: Set<String>] = [:]
        var links: [String: Set<String>] = [:]
        for pfad in seiten {
            let text = texte[pfad] ?? ""
            var z: [String: Int] = [:]
            for wort in woerter(Kopfzeile.ohneKopf(text)) { z[wort, default: 0] += 1 }
            zaehler[pfad] = z
            for wort in z.keys { df[wort, default: 0] += 1 }
            tags[pfad] = Set((Kopfzeile.lesen(text)?.tags ?? []).filter { !Wikitags.istThema($0, pfad: pfad) }.map { $0.lowercased() })
            links[pfad] = Set(Wikipruefung.links(text).map { Wikipruefung.stamm($0).lowercased() })
        }
        let n = Double(seiten.count)
        var gewichte: [String: [String: Double]] = [:]
        var laengen: [String: Double] = [:]
        for (pfad, z) in zaehler {
            var g: [String: Double] = [:]
            for (wort, anzahl) in z {
                g[wort] = (1 + log(Double(anzahl))) * (log((n + 1) / Double(df[wort, default: 0] + 1)) + 1)
            }
            gewichte[pfad] = g
            laengen[pfad] = sqrt(g.values.reduce(0) { $0 + $1 * $1 })
        }
        return Index(gewichte: gewichte, laengen: laengen, tags: tags, links: links, seiten: seiten)
    }

    /// Bis zu `hoechstens` Seiten, die `pfad` ähneln und noch nicht mit ihr verlinkt sind (in keiner Richtung).
    public static func aehnliche(zu pfad: String, index: Index, hoechstens: Int = hoechstens) -> [String] {
        guard let eigene = index.gewichte[pfad] else { return [] }
        let name = Wikipruefung.stamm(pfad).lowercased()
        let verlinkt = index.links[pfad] ?? []
        let eigeneTags = index.tags[pfad] ?? []
        let laenge = index.laengen[pfad] ?? 0
        let bewertet = index.seiten.compactMap { andere -> (String, Double)? in
            let andererName = Wikipruefung.stamm(andere).lowercased()
            guard andere != pfad, andererName != name, !verlinkt.contains(andererName),
                  !(index.links[andere] ?? []).contains(name), let g = index.gewichte[andere] else { return nil }
            var punkte = 0.0
            let l = laenge * (index.laengen[andere] ?? 0)
            if l > 0 {
                let (klein, gross) = eigene.count < g.count ? (eigene, g) : (g, eigene)
                punkte = klein.reduce(0) { $0 + $1.value * (gross[$1.key] ?? 0) } / l
            }
            punkte += 0.15 * Double(eigeneTags.intersection(index.tags[andere] ?? []).count)
            punkte += 0.06 * Double(verlinkt.intersection(index.links[andere] ?? []).subtracting([name, andererName]).count)
            return punkte >= schwelle ? (andere, punkte) : nil
        }
        return bewertet.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }.prefix(hoechstens).map(\.0)
    }

    /// Die Wörter eines Textes, die etwas sagen: vereinfacht wie in der Suche, mindestens vier Zeichen, ohne Füllwörter,
    /// mit einfacher Stammform (so ist „Routers“ wie „Router“). Links zählen mit ihrem Namen.
    static func woerter(_ text: String) -> [String] {
        Suche.einfach(text.replacingOccurrences(of: "-", with: " "))
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 4 && !Wikifrage.fuellwoerter.contains($0) && !$0.allSatisfy(\.isNumber) }
            .map(stamm)
    }

    static func stamm(_ wort: String) -> String {
        guard wort.count > 5 else { return wort }
        for endung in ["ern", "en", "er", "es", "e", "n", "s"] where wort.hasSuffix(endung) {
            return String(wort.dropLast(endung.count))
        }
        return wort
    }

    /// „Verlinken“: ein Link `- [[name]]` unter „## Verwandt“ (der Abschnitt kommt ans Ende, wenn es ihn nicht gibt).
    public static func verlinken(_ text: String, mit name: String) -> String {
        let zeile = "- [[\(name)]]"
        var zeilen = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        let ueberschriften = ["verwandt", "verwandte seiten", "siehe auch", "related", "see also"]
        if let i = zeilen.firstIndex(where: { z in
            let t = z.trimmingCharacters(in: .whitespaces)
            return t.hasPrefix("## ") && ueberschriften.contains(t.dropFirst(3).trimmingCharacters(in: .whitespaces).lowercased())
        }) {
            var j = i + 1
            while j < zeilen.count, !zeilen[j].hasPrefix("#") { j += 1 }
            var k = j
            while k > i + 1, zeilen[k - 1].trimmingCharacters(in: .whitespaces).isEmpty { k -= 1 }
            if k == i + 1 { zeilen.insert(contentsOf: ["", zeile], at: k) } else { zeilen.insert(zeile, at: k) }
            var ergebnis = zeilen.joined(separator: "\n")
            if !ergebnis.hasSuffix("\n") { ergebnis += "\n" }
            return ergebnis
        }
        let rumpf = text.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return rumpf + "\n\n## " + String(localized: "Verwandt") + "\n\n" + zeile + "\n"
    }
}
