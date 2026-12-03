import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-011 Dringend")
struct DringendTests {
    let kal = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)

    func um(_ t: Int, _ h: Int) -> Date {
        kal.date(from: DateComponents(year: 2026, month: 11, day: t, hour: h))!
    }

    @Test("S-011 „Dringend“ enthält überfällige, heute fällige und hoch dringliche offene Aufgaben, die überfälligen zuerst")
    func dringend() {
        let jetzt = um(26, 10)
        let aufgaben = [
            Aufgabe(titel: "Hoch ohne Datum", dringlichkeit: .hoch),
            Aufgabe(titel: "Später, mittel", faellig: um(29, 9), dringlichkeit: .mittel),
            Aufgabe(titel: "Hoch nächste Woche", faellig: um(30, 9), dringlichkeit: .hoch),
            Aufgabe(titel: "Heute Abend", faellig: um(26, 18)),
            Aufgabe(titel: "Heute früh, schon vorbei", faellig: um(26, 8)),
            Aufgabe(titel: "Gestern", faellig: um(25, 17)),
            Aufgabe(titel: "Letzte Woche", faellig: um(19, 9), dringlichkeit: .niedrig),
            Aufgabe(titel: "Erledigt überfällig", faellig: um(20, 9), erledigt: true),
            Aufgabe(titel: "Erledigt hoch", dringlichkeit: .hoch, erledigt: true),
            Aufgabe(titel: "Ohne alles"),
        ]
        #expect(Dringend.aufgaben(aufgaben, jetzt: jetzt, kalender: kal).map(\.titel) == [
            "Letzte Woche", "Gestern", "Heute früh, schon vorbei", "Heute Abend", "Hoch nächste Woche", "Hoch ohne Datum",
        ])
    }
}
