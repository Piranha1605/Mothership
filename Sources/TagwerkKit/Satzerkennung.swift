import Foundation

/// Was die KI aus einem Satz herausliest (rohe Felder, so wie das Modell sie füllt).
public struct Erkennung: Sendable, Equatable {
    /// „termin“, „aufgabe“ oder „keins“.
    public var art: String
    public var titel: String
    /// „2026-11-28“ oder leer.
    public var datum: String
    /// „10:00“ oder leer.
    public var uhrzeit: String
    /// Dauer in Minuten; 0 heißt: nicht genannt.
    public var dauerMinuten: Int
    /// „keine“, „niedrig“, „mittel“, „hoch“.
    public var dringlichkeit: String

    public init(art: String, titel: String, datum: String = "", uhrzeit: String = "", dauerMinuten: Int = 0, dringlichkeit: String = "keine") {
        self.art = art
        self.titel = titel
        self.datum = datum
        self.uhrzeit = uhrzeit
        self.dauerMinuten = dauerMinuten
        self.dringlichkeit = dringlichkeit
    }
}

/// Ein Eintrag, den die Person bestätigen kann.
public enum EintragVorschlag: Sendable, Equatable {
    case termin(Termin)
    case aufgabe(Aufgabe)

    /// Die Frage der KI über der Karte.
    public var frage: String {
        switch self {
        case .termin: String(localized: "Soll ich diesen Termin anlegen?")
        case .aufgabe: String(localized: "Soll ich diese Aufgabe anlegen?")
        }
    }

    public var istTermin: Bool { if case .termin = self { true } else { false } }

    /// Was die Karte zeigt und VoiceOver liest.
    public struct Text: Sendable, Equatable {
        public let art: String
        public let titel: String
        /// „Samstag, 28. November, 10:00–11:00 Uhr“ oder „fällig Freitag, 4. Dezember, Dringlichkeit hoch“.
        public let wann: String
        /// Kalender oder Liste, in die der Eintrag kommt.
        public let ort: String
        /// „Vorschlag: Termin Zahnarzt, Samstag 28. November, 10 bis 11 Uhr“.
        public let vorlesen: String
    }

    public func text(ort: String, kalender: Calendar = Monatsraster.kalender()) -> Text {
        let tag = Textsprache.format("EEEEdMMMM", kalender: kalender), zeit = Textsprache.format("jmm", kalender: kalender)
        /// Vorgelesen ohne Komma: „Samstag 28. November“.
        func tagGesprochen(_ d: Date) -> String { tag.string(from: d).replacingOccurrences(of: ",", with: "") }
        /// „10“ zur vollen Stunde, sonst „10:30“: so klingt es vorgelesen natürlich (auf Englisch „10 AM“, „10:30 AM“).
        func gesprochen(_ d: Date) -> String {
            guard kalender.component(.minute, from: d) == 0 else { return zeit.string(from: d) }
            return Textsprache.englisch ? Textsprache.format("j", kalender: kalender).string(from: d)
                                        : String(kalender.component(.hour, from: d))
        }
        switch self {
        case .termin(let t):
            let datum = tag.string(from: t.beginn), gesagt = tagGesprochen(t.beginn)
            if t.ganztaegig {
                return Text(art: String(localized: "Termin"), titel: t.titel, wann: String(localized: "\(datum), ganztägig"), ort: ort,
                            vorlesen: String(localized: "Vorschlag: Termin \(t.titel), \(gesagt), ganztägig"))
            }
            let von = zeit.string(from: t.beginn), bis = zeit.string(from: t.ende)
            let vonGesagt = gesprochen(t.beginn), bisGesagt = gesprochen(t.ende)
            return Text(art: String(localized: "Termin"), titel: t.titel,
                        wann: String(localized: "\(datum), \(von)–\(bis) Uhr"), ort: ort,
                        vorlesen: String(localized: "Vorschlag: Termin \(t.titel), \(gesagt), \(vonGesagt) bis \(bisGesagt) Uhr"))
        case .aufgabe(let a):
            let wort = a.dringlichkeit.wort
            let wann: String, gesagt: String
            switch (a.faellig, a.dringlichkeit == .keine) {
            case (let f?, true):
                wann = String(localized: "fällig \(tag.string(from: f))")
                gesagt = String(localized: "fällig \(tagGesprochen(f))")
            case (let f?, false):
                wann = String(localized: "fällig \(tag.string(from: f)), Dringlichkeit \(wort)")
                gesagt = String(localized: "fällig \(tagGesprochen(f)), Dringlichkeit \(wort)")
            case (nil, true):
                wann = String(localized: "ohne Datum")
                gesagt = wann
            case (nil, false):
                wann = String(localized: "ohne Datum, Dringlichkeit \(wort)")
                gesagt = wann
            }
            return Text(art: String(localized: "Aufgabe"), titel: a.titel, wann: wann, ort: ort,
                        vorlesen: String(localized: "Vorschlag: Aufgabe \(a.titel), \(gesagt)"))
        }
    }
}

/// Macht aus dem, was die KI liest, einen gültigen Vorschlag, oder nichts.
public enum Satzerkennung {
    /// Ohne genannte Dauer dauert ein Termin eine Stunde.
    public static let standardDauer = 60

    /// Fragewörter am Anfang: solche Sätze sind Fragen an die KI, keine Bitte zum Anlegen.
    static let fragewoerter: Set<String> = ["was", "wann", "wie", "wo", "wer", "wem", "wen", "welche", "welcher", "welches",
                                            "welchen", "warum", "wieso", "weshalb", "wozu", "woran", "wieviel", "wieviele",
                                            "habe", "hab", "hast", "gibt", "bin", "ist", "sind", "kannst", "danke", "hallo"]

    /// Vorprüfung ohne KI: Fragen und Dank gehen gleich an den Chat, ohne auf die Erkennung zu warten.
    public static func koennteEintragSein(_ satz: String) -> Bool {
        let s = satz.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !s.hasSuffix("?") else { return false }
        let erstes = s.lowercased().split(whereSeparator: { !$0.isLetter }).first.map(String.init) ?? ""
        return !fragewoerter.contains(erstes)
    }

    public static func vorschlag(aus erkennung: Erkennung, jetzt: Date, kalender: Calendar = Monatsraster.kalender()) -> EintragVorschlag? {
        let titel = erkennung.titel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !titel.isEmpty else { return nil }
        let tag = erkennung.datum.isEmpty ? nil : self.tag(erkennung.datum, kalender: kalender)
        if !erkennung.datum.isEmpty, tag == nil { return nil }
        // Ein Tag vor heute ist ein Lesefehler, kein Wunsch.
        if let tag, tag < kalender.startOfDay(for: jetzt) { return nil }
        let zeit = erkennung.uhrzeit.isEmpty ? nil : uhrzeit(erkennung.uhrzeit)
        if !erkennung.uhrzeit.isEmpty, zeit == nil { return nil }
        switch erkennung.art.lowercased() {
        case "termin", "event", "appointment":
            guard let tag else { return nil }
            if let (stunde, minute) = zeit {
                guard let beginn = kalender.date(bySettingHour: stunde, minute: minute, second: 0, of: tag) else { return nil }
                let dauer = erkennung.dauerMinuten > 0 ? erkennung.dauerMinuten : standardDauer
                guard let ende = kalender.date(byAdding: .minute, value: dauer, to: beginn) else { return nil }
                return .termin(Termin(titel: titel, beginn: beginn, ende: ende))
            }
            guard let morgen = kalender.date(byAdding: .day, value: 1, to: tag) else { return nil }
            return .termin(Termin(titel: titel, beginn: tag, ende: morgen, ganztaegig: true))
        case "aufgabe", "task", "todo":
            var faellig = tag
            if let tag, let (stunde, minute) = zeit { faellig = kalender.date(bySettingHour: stunde, minute: minute, second: 0, of: tag) }
            let dringlichkeit: Dringlichkeit = switch erkennung.dringlichkeit.lowercased() {
            case "niedrig", "low": .niedrig
            case "mittel", "medium": .mittel
            case "hoch", "high": .hoch
            default: .keine
            }
            return .aufgabe(Aufgabe(titel: titel, faellig: faellig, dringlichkeit: dringlichkeit))
        default:
            return nil
        }
    }

    /// „2026-11-28“ als Beginn dieses Tages.
    static func tag(_ text: String, kalender: Calendar) -> Date? {
        let teile = text.split(separator: "-").compactMap { Int($0) }
        guard teile.count == 3, (1...12).contains(teile[1]), (1...31).contains(teile[2]),
              let datum = kalender.date(from: DateComponents(year: teile[0], month: teile[1], day: teile[2])),
              kalender.component(.day, from: datum) == teile[2] else { return nil }
        // startOfDay: beginnt die Sommerzeit um Mitternacht, gibt es 0 Uhr an diesem Tag nicht.
        return kalender.startOfDay(for: datum)
    }

    /// „10:00“ (auch „10:00:00“) als Stunde und Minute.
    static func uhrzeit(_ text: String) -> (Int, Int)? {
        let teile = text.split(separator: ":").compactMap { Int($0) }
        guard teile.count == 2 || teile.count == 3, (0...23).contains(teile[0]), (0...59).contains(teile[1]) else { return nil }
        return (teile[0], teile[1])
    }
}
