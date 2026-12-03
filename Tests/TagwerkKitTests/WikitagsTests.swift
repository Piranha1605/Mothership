import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-076 Tags")
struct WikitagsTests {
    static func seite(_ titel: String, _ tags: String) -> String { "---\ntitle: \(titel)\ntags: [\(tags)]\n---\nText\n" }
    static let texte = [
        "wiki/systeme/netz/fritzbox.md": seite("FRITZ!Box", "systeme, netz, router"),
        "wiki/systeme/router.md": seite("Router", "systeme, Router, flur"),
        "wiki/systeme/nas.md": seite("NAS", "systeme, backup"),
        "wiki/next/plan.md": seite("Plan", "next, Backup, plan"),
        "wiki/next/ohne.md": "Kein Kopf\n",
    ]
    static let wiki = Wiki(themen: [WikiThema(ordner: "systeme", titel: "Systeme"), WikiThema(ordner: "next", titel: "neXt")],
                           dateien: texte.keys.sorted(), texte: texte)

    @Test func `S-076 Tags gesammelt und gezählt, Thema-Tags (Ordner der Seite) nicht doppelt`() {
        let tags = Wikitags.alle(Self.wiki)
        // „systeme“, „netz“, „next“ wiederholen nur den Ordner; Groß/klein zählt als ein Tag (die häufigere Schreibweise gewinnt).
        #expect(tags.map(\.name) == ["backup", "flur", "plan", "router"])
        #expect(tags.map(\.anzahl) == [2, 1, 1, 2])
        #expect(Wikitags.istThema("Netz", pfad: "wiki/systeme/netz/fritzbox.md"))
        #expect(!Wikitags.istThema("router", pfad: "wiki/systeme/netz/fritzbox.md"))
        #expect(Wikitags.istThema("Geräte", pfad: "wiki/geraete/router.md"))
    }

    @Test func `S-076 ein Tag zeigt genau seine Seiten, in ihren Themen`() {
        let gruppen = Wikiliste.gruppen(Self.wiki, tag: "BACKUP")
        #expect(gruppen.flatMap(\.eintraege).map(\.titel) == ["NAS", "Plan"])
        #expect(gruppen.map { $0.thema?.ordner } == ["systeme", "next"])
        #expect(Wikiliste.gruppen(Self.wiki, filter: "fri", tag: "router").flatMap(\.eintraege).map(\.titel) == ["FRITZ!Box"])
        #expect(Wikiliste.gruppen(Self.wiki, tag: "gibt-es-nicht").isEmpty)
    }
}
