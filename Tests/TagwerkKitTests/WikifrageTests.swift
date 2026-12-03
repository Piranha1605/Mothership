import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-092 Wiki fragen")
struct WikifrageTests {
    static func seite(_ pfad: String, _ titel: String, tags: [String] = [], _ text: String) -> WikiSuchseite {
        WikiSuchseite(pfad: pfad, titel: titel, tags: tags, text: text)
    }
    static let seiten = [
        seite("wiki/systeme/router-im-flur.md", "Router im Flur", "# Router im Flur\n\nDer Router hängt im Flur.\n"),
        seite("wiki/systeme/nas.md", "NAS", tags: ["backup"], "# NAS\n\nSichert die Macs über den Router.\n"),
        seite("wiki/kueche/pizza.md", "Pizza", "# Pizza\n\nTeig 24 Stunden gehen lassen.\n"),
    ]

    @Test func `S-092 die passenden Seiten zuerst; Füllwörter zählen nicht; ohne Treffer nichts`() {
        #expect(Wikifrage.woerter("Wo steht der Router?") == ["router"])
        let treffer = Wikifrage.seiten(fuer: "Wo steht der Router?", seiten: Self.seiten).map(\.pfad)
        #expect(treffer == ["wiki/systeme/router-im-flur.md", "wiki/systeme/nas.md"])
        #expect(Wikifrage.seiten(fuer: "Welches Backup?", seiten: Self.seiten).first?.pfad == "wiki/systeme/nas.md")
        #expect(Wikifrage.seiten(fuer: "Wie ist das?", seiten: Self.seiten).isEmpty)
        #expect(Wikifrage.seiten(fuer: "Router", seiten: Self.seiten, hoechstens: 1).count == 1)
    }

    @Test func `S-092 Grenze für die Länge: lange Seiten gekürzt, alles zusammen unter der Grenze`() {
        let lang = (1...5).map { (pfad: "wiki/x/s\($0).md", text: String(repeating: "Wort ", count: 2_000)) }
        let anweisungen = Wikifrage.anweisungen(index: "# Index", seiten: lang)
        #expect(anweisungen.count < Wikifrage.grenze + 5_500)
        #expect(anweisungen.contains("=== SEITE [[s1]]") && anweisungen.contains("[[dateiname]]") && anweisungen.contains("nicht im Wiki"))
        #expect(!anweisungen.contains("=== SEITE [[s5]]"))
    }

    @Test func `S-092 Belege aus der Antwort, Links klickbar, nur Seiten, die es gibt`() throws {
        let dateien = ["wiki/systeme/fritzbox-6490-cable.md", "wiki/systeme/nas.md", "index.md"]
        let antwort = "Der Router ist eine [[fritzbox-6490-cable|FRITZ!Box]], siehe auch [[nas]] und [[gibt-es-nicht]]. Nochmal [[nas]]."
        #expect(Wikifrage.belege(antwort, dateien: dateien) == ["wiki/systeme/fritzbox-6490-cable.md", "wiki/systeme/nas.md"])
        let md = Wikifrage.markdown(antwort, dateien: dateien)
        #expect(md == "Der Router ist eine [FRITZ!Box](mothership-wiki:fritzbox-6490-cable), siehe auch [nas](mothership-wiki:nas) und gibt-es-nicht. Nochmal [nas](mothership-wiki:nas).")
        #expect(Wikifrage.markdown("Siehe [[nas]].", dateien: dateien, titel: ["wiki/systeme/nas.md": "NAS im Keller"])
                == "Siehe [NAS im Keller](mothership-wiki:nas).")
        #expect(Wikifrage.name(aus: try #require(URL(string: "mothership-wiki:fritzbox-6490-cable"))) == "fritzbox-6490-cable")
        #expect(Wikifrage.name(aus: try #require(URL(string: "https://example.com"))) == nil)
    }

    @Test func `S-092 Als Seite sichern: Analyse im gewählten Thema, Belege, Inhaltsverzeichnis, Log query`() throws {
        let v = try #require(Wikifrage.vorschlag(frage: "Wo hängt der Router?", antwort: "Im Flur, siehe [[router-im-flur]].",
                                                 thema: "systeme", lage: WikiingestTests.lage, heute: "2026-12-02"))
        let seite = try #require(v.aenderungen.first { $0.pfad == "wiki/systeme/wo-haengt-der-router.md" })
        #expect(seite.vorher == nil && seite.nachher.contains("type: analysis") && seite.nachher.contains("title: \"Wo hängt der Router\"")
                && seite.nachher.contains("- [[router-im-flur]]") && seite.nachher.contains("Frage: Wo hängt der Router?"))
        #expect(v.aenderungen.contains { $0.pfad == "index.md" && $0.nachher.contains("[[wo-haengt-der-router]]") })
        #expect(v.log?.hasPrefix("## [2026-12-02] query | Wo hängt der Router") == true)
        let funde = Wikipruefung.pruefen(dateien: WikiingestTests.lage.dateien + [seite.pfad],
                                         texte: WikiingestTests.lage.texte.merging(Dictionary(uniqueKeysWithValues: v.aenderungen.map { ($0.pfad, $0.nachher) })) { $1 },
                                         stamm: WikiingestTests.lage.stamm, agents: WikiingestTests.agents).funde
        #expect(!funde.contains { $0.pfad == seite.pfad && $0.art != .keinEingehenderLink }, "\(funde)")
        #expect(Wikifrage.vorschlag(frage: "x", antwort: "  ", thema: "systeme", lage: WikiingestTests.lage, heute: "x") == nil)
    }
}
