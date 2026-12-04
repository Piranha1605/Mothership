import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-030 Agenten")
struct AgentenTests {
    let kal = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)
    func um(_ t: Int, _ h: Int, _ m: Int = 0) -> Date { kal.date(from: DateComponents(year: 2026, month: 11, day: t, hour: h, minute: m))! }

    var daten: Agentendaten {
        Agentendaten(termine: [Termin(titel: "Zahnarzt", beginn: um(28, 10), ende: um(28, 11))],
                     aufgaben: [Aufgabe(titel: "Angebot schicken", dringlichkeit: .hoch)],
                     notizen: [("Einkauf", "Brot, Milch")])
    }

    @Test("S-030 Ein Agent tut nur, was seine Erlaubnisse zulassen")
    func erlaubnisse() {
        var agent = Agent(name: "Helfer", auftrag: "Fasse zusammen")
        // Ohne Erlaubnisse sieht er nichts von der Person.
        let leer = Agentenkontext.anweisungen(agent, daten: daten, jetzt: um(27, 8), kalender: kal)
        #expect(!leer.contains("Zahnarzt") && !leer.contains("Angebot") && !leer.contains("Einkauf"))
        #expect(!Agentenpruefung.darf(agent, .termine) && !Agentenpruefung.darf(agent, .internet))
        // Nur Termine: nur die Termine.
        agent.rechte = [.termine]
        let termine = Agentenkontext.anweisungen(agent, daten: daten, jetzt: um(27, 8), kalender: kal)
        #expect(termine.contains("Zahnarzt") && !termine.contains("Angebot") && !termine.contains("Einkauf"))
        // Aufgaben und Notizen dazu.
        agent.rechte = [.termine, .aufgaben, .notizen]
        let alles = Agentenkontext.anweisungen(agent, daten: daten, jetzt: um(27, 8), kalender: kal)
        #expect(alles.contains("Zahnarzt") && alles.contains("Angebot schicken") && alles.contains("Einkauf: Brot, Milch"))
        #expect(Agentenpruefung.darf(agent, .notizen) && !Agentenpruefung.darf(agent, .internet) && !Agentenpruefung.darf(agent, .dateien))
        // Der Rahmen sagt der KI, was sie nicht hat, damit sie nichts erfindet.
        #expect(termine.contains("keinen Zugriff") && termine.contains("Aufgaben"))
        // Erlaubt, aber der Mac lässt Mothership nicht an den Kalender: die KI erfährt das und sagt nicht „keine Termine“.
        var ohne = daten
        ohne.termine = []
        ohne.ohneZugriff = [.termine]
        agent.rechte = [.termine]
        let gesperrt = Agentenkontext.anweisungen(agent, daten: ohne, jetzt: um(27, 8), kalender: kal)
        #expect(gesperrt.contains("darf Mothership den Kalender gerade nicht lesen") && !gesperrt.contains("Termine der nächsten sieben Tage"))
        // S-034: mit „Im Internet suchen“ bekommt er die Fundstellen; ohne Erlaubnis keine, auch wenn welche da wären.
        var mitNetz = daten
        mitNetz.fundstellen = [Fundstelle(titel: "Kölner Dom", auszug: "Eine Kathedrale.",
                                          quelle: Quelle(titel: "Kölner Dom", adresse: URL(string: "https://de.wikipedia.org/wiki/K")!))]
        agent.rechte = []
        #expect(!Agentenkontext.anweisungen(agent, daten: mitNetz, jetzt: um(27, 8), kalender: kal).contains("Kathedrale"))
        agent.rechte = [.internet]
        #expect(Agentenkontext.anweisungen(agent, daten: mitNetz, jetzt: um(27, 8), kalender: kal).contains("[1] Kölner Dom:\nEine Kathedrale."))
        #expect(!Agentenkontext.anweisungen(agent, daten: mitNetz, jetzt: um(27, 8), kalender: kal).contains("nur mit den folgenden Auszügen"))
        mitNetz.ohneZugriff = [.internet]
        #expect(Agentenkontext.anweisungen(agent, daten: mitNetz, jetzt: um(27, 8), kalender: kal).contains("nicht erlaubt"))
        // Das Datum kennt jeder Agent, auch ohne Erlaubnisse.
        #expect(leer.contains("Heute ist Freitag 2026-11-27."))
    }

    @Test("S-030 Ein Agent läuft, wann er soll: von Hand nie von selbst, täglich einmal nach der Uhrzeit, beim Start einmal")
    func wann() {
        let taeglich = Agent(name: "Morgen", auftrag: "x", start: .taeglich(stunde: 7, minute: 30))
        #expect(!Agentenpruefung.faellig(taeglich, zuletzt: nil, jetzt: um(27, 7, 0), kalender: kal))
        #expect(Agentenpruefung.faellig(taeglich, zuletzt: nil, jetzt: um(27, 7, 30), kalender: kal))
        #expect(!Agentenpruefung.faellig(taeglich, zuletzt: um(27, 7, 31), jetzt: um(27, 12), kalender: kal))
        #expect(Agentenpruefung.faellig(taeglich, zuletzt: um(26, 7, 31), jetzt: um(27, 9), kalender: kal))
        let vonHand = Agent(name: "Hand", auftrag: "x", start: .vonHand)
        #expect(!Agentenpruefung.faellig(vonHand, zuletzt: nil, jetzt: um(27, 9), kalender: kal))
        // Wurde „täglich“ erst nach der Uhrzeit eingestellt, zählt heute als erledigt (sonst liefe er sofort, halb getippt).
        #expect(!Agentenpruefung.faellig(taeglich, zuletzt: nil, geplantAb: um(27, 9), jetzt: um(27, 9, 5), kalender: kal))
        #expect(Agentenpruefung.faellig(taeglich, zuletzt: nil, geplantAb: um(27, 9), jetzt: um(28, 7, 31), kalender: kal))
        // Uhr zurückgestellt: ein Lauf „in der Zukunft“ hält den Agenten nicht auf.
        #expect(Agentenpruefung.faellig(taeglich, zuletzt: um(28, 7, 31), jetzt: um(27, 9), kalender: kal))
        // Sommerzeit: 02:30 gibt es am 29. März 2026 nicht; der Agent läuft trotzdem (ab 03:00).
        let nachts = Agent(name: "Nachts", auftrag: "x", start: .taeglich(stunde: 2, minute: 30))
        let maerz = kal.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 9))!
        #expect(Agentenpruefung.faellig(nachts, zuletzt: nil, jetzt: maerz, kalender: kal))
        let start = Agent(name: "Start", auftrag: "x", start: .beimStart)
        #expect(Agentenpruefung.beimStart(start) && !Agentenpruefung.beimStart(taeglich))
        #expect(!Agentenpruefung.faellig(start, zuletzt: nil, jetzt: um(27, 9), kalender: kal))
        // Ein ausgeschalteter Agent läuft nie von selbst.
        var aus = taeglich
        aus.an = false
        #expect(!Agentenpruefung.faellig(aus, zuletzt: nil, jetzt: um(27, 9), kalender: kal) && !Agentenpruefung.beimStart(aus))
    }

    @Test("S-030 Gespeicherte Agenten laden weiter, auch wenn Felder fehlen; ohne Namen oder Auftrag kein Agent")
    func laden() throws {
        let alt = #"[{"id":"7F0C3E52-3D51-4C1B-9A1B-2B3C4D5E6F70","name":"Alt","auftrag":"Hallo"},{"name":"kaputt"}]"#
        let liste = try JSONDecoder().decode(Agentenliste.self, from: Data(alt.utf8))
        #expect(liste.agenten.count == 1 && liste.agenten[0].start == .vonHand && liste.agenten[0].rechte.isEmpty && liste.agenten[0].an)
        #expect(Agentenpruefung.fehlt(Agent(name: " ", auftrag: "x")) == "Gib dem Agenten einen Namen.")
        #expect(Agentenpruefung.fehlt(Agent(name: "A", auftrag: "")) == "Sag dem Agenten in Worten, was er tun soll.")
        #expect(Agentenpruefung.fehlt(Agent(name: "A", auftrag: "B")) == nil)
    }

    @Test func `altes JSON ohne Beobachtung liest sich`() throws {
        let json = #"[{"name":"A","auftrag":"x","rechte":["termine"]}]"#
        let liste = try JSONDecoder().decode(Agentenliste.self, from: Data(json.utf8))
        #expect(liste.agenten.count == 1)
        #expect(liste.agenten[0].beobachtung == nil)
    }

    @Test func `Beobachtung übersteht Speichern und Lesen`() throws {
        var a = Agent(name: "A", auftrag: "x", rechte: [.quellen])
        a.beobachtung = Beobachtung(quellen: [Quellrepo(name: "o/r", pullRequests: true)], projekt: "p/q", schwerpunkt: "s", liste: "L")
        let neu = try JSONDecoder().decode(Agent.self, from: JSONEncoder().encode(a))
        #expect(neu == a)
        #expect(neu.beobachtung?.quellen.first?.name == "o/r")
    }

    @Test func `Vorlage der Beobachtung`() {
        let v = Beobachtung.vorlage
        #expect(v.quellen.map(\.name) == ["Lint-Free-Technology/uix", "home-assistant/frontend", "home-assistant/core"])
        #expect(v.quellen.map(\.pullRequests) == [true, true, false])
        #expect(v.projekt == "Piranha1605/glaswerk-styler")
        #expect(v.schwerpunkt == "custom_components/glaswerk")
        #expect(v.liste == "HATS")
    }

    @Test func `Recht Quellen hat einen Namen`() {
        #expect(!Agentenrecht.quellen.name.isEmpty)
    }
}
