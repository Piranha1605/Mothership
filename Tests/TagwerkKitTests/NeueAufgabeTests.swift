import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-010 Neue Aufgabe")
struct NeueAufgabeTests {
    let kal = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)

    @Test("S-010 Eine neue Aufgabe übernimmt das Datum der Klickstelle, ohne Uhrzeit")
    func vorschlag() {
        let klick = kal.date(from: DateComponents(year: 2026, month: 11, day: 27, hour: 14, minute: 40))!
        let neu = NeueAufgabe.vorschlag(tag: klick, kalender: kal)
        #expect(neu.faellig == kal.date(from: DateComponents(year: 2026, month: 11, day: 27)))
        #expect(neu.dringlichkeit == .keine)
        #expect(NeueAufgabe.vorschlag(tag: nil, kalender: kal).faellig == nil)
    }

    @Test("S-010 Ohne Titel wird keine Aufgabe angelegt")
    func pruefen() {
        #expect(NeueAufgabe.pruefen(Aufgabe(titel: "  ")) == .titelFehlt)
        #expect(NeueAufgabe.pruefen(Aufgabe(titel: "Angebot")) == nil)
    }
}
