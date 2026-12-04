import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-009 Aufgabenliste")
struct AufgabenlisteTests {
    let kal = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)

    func um(_ t: Int, _ h: Int) -> Date {
        kal.date(from: DateComponents(year: 2026, month: 11, day: t, hour: h))!
    }

    @Test("S-009 Aufgaben stehen in Überfällig, Heute, Demnächst, Ohne Datum, nach Datum und Dringlichkeit")
    func gruppen() {
        let jetzt = um(26, 10)
        let aufgaben = [
            Aufgabe(titel: "Ideen", liste: "Privat"),
            Aufgabe(titel: "Bericht", faellig: um(29, 9)),
            Aufgabe(titel: "Rechnung", faellig: um(26, 12), dringlichkeit: .mittel),
            Aufgabe(titel: "Früh heute", faellig: um(26, 8)),
            Aufgabe(titel: "Angebot", faellig: um(25, 17), dringlichkeit: .hoch),
            Aufgabe(titel: "Alt", faellig: um(20, 9)),
            Aufgabe(titel: "Erledigt", faellig: um(24, 9), erledigt: true),
            Aufgabe(titel: "Dringend heute", faellig: um(26, 12), dringlichkeit: .hoch),
        ]
        let g = Aufgabenliste.gruppen(aufgaben, jetzt: jetzt, kalender: kal)
        #expect(g.map(\.0) == [.ueberfaellig, .heute, .demnaechst, .ohneDatum])
        #expect(g[0].1.map(\.titel) == ["Alt", "Angebot"])
        #expect(g[1].1.map(\.titel) == ["Früh heute", "Dringend heute", "Rechnung"])
        #expect(g[2].1.map(\.titel) == ["Bericht"])
        #expect(g[3].1.map(\.titel) == ["Ideen"])
        let mit = Aufgabenliste.gruppen(aufgaben, jetzt: jetzt, mitErledigten: true, kalender: kal)
        #expect(mit.last?.0 == .erledigt)
        #expect(mit.last?.1.map(\.titel) == ["Erledigt"])
    }

    @Test("Quellen: listeAnlegen legt eine Liste an; derselbe Name liefert die vorhandene, keine zweite")
    @MainActor
    func listeAnlegen() async throws {
        let speicher = TestSpeicher(aufgaben: [Aufgabe(titel: "Brot", liste: "Privat")])
        let neu = try speicher.listeAnlegen("HATS")
        #expect(neu.titel == "HATS")
        #expect(speicher.erinnerungsListen().map(\.titel) == ["Privat", "HATS"])
        let nochmal = try speicher.listeAnlegen("HATS")
        #expect(nochmal == neu)
        #expect(speicher.erinnerungsListen().filter { $0.titel == "HATS" }.count == 1)
        // Eine Aufgabe in der neuen Liste macht daraus keine zweite.
        try speicher.sichern(Aufgabe(titel: "Selektor", liste: neu.titel, listeID: neu.id), neu: true)
        #expect(speicher.erinnerungsListen().filter { $0.titel == "HATS" } == [neu])
        // Vorhandene Liste mit dem Namen: kommt zurück, keine neue.
        #expect(try speicher.listeAnlegen("Privat").id == "Privat")
        #expect(speicher.erinnerungsListen().count == 2)
    }

    @Test("Quellen: ohne Zugriff auf die Erinnerungen legt listeAnlegen nichts an")
    @MainActor
    func listeAnlegenOhneZugriff() {
        let speicher = TestSpeicher(zugriff: .abgelehnt)
        #expect(throws: SpeicherFehler.keinZugriff(.erinnerungen)) { try speicher.listeAnlegen("HATS") }
        #expect(speicher.erinnerungsListen().isEmpty)
    }
}
