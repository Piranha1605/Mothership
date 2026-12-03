import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-015 Wetter")
struct WetterTests {
    let hamburg = Ort(name: "Hamburg", region: "Hamburg", land: "Deutschland", breite: 53.55073, laenge: 9.99302)
    let abgerufen = Date(timeIntervalSince1970: 1_800_000_000)

    /// Eine gespeicherte Antwort von api.open-meteo.com (gekürzt auf die Felder, die Mothership anfragt).
    let antwort = """
    {"latitude":53.55,"longitude":10.0,"generationtime_ms":0.05,"utc_offset_seconds":3600,"timezone":"Europe/Berlin",
     "current_units":{"time":"iso8601","interval":"seconds","temperature_2m":"°C","weather_code":"wmo code"},
     "current":{"time":"2026-11-27T14:00","interval":900,"temperature_2m":4.3,"weather_code":3},
     "daily_units":{"time":"iso8601","weather_code":"wmo code","temperature_2m_max":"°C","temperature_2m_min":"°C"},
     "daily":{"time":["2026-11-27"],"weather_code":[61],"temperature_2m_max":[6.1],"temperature_2m_min":[-0.6]}}
    """

    @Test("S-015 Eine gespeicherte Antwort von Open-Meteo wird in Temperatur, Höchst, Tiefst und Symbol übersetzt")
    func antwortLesen() throws {
        let wetter = try Wetterdienst.wetter(aus: Data(antwort.utf8), abgerufen: abgerufen)
        #expect(wetter == Wetter(temperatur: 4.3, hoechst: 6.1, tiefst: -0.6, lage: .bewoelkt, abgerufen: abgerufen))
        #expect(Wetterdienst.grad(wetter.temperatur) == "4°")
        #expect(Wetterdienst.grad(wetter.tiefst) == "−1°")
        #expect(Wetterdienst.grad(-0.4) == "0°")
        #expect(wetter.lage.wort == "Bedeckt" && wetter.lage.symbol == "cloud.fill")
        #expect(throws: WetterFehler.unlesbar) { try Wetterdienst.wetter(aus: Data("{}".utf8), abgerufen: abgerufen) }
        let ohneTag = #"{"current":{"temperature_2m":2.0,"weather_code":0},"daily":{"temperature_2m_max":[null],"temperature_2m_min":[]}}"#
        let teil = try Wetterdienst.wetter(aus: Data(ohneTag.utf8), abgerufen: abgerufen)
        #expect(teil.hoechst == 2 && teil.tiefst == 2 && teil.lage.symbol == "sun.max.fill")
    }

    @Test("S-015 Die WMO-Codes werden zu Wetterlagen")
    func lagen() {
        #expect([0, 1, 2, 3, 45, 48, 51, 55, 61, 65, 66, 71, 77, 80, 82, 85, 95, 99, 42].map(Wetterdienst.lage) == [
            .klar, .heiter, .heiter, .bewoelkt, .nebel, .nebel, .niesel, .niesel, .regen, .regen, .regen,
            .schnee, .schnee, .schauer, .schauer, .schnee, .gewitter, .gewitter, .unbekannt,
        ])
    }

    @Test("S-015 Was die Person liest und hört: Beschreibung des Ortes, Protokollzeile, VoiceOver-Satz, veraltet nach 10 Minuten")
    func worte() throws {
        #expect(hamburg.beschreibung == "Hamburg, Deutschland")
        #expect(Ort(name: "Hamburg", region: "New York", land: "Vereinigte Staaten", breite: 42.7, laenge: -78.8).beschreibung
                == "Hamburg, New York, Vereinigte Staaten")
        #expect(hamburg.gesendet == "Ort Hamburg (Lage 53.55, 9.99)")
        let wetter = try Wetterdienst.wetter(aus: Data(antwort.utf8), abgerufen: abgerufen)
        #expect(Wetterdienst.vorlesen(wetter, in: hamburg) == "Wetter in Hamburg: 4 Grad, bedeckt, höchstens 6, mindestens minus 1 Grad")
        #expect(!Wetterdienst.veraltet(wetter, jetzt: abgerufen.addingTimeInterval(599), nach: 600))
        #expect(Wetterdienst.veraltet(wetter, jetzt: abgerufen.addingTimeInterval(601), nach: 600))
        #expect(Wetterdienst.veraltet(nil, jetzt: abgerufen, nach: 600))
    }

    @Test("S-015 Die Ortssuche liest Name, Bundesland, Land und Lage; ohne Treffer leer")
    func ortssuche() throws {
        let treffer = """
        {"results":[{"id":2911298,"name":"Hamburg","latitude":53.55073,"longitude":9.99302,"elevation":6.0,
          "country_code":"DE","country":"Deutschland","admin1":"Hamburg","timezone":"Europe/Berlin"},
         {"id":4321,"name":"Hamburg","latitude":42.71,"longitude":-78.83,"country":"Vereinigte Staaten","admin1":"New York"}],
         "generationtime_ms":0.6}
        """
        let orte = try Wetterdienst.orte(aus: Data(treffer.utf8))
        #expect(orte.first == hamburg)
        #expect(orte.count == 2 && orte[1].region == "New York")
        #expect(try Wetterdienst.orte(aus: Data(#"{"generationtime_ms":0.3}"#.utf8)).isEmpty)
    }

    @Test("S-015 Zum Wetterdienst geht nur der Ort, verschlüsselt")
    func adressen() throws {
        let url = Wetterdienst.vorhersage(hamburg)
        #expect(url.scheme == "https" && url.host() == "api.open-meteo.com")
        let teile = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(teile.first { $0.name == "latitude" }?.value == "53.55")
        #expect(teile.first { $0.name == "longitude" }?.value == "9.99")
        let suche = try #require(Wetterdienst.suche("Bad Tölz"))
        #expect(suche.host() == "geocoding-api.open-meteo.com")
        #expect(URLComponents(url: suche, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "name" }?.value == "Bad Tölz")
        #expect(Wetterdienst.suche("   ") == nil)
    }
}
