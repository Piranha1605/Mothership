import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-024 Chat")
struct ChatTests {
    let kal = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)

    func um(_ t: Int, _ h: Int, _ m: Int = 0) -> Date {
        kal.date(from: DateComponents(year: 2026, month: 11, day: t, hour: h, minute: m))!
    }

    @Test("S-024 Die KI kennt die Termine der nächsten sieben Tage und die offenen Aufgaben")
    func kontext() {
        let termine = [
            Termin(titel: "Teamrunde", beginn: um(27, 9), ende: um(27, 10), ort: "Büro"),
            Termin(titel: "Messe", beginn: um(28, 0), ende: um(30, 0), ganztaegig: true),
            Termin(titel: "Urlaub", beginn: um(20, 9), ende: um(20, 10)),
        ]
        let aufgaben = [
            Aufgabe(titel: "Angebot schicken", faellig: um(26, 17), dringlichkeit: .hoch),
            Aufgabe(titel: "Bericht lesen", faellig: um(29, 9)),
            Aufgabe(titel: "Alt und erledigt", faellig: um(25, 9), erledigt: true),
        ]
        let text = Chatkontext.anweisungen(jetzt: um(27, 8, 30), termine: termine, aufgaben: aufgaben, sprache: .deutsch, kalender: kal)
        #expect(text.contains("Heute ist Freitag, 27. November 2026, 08:30 Uhr."))
        #expect(text.contains("Freitag, 27. November: 09:00–10:00 Teamrunde (Ort: Büro)"))
        #expect(text.contains("Samstag, 28. November: ganztägig Messe"))
        #expect(!text.contains("Urlaub"))
        #expect(text.contains("Angebot schicken (überfällig seit Donnerstag, 26. November, Dringlichkeit hoch)"))
        #expect(text.contains("Bericht lesen (fällig Sonntag, 29. November)"))
        #expect(!text.contains("Alt und erledigt"))
        #expect(text.contains("Antworte auf Deutsch"))
        #expect(Chatkontext.anweisungen(jetzt: um(27, 8), termine: [], aufgaben: [], sprache: .englisch, kalender: kal)
            .contains("Answer in English"))
    }
}
