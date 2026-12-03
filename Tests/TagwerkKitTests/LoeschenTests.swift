import Foundation
import Testing
@testable import TagwerkKit

@MainActor
@Suite("S-008 Löschen")
struct LoeschenTests {
    let kal = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)

    func um(_ t: Int, _ h: Int) -> Date {
        kal.date(from: DateComponents(year: 2026, month: 11, day: t, hour: h))!
    }

    @Test("S-008 Löschen und Rückgängig stellen einen Termin mit allen Angaben wieder her")
    func loeschenUndZurueck() throws {
        var team = Termin(titel: "Teamrunde", beginn: um(26, 9), ende: um(26, 10), ort: "Raum 3",
                          kalender: "Arbeit", kalenderID: "arbeit")
        team.notiz = "Agenda mitbringen"
        let speicher = TestSpeicher(termine: [team])
        let geloescht = try Loeschen.ausfuehren(team, wiederholung: .nurDieser, in: speicher)
        #expect(try speicher.termine(von: um(26, 0), bis: um(27, 0)).isEmpty)
        let zurueck = try Loeschen.wiederherstellen(geloescht, in: speicher)
        let gefunden = try speicher.termine(von: um(26, 0), bis: um(27, 0))
        #expect(gefunden.count == 1)
        #expect(gefunden.first?.id == zurueck.id)
        #expect(gefunden.first.map { ($0.titel, $0.ort, $0.notiz, $0.kalenderID, $0.beginn, $0.ende) }
                ?? ("", "", "", "", .distantPast, .distantPast) == ("Teamrunde", "Raum 3", "Agenda mitbringen", "arbeit", um(26, 9), um(26, 10)))
    }
}
