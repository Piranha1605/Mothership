import Foundation
import Testing
@testable import TagwerkKit

@MainActor
@Suite("S-002 Speicher-Adapter")
struct SpeicherTests {
    let tag = Date(timeIntervalSince1970: 1_764_144_000) // 26.11.2025, 08:00 UTC

    @Test("S-002 Der Test-Adapter liefert Termine im Zeitraum und Aufgaben")
    func liefert() async throws {
        let drin = Termin(titel: "Teamrunde", beginn: tag, ende: tag.addingTimeInterval(3600))
        let draussen = Termin(titel: "Urlaub", beginn: tag.addingTimeInterval(40 * 86_400),
                              ende: tag.addingTimeInterval(41 * 86_400))
        let aufgabe = Aufgabe(titel: "Angebot schicken", dringlichkeit: .hoch)
        let speicher = TestSpeicher(termine: [drin, draussen], aufgaben: [aufgabe])
        let termine = try speicher.termine(von: tag.addingTimeInterval(-86_400), bis: tag.addingTimeInterval(86_400))
        #expect(termine.map(\.titel) == ["Teamrunde"])
        #expect(try await speicher.aufgaben().map(\.titel) == ["Angebot schicken"])
    }
}

extension SpeicherTests {
    @Test("S-002 Der Test-Adapter nimmt Änderungen an")
    func nimmtAenderungenAn() async throws {
        var termin = Termin(titel: "Teamrunde", beginn: tag, ende: tag.addingTimeInterval(3600))
        var aufgabe = Aufgabe(titel: "Angebot schicken")
        let speicher = TestSpeicher(termine: [termin], aufgaben: [aufgabe])
        termin.titel = "Teamrunde mit Anna"
        aufgabe.erledigt = true
        try speicher.sichern(termin)
        try speicher.sichern(aufgabe)
        let neu = Aufgabe(titel: "Rechnung prüfen")
        try speicher.sichern(neu, neu: true)
        #expect(try speicher.termine(von: tag, bis: tag.addingTimeInterval(7200)).map(\.titel) == ["Teamrunde mit Anna"])
        #expect(try await speicher.aufgaben().map(\.erledigt) == [true, false])
    }
}

extension SpeicherTests {
    @Test("S-002 Kein Zugriff wird als eigener Zustand gemeldet")
    func keinZugriff() async throws {
        let speicher = TestSpeicher(termine: [Termin(titel: "Teamrunde", beginn: tag, ende: tag)],
                                    zugriff: .nieGefragt, antwortAufFrage: .abgelehnt)
        #expect(speicher.zugriff(auf: .kalender) == .nieGefragt)
        #expect(await speicher.zugriffErbitten(auf: .kalender) == .abgelehnt)
        #expect(speicher.zugriff(auf: .kalender) == .abgelehnt)
        #expect(throws: SpeicherFehler.keinZugriff(.kalender)) {
            try speicher.termine(von: tag.addingTimeInterval(-60), bis: tag.addingTimeInterval(60))
        }
        await #expect(throws: SpeicherFehler.keinZugriff(.erinnerungen)) { try await speicher.aufgaben() }
    }
}

@Suite("S-002 Dringlichkeit und Priorität")
struct PrioritaetTests {
    @Test("S-002 Apples Priorität wird zur Dringlichkeit", arguments: [
        (0, Dringlichkeit.keine), (1, .hoch), (4, .hoch), (5, .mittel), (6, .niedrig), (9, .niedrig),
    ])
    func ausPrioritaet(_ prioritaet: Int, _ erwartet: Dringlichkeit) {
        #expect(Dringlichkeit(prioritaet: prioritaet) == erwartet)
    }

    @Test("S-002 Eine unveränderte Dringlichkeit behält Apples genaue Priorität")
    func behaeltPrioritaet() {
        #expect(Dringlichkeit.hoch.prioritaet(vorher: 3) == 3)
        #expect(Dringlichkeit.mittel.prioritaet(vorher: 3) == 5)
        #expect(Dringlichkeit.keine.prioritaet(vorher: 7) == 0)
    }
}
