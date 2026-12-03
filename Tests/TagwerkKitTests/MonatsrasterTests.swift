import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-003 Monatsraster")
struct MonatsrasterTests {
    let kal = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)

    func tag(_ j: Int, _ m: Int, _ t: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        kal.date(from: DateComponents(year: j, month: m, day: t, hour: h, minute: min))!
    }

    @Test("S-003 Das Raster beginnt am Montag und zeigt ganze Wochen")
    func raster() {
        // November 2026: der 1. ist ein Sonntag, der 30. ein Montag.
        let tage = Monatsraster.tage(monat: tag(2026, 11, 15), termine: [], kalender: kal)
        #expect(tage.count == 42)
        #expect(tage.first?.datum == tag(2026, 10, 26))
        #expect(tage.last?.datum == tag(2026, 12, 6))
        #expect(tage.first?.imMonat == false)
        #expect(tage.first { $0.datum == tag(2026, 11, 1) }?.imMonat == true)
    }
}

extension MonatsrasterTests {
    @Test("S-003 Je Tag stehen die Termine sortiert, ganztägige zuerst, mehrtägige an jedem Tag")
    func termineJeTag() {
        let zahnarzt = Termin(titel: "Zahnarzt", beginn: tag(2026, 11, 26, 15), ende: tag(2026, 11, 26, 16))
        let team = Termin(titel: "Teamrunde", beginn: tag(2026, 11, 26, 9), ende: tag(2026, 11, 26, 10))
        let messe = Termin(titel: "Messe", beginn: tag(2026, 11, 25), ende: tag(2026, 11, 28), ganztaegig: true)
        let tage = Monatsraster.tage(monat: tag(2026, 11, 1), termine: [zahnarzt, team, messe], kalender: kal)
        func titel(_ t: Int) -> [String] { tage.first { $0.datum == tag(2026, 11, t) }?.termine.map(\.titel) ?? [] }
        #expect(titel(26) == ["Messe", "Teamrunde", "Zahnarzt"])
        #expect(titel(25) == ["Messe"])
        #expect(titel(27) == ["Messe"])
        #expect(titel(28) == [])
    }
}
