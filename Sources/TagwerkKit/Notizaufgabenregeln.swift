import AppKit

/// Aus einer Notiz werden Aufgaben (S-026): mit KI liest sie die Notiz, ohne KI zählen offene Häkchen und Listenpunkte.
@MainActor
public enum Notizaufgaben {
    /// Höchstens so viele Vorschläge auf einmal: mehr liest niemand in einem Blatt durch.
    nonisolated public static let grenze = 20
    /// So viel Text bekommt die KI: das Modell auf dem Mac fasst nicht mehr gut.
    nonisolated public static let textGrenze = 6000

    /// Ohne KI: jedes offene Häkchen und jeder Listenpunkt ist eine Aufgabe ohne Datum; schon offene Aufgaben nicht.
    public static func ohneKI(_ text: NSAttributedString, vorhanden: [Aufgabe] = []) -> [Aufgabe] {
        var titel: [String] = []
        for absatz in absaetze(text) {
            switch absatz.art {
            case .offen, .punkt: titel.append(absatz.zeile)
            case .erledigt, .text: continue
            }
        }
        return eindeutig(titel.map { Aufgabe(titel: $0) }, vorhanden: vorhanden)
    }

    /// Der Text für die KI: Häkchen als „[ ]“ und „[x]“, Listenpunkte als „-“, auf die Grenze gekürzt (an einem Zeilenende).
    public static func fuerKI(_ text: NSAttributedString) -> String {
        let zeilen = absaetze(text).map { absatz -> String in
            switch absatz.art {
            case .offen: "[ ] \(absatz.zeile)"
            case .erledigt: "[x] \(absatz.zeile)"
            case .punkt: "- \(absatz.zeile)"
            case .text: absatz.zeile
            }
        }
        let ganz = zeilen.joined(separator: "\n")
        guard ganz.count > textGrenze else { return ganz }
        let anfang = ganz.prefix(textGrenze)
        return String(anfang.lastIndex(of: "\n").map { anfang[..<$0] } ?? anfang)
    }

    /// Ob die KI nur den Anfang der Notiz bekommt.
    public static func gekuerzt(_ text: NSAttributedString) -> Bool {
        absaetze(text).map { $0.zeile.count + 4 }.reduce(0, +) > textGrenze
    }

    /// Aus dem, was die KI liest: gültige Aufgaben (wie im Chat geprüft), ohne doppelte und ohne die, die schon offen sind.
    public static func vorschlaege(aus gelesen: [Erkennung], vorhanden: [Aufgabe], jetzt: Date,
                                   kalender: Calendar = Monatsraster.kalender()) -> [Aufgabe] {
        let aufgaben = gelesen.compactMap { e -> Aufgabe? in
            var als = e
            als.art = "aufgabe"
            if case .aufgabe(let a)? = Satzerkennung.vorschlag(aus: als, jetzt: jetzt, kalender: kalender) { return a }
            // Ein Datum, das schon vorbei ist (oder unlesbar): aus einer Notiz bleibt es trotzdem eine Aufgabe, ohne Datum.
            als.datum = ""
            als.uhrzeit = ""
            guard case .aufgabe(let a)? = Satzerkennung.vorschlag(aus: als, jetzt: jetzt, kalender: kalender) else { return nil }
            return a
        }
        return eindeutig(aufgaben, vorhanden: vorhanden)
    }

    /// Was die KI zu Beginn bekommt.
    public static func anweisungen(jetzt: Date, kalender: Calendar = Monatsraster.kalender()) -> String {
        """
        Du liest eine Notiz und findest darin, was die Person noch erledigen muss.
        Nur echte Aufgaben: keine Überschriften, keine erledigten Punkte („[x]“), nichts, was nur eine Information ist.
        Der Titel ist kurz, beginnt mit dem, was zu tun ist, und enthält weder Datum noch Uhrzeit noch Wörter wie „dringend“.
        \(Erkennungsrahmen.datumszeilen(jetzt: jetzt, kalender: kalender))
        Schreib das Datum als JJJJ-MM-TT; steht keins in der Notiz, lass es leer.
        \(Textsprache.antwortSprache)
        """
    }

    // MARK: Intern

    enum Art { case offen, erledigt, punkt, text }

    struct Absatz {
        let zeile: String
        let art: Art
    }

    /// Die Absätze mit ihrer Art, ohne Listenzeichen und Anhänge, leere weggelassen.
    static func absaetze(_ text: NSAttributedString) -> [Absatz] {
        var ergebnis: [Absatz] = []
        let ns = text.string as NSString
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byParagraphs) { teil, bereich, _, _ in
            guard let teil else { return }
            // Die Art aus dem Absatz selbst (Häkchen oder Liste im Absatzstil), nicht aus Tabs: eingerückter Text bleibt Text.
            var art = Art.text
            switch bereich.length > 0 ? Textformat.art(text, bereich) : nil {
            case .haekchen:
                let anhang = text.attribute(.attachment, at: bereich.location, effectiveRange: nil) as? NSTextAttachment
                art = anhang.flatMap(Textformat.istHaekchen) == true ? .erledigt : .offen
            case .punkte, .nummern: art = .punkt
            case nil: art = .text
            }
            let ohneAnhang = teil.replacingOccurrences(of: "\u{FFFC}", with: "")
            let zeichen = art == .punkt ? Textformat.listenzeichenLaenge(ohneAnhang) : 0
            let zeile = String(ohneAnhang.dropFirst(zeichen)).trimmingCharacters(in: .whitespaces)
            if !zeile.isEmpty { ergebnis.append(Absatz(zeile: zeile, art: art)) }
        }
        return ergebnis
    }

    /// Jeder Titel einmal (ohne Groß- und Kleinschreibung), keiner, den es schon als offene Aufgabe gibt; höchstens die Grenze.
    static func eindeutig(_ aufgaben: [Aufgabe], vorhanden: [Aufgabe]) -> [Aufgabe] {
        func schluessel(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        var gesehen = Set(vorhanden.filter { !$0.erledigt }.map { schluessel($0.titel) })
        var ergebnis: [Aufgabe] = []
        for var a in aufgaben {
            a.titel = a.titel.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !a.titel.isEmpty, gesehen.insert(schluessel(a.titel)).inserted else { continue }
            ergebnis.append(a)
            if ergebnis.count == grenze { break }
        }
        return ergebnis
    }
}
