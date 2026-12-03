import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-079 Versionen")
struct WikiversionenTests {
    static let null = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func `S-079 Takt: beim Tippen höchstens eine je zehn Minuten, vor Aktionen und Änderungen von außen immer`() {
        #expect(Wikiversionen.sichern(anlass: .tippen, letzte: nil, jetzt: Self.null))
        #expect(!Wikiversionen.sichern(anlass: .tippen, letzte: Self.null, jetzt: Self.null + 9 * 60))
        #expect(Wikiversionen.sichern(anlass: .tippen, letzte: Self.null, jetzt: Self.null + 10 * 60))
        for anlass in [Wikiversion.Anlass.umbenennen, .zusammenfuehren, .loeschen, .andereFassung, .vonAussen, .wiederherstellen] {
            #expect(Wikiversionen.sichern(anlass: anlass, letzte: Self.null, jetzt: Self.null + 1))
        }
    }

    @Test func `S-079 Aufräumen nach 30 Tagen, Name und Lesen einer Version`() {
        let alt = Wikiversion(datum: Self.null - 31 * 86_400, anlass: .tippen)
        let jung = Wikiversion(datum: Self.null - 29 * 86_400, anlass: .vonAussen)
        #expect(Wikiversionen.abgelaufen([alt, jung], jetzt: Self.null) == [alt])
        let name = jung.dateiname
        #expect(name.hasSuffix(".md") && !name.contains("/") && !name.contains(":"))
        #expect(Wikiversion(dateiname: name) == jung)
        #expect(Wikiversion(dateiname: "kaputt.md") == nil)
        #expect(Wikiversion.Anlass.vonAussen.vonMothership == false && Wikiversion.Anlass.tippen.vonMothership)
    }

    @Test func `S-079 zwei Versionen in derselben Sekunde: die zuletzt gesicherte ist die neueste`() throws {
        let ordner = FileManager.default.temporaryDirectory.appendingPathComponent("versionen-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: ordner) }
        let ablage = Versionsablage(ordner: ordner)
        let pfad = "wiki/a.md"
        ablage.sichern("eins", von: pfad, anlass: .tippen, jetzt: Self.null + 0.2)
        ablage.sichern("zwei", von: pfad, anlass: .wiederherstellen, jetzt: Self.null + 0.6)
        #expect(ablage.liste(pfad).map(\.anlass) == [.wiederherstellen, .tippen])
        // Dieselbe Millisekunde, derselbe Anlass: beide bleiben, die spätere zuerst.
        ablage.sichern("drei", von: pfad, anlass: .umbenennen, jetzt: Self.null + 0.9)
        ablage.sichern("vier", von: pfad, anlass: .umbenennen, jetzt: Self.null + 0.9)
        let liste = ablage.liste(pfad)
        #expect(liste.count == 4 && liste.first.flatMap { ablage.text($0, von: pfad) } == "vier")
        // Namen aus der ersten Fassung (ganze Sekunden) lesen sich weiter.
        #expect(Wikiversion(dateiname: "2026-12-02T10-15-00Z_tippen.md") != nil)
    }

    @Test func `S-079 Unterschied zweier Fassungen zeilenweise`() {
        let alt = "Titel\nZeile eins\nZeile zwei\nEnde"
        let neu = "Titel\nZeile eins geändert\nZeile zwei\nNeu dazu\nEnde"
        let diff = Zeilendiff.vergleichen(alt, neu)
        #expect(diff == [.gleich("Titel"), .weg("Zeile eins"), .neu("Zeile eins geändert"), .gleich("Zeile zwei"),
                         .neu("Neu dazu"), .gleich("Ende")])
        #expect(Zeilendiff.vergleichen("a\nb", "a\nb").allSatisfy { if case .gleich = $0 { true } else { false } })
        #expect(Zeilendiff.vergleichen("", "x") == [.weg(""), .neu("x")])
    }

    @Test func `S-079 Ablage: sichern im Takt, keine doppelte Fassung, umziehen, aufräumen`() throws {
        let ordner = FileManager.default.temporaryDirectory.appendingPathComponent("versionen-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: ordner) }
        let ablage = Versionsablage(ordner: ordner)
        let seite = "wiki/systeme/router.md"
        #expect(ablage.sichern("eins", von: seite, anlass: .tippen, jetzt: Self.null) != nil)
        #expect(ablage.sichern("zwei", von: seite, anlass: .tippen, jetzt: Self.null + 60) == nil)
        #expect(ablage.sichern("zwei", von: seite, anlass: .umbenennen, jetzt: Self.null + 120) != nil)
        // Derselbe Text wie die neueste Version: keine zweite.
        #expect(ablage.sichern("zwei", von: seite, anlass: .vonAussen, jetzt: Self.null + 180) == nil)
        #expect(ablage.liste(seite).map(\.anlass) == [.umbenennen, .tippen])
        // Eine Version vor einer Aktion hält die nächste beim Sichern nicht auf.
        let andere = "wiki/andere.md"
        ablage.sichern("vor dem Umbenennen", von: andere, anlass: .umbenennen, jetzt: Self.null)
        #expect(ablage.sichern("vor dem Tippen", von: andere, anlass: .tippen, jetzt: Self.null + 30) != nil)
        // Von außen geändert, kurz nach dem letzten Sichern: was von außen kam, wird beim nächsten Sichern aufgehoben.
        ablage.sichern("meins", von: andere, anlass: .vonAussen, jetzt: Self.null + 60)
        #expect(ablage.sichern("von Claude Code", von: andere, anlass: .tippen, jetzt: Self.null + 90) != nil)
        #expect(ablage.sichern("noch einmal", von: andere, anlass: .tippen, jetzt: Self.null + 120) == nil)
        #expect(ablage.liste(seite).first.flatMap { ablage.text($0, von: seite) } == "zwei")
        ablage.umziehen([seite: "wiki/netz/router.md"])
        #expect(ablage.liste(seite).isEmpty)
        #expect(ablage.liste("wiki/netz/router.md").count == 2)
        ablage.aufraeumen(jetzt: Self.null + 30 * 86_400 + 100)
        #expect(ablage.liste("wiki/netz/router.md").map(\.anlass) == [.umbenennen])
        ablage.aufraeumen(jetzt: Self.null + 40 * 86_400)
        #expect(!FileManager.default.fileExists(atPath: ordner.appendingPathComponent("wiki/netz").path))
    }
}
