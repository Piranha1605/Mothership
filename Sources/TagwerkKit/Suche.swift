import Foundation

/// Was eine Suche fand.
public struct Suchtreffer: Sendable, Equatable {
    public var termine: [Termin]
    public var aufgaben: [Aufgabe]
    /// Passende Notizen, zuletzt geänderte zuerst (S-018).
    public var notizen: [NotizInfo] = []
    /// S-081: passende Wiki-Seiten, Titel vor Tags vor Text.
    public var wiki: [WikiTreffer] = []
    public var leer: Bool { termine.isEmpty && aufgaben.isEmpty && notizen.isEmpty && wiki.isEmpty }
}

/// Die Suche über Termine (Titel, Ort, Notiz), Aufgaben (Titel, Notiz) und Notizen (Titel, Text), ohne Rücksicht auf
/// Groß- und Kleinschreibung und Umlaute.
public enum Suche {
    /// Ein Jahr zurück bis ein Jahr voraus, jeweils ganze Tage.
    public static func zeitraum(jetzt: Date, kalender: Calendar = Monatsraster.kalender()) -> DateInterval {
        let heute = kalender.startOfDay(for: jetzt)
        let start = kalender.date(byAdding: .year, value: -1, to: heute) ?? heute
        let bisJahr = kalender.date(byAdding: .year, value: 1, to: heute) ?? heute
        return DateInterval(start: start, end: kalender.date(byAdding: .day, value: 1, to: bisJahr) ?? bisJahr)
    }

    /// Termine im `bereich`, die passen, nach Beginn; Aufgaben, die passen, offene in der Reihenfolge der
    /// Aufgaben-Seite, erledigte zuletzt.
    public static func treffer(_ text: String, termine: [Termin], aufgaben: [Aufgabe], notizen: [NotizInfo] = [],
                               wiki: [WikiSuchseite] = [], bereich: DateInterval) -> Suchtreffer {
        let suche = einfach(text)
        guard !suche.isEmpty else { return Suchtreffer(termine: [], aufgaben: []) }
        func passt(_ felder: [String]) -> Bool { felder.contains { einfach($0).contains(suche) } }
        let passendeTermine = termine
            .filter { $0.beginn < bereich.end && bereich.start < $0.ende && passt([$0.titel, $0.ort, $0.notiz]) }
            .sorted { $0.beginn != $1.beginn ? $0.beginn < $1.beginn : $0.titel < $1.titel }
        let passendeAufgaben = aufgaben.filter { passt([$0.titel, $0.notiz]) }
            .sorted { $0.erledigt != $1.erledigt ? !$0.erledigt : Aufgabenliste.vorher($0, $1) }
        let passendeNotizen = notizen.filter { passt([$0.titel, $0.volltext]) }
            .sorted { $0.geaendert != $1.geaendert ? $1.geaendert < $0.geaendert : $0.titel < $1.titel }
        return Suchtreffer(termine: passendeTermine, aufgaben: passendeAufgaben, notizen: passendeNotizen,
                           wiki: Wikisuche.treffer(text, seiten: wiki))
    }

    /// Die Stelle in einer Notiz, wenn das Gesuchte im Text steht und nicht schon im Titel; sonst nil.
    public static func stelle(_ text: String, in notiz: NotizInfo) -> String? {
        let suche = einfach(text)
        guard !suche.isEmpty, !einfach(notiz.titel).contains(suche) else { return nil }
        let ohneTitel = notiz.volltext.hasPrefix(notiz.titel) ? String(notiz.volltext.dropFirst(notiz.titel.count)) : notiz.volltext
        return stelle(text, in: ohneTitel.trimmingCharacters(in: .whitespaces))
    }

    /// Die Stelle im Text, an der das Gesuchte steht: zwei Wörter davor, das Wort, zwei danach, gekürzt mit „…“.
    /// Nil, wenn es nicht vorkommt. Verglichen wird vereinfacht, gezeigt wird der Originaltext.
    public static func stelle(_ text: String, in volltext: String, umfeld: Int = 2) -> String? {
        let suche = einfach(text)
        guard !suche.isEmpty else { return nil }
        let woerter = volltext.split(whereSeparator: \.isWhitespace).map(String.init)
        // Das erste Wort, ab dem der Text mit dem Gesuchten beginnt oder das es enthält.
        guard let i = woerter.indices.first(where: { i in
            einfach(woerter[i]).contains(suche)
                || einfach(woerter[i...].prefix(suche.split(separator: " ").count + 1).joined(separator: " ")).hasPrefix(suche)
        }) else { return nil }
        let von = Swift.max(i - umfeld, 0)
        let bis = Swift.min(i + umfeld + 1, woerter.count)
        return (von > 0 ? "… " : "") + woerter[von..<bis].joined(separator: " ") + (bis < woerter.count ? " …" : "")
    }

    /// Ob zwei Texte für die Suche gleich sind (S-081: eine Wiki-Seite, die genau so heißt).
    public static func gleich(_ a: String, _ b: String) -> Bool { einfach(a) == einfach(b) }

    /// Klein, ohne Akzente, Umlaute und ihre Umschreibung gleich: „Büro“, „BUERO“ und „buro“ werden zu „buro“.
    /// Bewusst in Kauf genommen: „ue“ in anderen Wörtern zählt auch („Duell“ passt zu „dull“).
    public static func einfach(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(with: Textsprache.locale)
            .replacingOccurrences(of: "ß", with: "ss")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Textsprache.locale)
            .replacingOccurrences(of: "ae", with: "a")
            .replacingOccurrences(of: "oe", with: "o")
            .replacingOccurrences(of: "ue", with: "u")
    }
}
