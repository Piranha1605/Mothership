import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-093 Ähnliche Seiten")
struct WikiaehnlichTests {
    static func seite(_ titel: String, _ ordner: String, tags: [String] = [], _ text: String) -> String {
        var s = Wikiseite.neu(titel: titel, art: .entity, ordner: ordner, datum: "2026-11-01", text: "# \(titel)\n\n\(text)\n")
        if !tags.isEmpty { s = Kopfzeile.setzen("tags", "[\(([ordner] + tags).joined(separator: ", "))]", in: s) }
        return s
    }
    static let texte: [String: String] = [
        "index.md": "# Index",
        "wiki/systeme/router-im-flur.md": seite("Router im Flur", "systeme", tags: ["netz"], "Der Router hängt im Flur, das WLAN kommt vom Router. Siehe [[nas]]."),
        "wiki/systeme/fritzbox.md": seite("FRITZ!Box", "systeme", tags: ["netz"], "Die FRITZ!Box ist der Router im Keller und macht das WLAN."),
        "wiki/systeme/nas.md": seite("NAS", "systeme", "Das NAS sichert die Macs über den Router."),
        "wiki/kueche/pizza.md": seite("Pizza", "kueche", "Teig mit Mehl, Wasser und Hefe 24 Stunden gehen lassen, dann backen."),
        "wiki/kueche/brot.md": seite("Brot", "kueche", "Sauerteig mit Mehl und Wasser, lange gehen lassen und heiß backen."),
    ]

    @Test func `S-093 die Router-Seite findet die andere Router-Seite vor Rezepten; schon verlinkte fallen weg`() {
        let index = Wikiaehnlich.index(Self.texte)
        let router = Wikiaehnlich.aehnliche(zu: "wiki/systeme/router-im-flur.md", index: index)
        #expect(router.first == "wiki/systeme/fritzbox.md")
        #expect(!router.contains("wiki/systeme/nas.md"), "schon verlinkt")
        #expect(!router.contains("wiki/kueche/pizza.md") && !router.contains("wiki/kueche/brot.md"), "\(router)")
        // In der Gegenrichtung zählt der Link auch: das NAS schlägt den Router nicht vor.
        #expect(!Wikiaehnlich.aehnliche(zu: "wiki/systeme/nas.md", index: index).contains("wiki/systeme/router-im-flur.md"))
        #expect(Wikiaehnlich.aehnliche(zu: "wiki/kueche/pizza.md", index: index).first == "wiki/kueche/brot.md")
        #expect(Wikiaehnlich.aehnliche(zu: "index.md", index: index).isEmpty)
    }

    @Test func `S-093 Verlinken setzt den Link unter Verwandt`() {
        #expect(Wikiaehnlich.verlinken("# A\n\nText.\n", mit: "b") == "# A\n\nText.\n\n## Verwandt\n\n- [[b]]\n")
        #expect(Wikiaehnlich.verlinken("# A\n\n## Verwandt\n\n- [[c]]\n\n## Danach\n\nx\n", mit: "b")
                == "# A\n\n## Verwandt\n\n- [[c]]\n- [[b]]\n\n## Danach\n\nx\n")
        #expect(Wikiaehnlich.verlinken("# A\n\n## Verwandt\n", mit: "b") == "# A\n\n## Verwandt\n\n- [[b]]\n")
    }
}
