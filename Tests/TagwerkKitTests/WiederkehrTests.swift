import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-036 Wiederkehrende Termine")
struct WiederkehrTests {
    let kal = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)

    func tag(_ j: Int, _ m: Int, _ t: Int, _ h: Int = 0) -> Date {
        kal.date(from: DateComponents(year: j, month: m, day: t, hour: h))!
    }

    @Test("S-036 Jährliche Wiederholung am 29. Februar fällt in anderen Jahren auf den 28. Februar")
    func schalttag() {
        let tage = Wiederkehr.vorkommen(.jaehrlich, beginn: tag(2024, 2, 29), von: tag(2024, 1, 1), bis: tag(2029, 1, 1), kalender: kal)
        #expect(tage == [tag(2024, 2, 29), tag(2025, 2, 28), tag(2026, 2, 28), tag(2027, 2, 28), tag(2028, 2, 29)])
        // Für den Mac-Kalender: „letzter Tag im Februar“, sonst ließe er die Jahre ohne 29. aus.
        #expect(Wiederkehr.regel(.jaehrlich, beginn: tag(2024, 2, 29), kalender: kal)
                == Wiederkehr.Regel(rhythmus: .jaehrlich, monat: 2, tagImMonat: -1))
        #expect(Wiederkehr.regel(.jaehrlich, beginn: tag(2024, 3, 1), kalender: kal)
                == Wiederkehr.Regel(rhythmus: .jaehrlich, monat: nil, tagImMonat: nil))
    }

    @Test("S-036 Täglich, wöchentlich und monatlich zählen nach der Uhr, auch über die Zeitumstellung")
    func rhythmen() {
        let beginn = tag(2026, 3, 27, 9)
        let taeglich = Wiederkehr.vorkommen(.taeglich, beginn: beginn, von: beginn, bis: tag(2026, 3, 31), kalender: kal)
        #expect(taeglich == [tag(2026, 3, 27, 9), tag(2026, 3, 28, 9), tag(2026, 3, 29, 9), tag(2026, 3, 30, 9)])
        let woche = Wiederkehr.vorkommen(.woechentlich, beginn: beginn, von: tag(2026, 4, 1), bis: tag(2026, 4, 30), kalender: kal)
        #expect(woche == [tag(2026, 4, 3, 9), tag(2026, 4, 10, 9), tag(2026, 4, 17, 9), tag(2026, 4, 24, 9)])
        // Das erste Vorkommen ist genau der Beginn, auch mit Bruchteilen einer Sekunde.
        let krumm = beginn.addingTimeInterval(0.25)
        #expect(Wiederkehr.vorkommen(.woechentlich, beginn: krumm, von: krumm, bis: krumm.addingTimeInterval(60), kalender: kal) == [krumm])
        #expect(Wiederkehr.vorkommen(.nie, beginn: beginn, von: beginn, bis: tag(2027, 1, 1), kalender: kal) == [beginn])
    }

    @Test("S-036 Monatlich am 31. fällt auf den letzten Tag kürzerer Monate")
    func monatsende() {
        let tage = Wiederkehr.vorkommen(.monatlich, beginn: tag(2026, 1, 31), von: tag(2026, 1, 1), bis: tag(2026, 5, 1), kalender: kal)
        #expect(tage == [tag(2026, 1, 31), tag(2026, 2, 28), tag(2026, 3, 31), tag(2026, 4, 30)])
        #expect(Wiederkehr.regel(.monatlich, beginn: tag(2026, 1, 31), kalender: kal)
                == Wiederkehr.Regel(rhythmus: .monatlich, monat: nil, tagImMonat: -1))
        // Am 30. fällt der Februar aus, wie im Mac-Kalender.
        let dreissig = Wiederkehr.vorkommen(.monatlich, beginn: tag(2026, 1, 30), von: tag(2026, 1, 1), bis: tag(2026, 4, 1), kalender: kal)
        #expect(dreissig == [tag(2026, 1, 30), tag(2026, 3, 30)])
    }

    @Test("S-036 Vorkommen vor dem Beginn gibt es nicht; ein Vorkommen, das in den Bereich hineinragt, zählt")
    func bereich() {
        let tage = Wiederkehr.vorkommen(.jaehrlich, beginn: tag(2026, 6, 1), von: tag(2020, 1, 1), bis: tag(2027, 1, 1), kalender: kal)
        #expect(tage == [tag(2026, 6, 1)])
        let ragt = Wiederkehr.vorkommen(.taeglich, beginn: tag(2026, 6, 1, 23), von: tag(2026, 6, 2), bis: tag(2026, 6, 3),
                                        dauer: 7200, kalender: kal)
        #expect(ragt == [tag(2026, 6, 1, 23), tag(2026, 6, 2, 23)])
    }

    @Test("S-036 Geburtstag und Betriebsjubiläum haben ein eigenes Icon und kommen jährlich und ganztägig")
    func arten() {
        #expect(Terminart.geburtstag.symbol == "birthday.cake")
        #expect(Terminart.jubilaeum.symbol != nil)
        #expect(Terminart.termin.symbol == nil)
        #expect(Terminart.geburtstag.rhythmus == .jaehrlich)
        // Die Art steht als Merkzeichen am Termin im Mac-Kalender und kommt von dort zurück.
        for art in Terminart.allCases {
            #expect(Terminart(merkzeichen: art.merkzeichen) == art)
        }
        #expect(Terminart.termin.merkzeichen == nil)
        #expect(Terminart(merkzeichen: URL(string: "https://example.com")) == .termin)
    }

    @Test("S-036 Ein Termin der Art Geburtstag wird beim Wählen jährlich und ganztägig")
    func artWaehlen() {
        var t = Termin(titel: "Anna", beginn: tag(2026, 5, 4, 9), ende: tag(2026, 5, 4, 10))
        t = Wiederkehr.mitArt(t, .geburtstag, kalender: kal)
        #expect(t.art == .geburtstag && t.rhythmus == .jaehrlich && t.ganztaegig)
        #expect(t.beginn == tag(2026, 5, 4) && t.ende == tag(2026, 5, 5))
        // Zurück zu „Termin“ lässt Zeit und Wiederholung, wie sie sind.
        let zurueck = Wiederkehr.mitArt(t, .termin, kalender: kal)
        #expect(zurueck.art == .termin && zurueck.rhythmus == .jaehrlich && zurueck.ganztaegig)
    }
}

@MainActor
@Suite("S-036 Serien im Test-Speicher wie im Mac-Kalender")
struct SerienTests {
    let kal = Monatsraster.kalender()

    func tag(_ t: Int, _ h: Int = 9) -> Date {
        kal.date(from: DateComponents(year: 2030, month: 1, day: t, hour: h))!
    }

    func speicher() -> TestSpeicher {
        TestSpeicher(termine: [Termin(id: "s", titel: "Laufen", beginn: tag(7), ende: tag(7, 10), rhythmus: .woechentlich)])
    }

    func alle(_ s: TestSpeicher) throws -> [Termin] { try s.termine(von: tag(1, 0), bis: tag(31, 0)) }

    @Test("S-036 „Nur diesen Termin“ ändern löst das Vorkommen aus der Serie, die anderen bleiben")
    func nurDieser() throws {
        let s = speicher()
        var zweites = try alle(s)[1]
        zweites.beginn = tag(15, 18); zweites.ende = tag(15, 19)
        try s.sichern(zweites, wiederholung: .nurDieser, bisherBeginn: tag(14))
        let danach = try alle(s)
        #expect(danach.map(\.beginn) == [tag(7), tag(15, 18), tag(21), tag(28)])
    }

    @Test("S-036 „Alle folgenden“ ab einem späteren Vorkommen lässt die früheren, wie sie waren")
    func alleFolgenden() throws {
        let s = speicher()
        var drittes = try alle(s)[2]
        drittes.titel = "Joggen"
        try s.sichern(drittes, wiederholung: .alleFolgenden, bisherBeginn: tag(21))
        #expect(try alle(s).map(\.titel) == ["Laufen", "Laufen", "Joggen", "Joggen"])
        try s.loeschen(try alle(s)[3], wiederholung: .alleFolgenden)
        #expect(try alle(s).map(\.titel) == ["Laufen", "Laufen", "Joggen"])
    }

    @Test("S-036 Rückgängig nach dem Löschen eines Vorkommens holt nur dieses zurück, keine zweite Serie")
    func loeschenZurueck() throws {
        let s = speicher()
        let zweites = try alle(s)[1]
        let geloescht = try Loeschen.ausfuehren(zweites, wiederholung: .nurDieser, in: s)
        #expect(try alle(s).count == 3)
        _ = try Loeschen.wiederherstellen(geloescht, in: s)
        #expect(try alle(s).map(\.beginn) == [tag(7), tag(14), tag(21), tag(28)])
    }

    @Test("S-036 Aus „Nie“ wird „Wöchentlich“ und mit Rückgängig wieder ein einzelner Termin")
    func rhythmusZurueck() throws {
        let s = TestSpeicher(termine: [Termin(id: "e", titel: "Arzt", beginn: tag(7), ende: tag(7, 10))])
        let vorher = try alle(s)[0]
        var ziel = vorher
        ziel.rhythmus = .woechentlich
        let aenderung = try Verschieben.ausfuehren(vorher, nach: ziel, wiederholung: .nurDieser, in: s, art: .alles)
        #expect(try alle(s).count == 4)
        _ = try Verschieben.rueckgaengig(aenderung, in: s)
        #expect(try alle(s).count == 1)
    }

    @Test("S-036 Ganztägige Vorkommen enden um Mitternacht, auch am Tag der Zeitumstellung")
    func ganztaegig() throws {
        let k = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)
        let start = k.date(from: DateComponents(year: 2030, month: 3, day: 24))!
        let s = TestSpeicher(termine: [Termin(id: "g", titel: "Lena", beginn: start, ende: k.date(byAdding: .day, value: 1, to: start)!,
                                              ganztaegig: true, rhythmus: .woechentlich)])
        let bis = k.date(from: DateComponents(year: 2030, month: 4, day: 3))!
        for t in try s.termine(von: start, bis: bis) {
            #expect(k.startOfDay(for: t.ende) == t.ende)
        }
    }
}
