import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-066 Liste der Seite Wiki")
struct WikilisteTests {
    static func seite(_ titel: String) -> String { "---\ntitle: \"\(titel)\"\ntype: entity\n---\nText\n" }

    static let wiki: Wiki = {
        let texte = [
            "wiki/systeme/router.md": seite("Router im Flur"),
            "wiki/systeme/netz/fritzbox.md": seite("FRITZ!Box 6490 Cable — 192.168.178.1"),
            "wiki/next/plan.md": seite("neXt — Plan"),
            "wiki/next/aenderungen.md": seite("Änderungen am 22.11."),
            "wiki/lose-seite.md": seite("Lose Seite"),
            "wiki/fremd/x.md": "ohne Kopfzeile",
            "index.md": "# Index",
        ]
        let themen = [WikiThema(ordner: "next", titel: "neXt"), WikiThema(ordner: "archiv", titel: "Archiv"),
                      WikiThema(ordner: "systeme", titel: "Systeme und Geräte")]
        return Wiki(themen: themen, dateien: Array(texte.keys).sorted(), texte: texte)
    }()

    @Test func `S-066 Themen in ihrer Reihenfolge, Seiten nach Titel, leere Themen fehlen, Lose am Ende`() {
        let gruppen = Wikiliste.gruppen(Self.wiki)
        #expect(gruppen.map { $0.thema?.titel } == ["neXt", "Systeme und Geräte", nil])
        #expect(gruppen[0].eintraege.map(\.titel) == ["Änderungen am 22.11.", "neXt — Plan"])
        #expect(gruppen[1].eintraege.map(\.titel) == ["FRITZ!Box 6490 Cable — 192.168.178.1", "Router im Flur"])
        #expect(gruppen[1].eintraege.first?.pfad == "wiki/systeme/netz/fritzbox.md")
        // Ohne Kopfzeile gilt der Dateiname als Titel.
        #expect(gruppen[2].eintraege.map(\.titel) == ["Lose Seite", "x"])
    }

    @Test func `S-066 Der Filter sucht im Titel, Groß und klein und Umlaute egal`() {
        #expect(Wikiliste.gruppen(Self.wiki, filter: "fritz").flatMap(\.eintraege).map(\.pfad) == ["wiki/systeme/netz/fritzbox.md"])
        #expect(Wikiliste.gruppen(Self.wiki, filter: "AENDERUNG").flatMap(\.eintraege).map(\.pfad) == ["wiki/next/aenderungen.md"])
        #expect(Wikiliste.gruppen(Self.wiki, filter: "änderung").count == 1)
        #expect(Wikiliste.gruppen(Self.wiki, filter: "gibt es nicht").isEmpty)
        #expect(Wikiliste.gruppen(Self.wiki, filter: "  ").count == 3)
    }

    @Test func `S-066 Ein Wiki-Ordner wird erkannt und im Benutzerordner vorgeschlagen, ohne tiefer zu suchen`() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent("Mothership-Home-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: home) }
        func ordner(_ pfad: String, _ dateien: [String] = []) throws {
            try fm.createDirectory(at: home.appendingPathComponent(pfad), withIntermediateDirectories: true)
            for d in dateien { try "x".write(to: home.appendingPathComponent(pfad).appendingPathComponent(d), atomically: true, encoding: .utf8) }
        }
        try ordner("Dokumente/tief/wiki/wiki", ["AGENTS.md"])
        try ordner("Bilder")
        try ordner("halb/wiki")
        try ordner("Zettel", ["index.md"])
        // Schreibtisch, Dokumente und Downloads schützt macOS mit einer eigenen Frage: dort schaut der Vorschlag nicht nach.
        try ordner("Documents/wiki", ["../AGENTS.md"])
        try ordner("Desktop/wiki", ["../AGENTS.md"])
        #expect(Wikiordner.vorschlag(in: home) == nil)
        try ordner("neXt/wiki/systeme", [])
        try "x".write(to: home.appendingPathComponent("neXt/AGENTS.md"), atomically: true, encoding: .utf8)
        try ordner("zweites/wiki", ["../index.md"])
        #expect(Wikiordner.istWiki(home.appendingPathComponent("neXt")))
        #expect(Wikiordner.istWiki(home.appendingPathComponent("zweites")))
        #expect(!Wikiordner.istWiki(home.appendingPathComponent("halb")))
        #expect(!Wikiordner.istWiki(home.appendingPathComponent("Zettel")))
        #expect(!Wikiordner.istWiki(home.appendingPathComponent("gibt-es-nicht")))
        #expect(Wikiordner.vorschlag(in: home)?.lastPathComponent == "neXt")
    }

    @Test func `S-066 Die Mitte zeigt den Text ohne Kopfzeile`() {
        #expect(Kopfzeile.ohneKopf("---\ntitle: X\n---\n\n# Titel\nText\n") == "# Titel\nText\n")
        #expect(Kopfzeile.ohneKopf("# Ohne\nText") == "# Ohne\nText")
    }
}
