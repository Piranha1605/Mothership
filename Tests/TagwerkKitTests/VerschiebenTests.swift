import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-005 Verschieben")
struct VerschiebenTests {
    let kal = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)

    func um(_ t: Int, _ h: Int = 0, _ m: Int = 0) -> Date {
        kal.date(from: DateComponents(year: 2026, month: 11, day: t, hour: h, minute: m))!
    }

    @Test("S-005 Auf einen anderen Tag gezogen behält ein Termin Uhrzeit und Dauer, ganztägige und mehrtägige bleiben es")
    func aufTag() {
        let team = Termin(titel: "Teamrunde", beginn: um(26, 9, 15), ende: um(26, 10, 45))
        let neu = Verschieben.aufTag(team, um(28), kalender: kal)
        #expect(neu.beginn == um(28, 9, 15))
        #expect(neu.ende == um(28, 10, 45))
        let messe = Termin(titel: "Messe", beginn: um(3), ende: um(6), ganztaegig: true)
        let messeNeu = Verschieben.aufTag(messe, um(10), kalender: kal)
        #expect(messeNeu.beginn == um(10))
        #expect(messeNeu.ende == um(13))
        #expect(messeNeu.ganztaegig)
    }
}

extension VerschiebenTests {
    @Test("S-005 Wiederkehrend: die gewählte Reichweite geht an den Kalender, Rückgängig stellt den alten Zustand her")
    @MainActor
    func wiederkehrend() throws {
        let laufen = Termin(titel: "Laufen", beginn: um(30, 18), ende: um(30, 19), wiederkehrend: true)
        let speicher = TestSpeicher(termine: [laufen])
        let aenderung = try Verschieben.ausfuehren(laufen, aufTag: um(29), wiederholung: .alleFolgenden,
                                                   in: speicher, kalender: kal)
        #expect(speicher.letzteWiederholung == .alleFolgenden)
        #expect(try speicher.termine(von: um(29), bis: um(30)).map(\.titel) == ["Laufen"])
        _ = try Verschieben.rueckgaengig(aenderung, in: speicher)
        #expect(speicher.letzteWiederholung == .alleFolgenden)
        #expect(try speicher.termine(von: um(29), bis: um(30)).isEmpty)
        #expect(try speicher.termine(von: um(30), bis: um(31)).first?.beginn == um(30, 18))
    }

    @Test("S-005 Ein nicht änderbarer Termin wird mit Grund abgelehnt")
    @MainActor
    func nichtAenderbar() {
        let eingeladen = Termin(titel: "Jahresgespräch", beginn: um(27, 10), ende: um(27, 11),
                                aenderbar: false, eingeladen: true)
        let gesperrt = Termin(titel: "Feiertag", beginn: um(27), ende: um(28), ganztaegig: true, aenderbar: false)
        #expect(Verschieben.sperrgrund(eingeladen) == .eingeladen)
        #expect(Verschieben.sperrgrund(gesperrt) == .kalenderGesperrt)
        let speicher = TestSpeicher(termine: [eingeladen])
        #expect(throws: SpeicherFehler.nichtAenderbar) {
            try Verschieben.ausfuehren(eingeladen, aufTag: um(28), wiederholung: .nurDieser, in: speicher, kalender: kal)
        }
    }
}

@Suite("S-006 Auf eine andere Zeit ziehen")
struct AufZeitTests {
    let kal = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)

    func um(_ t: Int, _ h: Int, _ m: Int = 0) -> Date {
        kal.date(from: DateComponents(year: 2026, month: 11, day: t, hour: h, minute: m))!
    }

    @Test("S-006 Der neue Beginn rastet auf die Viertelstunde ein, die Dauer bleibt")
    func viertelstunde() {
        let team = Termin(titel: "Teamrunde", beginn: um(26, 9), ende: um(26, 10, 30))
        #expect(Verschieben.aufZeit(team, um(27, 10, 7), kalender: kal)?.beginn == um(27, 10))
        #expect(Verschieben.aufZeit(team, um(27, 10, 8), kalender: kal)?.beginn == um(27, 10, 15))
        #expect(Verschieben.aufZeit(team, um(27, 10, 8), kalender: kal)?.ende == um(27, 11, 45))
    }

    @Test("S-006 Über Mitternacht hinaus wird abgelehnt")
    func mitternacht() {
        let team = Termin(titel: "Teamrunde", beginn: um(26, 9), ende: um(26, 10, 30))
        #expect(Verschieben.aufZeit(team, um(26, 23), kalender: kal) == nil)
        #expect(Verschieben.aufZeit(team, um(26, 22, 30), kalender: kal)?.ende == um(27, 0))
    }
}

extension AufZeitTests {
    func am(_ m: Int, _ t: Int, _ h: Int, _ min: Int = 0) -> Date {
        kal.date(from: DateComponents(year: 2026, month: m, day: t, hour: h, minute: min))!
    }

    @Test("S-006 Ziehen rechnet nach der Uhr, auch an Tagen der Zeitumstellung")
    func zielNachUhr() {
        let frueh = Termin(titel: "Frühdienst", beginn: am(3, 29, 1), ende: am(3, 29, 2))
        #expect(Verschieben.zielBeginn(frueh, tage: 0, minuten: 120, kalender: kal) == am(3, 29, 3))
        let herbst = Termin(titel: "Frühdienst", beginn: am(10, 25, 1), ende: am(10, 25, 2))
        #expect(Verschieben.zielBeginn(herbst, tage: 0, minuten: 180, kalender: kal) == am(10, 25, 4))
        #expect(Verschieben.zielBeginn(frueh, tage: 1, minuten: 30, kalender: kal) == am(3, 30, 1, 30))
    }

    @Test("S-006 Über den Rand des Tages hinaus gezogen springt der Termin zurück")
    func ausserhalb() {
        let team = Termin(titel: "Teamrunde", beginn: um(26, 1), ende: um(26, 2))
        #expect(Verschieben.zielBeginn(team, tage: 0, minuten: -90, kalender: kal) == nil)
        let spaet = Termin(titel: "Spät", beginn: um(26, 23), ende: um(26, 23, 30))
        #expect(Verschieben.zielBeginn(spaet, tage: 0, minuten: 60, kalender: kal) == nil)
    }

    @Test("S-006 Ein Termin über mehrere Tage lässt sich trotzdem auf eine andere Zeit ziehen")
    func mehrtaegig() {
        let nacht = Termin(titel: "Nachtschicht", beginn: um(26, 22), ende: um(27, 6))
        #expect(Verschieben.aufZeit(nacht, um(26, 21), kalender: kal)?.ende == um(27, 5))
        #expect(Verschieben.aufZeit(Termin(titel: "x", beginn: um(26, 9), ende: um(26, 10)), um(26, 23, 53), kalender: kal) == nil)
    }
}
