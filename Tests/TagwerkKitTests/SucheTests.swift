import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-016 Suche")
struct SucheTests {
    let kal = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)

    func um(_ m: Int, _ t: Int, _ h: Int) -> Date {
        kal.date(from: DateComponents(year: 2026, month: m, day: t, hour: h))!
    }

    @Test("S-016 Die Suche findet unabhängig von Groß- und Kleinschreibung und Umlauten, Termine im Bereich ein Jahr zurück bis ein Jahr voraus")
    func finden() {
        let termine = [
            Termin(titel: "Rückruf Steuerbüro", beginn: um(11, 28, 8), ende: um(11, 28, 9)),
            Termin(titel: "Teamrunde", beginn: um(11, 27, 9), ende: um(11, 27, 10), ort: "Büro Hamburg"),
            Termin(titel: "Zahnarzt", beginn: um(11, 20, 15), ende: um(11, 20, 16), notiz: "Röntgenbild mitbringen"),
            Termin(titel: "Mittag", beginn: um(11, 27, 12), ende: um(11, 27, 13)),
        ]
        let aufgaben = [
            Aufgabe(titel: "Rechnung prüfen", faellig: um(11, 27, 12)),
            Aufgabe(titel: "Grüße an das BÜRO", faellig: um(11, 26, 9)),
            Aufgabe(titel: "Ideen sammeln", notiz: "für das Büro"),
            Aufgabe(titel: "Büro aufräumen", erledigt: true),
            Aufgabe(titel: "Einkaufen"),
        ]
        let jetzt = um(11, 27, 10)
        let bereich = Suche.zeitraum(jetzt: jetzt, kalender: kal)
        #expect(bereich.start == kal.date(from: DateComponents(year: 2025, month: 11, day: 27))!)
        #expect(bereich.end == kal.date(from: DateComponents(year: 2027, month: 11, day: 28))!)
        func treffer(_ text: String) -> Suchtreffer { Suche.treffer(text, termine: termine, aufgaben: aufgaben, bereich: bereich) }

        let buero = treffer("buero")
        #expect(buero.termine.map(\.titel) == ["Teamrunde", "Rückruf Steuerbüro"])
        #expect(buero.aufgaben.map(\.titel) == ["Grüße an das BÜRO", "Ideen sammeln", "Büro aufräumen"])
        #expect(treffer("BÜRO").termine.count == 2)
        #expect(treffer("ruckruf").termine.map(\.titel) == ["Rückruf Steuerbüro"])
        #expect(treffer("röntgen").termine.map(\.titel) == ["Zahnarzt"])
        #expect(treffer("grusse").aufgaben.map(\.titel) == ["Grüße an das BÜRO"])
        #expect(treffer("  ").leer)

        // Außerhalb des Bereichs: ein Termin vor über einem Jahr und einer in über einem Jahr.
        let alt = Termin(titel: "Büro alt", beginn: kal.date(from: DateComponents(year: 2025, month: 11, day: 26, hour: 9))!,
                         ende: kal.date(from: DateComponents(year: 2025, month: 11, day: 26, hour: 10))!)
        let fern = Termin(titel: "Büro fern", beginn: kal.date(from: DateComponents(year: 2027, month: 11, day: 28, hour: 9))!,
                          ende: kal.date(from: DateComponents(year: 2027, month: 11, day: 28, hour: 10))!)
        let grenze = Termin(titel: "Büro Grenze", beginn: kal.date(from: DateComponents(year: 2027, month: 11, day: 27, hour: 9))!,
                            ende: kal.date(from: DateComponents(year: 2027, month: 11, day: 27, hour: 10))!)
        #expect(Suche.treffer("büro", termine: [alt, fern, grenze], aufgaben: [], bereich: bereich).termine.map(\.titel)
                == ["Büro Grenze"])
    }

    @Test("S-018 Volltextsuche findet Wörter in Notizen")
    func notizen() {
        func notiz(_ titel: String, _ text: String, _ tag: Int) -> NotizInfo {
            NotizInfo(id: UUID(), titel: titel, anfang: "", erstellt: um(11, tag, 9), geaendert: um(11, tag, 9), geoeffnet: nil,
                      volltext: "\(titel) \(text)")
        }
        let notizen = [
            notiz("Einkauf", "Brot, Milch, Käse", 20),
            notiz("Besprechung Kunde Meier", "Angebot für 2027 Preise bis Freitag klären, danach Angebot schicken.", 26),
            notiz("Ideen", "Neue Kaffeemaschine für das Büro", 25),
        ]
        let bereich = Suche.zeitraum(jetzt: um(11, 27, 10), kalender: kal)
        func treffer(_ text: String) -> [String] {
            Suche.treffer(text, termine: [], aufgaben: [], notizen: notizen, bereich: bereich).notizen.map(\.titel)
        }
        #expect(treffer("kase") == ["Einkauf"])
        #expect(treffer("FREITAG") == ["Besprechung Kunde Meier"])
        #expect(treffer("für") == ["Besprechung Kunde Meier", "Ideen"])
        #expect(treffer("buero") == ["Ideen"])
        #expect(treffer("Zahnarzt").isEmpty)
        #expect(Suche.stelle("freitag", in: notizen[1].volltext) == "… Preise bis Freitag klären, danach …")
        #expect(Suche.stelle("kase", in: notizen[0].volltext) == "… Brot, Milch, Käse")
        #expect(Suche.stelle("bis freitag", in: notizen[1].volltext) == "… 2027 Preise bis Freitag klären, …")
        // Steht das Gesuchte schon im Titel, braucht es keine Stelle.
        #expect(Suche.stelle("meier", in: notizen[1]) == nil)
        #expect(Suche.stelle("brot", in: "") == nil)
        #expect(Suche.stelle("milch", in: "Ware\tMilch\tPreis") == "Ware Milch Preis")
        #expect(Suche.stelle("freitag", in: notizen[1]) == "… Preise bis Freitag klären, danach …")
        #expect(Suche.stelle("zahnarzt", in: notizen[1].volltext) == nil)
    }
}
