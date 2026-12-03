import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-070 Änderungen von außen")
struct WikiwacheTests {
    @Test func `S-070 Konfliktfassungen von Syncthing sind keine Seiten, die Seite kennt sie`() {
        let dateien = ["wiki/systeme/router.md", "wiki/systeme/router.sync-conflict-20261201-101500-ABCDEFG.md",
                       "wiki/systeme/router-alt.md", "wiki/next/router.sync-conflict-20261130-090000-XYZ.md"]
        #expect(Syncthing.istKonfliktfassung("wiki/systeme/router.sync-conflict-20261201-101500-ABCDEFG.md"))
        #expect(!Syncthing.istKonfliktfassung("wiki/systeme/router.md"))
        #expect(Syncthing.konfliktfassungen(von: "wiki/systeme/router.md", dateien: dateien)
                == ["wiki/systeme/router.sync-conflict-20261201-101500-ABCDEFG.md"])
        #expect(Syncthing.konfliktfassungen(von: "wiki/systeme/router-alt.md", dateien: dateien).isEmpty)
        let texte = Dictionary(uniqueKeysWithValues: dateien.map { ($0, "x") })
        #expect(Wiki(themen: [], dateien: dateien, texte: texte).seiten == ["wiki/systeme/router-alt.md", "wiki/systeme/router.md"])
    }
}
