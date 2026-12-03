import Foundation

/// Ein Tag im Raster der Monatsansicht.
public struct RasterTag: Sendable, Equatable, Identifiable {
    /// Beginn des Tages (00:00).
    public var datum: Date
    /// Falsch für die Tage des Vor- und Folgemonats, die das Raster auffüllen.
    public var imMonat: Bool
    /// Die Termine des Tages: ganztägige zuerst, dann nach Beginn.
    public var termine: [Termin]
    public var id: Date { datum }
}

/// Die Regel der Monatsansicht: welche Tage das Raster zeigt und welche Termine an welchem Tag stehen.
public enum Monatsraster {
    /// Ein Kalender mit Montag als erstem Wochentag, wie in Deutschland; Namen der Tage in der Sprache von Mothership.
    public static func kalender(_ zeitzone: TimeZone = .autoupdatingCurrent) -> Calendar {
        var kalender = Calendar(identifier: .gregorian)
        kalender.locale = Textsprache.locale
        kalender.firstWeekday = 2
        kalender.timeZone = zeitzone
        return kalender
    }

    /// Die Kurznamen der Wochentage in der Reihenfolge des Rasters: Mo, Di, … So.
    public static func wochentage(_ kalender: Calendar = kalender()) -> [String] {
        let namen = kalender.shortStandaloneWeekdaySymbols.map { $0.replacingOccurrences(of: ".", with: "") }
        let start = kalender.firstWeekday - 1
        return Array(namen[start...] + namen[..<start])
    }

    /// Ganze Wochen von Montag vor dem Monatsersten bis Sonntag nach dem Monatsletzten.
    public static func tage(monat: Date, termine: [Termin], kalender: Calendar = kalender()) -> [RasterTag] {
        let bereich = zeitraum(monat: monat, kalender: kalender)
        let monatsNummer = kalender.component(.month, from: monat)
        var tage: [RasterTag] = []
        var tag = bereich.start
        while tag < bereich.end {
            let naechster = kalender.date(byAdding: .day, value: 1, to: tag)!
            tage.append(RasterTag(datum: tag, imMonat: kalender.component(.month, from: tag) == monatsNummer,
                                  termine: termineAm(DateInterval(start: tag, end: naechster), aus: termine)))
            tag = naechster
        }
        return tage
    }

    /// Die Termine, die einen Tag berühren: ganztägige zuerst, dann nach Beginn und Titel.
    /// Ein Termin ohne Dauer zählt zu dem Tag, an dem er beginnt.
    public static func termineAm(_ tag: DateInterval, aus termine: [Termin]) -> [Termin] {
        termine
            // Nicht `>=` auf Date: das stürzt in diesem Werkzeugstand ab (FIXLOG 2026-11-26).
            .filter { $0.beginn < tag.end && ($0.ende > tag.start || !($0.beginn < tag.start)) }
            .sorted {
                if $0.ganztaegig != $1.ganztaegig { return $0.ganztaegig }
                if $0.beginn != $1.beginn { return $0.beginn < $1.beginn }
                return $0.titel < $1.titel
            }
    }

    /// Der ganze Tag, in dem `datum` liegt: von 0:00 bis 0:00 des nächsten Tages (Wanduhrzeit, auch bei Zeitumstellung).
    public static func tag(_ datum: Date, kalender: Calendar = kalender()) -> DateInterval {
        let start = kalender.startOfDay(for: datum)
        return DateInterval(start: start, end: kalender.date(byAdding: .day, value: 1, to: start) ?? start)
    }

    /// Erster und letzter Tag (ausschließlich) des Rasters, zum Laden der Termine.
    public static func zeitraum(monat: Date, kalender: Calendar = kalender()) -> DateInterval {
        let monatsBereich = kalender.dateInterval(of: .month, for: monat)!
        let start = kalender.dateInterval(of: .weekOfYear, for: monatsBereich.start)!.start
        let letzterTag = kalender.date(byAdding: .day, value: -1, to: monatsBereich.end)!
        let ende = kalender.dateInterval(of: .weekOfYear, for: letzterTag)!.end
        return DateInterval(start: start, end: ende)
    }
}
