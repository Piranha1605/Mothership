import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-078 Graph")
struct WikigraphTests {
    static let texte = [
        "wiki/systeme/router.md": "---\ntitle: Router\n---\nSiehe [[nas]] und [[fritzbox]] und [[fehlt]] und ![[router.png]].",
        "wiki/systeme/nas.md": "---\ntitle: NAS\n---\nZurück zum [[router]], noch einmal [[router|hier]].",
        "wiki/systeme/netz/fritzbox.md": "---\ntitle: FRITZ!Box\n---\nOhne Links.",
        "wiki/next/plan.md": "---\ntitle: Plan\n---\nDer [[nas]].",
        "wiki/next/allein.md": "---\ntitle: Allein\n---\nNichts.",
    ]
    static let wiki = Wiki(themen: [WikiThema(ordner: "systeme", titel: "Systeme"), WikiThema(ordner: "next", titel: "neXt")],
                           dateien: (texte.keys + ["wiki/systeme/router.png"]).sorted(), texte: texte)

    @Test func `S-078 Knoten und Kanten, tote Links und Bilder keine Kante, jede Verbindung einmal`() {
        let graph = Wikigraph.bauen(Self.wiki)
        #expect(graph.knoten.map(\.pfad) == Self.wiki.seiten)
        #expect(Set(graph.kanten.map { [$0.von, $0.nach].sorted().joined(separator: "→") }) == [
            "wiki/systeme/nas.md→wiki/systeme/router.md",
            "wiki/systeme/netz/fritzbox.md→wiki/systeme/router.md",
            "wiki/next/plan.md→wiki/systeme/nas.md",
        ])
        #expect(graph.kanten.count == 3)
        let router = graph.knoten.first { $0.pfad == "wiki/systeme/router.md" }
        #expect(router?.grad == 2 && router?.thema == "systeme" && router?.titel == "Router")
        #expect(graph.knoten.first { $0.pfad == "wiki/systeme/netz/fritzbox.md" }?.thema == "systeme")
        #expect(graph.knoten.first { $0.pfad == "wiki/next/allein.md" }?.grad == 0)
    }

    @Test func `S-078 Umgebung mit Tiefe 1: die Seite und ihre direkten Nachbarn`() {
        let umgebung = Wikigraph.bauen(Self.wiki).umgebung(von: "wiki/systeme/nas.md")
        #expect(Set(umgebung.knoten.map(\.pfad)) == ["wiki/systeme/nas.md", "wiki/systeme/router.md", "wiki/next/plan.md"])
        // Nur Kanten zwischen gezeigten Knoten.
        #expect(umgebung.kanten.count == 2)
    }

    @Test func `S-078 die Anordnung kommt zur Ruhe und bleibt gleich`() {
        let graph = Wikigraph.bauen(Self.wiki)
        var anordnung = Kraftlayout(graph: graph, groesse: 400)
        var schritte = 0
        while anordnung.schritt() > 0.5, schritte < 2_000 { schritte += 1 }
        #expect(schritte < 2_000)
        // Verbundene Knoten liegen näher beieinander als der allein stehende am Rest.
        let p = anordnung.positionen
        func abstand(_ a: String, _ b: String) -> Double { hypot(p[a]!.x - p[b]!.x, p[a]!.y - p[b]!.y) }
        #expect(abstand("wiki/systeme/router.md", "wiki/systeme/nas.md") < abstand("wiki/systeme/router.md", "wiki/next/allein.md"))
        // Dieselbe Eingabe, dieselbe Anordnung (kein Zufall).
        var zweite = Kraftlayout(graph: graph, groesse: 400)
        for _ in 0...schritte { _ = zweite.schritt() }
        #expect(abs(zweite.positionen["wiki/next/plan.md"]!.x - p["wiki/next/plan.md"]!.x) < 1)
    }

    // Feintuning 2: die Schalter aus neXt.
    static let texte2: [String: String] = [
        "wiki/systeme/router.md": "---\ntitle: Router\ntype: entity\n---\nSiehe [[nas]], ![[router.png]], [[fehlt]] und `raw/notiz.md`.",
        "wiki/systeme/nas.md": "---\ntitle: NAS\ntype: concept\n---\nZum [[router]].",
        "raw/notiz.md": "Rohtext ohne Links.",
        "journal/2026.md": "Tagebuch, siehe [[router]].",
        "journal/allein.md": "Nichts.",
        "index.md": "- [[router]]",
    ]
    static let wiki2 = Wiki(themen: [WikiThema(ordner: "systeme", titel: "Systeme")],
                            dateien: (texte2.keys + ["wiki/systeme/router.png"]).sorted(), texte: texte2)

    @Test func `Feintuning 2 Nur Wiki, Bereiche nach type und Eingang`() {
        let g = Wikigraph.bauen(Self.wiki2)
        #expect(Set(g.knoten.map(\.pfad)) == ["wiki/systeme/router.md", "wiki/systeme/nas.md", "raw/notiz.md", "index.md"])
        #expect(g.knoten.first { $0.pfad == "raw/notiz.md" }?.bereich == .eingang)
        #expect(g.knoten.first { $0.pfad == "wiki/systeme/router.md" }?.bereich == .entitaeten)
        #expect(g.knoten.first { $0.pfad == "wiki/systeme/nas.md" }?.bereich == .konzepte)
        let alles = Wikigraph.bauen(Self.wiki2, .init(nurWiki: false))
        #expect(alles.knoten.contains { $0.pfad == "journal/2026.md" } && alles.knoten.contains { $0.pfad == "journal/allein.md" })
    }

    @Test func `Feintuning 2 Brücke über einen Pfad in Backticks, gestrichelt, nur wenn eingeschaltet`() {
        let mit = Wikigraph.bauen(Self.wiki2)
        #expect(mit.kanten.contains(.init(von: "raw/notiz.md", nach: "wiki/systeme/router.md", verweis: true)))
        let ohne = Wikigraph.bauen(Self.wiki2, .init(bruecken: false))
        #expect(!ohne.kanten.contains { $0.verweis })
    }

    @Test func `Feintuning 2 Anhänge und Links ohne Ziel als eigene Punkte`() {
        let g = Wikigraph.bauen(Self.wiki2, .init(anhaenge: true, toteLinks: true))
        let bild = g.knoten.first { $0.pfad == "wiki/systeme/router.png" }
        #expect(bild != nil && bild?.istSeite == false)
        let tot = g.knoten.first { $0.istTot }
        #expect(tot?.titel == "fehlt" && tot?.pfad == "tot:fehlt")
        #expect(g.kanten.contains { $0.nach == "wiki/systeme/router.png" || $0.von == "wiki/systeme/router.png" })
    }

    @Test func `Feintuning 2 Seiten ohne Links ausblenden, Ordner ausblenden`() {
        let g = Wikigraph.bauen(Self.wiki2, .init(nurWiki: false, waisen: false))
        #expect(!g.knoten.contains { $0.pfad == "journal/allein.md" })
        let ohne = Wikigraph.bauen(Self.wiki2, .init(nurWiki: false, ohne: ["journal"]))
        #expect(!ohne.knoten.contains { $0.pfad.hasPrefix("journal/") })
    }

    @Test func `Feintuning 2 Inseln nach Ordnern, die größte Gruppe ist keine Insel`() {
        let g = Wikigraph.bauen(Self.wiki2, .init(nurWiki: false, bruecken: false))
        let inseln = g.inseln()
        // Router, NAS, index und journal/2026 hängen zusammen; raw/notiz und journal/allein stehen allein.
        #expect(Set(inseln.map(\.ordner)) == ["raw", "journal"])
        #expect(inseln.first { $0.ordner == "journal" }?.pfade == ["journal/allein.md"])
        let mitBruecke = Wikigraph.bauen(Self.wiki2, .init(nurWiki: false)).inseln()
        #expect(mitBruecke.first { $0.ordner == "raw" }?.ueberbrueckt == true)
    }
}
