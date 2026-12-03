import Foundation

// S-092: „Wiki fragen“ im Chat, wie der Skill `query` des Wikis: die KI bekommt das Inhaltsverzeichnis und die passenden
// Seiten und antwortet nur daraus, mit [[Links]] als Belegen. Eine gute Antwort wird auf Wunsch eine Seite (Art Analyse)
// über einen Vorschlag mit Log `query`.

public enum Wikifrage {
    /// So viele Zeichen Seitentext gehen höchstens mit; eine einzelne Seite höchstens so viele.
    public static let grenze = 12_000
    public static let seitenGrenze = 4_000
    /// So viele Seiten gehen höchstens mit.
    public static let hoechstens = 6

    /// Wörter, die nichts über das Thema sagen.
    static let fuellwoerter: Set<String> = [
        "der", "die", "das", "den", "dem", "des", "ein", "eine", "einen", "einem", "einer", "und", "oder", "aber", "ist", "sind",
        "war", "wie", "was", "wer", "wo", "wann", "warum", "welche", "welcher", "welches", "hat", "haben", "habe", "ich", "mein",
        "meine", "meinen", "mir", "mich", "du", "wir", "uns", "im", "in", "am", "an", "auf", "aus", "bei", "mit", "von", "vom",
        "zu", "zum", "zur", "für", "fur", "über", "uber", "nach", "noch", "nicht", "kein", "keine", "es", "er", "sie", "man",
        "steht", "gibt", "denn", "auch", "so", "da", "dort", "hier", "the", "a", "an", "and", "or", "is", "are", "what", "where",
        "when", "why", "how", "which", "who", "my", "of", "to", "for", "on", "with", "does", "do", "did",
    ]

    /// Die Wörter einer Frage, die für die Suche zählen (vereinfacht wie in der Suche, ohne Füllwörter).
    public static func woerter(_ frage: String) -> [String] {
        var gesehen = Set<String>()
        return Suche.einfach(frage)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 3 && !fuellwoerter.contains($0) && gesehen.insert($0).inserted }
    }

    /// Die Seiten, die zur Frage passen: je Wort im Titel 3 Punkte, in einem Tag 2, im Text 1; die besten zuerst,
    /// höchstens `hoechstens`. Seiten ohne Punkte fallen weg.
    public static func seiten(fuer frage: String, seiten: [WikiSuchseite], hoechstens: Int = hoechstens) -> [WikiSuchseite] {
        let woerter = woerter(frage)
        guard !woerter.isEmpty else { return [] }
        let bewertet = seiten.compactMap { seite -> (WikiSuchseite, Int)? in
            let rumpf = seite.einfachZeilen.dropFirst(seite.kopfZeilen).joined(separator: "\n")
            let punkte = woerter.reduce(0) { summe, wort in
                summe + (seite.einfachTitel.contains(wort) ? 3 : 0) + (seite.einfachTags.contains { $0.contains(wort) } ? 2 : 0)
                    + (rumpf.contains(wort) ? 1 : 0)
            }
            return punkte > 0 ? (seite, punkte) : nil
        }
        return bewertet.sorted { a, b in
            a.1 != b.1 ? a.1 > b.1 : a.0.titel.localizedStandardCompare(b.0.titel) == .orderedAscending
        }
        .prefix(hoechstens).map(\.0)
    }

    /// Die Anweisungen: nur aus dem Wiki antworten, mit [[dateiname]] belegen, sonst sagen, dass das Wiki es nicht weiß.
    /// Die Seiten gehen mit, bis die Grenze erreicht ist (jede höchstens `seitenGrenze` Zeichen).
    public static func anweisungen(index: String, seiten: [(pfad: String, text: String)], sprache: String? = nil) -> String {
        var rest = grenze
        var teile: [String] = []
        for seite in seiten where rest > 200 {
            let text = Wikiingest.gekuerzt(seite.text, min(seitenGrenze, rest))
            teile.append("=== SEITE [[\(Wikipruefung.stamm(seite.pfad))]] (\(seite.pfad))\n" + text)
            rest -= text.count
        }
        return """
        Du beantwortest Fragen aus einem persönlichen Wiki. Antworte nur aus den Seiten unten und dem Inhaltsverzeichnis, \
        nicht aus eigenem Wissen. Belege jede Aussage mit einem Link auf die Seite in der Form [[dateiname]]. \
        Steht die Antwort nicht im Wiki, sag das in einem Satz und nenne, welche Seite oder Quelle fehlt. \
        Antworte kurz, in ganzen Sätzen\(sprache.map { ", auf \($0)" } ?? "").

        Inhaltsverzeichnis:
        \(Wikiingest.gekuerzt(index, 4_000))

        \(teile.joined(separator: "\n\n"))
        """
    }

    /// Die Seiten, auf die die Antwort verlinkt (in der Reihenfolge, jede einmal); Links ohne Seite fallen weg.
    public static func belege(_ antwort: String, dateien: [String]) -> [String] {
        let seiten = dateien.filter { $0.hasPrefix("wiki/") && $0.hasSuffix(".md") }
        var ergebnis: [String] = []
        for link in Wikipruefung.links(antwort) {
            let name = Wikipruefung.stamm(link).lowercased()
            if let pfad = seiten.first(where: { Wikipruefung.stamm($0).lowercased() == name }), !ergebnis.contains(pfad) {
                ergebnis.append(pfad)
            }
        }
        return ergebnis
    }

    /// Die Antwort als Markdown für die Anzeige: `[[name]]` und `[[name|Text]]` werden Links `mothership-wiki:name`
    /// (nur auf Seiten, die es gibt; sonst bleibt der Text ohne Klammern). Ohne eigenen Text zeigt der Link den Titel der
    /// Seite aus `titel` (Pfad → Titel), wenn es ihn gibt.
    public static let schema = "mothership-wiki"
    public static func markdown(_ antwort: String, dateien: [String], titel: [String: String] = [:]) -> String {
        let namen = Set(dateien.filter { $0.hasPrefix("wiki/") && $0.hasSuffix(".md") }.map { Wikipruefung.stamm($0).lowercased() })
        guard let muster = try? NSRegularExpression(pattern: #"\[\[([^\]|#]+)(?:#[^\]|]*)?(?:\|([^\]]+))?\]\]"#) else { return antwort }
        var ergebnis = ""
        let ns = antwort as NSString
        var ende = 0
        for treffer in muster.matches(in: antwort, range: NSRange(location: 0, length: ns.length)) {
            ergebnis += ns.substring(with: NSRange(location: ende, length: treffer.range.location - ende))
            let ziel = ns.substring(with: treffer.range(at: 1)).trimmingCharacters(in: .whitespaces)
            let name = Wikipruefung.stamm(ziel)
            let seitentitel = titel.first { Wikipruefung.stamm($0.key).lowercased() == name.lowercased() }?.value
            let text = treffer.range(at: 2).location != NSNotFound ? ns.substring(with: treffer.range(at: 2)) : (seitentitel ?? ziel)
            if namen.contains(name.lowercased()), let kodiert = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) {
                ergebnis += "[\(text)](\(schema):\(kodiert))"
            } else {
                ergebnis += text
            }
            ende = treffer.range.location + treffer.range.length
        }
        ergebnis += ns.substring(from: ende)
        return ergebnis
    }

    /// Der Name aus einem Link `mothership-wiki:name`; nil für andere Links.
    public static func name(aus url: URL) -> String? {
        guard url.scheme == schema else { return nil }
        let name = url.absoluteString.dropFirst(schema.count + 1)
        return String(name).removingPercentEncoding.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// „Als Seite sichern“: aus Frage und Antwort eine Seite (Art Analyse) im gewählten Thema, mit den Belegen als Quellen,
    /// als Vorschlag mit Log `query`.
    public static func vorschlag(frage: String, antwort: String, thema: String, lage: Wikiingest.Lage, heute: String) -> Wikivorschlag? {
        let rumpf = antwort.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rumpf.isEmpty else { return nil }
        let titel = titel(frage)
        let belege = belege(rumpf, dateien: lage.dateien)
        var text = "---\ntitle: \"\(titel.replacingOccurrences(of: "\"", with: "'"))\"\ntype: analysis\n---\n# \(titel)\n\n"
        text += "> " + String(localized: "Frage:") + " \(frage.trimmingCharacters(in: .whitespacesAndNewlines))\n\n" + rumpf + "\n"
        if !belege.isEmpty {
            text += "\n## " + String(localized: "Aus dem Wiki") + "\n\n" + belege.map { "- [[\(Wikipruefung.stamm($0))]]" }.joined(separator: "\n") + "\n"
        }
        let neu = Wikiingest.Seite(pfad: "wiki/\(thema)/\(Wikiname.aus(titel)).md", text: text)
        let warum = String(localized: "Eine Antwort aus „Wiki fragen“, als Seite gesichert.")
        return Wikiingest.vorschlag(Wikiingest.Antwort(titel: titel, warum: warum, neu: [neu]), quelle: nil, quellTitel: titel,
                                    lage: lage, heute: heute, logArt: "query")
    }

    /// Der Titel einer Seite aus einer Frage: ohne Fragezeichen am Ende, erster Buchstabe groß, höchstens 80 Zeichen.
    public static func titel(_ frage: String) -> String {
        var t = frage.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "?!.")))
        t = t.components(separatedBy: .newlines).first ?? t
        if t.count > 80 { t = String(t.prefix(80)).trimmingCharacters(in: .whitespaces) + " …" }
        return t.prefix(1).uppercased() + t.dropFirst()
    }
}
