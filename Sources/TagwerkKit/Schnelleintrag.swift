import Foundation

/// Was die Person im kleinen Fenster anlegen will (S-038).
public enum Eintragsart: String, Sendable, CaseIterable, Identifiable {
    case termin, aufgabe
    public var id: Self { self }
}

/// Liest einen kurzen Satz wie „Morgen 10 Uhr Zahnarzt“ ohne KI: Tag, Uhrzeit, und der Rest ist der Titel.
/// Versteht heute, morgen, übermorgen, Wochentage, „3.12.“, „10 Uhr“, „10:30“, „um 10“.
public enum Schnelleintrag {
    public struct Gelesen: Sendable, Equatable {
        public var titel: String
        /// Beginn des genannten Tages; nil, wenn keiner genannt ist.
        public var tag: Date?
        public var stunde: Int?
        public var minute: Int?
    }

    static let wochentage: [(woerter: Set<String>, nummer: Int)] = [
        (["sonntag", "so."], 1), (["montag", "mo", "mo."], 2), (["dienstag", "di", "di."], 3),
        (["mittwoch", "mi", "mi."], 4), (["donnerstag", "do", "do."], 5), (["freitag", "fr"], 6),
        (["samstag", "sonnabend", "sa", "sa."], 7),
        // S-037: auch englisch. Kürzel wie „Sun“ oder „Wed“ nur großgeschrieben (sonst „sun“ als Wort).
        (["sunday", "sun"], 1), (["monday", "mon"], 2), (["tuesday", "tue", "tues"], 3), (["wednesday", "wed"], 4),
        (["thursday", "thu", "thur", "thurs"], 5), (["friday", "fri"], 6), (["saturday", "sat"], 7),
    ]

    /// Wörter vor einem Wochentag, die „die nächste Woche“ meinen.
    static let naechste: Set<String> = ["nächsten", "nächste", "kommenden", "kommende", "next"]

    public static func lesen(_ satz: String, jetzt: Date, kalender: Calendar = Monatsraster.kalender()) -> Gelesen {
        var woerter = satz.split(whereSeparator: \.isWhitespace).map(String.init)
        var ergebnis = Gelesen(titel: "", tag: nil, stunde: nil, minute: nil)
        let heute = kalender.startOfDay(for: jetzt)
        var weg = Set<Int>()

        func klein(_ i: Int) -> String {
            woerter[i].lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",;!?"))
        }
        /// Ohne Satzpunkt am Ende („10 Uhr.“, „Montag.“); Daten wie „3.12.“ behalten ihren.
        func ohnePunkt(_ i: Int) -> String {
            let w = klein(i)
            return w.hasSuffix(".") ? String(w.dropLast()) : w
        }
        /// „am“, „um“, „nächsten“ vor einer erkannten Angabe gehören zu ihr (bis zu zwei Wörter: „am nächsten Montag“).
        func davorWeg(_ i: Int, _ erlaubt: Set<String>) {
            var j = i - 1
            while j >= 0, i - j <= 2, !weg.contains(j), erlaubt.contains(klein(j)) {
                weg.insert(j)
                j -= 1
            }
        }

        for i in woerter.indices where !weg.contains(i) {
            let w = klein(i)
            let wort = ohnePunkt(i)
            // Tag
            if ergebnis.tag == nil {
                let versatz: Int? = switch wort {
                case "heute", "today": 0
                case "morgen", "tomorrow": 1
                case "übermorgen": 2
                default: nil
                }
                if let versatz {
                    ergebnis.tag = kalender.date(byAdding: .day, value: versatz, to: heute)
                    weg.insert(i)
                    continue
                }
                // Kurze Wochentage nur großgeschrieben („Mo“, „Wed“), damit „so“, „do“ oder „sun“ im Satz bleiben.
                let kurz = wort.count <= 4 && !["mo.", "di.", "mi.", "do.", "so.", "sa."].contains(w)
                // „Fr.“ mit Punkt ist meist „Frau“: Kürzel mit Punkt zählen nur, wenn die Liste sie so kennt.
                if let tag = wochentage.first(where: { $0.woerter.contains(w) || ($0.woerter.contains(wort) && (w == wort || !kurz)) }),
                   !kurz || woerter[i].first?.isUppercase == true, wort != "so" {
                    let naechsteWoche = i > 0 && Self.naechste.contains(klein(i - 1))
                    ergebnis.tag = naechsterWochentag(tag.nummer, ab: heute, heuteMit: !naechsteWoche, kalender: kalender)
                    weg.insert(i)
                    davorWeg(i, Self.naechste.union(["am", "on"]))
                    continue
                }
                if let datum = datum(w, heute: heute, kalender: kalender) {
                    ergebnis.tag = datum
                    weg.insert(i)
                    davorWeg(i, ["am"])
                    continue
                }
            }
            // Uhrzeit: „10 Uhr“, „10:30“, „10.30 Uhr“, „um 10“; englisch „10am“, „10:30 pm“, „at 10“
            if ergebnis.stunde == nil {
                let folgtTageszeit = i + 1 < woerter.count && ["am", "pm"].contains(ohnePunkt(i + 1))
                    && !(i + 2 < woerter.count && woerter[i + 2].first?.isUppercase == true && ohnePunkt(i + 1) == "am")
                if let (h, m) = englisch(wort, dahinter: folgtTageszeit ? ohnePunkt(i + 1) : nil) {
                    ergebnis.stunde = h
                    ergebnis.minute = m
                    weg.insert(i)
                    if folgtTageszeit { weg.insert(i + 1) }
                    davorWeg(i, ["at", "um"])
                    continue
                }
                let folgtUhr = i + 1 < woerter.count && ohnePunkt(i + 1) == "uhr"
                let nachUm = i > 0 && ["um", "at"].contains(klein(i - 1))
                if let (h, m) = uhrzeit(folgtUhr || nachUm ? wort : w, sicher: folgtUhr || nachUm) ?? (wort != w ? uhrzeit(wort, sicher: false) : nil) {
                    ergebnis.stunde = h
                    ergebnis.minute = m
                    weg.insert(i)
                    if folgtUhr { weg.insert(i + 1) }
                    davorWeg(i, ["um", "ab", "at"])
                    continue
                }
            }
        }
        woerter = woerter.indices.filter { !weg.contains($0) }.map { woerter[$0] }
        ergebnis.titel = woerter.joined(separator: " ")
            .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",;:-–.")))
        return ergebnis
    }

    /// Der Eintrag, den das kleine Fenster anlegen würde. `art` nil: mit Uhrzeit ein Termin, sonst eine Aufgabe.
    public static func vorschlag(_ g: Gelesen, art: Eintragsart?, jetzt: Date,
                                 kalender: Calendar = Monatsraster.kalender()) -> EintragVorschlag? {
        guard !g.titel.isEmpty else { return nil }
        let heute = kalender.startOfDay(for: jetzt)
        let art = art ?? (g.stunde == nil ? .aufgabe : .termin)
        let mitUhrzeit: Date? = g.stunde.flatMap { h in
            kalender.date(bySettingHour: h, minute: g.minute ?? 0, second: 0, of: g.tag ?? heute,
                          matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward)
        }
        switch art {
        case .termin:
            if let beginn = mitUhrzeit {
                let ende = beginn.addingTimeInterval(TimeInterval(Satzerkennung.standardDauer * 60))
                return .termin(Termin(titel: g.titel, beginn: beginn, ende: ende))
            }
            if let tag = g.tag, let morgen = kalender.date(byAdding: .day, value: 1, to: tag) {
                return .termin(Termin(titel: g.titel, beginn: tag, ende: morgen, ganztaegig: true))
            }
            // Ohne Tag und Uhrzeit: heute zur nächsten vollen Stunde.
            guard let stunde = kalender.dateInterval(of: .hour, for: jetzt)?.end else { return nil }
            return .termin(Termin(titel: g.titel, beginn: stunde, ende: stunde.addingTimeInterval(3600)))
        case .aufgabe:
            return .aufgabe(Aufgabe(titel: g.titel, faellig: mitUhrzeit ?? g.tag))
        }
    }

    /// Der nächste solche Wochentag (1 = Sonntag), heute eingeschlossen oder nicht.
    static func naechsterWochentag(_ nummer: Int, ab heute: Date, heuteMit: Bool, kalender: Calendar) -> Date? {
        let jetzt = kalender.component(.weekday, from: heute)
        var abstand = (nummer - jetzt + 7) % 7
        if abstand == 0, !heuteMit { abstand = 7 }
        return kalender.date(byAdding: .day, value: abstand, to: heute)
    }

    /// „3.12.“ oder „3.12.2027“. Ohne Jahr: dieses Jahr, oder das nächste, wenn der Tag schon vorbei ist.
    static func datum(_ w: String, heute: Date, kalender: Calendar) -> Date? {
        guard w.hasSuffix(".") || w.split(separator: ".").count == 3 else { return nil }
        let teile = w.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard teile.count == 3, let tag = Int(teile[0]), let monat = Int(teile[1]),
              (1...31).contains(tag), (1...12).contains(monat) else { return nil }
        var jahr = kalender.component(.year, from: heute)
        if !teile[2].isEmpty {
            guard let j = Int(teile[2]) else { return nil }
            jahr = j < 100 ? 2000 + j : j
        }
        func am(_ jahr: Int) -> Date? {
            guard let d = kalender.date(from: DateComponents(year: jahr, month: monat, day: tag)),
                  kalender.component(.day, from: d) == tag else { return nil }
            return kalender.startOfDay(for: d)
        }
        guard let d = am(jahr) else { return nil }
        if teile[2].isEmpty, d < heute { return am(jahr + 1) }
        return d
    }

    /// „10am“, „10:30pm“ oder „10“ mit „am“/„pm“ dahinter; 12am ist Mitternacht, 12pm Mittag.
    static func englisch(_ w: String, dahinter: String?) -> (Int, Int)? {
        var zahl = w
        var tageszeit = dahinter
        if dahinter == nil {
            guard w.hasSuffix("am") || w.hasSuffix("pm") else { return nil }
            tageszeit = String(w.suffix(2))
            zahl = String(w.dropLast(2))
        }
        guard let tageszeit, let (h, m) = uhrzeit(zahl.replacingOccurrences(of: ".", with: ":"), sicher: true),
              (1...12).contains(h) else { return nil }
        return (h % 12 + (tageszeit == "pm" ? 12 : 0), m)
    }

    /// „10“, „10:30“, „10.30“. Eine bloße Zahl gilt nur nach „um“ oder vor „Uhr“ (`sicher`).
    static func uhrzeit(_ w: String, sicher: Bool) -> (Int, Int)? {
        let teile = w.split(whereSeparator: { $0 == ":" || $0 == "." }).map(String.init)
        guard (1...2).contains(teile.count), teile.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              let h = Int(teile[0]), (0...23).contains(h) else { return nil }
        if teile.count == 1 { return sicher ? (h, 0) : nil }
        guard teile[1].count == 2, let m = Int(teile[1]), (0...59).contains(m) else { return nil }
        // „18.30“ ohne „Uhr“ könnte ein Datum sein; mit Doppelpunkt ist es immer eine Uhrzeit.
        if w.contains("."), !sicher { return nil }
        return (h, m)
    }
}

/// Das Tastenkürzel, das das kleine Fenster von überall öffnet (S-038).
public struct Tastenkuerzel: Sendable, Equatable, Codable {
    /// Was auf der Taste steht („N“, „Leertaste“).
    public var taste: String
    /// Der Tastencode des Mac (unabhängig vom Tastaturlayout).
    public var tastencode: Int
    public var steuer: Bool
    public var wahl: Bool
    public var befehl: Bool
    public var umschalt: Bool

    public init(taste: String, tastencode: Int, steuer: Bool = false, wahl: Bool = false, befehl: Bool = false,
                umschalt: Bool = false) {
        self.taste = taste; self.tastencode = tastencode
        self.steuer = steuer; self.wahl = wahl; self.befehl = befehl; self.umschalt = umschalt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        taste = try c.decodeIfPresent(String.self, forKey: .taste) ?? Self.standard.taste
        tastencode = try c.decodeIfPresent(Int.self, forKey: .tastencode) ?? Self.standard.tastencode
        steuer = try c.decodeIfPresent(Bool.self, forKey: .steuer) ?? false
        wahl = try c.decodeIfPresent(Bool.self, forKey: .wahl) ?? false
        befehl = try c.decodeIfPresent(Bool.self, forKey: .befehl) ?? false
        umschalt = try c.decodeIfPresent(Bool.self, forKey: .umschalt) ?? false
    }

    /// ⌃⌥⌘N: „N“ wie „neu“; kaum ein Programm nutzt diese Kombination.
    public static let standard = Tastenkuerzel(taste: "N", tastencode: 45, steuer: true, wahl: true, befehl: true)

    /// In der Reihenfolge, in der der Mac Kürzel schreibt: ⌃⌥⇧⌘.
    public var anzeige: String {
        (steuer ? "⌃" : "") + (wahl ? "⌥" : "") + (umschalt ? "⇧" : "") + (befehl ? "⌘" : "") + taste
    }

    public enum Problem: Sendable, Equatable { case braucht, vergeben }

    /// Kürzel, die der Mac selbst belegt (Bildschirm sperren, Sofort beenden, Emoji, Finder-Suche, Dock, Vollbild).
    static let vomMac: [(code: Int, steuer: Bool, wahl: Bool, befehl: Bool)] = [
        (12, true, false, true), (53, false, true, true), (49, true, false, true), (49, false, true, true),
        (2, false, true, true), (3, true, false, true), (49, true, true, false),
    ]

    public static func pruefen(_ k: Tastenkuerzel) -> Problem? {
        // Mit nur ⌘ oder nur ⌥ würde Mothership anderen Programmen Kürzel und Sonderzeichen wegnehmen.
        guard [k.steuer, k.wahl, k.befehl].filter({ $0 }).count >= 2 else { return .braucht }
        if !k.umschalt, vomMac.contains(where: { $0.code == k.tastencode && $0.steuer == k.steuer
                                                 && $0.wahl == k.wahl && $0.befehl == k.befehl }) {
            return .vergeben
        }
        return nil
    }
}
