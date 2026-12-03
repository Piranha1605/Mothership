import Foundation
import Synchronization
import Testing
@testable import TagwerkKit

/// Zählt, was rausgehen würde, und antwortet wie die Wikipedia.
private final class Wiki: Transport {
    private let urls = Mutex<[URL]>([])
    var anzahl: Int { urls.withLock { $0.count } }
    func laden(_ url: URL) async throws -> Data {
        urls.withLock { $0.append(url) }
        return Data(#"{"query":{"pages":[{"title":"Kölner Dom","index":1,"extract":"Der Kölner Dom ist eine Kathedrale.","fullurl":"https://de.wikipedia.org/wiki/K%C3%B6lner_Dom"}]}}"#.utf8)
    }
}

@MainActor
@Suite("S-034 Recherche")
struct RechercheTests {
    @Test("S-034 Ohne Erlaubnis „Recherche“ geht keine Anfrage raus")
    func erlaubnis() async throws {
        let netz = Wiki()
        let url = try #require(Recherche.adresse("Kölner Dom"))
        // Verboten: nichts geht raus.
        let verboten = Internetpforte(transport: netz, erlaubnisse: [.recherche: .verboten])
        await #expect(throws: InternetFehler.nichtErlaubt(.recherche)) { try await verboten.anfrage(url, zweck: .recherche, was: "Suche „Kölner Dom“") }
        // Die Erlaubnis fürs Wetter gilt nicht für die Recherche: die Person wird gefragt, sagt nein, nichts geht raus.
        let nurWetter = Internetpforte(transport: netz, erlaubnisse: [.wetter: .erlaubt])
        nurWetter.fragen = { _ in false }
        await #expect(throws: InternetFehler.nichtErlaubt(.recherche)) { try await nurWetter.anfrage(url, zweck: .recherche, was: "x") }
        #expect(netz.anzahl == 0)
        // Recherche darf nur zur Wikipedia, nicht zum Wetterdienst und umgekehrt.
        let erlaubt = Internetpforte(transport: netz, erlaubnisse: [.recherche: .erlaubt])
        await #expect(throws: InternetFehler.falschesZiel("api.open-meteo.com")) {
            try await erlaubt.anfrage(URL(string: "https://api.open-meteo.com/v1/forecast")!, zweck: .recherche, was: "x")
        }
        let daten = try await erlaubt.anfrage(url, zweck: .recherche, was: "Suche „Kölner Dom“")
        #expect(netz.anzahl == 1 && erlaubt.protokoll.first?.zweck == .recherche)
        let funde = try Recherche.fundstellen(aus: daten)
        #expect(funde.map(\.titel) == ["Kölner Dom"] && funde.first?.quelle.adresse.host() == "de.wikipedia.org")
    }

    @Test("S-034 Aus einer Frage werden Suchbegriffe; die Adresse geht nur an die Wikipedia, mit https")
    func adresse() throws {
        #expect(Recherche.suchbegriffe("Wann wurde der Kölner Dom gebaut?") == "Kölner Dom gebaut")
        #expect(Recherche.suchbegriffe("Was ist das?") == "Was ist das")
        let url = try #require(Recherche.adresse("Kölner Dom"))
        #expect(url.scheme == "https" && url.host() == "de.wikipedia.org" && url.absoluteString.contains("gsrsearch=K%C3%B6lner%20Dom"))
        #expect(Recherche.adresse("  ") == nil)
        // Ein „-“ vorn hieße „ohne“; lange Fragen werden auf wenige Wörter gekürzt.
        #expect(Recherche.suchbegriffe("-Dom Köln") == "Dom Köln")
        #expect(Recherche.suchbegriffe(String(repeating: "Kathedrale Gotik Baujahr Türme ", count: 10)).split(separator: " ").count == Recherche.woerterGrenze)
    }

    @Test("S-034 Die Antwort der Wikipedia wird zu Fundstellen mit Quelle; fremde Adressen und leere Auszüge fallen weg")
    func lesen() throws {
        let json = #"{"query":{"pages":[{"title":"B","index":2,"extract":"Zwei.","fullurl":"https://de.wikipedia.org/wiki/B"},{"title":"A","index":1,"extract":"Eins.","fullurl":"https://de.wikipedia.org/wiki/A"},{"title":"Leer","index":3,"extract":"","fullurl":"https://de.wikipedia.org/wiki/Leer"},{"title":"Fremd","index":4,"extract":"x","fullurl":"https://example.com/x"}]}}"#
        let f = try Recherche.fundstellen(aus: Data(json.utf8))
        #expect(f.map(\.titel) == ["A", "B"])
        #expect(Recherche.anweisungen(f).contains("[1] A:\nEins.") && Recherche.anweisungen(f).contains("[2] B:"))
        #expect(Recherche.ohneKI(f) == "A: Eins.\n\nB: Zwei.")
        #expect(Recherche.ohneKI([]) == "In der Wikipedia steht dazu nichts.")
        #expect(try Recherche.fundstellen(aus: Data(#"{"batchcomplete":true}"#.utf8)).isEmpty)
        // Meldet die Wikipedia ein Problem, ist das ein Fehler, nicht „nichts gefunden“.
        #expect(throws: Recherche.Fehler.suche) { try Recherche.fundstellen(aus: Data(#"{"error":{"code":"toolong"}}"#.utf8)) }
        #expect(Recherche.fuerAgenten(f, fehlgeschlagen: false).hasPrefix("Aus der Wikipedia (für Wissensfragen"))
        #expect(Recherche.fuerAgenten([], fehlgeschlagen: true).contains("nicht erreichbar"))
    }
}
