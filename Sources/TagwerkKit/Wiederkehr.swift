import Foundation

/// Wie oft ein Termin wiederkommt. `eigener`: eine Regel aus dem Mac-Kalender, die Mothership nicht
/// nachbaut (etwa „alle zwei Wochen“ oder mit Enddatum); sie bleibt, wie sie ist.
public enum Rhythmus: String, Sendable, CaseIterable, Identifiable {
    case nie, taeglich, woechentlich, monatlich, jaehrlich, eigener
    public var id: Self { self }

    /// Was die Person im Termin-Fenster wählen kann.
    public static let waehlbar: [Rhythmus] = [.nie, .taeglich, .woechentlich, .monatlich, .jaehrlich]

    public var wiederholtSich: Bool { self != .nie }
}

/// Was für ein Termin es ist. Geburtstag und Betriebsjubiläum bekommen ein eigenes Icon.
public enum Terminart: String, Sendable, CaseIterable, Identifiable {
    case termin, geburtstag, jubilaeum
    public var id: Self { self }

    /// Das SF Symbol im Kalender und auf der Startseite; ein gewöhnlicher Termin hat keins.
    public var symbol: String? {
        switch self {
        case .termin: nil
        case .geburtstag: "birthday.cake"
        case .jubilaeum: "rosette"
        }
    }

    /// Geburtstage und Jubiläen kommen jedes Jahr.
    public var rhythmus: Rhythmus? { self == .termin ? nil : .jaehrlich }

    /// Merkzeichen am Termin im Mac-Kalender (im Feld „URL“), damit die Art beim Neuladen
    /// und auf anderen Geräten erhalten bleibt. Ein gewöhnlicher Termin trägt keins.
    public static let schema = "tagwerk"
    public var merkzeichen: URL? {
        self == .termin ? nil : URL(string: "\(Self.schema)://art/\(rawValue)")
    }

    public init(merkzeichen url: URL?) {
        guard let url, url.scheme == Self.schema, url.host() == "art",
              let art = Terminart(rawValue: url.lastPathComponent) else { self = .termin; return }
        self = art
    }
}

/// Die Regeln für wiederkehrende Termine.
public enum Wiederkehr {
    /// Die Regel für den Mac-Kalender. `tagImMonat` -1 heißt: der letzte Tag des Monats.
    public struct Regel: Sendable, Equatable {
        public var rhythmus: Rhythmus
        public var monat: Int?
        public var tagImMonat: Int?
        public init(rhythmus: Rhythmus, monat: Int?, tagImMonat: Int?) {
            self.rhythmus = rhythmus; self.monat = monat; self.tagImMonat = tagImMonat
        }
    }

    /// Wie der Mac-Kalender den Rhythmus speichern soll. Am 29. Februar (jährlich) und am 31. (monatlich)
    /// heißt die Regel „letzter Tag des Monats“, sonst ließe der Kalender die kürzeren Monate und Jahre aus.
    public static func regel(_ rhythmus: Rhythmus, beginn: Date, kalender: Calendar) -> Regel? {
        guard rhythmus.wiederholtSich, rhythmus != .eigener else { return nil }
        let teile = kalender.dateComponents([.month, .day], from: beginn)
        switch rhythmus {
        case .jaehrlich where teile.month == 2 && teile.day == 29:
            return Regel(rhythmus: .jaehrlich, monat: 2, tagImMonat: -1)
        case .monatlich where teile.day == 31:
            return Regel(rhythmus: .monatlich, monat: nil, tagImMonat: -1)
        default:
            return Regel(rhythmus: rhythmus, monat: nil, tagImMonat: nil)
        }
    }

    /// Die Beginne aller Vorkommen, die in `von..<bis` liegen oder (mit ihrer Dauer) hineinragen.
    /// Gezählt wird nach der Uhr: 9 Uhr bleibt 9 Uhr, auch nach der Zeitumstellung.
    public static func vorkommen(_ rhythmus: Rhythmus, beginn: Date, von: Date, bis: Date,
                                 dauer: TimeInterval = 0, kalender: Calendar) -> [Date] {
        guard rhythmus.wiederholtSich, rhythmus != .eigener else {
            return beginn < bis && von < beginn.addingTimeInterval(max(dauer, 1)) ? [beginn] : []
        }
        var tage: [Date] = []
        var n = 0
        // Bis 100 Jahre oder 40 000 Vorkommen; mehr zeigt keine Ansicht.
        while n < 40_000 {
            guard let naechstes = schritt(rhythmus, n, ab: beginn, kalender: kalender) else { break }
            n += 1
            // Monatlich am 29. oder 30.: Monate ohne diesen Tag fallen aus, wie im Mac-Kalender.
            guard let datum = naechstes else { continue }
            if !(datum < bis) { break }
            if von < datum.addingTimeInterval(max(dauer, 1)) { tage.append(datum) }
            if rhythmus == .jaehrlich && n > 100 { break }
        }
        return tage
    }

    /// Das n-te Vorkommen. Fehlt der Tag im Monat, gilt beim 29. Februar (jährlich) und beim 31. (monatlich)
    /// der letzte Tag des Monats; monatlich am 29. oder 30. fällt der Monat aus (`.some(nil)`).
    private static func schritt(_ rhythmus: Rhythmus, _ n: Int, ab beginn: Date, kalender: Calendar) -> Date?? {
        let uhr = kalender.dateComponents([.hour, .minute, .second, .nanosecond], from: beginn)
        let tag = kalender.dateComponents([.year, .month, .day], from: beginn)
        var ziel = DateComponents()
        switch rhythmus {
        case .taeglich, .woechentlich:
            guard let d = kalender.date(byAdding: .day, value: n * (rhythmus == .taeglich ? 1 : 7),
                                        to: kalender.startOfDay(for: beginn)) else { return nil }
            ziel = kalender.dateComponents([.year, .month, .day], from: d)
        case .monatlich, .jaehrlich:
            let monate = (tag.year ?? 0) * 12 + (tag.month ?? 1) - 1 + n * (rhythmus == .monatlich ? 1 : 12)
            ziel.year = monate / 12
            ziel.month = monate % 12 + 1
            guard let ersterTag = kalender.date(from: DateComponents(year: ziel.year, month: ziel.month, day: 1)),
                  let tageImMonat = kalender.range(of: .day, in: .month, for: ersterTag)?.count else { return nil }
            let gewuenscht = tag.day ?? 1
            if rhythmus == .monatlich, gewuenscht < 31, gewuenscht > tageImMonat { return .some(nil) }
            ziel.day = min(gewuenscht, tageImMonat)
        default:
            return nil
        }
        ziel.hour = uhr.hour; ziel.minute = uhr.minute; ziel.second = uhr.second; ziel.nanosecond = uhr.nanosecond
        guard let datum = kalender.date(from: ziel) else { return nil }
        return .some(datum)
    }

    /// Wählt die Art. Geburtstag und Jubiläum werden jährlich und ganztägig; „Termin“ lässt alles, wie es ist.
    public static func mitArt(_ termin: Termin, _ art: Terminart, kalender: Calendar) -> Termin {
        var t = termin
        t.art = art
        guard let rhythmus = art.rhythmus else { return t }
        t.rhythmus = rhythmus
        if !t.ganztaegig {
            let tag = kalender.startOfDay(for: t.beginn)
            t.ganztaegig = true
            t.beginn = tag
            t.ende = kalender.date(byAdding: .day, value: 1, to: tag) ?? tag
        }
        return t
    }
}

/// Eine Regel aus dem Mac-Kalender, Wert für Wert festgehalten. So kann Rückgängig auch eine Regel
/// zurückschreiben, die Mothership nicht selbst anbietet (etwa „alle zwei Wochen, bis Juni“).
public struct Regelkopie: Sendable, Equatable {
    /// 0 täglich, 1 wöchentlich, 2 monatlich, 3 jährlich (wie im Mac-Kalender).
    public var frequenz: Int
    public var intervall: Int
    /// Wochentage (1 = Sonntag) mit der Woche im Monat oder Jahr (0 = jede).
    public var wochentage: [Int]
    public var wochenNummern: [Int]
    public var monatsTage: [Int]?
    public var monate: [Int]?
    public var jahresWochen: [Int]?
    public var jahresTage: [Int]?
    public var positionen: [Int]?
    public var endeDatum: Date?
    public var endeAnzahl: Int?

    public init(frequenz: Int, intervall: Int, wochentage: [Int] = [], wochenNummern: [Int] = [],
                monatsTage: [Int]? = nil, monate: [Int]? = nil, jahresWochen: [Int]? = nil, jahresTage: [Int]? = nil,
                positionen: [Int]? = nil, endeDatum: Date? = nil, endeAnzahl: Int? = nil) {
        self.frequenz = frequenz; self.intervall = intervall; self.wochentage = wochentage
        self.wochenNummern = wochenNummern; self.monatsTage = monatsTage; self.monate = monate
        self.jahresWochen = jahresWochen; self.jahresTage = jahresTage; self.positionen = positionen
        self.endeDatum = endeDatum; self.endeAnzahl = endeAnzahl
    }
}
