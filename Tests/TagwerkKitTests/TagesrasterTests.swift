import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-004 Tagesraster")
struct TagesrasterTests {
    let kal = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)

    func um(_ h: Int, _ m: Int = 0, tag: Int = 26) -> Date {
        kal.date(from: DateComponents(year: 2026, month: 11, day: tag, hour: h, minute: m))!
    }

    var tag: DateInterval { DateInterval(start: um(0), end: um(0, tag: 27)) }

    @Test("S-004 Beginn und Dauer werden zu Position und Höhe in Minuten")
    func position() {
        let p = Tagesraster.platzieren([Termin(titel: "Teamrunde", beginn: um(9), ende: um(10, 30))], tag: tag)
        #expect(p.map(\.oben) == [540])
        #expect(p.map(\.dauer) == [90])
        #expect(p.map(\.spalten) == [1])
    }
}

extension TagesrasterTests {
    @Test("S-004 Überschneidende Termine stehen nebeneinander, andere nehmen die ganze Breite")
    func nebeneinander() {
        let a = Termin(titel: "A", beginn: um(9), ende: um(10))
        let b = Termin(titel: "B", beginn: um(9, 30), ende: um(11))
        let c = Termin(titel: "C", beginn: um(9, 45), ende: um(10, 15))
        let d = Termin(titel: "D", beginn: um(14), ende: um(15))
        let p = Tagesraster.platzieren([d, c, b, a], tag: tag)
        func f(_ t: String) -> (Int, Int)? { p.first { $0.termin.titel == t }.map { ($0.spalte, $0.spalten) } }
        #expect(f("A")! == (0, 3))
        #expect(f("B")! == (1, 3))
        #expect(f("C")! == (2, 3))
        #expect(f("D")! == (0, 1))
    }

    @Test("S-004 Ein Termin über Mitternacht wird auf den Tag begrenzt")
    func mitternacht() {
        let nacht = Termin(titel: "Nachtschicht", beginn: um(22), ende: um(2, tag: 27))
        let p = Tagesraster.platzieren([nacht], tag: tag)
        #expect(p.map(\.oben) == [1320])
        #expect(p.map(\.dauer) == [120])
    }
}

extension TagesrasterTests {
    @Test("S-004 An Tagen der Zeitumstellung steht ein Termin an seiner Uhrzeit", arguments: [(3, 29), (10, 25)])
    func zeitumstellung(_ monat: Int, _ tagImMonat: Int) {
        let beginn = kal.date(from: DateComponents(year: 2026, month: monat, day: tagImMonat, hour: 10))!
        let ende = kal.date(from: DateComponents(year: 2026, month: monat, day: tagImMonat, hour: 11))!
        let tag = kal.dateInterval(of: .day, for: beginn)!
        let p = Tagesraster.platzieren([Termin(titel: "Arzt", beginn: beginn, ende: ende)], tag: tag, kalender: kal)
        #expect(p.map(\.oben) == [600])
        #expect(p.map(\.dauer) == [60])
    }
}
