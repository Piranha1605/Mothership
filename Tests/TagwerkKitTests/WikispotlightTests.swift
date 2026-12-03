import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-083 Wiki-Seiten in Spotlight")
struct WikispotlightTests {
    static let ordner = "/Users/x/neXt"

    static func seite(_ pfad: String, _ titel: String, tags: [String] = [], text: String) -> WikiSuchseite {
        WikiSuchseite(pfad: pfad, titel: titel, tags: tags, text: text)
    }

    @Test func `S-083 nur Wiki-Seiten, lesbarer Text, Kennung mit Ordner`() {
        let seiten = [
            Self.seite("wiki/systeme/router.md", "Router im Flur", tags: ["netzwerk"],
                       text: "---\ntitle: Router im Flur\ntags: [netzwerk, systeme]\n---\n\n# Router im Flur\n\nSiehe [[nas-im-keller|das NAS]] und **Kabel**.\n"),
            Self.seite("raw/handbuch.md", "Handbuch", text: "# Handbuch\n"),
            Self.seite("files/privat/geheim.md", "Geheim", text: "geheim"),
            Self.seite("wiki/.versteckt/x.md", "X", text: "x"),
        ]
        let eintraege = Wikispotlight.eintraege(ordner: Self.ordner, seiten: seiten)
        #expect(eintraege.map(\.pfad) == ["wiki/systeme/router.md"])
        let router = eintraege[0]
        #expect(router.id == Self.ordner + "|wiki/systeme/router.md" && router.titel == "Router im Flur" && router.tags == ["netzwerk"])
        #expect(!router.text.contains("title:") && router.text.contains("Siehe das NAS und Kabel."))
        #expect(router.beschreibung == "Siehe das NAS und Kabel.")
    }

    @Test func `S-083 Pfad aus der Kennung nur für dieses Wiki und nur Wiki-Seiten`() {
        #expect(Wikispotlight.pfad(aus: Self.ordner + "|wiki/a.md", ordner: Self.ordner) == "wiki/a.md")
        #expect(Wikispotlight.pfad(aus: "/anderes|wiki/a.md", ordner: Self.ordner) == nil)
        #expect(Wikispotlight.pfad(aus: Self.ordner + "|files/privat/a.md", ordner: Self.ordner) == nil)
        #expect(Wikispotlight.pfad(aus: Self.ordner + "|wiki/../files/privat/a.md", ordner: Self.ordner) == nil)
    }

    @Test func `S-083 Abgleich: neu, geändert, weg, unverändert bleibt und wird nicht neu aufbereitet`() {
        let a = Spotlightseite(pfad: "wiki/a.md", titel: "A", text: "eins")
        let b = Spotlightseite(pfad: "wiki/b.md", titel: "B", text: "zwei")
        let bNeu = Spotlightseite(pfad: "wiki/b.md", titel: "B", text: "drei")
        let erst = Wikispotlight.plan([a, b], ordner: Self.ordner, bisher: [:])
        #expect(erst.eintragen.map(\.pfad) == ["wiki/a.md", "wiki/b.md"] && erst.entfernen.isEmpty && erst.stand.count == 2)
        let bisher = erst.stand.merging(["alt|wiki/c.md": 1]) { a, _ in a }
        let plan = Wikispotlight.plan([a, bNeu, Spotlightseite(pfad: "raw/x.md", titel: "X", text: "x")], ordner: Self.ordner, bisher: bisher)
        #expect(plan.eintragen.map(\.pfad) == ["wiki/b.md"])
        #expect(plan.entfernen == ["alt|wiki/c.md"])
        #expect(plan.stand.count == 2)
    }
}
