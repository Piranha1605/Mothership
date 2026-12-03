import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-023 KI")
struct KITests {
    @Test("S-023 Ohne verfügbare KI meldet Mothership den Zustand „nicht verfügbar“ mit Grund")
    func zustand() {
        let an = KIEinstellungen()
        #expect(KIPruefung.zustand(an, apple: .verfuegbar) == .bereit)
        #expect(KIPruefung.zustand(an, apple: .geraetUngeeignet) == .nichtVerfuegbar(.macUngeeignet))
        #expect(KIPruefung.zustand(an, apple: .appleIntelligenceAus) == .nichtVerfuegbar(.appleIntelligenceAus))
        #expect(KIPruefung.zustand(an, apple: .modellNichtBereit) == .nichtVerfuegbar(.modellLaedt))
        #expect(KIPruefung.zustand(an, apple: .anderer) == .nichtVerfuegbar(.unbekannt))
        var aus = KIEinstellungen()
        aus.an = false
        #expect(KIPruefung.zustand(aus, apple: .verfuegbar) == .nichtVerfuegbar(.ausgeschaltet))
        #expect(KIPruefung.satz(.nichtVerfuegbar(.macUngeeignet))
                == "Dieser Mac kann die Apple-KI nicht ausführen. Alles andere in Mothership geht wie immer.")
        #expect(KIPruefung.satz(.bereit) == "Die Apple-KI ist bereit. Sie läuft auf diesem Mac, nichts geht ins Internet.")
    }

    @Test("S-023 Gespeicherte Einstellungen laden weiter, auch wenn Felder fehlen")
    func laden() throws {
        let alt = try JSONDecoder().decode(KIEinstellungen.self, from: Data(#"{"an":false}"#.utf8))
        #expect(alt.an == false && alt.quelle == .apple && alt.speichergrenzeGB == 8 && alt.sprache == .automatisch)
        // Ein Wert falscher Art kippt nicht alles; eine Grenze außerhalb der Auswahl wird zur nächsten.
        let schief = try JSONDecoder().decode(KIEinstellungen.self, from: Data(#"{"an":"ja","speichergrenzeGB":12,"sprache":"klingonisch"}"#.utf8))
        // 12 liegt gleich weit von 8 und 16: die kleinere Grenze gilt.
        #expect(schief.an == true && schief.speichergrenzeGB == 8)
        #expect(schief.sprache == .automatisch)
    }

    @Test("S-037 Die Antwortsprache folgt ohne eigene Wahl dem Mac; was vor 1.4 gespeichert war, hält sie nicht fest")
    func antwortsprache() throws {
        let vorher = try JSONDecoder().decode(KIEinstellungen.self, from: Data(#"{"an":true,"sprache":"deutsch"}"#.utf8))
        #expect(vorher.sprache == .automatisch && vorher.sprache.wirksam == .deutsch)
        let gewaehlt = try JSONDecoder().decode(KIEinstellungen.self, from: Data(#"{"antwortsprache":"englisch"}"#.utf8))
        #expect(gewaehlt.sprache == .englisch && gewaehlt.sprache.wirksam == .englisch)
        let wieder = try JSONDecoder().decode(KIEinstellungen.self, from: JSONEncoder().encode(gewaehlt))
        #expect(wieder.sprache == .englisch)
    }
}
