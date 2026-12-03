import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-069 Wiki-Seite bearbeiten")
struct WikibearbeitungTests {
    static let seite = "---\ntitle: \"Router\"\ntype: entity\ncreated: 2026-11-20\nupdated: 2026-11-21\ntags: [systeme]\nsources: []\n---\n\n# Router\n\nAlt.\n"

    @Test func `S-069 Sichern setzt updated auf heute und ändert sonst nichts außer dem Text`() {
        let teile = Wikibearbeitung.teilen(Self.seite)
        #expect(teile.kopf + teile.rumpf == Self.seite)
        #expect(teile.rumpf == "\n# Router\n\nAlt.\n")
        let neu = Wikibearbeitung.sichern(original: Self.seite, rumpf: "\n# Router\n\nNeu und länger.\n", datum: "2026-12-01")
        #expect(neu == Self.seite.replacingOccurrences(of: "updated: 2026-11-21", with: "updated: 2026-12-01")
            .replacingOccurrences(of: "Alt.", with: "Neu und länger."))
        // Ohne Kopfzeile: nur der Text; mit Windows-Zeilenenden bleiben sie.
        #expect(Wikibearbeitung.teilen("# Ohne\nText").kopf == "")
        #expect(Wikibearbeitung.sichern(original: "# Ohne\n", rumpf: "# Ohne\nmehr\n", datum: "2026-12-01") == "# Ohne\nmehr\n")
        let crlf = "---\r\ntitle: X\r\nupdated: 2026-11-21\r\n---\r\nText\r\n"
        #expect(Wikibearbeitung.teilen(crlf).rumpf == "Text\r\n")
        #expect(Wikibearbeitung.sichern(original: crlf, rumpf: "Neu\r\n", datum: "2026-12-01")
                == "---\r\ntitle: X\r\nupdated: 2026-12-01\r\n---\r\nNeu\r\n")
        // Neue Zeilen im Editor (`\n`) bekommen in einer Seite mit Windows-Zeilenenden auch `\r\n`.
        #expect(Wikibearbeitung.sichern(original: crlf, rumpf: "Neu\r\nZweite\nDritte\n", datum: "2026-12-01")
                == "---\r\ntitle: X\r\nupdated: 2026-12-01\r\n---\r\nNeu\r\nZweite\r\nDritte\r\n")
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let datum = kalender.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 23, minute: 30))!
        #expect(Wikibearbeitung.heute(datum, kalender: kalender) == "2026-12-01")
    }

    @Test func `S-069 Konflikt erkannt, wenn sich die Datei seit dem Öffnen geändert hat`() {
        #expect(!Wikibearbeitung.konflikt(bekannt: Self.seite, aufPlatte: Self.seite))
        #expect(Wikibearbeitung.konflikt(bekannt: Self.seite, aufPlatte: Self.seite + "Von Claude Code.\n"))
        #expect(Wikibearbeitung.konflikt(bekannt: Self.seite, aufPlatte: nil))
    }

    @Test func `S-069 Nach doppelter eckiger Klammer passende Seiten vorschlagen`() {
        let text = "Siehe [[rou und [[fertig]] und [[" as NSString
        #expect(Wikibearbeitung.offenerLink(text as String, bis: 11)?.eingabe == "rou")
        #expect(Wikibearbeitung.offenerLink(text as String, bis: 11)?.anfang == 8)
        #expect(Wikibearbeitung.offenerLink(text as String, bis: 26) == nil)
        #expect(Wikibearbeitung.offenerLink(text as String, bis: text.length)?.eingabe == "")
        #expect(Wikibearbeitung.offenerLink("Zeile [[ab\nneu", bis: 14) == nil)
        let seiten = [WikiEintrag(pfad: "wiki/systeme/router-im-flur.md", titel: "Router im Flur"),
                      WikiEintrag(pfad: "wiki/systeme/netz/fritzbox.md", titel: "FRITZ!Box 6490 Cable"),
                      WikiEintrag(pfad: "wiki/next/next-ablauf.md", titel: "neXt — Ablauf"),
                      WikiEintrag(pfad: "wiki/vorlagen/groesse-und-masse.md", titel: "Größe & Maße"),
                      WikiEintrag(pfad: "wiki/systeme/nas.md", titel: "NAS hinter dem Router")]
        #expect(Wikibearbeitung.vorschlaege("rou", seiten: seiten).map(\.titel) == ["Router im Flur", "NAS hinter dem Router"])
        #expect(Wikibearbeitung.vorschlaege("GROESSE", seiten: seiten).map(\.titel) == ["Größe & Maße"])
        #expect(Wikibearbeitung.vorschlaege("ablauf", seiten: seiten).map(\.titel) == ["neXt — Ablauf"])
        #expect(Wikibearbeitung.vorschlaege("", seiten: seiten, hoechstens: 2).map(\.titel) == ["FRITZ!Box 6490 Cable", "Größe & Maße"])
    }

    @Test func `S-069 Nach dem Sichern kennt das Wiki den neuen Text ohne neues Lesen`() {
        let wiki = Wiki(themen: [], dateien: ["wiki/a.md", "wiki/b.md"], texte: ["wiki/a.md": "alt [[b]]", "wiki/b.md": "b"])
        let neu = wiki.mitText("wiki/a.md", "neu ohne Link")
        #expect(neu.texte["wiki/a.md"] == "neu ohne Link" && neu.dateien == wiki.dateien)
        #expect(neu.backlinks("wiki/b.md").isEmpty && wiki.backlinks("wiki/b.md") == ["wiki/a.md"])
    }
}
