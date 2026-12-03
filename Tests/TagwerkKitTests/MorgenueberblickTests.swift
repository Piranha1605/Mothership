import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-031 Morgenüberblick")
struct MorgenueberblickTests {
    let kal = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)
    func um(_ t: Int, _ h: Int, _ m: Int = 0) -> Date { kal.date(from: DateComponents(year: 2026, month: 11, day: t, hour: h, minute: m))! }

    @Test("S-031 Ohne KI fasst Mothership den Tag selbst zusammen: Termine von heute, dringende Aufgaben")
    func ohneKI() {
        let termine = [Termin(titel: "Teamrunde", beginn: um(27, 9), ende: um(27, 10)),
                       Termin(titel: "Kunde Meier", beginn: um(27, 11, 30), ende: um(27, 12, 30)),
                       Termin(titel: "Morgen", beginn: um(28, 9), ende: um(28, 10)),
                       Termin(titel: "Messe", beginn: um(27, 0), ende: um(28, 0), ganztaegig: true)]
        let aufgaben = [Aufgabe(titel: "Angebot schicken", faellig: um(25, 0)),
                        Aufgabe(titel: "Rechnung prüfen", faellig: um(27, 0)),
                        Aufgabe(titel: "Irgendwann", faellig: um(30, 0)),
                        Aufgabe(titel: "Erledigt", faellig: um(27, 0), erledigt: true)]
        let text = Morgenueberblick.ohneKI(termine: termine, aufgaben: aufgaben, jetzt: um(27, 7), kalender: kal)
        #expect(text == """
        Guten Morgen! Heute ist Freitag, 27. November.
        Termine heute: ganztägig Messe; 09:00 Teamrunde; 11:30 Kunde Meier.
        Dringend: Angebot schicken (überfällig); Rechnung prüfen (heute fällig).
        """)
        let leer = Morgenueberblick.ohneKI(termine: [], aufgaben: [], jetzt: um(27, 7), kalender: kal)
        #expect(leer.contains("Heute stehen keine Termine an.") && leer.contains("Nichts ist dringend."))
        // Ohne Zugriff sagt er das, statt „keine Termine“.
        let gesperrt = Morgenueberblick.ohneKI(termine: [], aufgaben: [], ohneZugriff: [.termine], jetzt: um(27, 7), kalender: kal)
        #expect(gesperrt.contains("darf den Kalender gerade nicht lesen") && !gesperrt.contains("keine Termine"))
    }

    @Test("S-031 Der mitgelieferte Morgenüberblick sieht Termine und Aufgaben und läuft täglich um 7 Uhr")
    func agent() {
        let a = Morgenueberblick.agent
        #expect(a.mitgeliefert && a.rechte == [.termine, .aufgaben] && a.start == .taeglich(stunde: 7, minute: 0) && a.an)
        #expect(Morgenueberblick.istMorgenueberblick(a) && !Morgenueberblick.istMorgenueberblick(Agent(name: "Morgenüberblick", auftrag: "x")))
    }
}
