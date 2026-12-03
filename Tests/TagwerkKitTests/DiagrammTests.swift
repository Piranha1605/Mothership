import CoreGraphics
import Testing
@testable import TagwerkKit

@Suite("S-019 Diagramm")
struct DiagrammTests {
    let beispiel = Diagramm(
        kaesten: [Kasten(id: "k1", text: "Idee"), Kasten(id: "k2", text: "Plan „A“ mit \"Zitat\""), Kasten(id: "k3", text: "Umsetzung")],
        pfeile: [Pfeil(von: "k1", nach: "k2"), Pfeil(von: "k2", nach: "k3"), Pfeil(von: "k1", nach: "k3")])

    @Test("S-019 Kästchen und Pfeile werden in gültigen Mermaid-Text übersetzt und zurück")
    func mermaid() throws {
        let text = Mermaid.text(beispiel)
        #expect(text == """
        flowchart TD
            k1["Idee"]
            k2["Plan „A“ mit #quot;Zitat#quot;"]
            k3["Umsetzung"]
            k1 --> k2
            k2 --> k3
            k1 --> k3
        """)
        #expect(try Mermaid.lesen(text) == beispiel)
        #expect(throws: DiagrammFehler.keinDiagramm) { try Mermaid.lesen("Einkaufsliste") }
        // Mermaid von anderswo: `graph TD`, Leerzeichen, Kommentare; ein Pfeil zu einem unbekannten Kästchen bekommt eins.
        let fremd = try Mermaid.lesen("graph TD\n  %% Kommentar\n  a[\"Start\"]\n  a-->b\n")
        #expect(fremd.kaesten.map(\.id) == ["a", "b"] && fremd.pfeile == [Pfeil(von: "a", nach: "b")])
    }

    @Test("S-019 Mothership ordnet von oben nach unten: jedes Kästchen eine Ebene unter dem tiefsten Vorgänger")
    func anordnen() throws {
        let lage = Diagrammlayout.anordnen(beispiel)
        let zeile = Diagrammlayout.kasten.height + Diagrammlayout.abstand.height
        let k1 = try #require(lage["k1"]), k2 = try #require(lage["k2"]), k3 = try #require(lage["k3"])
        #expect(k1.y == Diagrammlayout.kasten.height / 2)
        #expect(k2.y == k1.y + zeile)
        #expect(k3.y == k1.y + 2 * zeile)
        // Zwei Kästchen in einer Ebene liegen nebeneinander, nicht übereinander.
        var breit = Diagramm(kaesten: [Kasten(id: "a", text: "A"), Kasten(id: "b", text: "B"), Kasten(id: "c", text: "C")],
                             pfeile: [Pfeil(von: "a", nach: "b"), Pfeil(von: "a", nach: "c")])
        var l = Diagrammlayout.anordnen(breit)
        let b = try #require(l["b"]), c = try #require(l["c"])
        #expect(b.y == c.y && b.x < c.x)
        #expect(Diagrammlayout.groesse(breit).width == 2 * Diagrammlayout.kasten.width + Diagrammlayout.abstand.width)
        // Ein Kreis (a → b → a) hängt nicht: Mothership legt ihn trotzdem aus.
        breit.pfeile.append(Pfeil(von: "b", nach: "a"))
        l = Diagrammlayout.anordnen(breit)
        #expect(l.count == 3)
    }

    @Test("S-019 Kästchen hinzufügen verbindet mit dem gewählten; kein Pfeil auf sich selbst, keiner doppelt; das letzte bleibt")
    func bearbeiten() {
        var d = Diagramm.neu()
        let zwei = d.kastenHinzufuegen(text: "Plan", unter: "k1")
        #expect(d.pfeile == [Pfeil(von: "k1", nach: zwei)])
        d.verbinden("k1", zwei)
        d.verbinden(zwei, zwei)
        #expect(d.pfeile.count == 1)
        #expect(d.beschreibung == "Kästchen führt zu Plan")
        d.entfernen(zwei)
        #expect(d.kaesten.count == 1 && d.pfeile.isEmpty)
        d.entfernen("k1")
        #expect(d.kaesten.count == 1)
    }

    @Test("S-019 Text mit Zeilenumbruch, „-->“, „#“ und Anführungszeichen übersteht Mermaid; nie ein Pfeil auf sich selbst")
    func sonderzeichen() throws {
        var d = Diagramm.neu()
        d.umbenennen("k1", "A --> B\nzweite Zeile mit #quot; und \"Zitat\"")
        d.kastenHinzufuegen(text: "  ", unter: "k1")
        let zurueck = try Mermaid.lesen(Mermaid.text(d))
        #expect(zurueck.kaesten.map(\.text) == ["A --> B zweite Zeile mit #quot; und \"Zitat\"", "Kästchen"])
        #expect(zurueck.pfeile == [Pfeil(von: "k1", nach: "k2")])
        #expect(try Mermaid.lesen("flowchart TD\n a[\"A\"]\n a --> a").pfeile.isEmpty)
        #expect(d.moeglicheZiele(von: "k1").isEmpty && d.moeglicheZiele(von: "k2").map(\.id) == ["k1"])
        #expect(d.beschreibung(von: "k2") == "Kästchen")
    }

    @Test("S-019 Ein Pfeil über eine Ebene hinweg biegt seitlich aus, statt durch das Kästchen dazwischen zu laufen")
    func pfeilwege() throws {
        let lage = Diagrammlayout.anordnen(beispiel)
        let k1 = try #require(lage["k1"]), k2 = try #require(lage["k2"]), k3 = try #require(lage["k3"])
        #expect(Diagrammlayout.weg(von: k1, nach: k2).biegung == nil)
        let ueber = Diagrammlayout.weg(von: k1, nach: k3)
        let biegung = try #require(ueber.biegung)
        #expect(biegung.x > k2.x + Diagrammlayout.kasten.width / 2)
        #expect(Diagrammlayout.kasten(bei: k2, in: lage) == "k2" && Diagrammlayout.kasten(bei: CGPoint(x: -50, y: 0), in: lage) == nil)
    }
}
