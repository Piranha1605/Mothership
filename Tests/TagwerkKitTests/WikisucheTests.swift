import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-081 Wiki-Seiten in der Suche")
struct WikisucheTests {
    static func seite(_ pfad: String, _ titel: String, tags: [String] = [], _ rumpf: String) -> WikiSuchseite {
        let text = "---\ntitle: \(titel)\ntags: [\(tags.joined(separator: ", "))]\n---\n\n" + rumpf
        return WikiSuchseite(pfad: pfad, titel: titel, tags: tags, text: text)
    }

    static let seiten = [
        seite("wiki/a/router.md", "Router im Flur", tags: ["netzwerk"], "# Router\n\nDie Größe des Gehäuses.\n"),
        seite("wiki/a/groesse.md", "Größe & Maße", "# Größe\n\nTabelle.\n"),
        seite("wiki/a/nas.md", "NAS", tags: ["groessen"], "# NAS\n\nNichts.\n"),
        seite("wiki/b/code.md", "Code", "# Code\n\nText davor.\n\n```\nlet groesse = 3\n```\n"),
        seite("wiki/b/leer.md", "Leer", "# Leer\n\nNichts hier.\n"),
    ]

    @Test func `S-081 Titel vor Tags vor Text, Umlaute und Umschreibung gleich, Code zählt`() {
        let treffer = Wikisuche.treffer("groesse", seiten: Self.seiten)
        #expect(treffer.map(\.pfad) == ["wiki/a/groesse.md", "wiki/a/nas.md", "wiki/b/code.md", "wiki/a/router.md"])
        #expect(treffer.map(\.art) == [.titel, .tag, .text, .text])
        #expect(Wikisuche.treffer("GRÖSSE", seiten: Self.seiten).count == 4)
        #expect(Wikisuche.treffer("", seiten: Self.seiten).isEmpty)
    }

    @Test func `S-081 Fundstelle mit Umfeld und der Block zum Springen`() throws {
        let router = try #require(Wikisuche.treffer("gehäuse", seiten: Self.seiten).first)
        #expect(router.stelle == "Die Größe des Gehäuses.")
        // Block 0 ist die Überschrift, Block 1 der Absatz.
        let text = Self.seiten[0].text
        #expect(router.zeile.flatMap { Wikisuche.block($0, in: text) } == 1)
        let code = try #require(Wikisuche.treffer("let groesse", seiten: Self.seiten).first)
        #expect(code.pfad == "wiki/b/code.md" && code.zeile.flatMap { Wikisuche.block($0, in: Self.seiten[3].text) } == 2)
        let tag = try #require(Wikisuche.treffer("netzwerk", seiten: Self.seiten).first)
        #expect(tag.art == .tag && tag.stelle == "netzwerk" && tag.zeile == nil)
        // Thema-Tags (der Ordner der Seite) zählen nicht.
        let imThema = WikiSuchseite(pfad: "wiki/geraete/x.md", titel: "X", tags: ["geraete"], text: "Text")
        #expect(Wikisuche.treffer("geraete", seiten: [imThema]).isEmpty)
        // Links lesen sich als ihr Text, die Markierung findet auch Umschreibungen.
        #expect(Wikisuche.lesbar("Siehe [[router|den Router]] und **[[nas]]**") == "Siehe den Router und nas")
        let fund = Wikisuche.fundstelle("groesse", in: "Größe & Maße")
        #expect(fund.map { String("Größe & Maße"[$0]) } == "Größe")
    }

    @Test func `S-081 die Kopfzeile zählt nur ohne Treffer im Text, ein Treffer dort springt nirgendwohin`() throws {
        var mitQuelle = Self.seite("wiki/c/q.md", "Quelle", "# Q\n\nText.\n")
        mitQuelle = WikiSuchseite(pfad: mitQuelle.pfad, titel: mitQuelle.titel, tags: [],
                                  text: mitQuelle.text.replacingOccurrences(of: "---\n\n", with: "sources: [raw/handbuch.pdf]\n---\n\n"))
        let t = try #require(Wikisuche.treffer("handbuch", seiten: [mitQuelle]).first)
        #expect(t.art == .text && t.zeile == nil)
        // Steht es auch im Text, gewinnt der Text.
        let auchImText = WikiSuchseite(pfad: "wiki/c/q.md", titel: "Quelle", tags: [], text: mitQuelle.text + "\nDas Handbuch liegt im Eingang.\n")
        #expect(Wikisuche.treffer("handbuch", seiten: [auchImText]).first?.stelle == "Das Handbuch liegt im Eingang.")
    }
}
