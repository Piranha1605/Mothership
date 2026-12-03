import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-027 Diagramm aus Worten")
struct DiagrammKITests {
    @Test("S-027 Ungültiger Mermaid-Text der KI wird erkannt und nicht übernommen")
    func ungueltig() {
        // Kein Diagramm, Prosa, leer, unbekannte Pfeile, zu viele Kästchen.
        #expect(throws: MermaidFehler.keinDiagramm) { try Mermaid.pruefen("Hier ist dein Diagramm: Anfrage, dann Angebot.") }
        #expect(throws: MermaidFehler.keinDiagramm) { try Mermaid.pruefen("") }
        #expect(throws: MermaidFehler.leer) { try Mermaid.pruefen("flowchart TD\n%% nichts") }
        #expect(throws: MermaidFehler.unbekannteZeile("A ==> B")) { try Mermaid.pruefen("flowchart TD\nA[Start]\nA ==> B") }
        #expect(throws: MermaidFehler.unbekannteZeile("Das ist ein Ablauf.")) {
            try Mermaid.pruefen("flowchart TD\nA[Start] --> B[Ende]\nDas ist ein Ablauf.")
        }
        #expect(throws: MermaidFehler.unbekannteZeile("A[Start --> B")) { try Mermaid.pruefen("flowchart TD\nA[Start --> B") }
        let viele = "flowchart TD\n" + (1...(Mermaid.hoechstens + 1)).map { "k\($0)[\"Schritt \($0)\"]" }.joined(separator: "\n")
        #expect(throws: MermaidFehler.zuGross) { try Mermaid.pruefen(viele) }
    }

    @Test("S-027 Gültiger Mermaid-Text der KI wird gelesen: mit Codeblock, Kästchen im Pfeil, Ketten, Beschriftungen")
    func gueltig() throws {
        let text = """
        ```mermaid
        graph LR
            A[Anfrage] --> B("Angebot")
            B -->|ja| C{Auftrag}
            B -- nein --> D[Absage]
            C --> E[Rechnung] --> F[Fertig]
        ```
        """
        let d = try Mermaid.pruefen(text)
        #expect(d.kaesten.map(\.text) == ["Anfrage", "Angebot", "Auftrag", "Absage", "Rechnung", "Fertig"])
        // Die Kennungen sind Motherships eigene (k1, k2 …), die Pfeile stimmen.
        #expect(d.kaesten.map(\.id) == ["k1", "k2", "k3", "k4", "k5", "k6"])
        #expect(d.pfeile == [Pfeil(von: "k1", nach: "k2"), Pfeil(von: "k2", nach: "k3"), Pfeil(von: "k2", nach: "k4"),
                             Pfeil(von: "k3", nach: "k5"), Pfeil(von: "k5", nach: "k6")])
        // Strichpunkte am Ende, „&“ und gepunktete Pfeile, wie die KI auf dem Mac sie gern schreibt.
        let mehr = try Mermaid.pruefen("flowchart TD\nA[Start] --> B[Prüfen] & C[Ablegen];\nB -.-> D[Ende];")
        #expect(mehr.kaesten.map(\.text) == ["Start", "Prüfen", "Ablegen", "Ende"])
        #expect(mehr.pfeile == [Pfeil(von: "k1", nach: "k2"), Pfeil(von: "k1", nach: "k3"), Pfeil(von: "k2", nach: "k4")])
        // Beschriftungen an Pfeilen fallen weg; der Pfeil bleibt.
        #expect(try Mermaid.pruefen("graph TD\nA -->|ja| B").pfeile == [Pfeil(von: "k1", nach: "k2")])
        // Klammern, Pfeile und Anführungszeichen im Text eines Kästchens (Motherships eigene Form) bleiben ganz.
        var heikel = Diagramm.neu()
        heikel.umbenennen("k1", "Liste [1] {a}")
        heikel.kastenHinzufuegen(text: "a --> b -- c --> d", unter: "k1")
        heikel.kastenHinzufuegen(text: "Sag \"Hallo\" #1", unter: "k2")
        #expect(try Mermaid.pruefen(Mermaid.text(heikel)) == heikel)
        // Weitere Formen: Untergruppen, [[ ]] und ([ ]), Schrägstriche; eine Zeile, die mit „class“ beginnt, aber ein Pfeil ist.
        let formen = try Mermaid.pruefen("flowchart TD\nsubgraph Teil\nA[[Plan]] --> B([Bau])\nend\nB --> C[/Test/]\nclass1 --> A\nclassDef x fill:#f00")
        #expect(formen.kaesten.map(\.text) == ["Plan", "Bau", "Test", "class1"])
        #expect(formen.pfeile.count == 3)
        // Motherships eigene Form geht auch.
        var eigen = Diagramm.neu()
        eigen.kastenHinzufuegen(text: "Plan", unter: "k1")
        #expect(try Mermaid.pruefen(Mermaid.text(eigen)) == eigen)
    }

    @Test("S-027 Die Anfrage an die KI enthält das bisherige Diagramm, wenn es eins gibt")
    func anfrage() {
        #expect(DiagrammKI.anfrage(wunsch: "Anfrage, dann Angebot", bisher: .neu()) == "Beschreibung: Anfrage, dann Angebot")
        var d = Diagramm.neu()
        d.umbenennen("k1", "Idee")
        let a = DiagrammKI.anfrage(wunsch: "Füge Test hinzu", bisher: d)
        #expect(a.contains("Bisheriges Diagramm:\nflowchart TD") && a.contains("k1[\"Idee\"]") && a.hasSuffix("Änderung: Füge Test hinzu"))
    }
}
