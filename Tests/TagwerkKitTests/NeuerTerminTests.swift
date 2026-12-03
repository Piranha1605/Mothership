import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-007 Neuer Termin")
struct NeuerTerminTests {
    let kal = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)

    func um(_ t: Int, _ h: Int, _ m: Int = 0) -> Date {
        kal.date(from: DateComponents(year: 2026, month: 11, day: t, hour: h, minute: m))!
    }

    @Test("S-007 Ein neuer Termin übernimmt Tag und Uhrzeit der Klickstelle und dauert eine Stunde")
    func vorschlag() {
        let woche = NeuerTermin.vorschlag(tag: um(27, 0), minuten: 14 * 60 + 40, kalender: kal)
        #expect(woche.beginn == um(27, 14, 30))
        #expect(woche.ende == um(27, 15, 30))
        let monat = NeuerTermin.vorschlag(tag: um(27, 0), minuten: nil, kalender: kal)
        #expect(monat.beginn == um(27, 9))
        #expect(monat.ende == um(27, 10))
    }
}

extension NeuerTerminTests {
    @Test("S-007 Ohne Titel oder mit Ende vor Beginn wird nicht angelegt")
    func pruefen() {
        var t = NeuerTermin.vorschlag(tag: um(27, 0), minuten: nil, kalender: kal)
        #expect(NeuerTermin.pruefen(t) == .titelFehlt)
        t.titel = "   "
        #expect(NeuerTermin.pruefen(t) == .titelFehlt)
        t.titel = "Zahnarzt"
        #expect(NeuerTermin.pruefen(t) == nil)
        t.ende = t.beginn.addingTimeInterval(-60)
        #expect(NeuerTermin.pruefen(t) == .endeVorBeginn)
    }
}
