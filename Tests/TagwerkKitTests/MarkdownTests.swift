import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-067 Markdown in Blöcke")
struct MarkdownTests {
    /// Nachgebaut nach der Beschreibung der Musterdatei von neXt (jeder Baustein einmal), nicht kopiert.
    static let muster = """
    # Muster

    Ein Satz mit **fett**, *kursiv*, ~~durch~~ und `Code`.
    Zweite Zeile im selben Absatz.\\
    Nach einem Umbruch.

    ## Listen

    - eins
    - zwei
      - zwei a
    1. erstens
    2. zweitens
    - [ ] offen
    - [x] erledigt

    > Ein Zitat
    > über zwei Zeilen.

    Siehe [[router-im-flur]], [[next-plan|den Plan]], [[next-plan#Bausteine]] und [Apple](https://www.apple.com).

    ![[router.png]]

    ---

    | Gerät | Ort | Preis |
    | :--- | :---: | ---: |
    | Router | Flur | 99 |
    | NAS | Keller | 300 |

    ```swift
    let a = 1
    ```

    ```mermaid
    flowchart TD
        a --> b
    ```

    $$
    E = mc^2
    $$

    <div>rohes HTML</div>
    """

    @Test func `S-067 alle Bausteine der Musterdatei werden erkannt`() {
        #expect(Markdown.bloecke(Self.muster) == [
            .ueberschrift(ebene: 1, text: "Muster"),
            .absatz("Ein Satz mit **fett**, *kursiv*, ~~durch~~ und `Code`. Zweite Zeile im selben Absatz.\nNach einem Umbruch."),
            .ueberschrift(ebene: 2, text: "Listen"),
            .liste(geordnet: false, punkte: [Listenpunkt(text: "eins"), Listenpunkt(text: "zwei"), Listenpunkt(text: "zwei a", ebene: 1)]),
            .liste(geordnet: true, punkte: [Listenpunkt(text: "erstens", nummer: 1), Listenpunkt(text: "zweitens", nummer: 2)]),
            .liste(geordnet: false, punkte: [Listenpunkt(text: "offen", erledigt: false), Listenpunkt(text: "erledigt", erledigt: true)]),
            .zitat("Ein Zitat über zwei Zeilen."),
            .absatz("Siehe [[router-im-flur]], [[next-plan|den Plan]], [[next-plan#Bausteine]] und [Apple](https://www.apple.com)."),
            .bild("router.png"),
            .trennlinie,
            .tabelle(kopf: ["Gerät", "Ort", "Preis"], ausrichtung: [.links, .mitte, .rechts],
                     zeilen: [["Router", "Flur", "99"], ["NAS", "Keller", "300"]]),
            .code(sprache: "swift", text: "let a = 1"),
            .diagramm("flowchart TD\n    a --> b"),
            .formel("E = mc^2"),
            .absatz("<div>rohes HTML</div>"),
        ])
    }

    @Test func `S-067 ein Codeblock ohne Ende läuft bis zum Schluss, Tabellen ohne Trennzeile sind Text`() {
        #expect(Markdown.bloecke("```\nkein Ende") == [.code(sprache: nil, text: "kein Ende")])
        #expect(Markdown.bloecke("| a | b |\nkein Trenner") == [.absatz("| a | b | kein Trenner")])
        #expect(Markdown.bloecke("") == [])
        // HTML-Kommentare (etwa `<!-- Abgerufen … -->` in Rohdateien) zeigt Markdown nicht, auch über mehrere Zeilen.
        #expect(Markdown.bloecke("<!-- Abgerufen 2026-11-20 -->\n# Handbuch") == [.ueberschrift(ebene: 1, text: "Handbuch")])
        #expect(Markdown.bloecke("<!--\nnotiz\n-->\nText") == [.absatz("Text")])
        // Ein nie geschlossener Kommentar versteckt nichts; Text nach `-->` in derselben Zeile bleibt.
        #expect(Markdown.bloecke("<!-- offen\n# Titel") == [.absatz("<!-- offen"), .ueberschrift(ebene: 1, text: "Titel")])
        #expect(Markdown.bloecke("<!-- x --> danach") == [.absatz("danach")])
        // Zwei Bilder in einer Zeile und eine Formel mitten im Satz bleiben Text, statt Bilder oder die Seite zu verschlucken.
        #expect(Markdown.bloecke("![[a.png]] ![[b.png]]") == [.absatz("![[a.png]] ![[b.png]]")])
        #expect(Markdown.bloecke("$$E=mc^2$$ gilt.\n\nDanach") == [.absatz("$$E=mc^2$$ gilt."), .absatz("Danach")])
        // Nummerierte Listen behalten ihre Zahlen (auch ab 3), Unterlisten zählen je Oberpunkt neu.
        #expect(Markdown.bloecke("3. drei\n4. vier") == [.liste(geordnet: true, punkte: [
            Listenpunkt(text: "drei", nummer: 3), Listenpunkt(text: "vier", nummer: 4)])])
        // In Tabellen trennt `\|` keine Zelle, und überzählige Zellen bleiben.
        #expect(Markdown.bloecke("| a | b |\n| --- | --- |\n| x \\| y | z | mehr |") == [
            .tabelle(kopf: ["a", "b"], ausrichtung: [.links, .links], zeilen: [["x | y", "z", "mehr"]])])
    }

    @Test func `S-067 Wikilinks im Satz werden zu Links, ihr Text bleibt, Code bleibt unberührt`() throws {
        #expect(Markdown.imSatz("Siehe [[router-im-flur]].") == "Siehe [router-im-flur](wiki:router-im-flur).")
        #expect(Markdown.imSatz("[[next-plan|den Plan]]") == "[den Plan](wiki:next-plan)")
        #expect(Markdown.imSatz("[[next-plan#Bausteine 2]]") == "[next-plan#Bausteine 2](wiki:next-plan#Bausteine%202)")
        #expect(Markdown.imSatz("`[[kein]]` und [[ja]]") == "`[[kein]]` und [ja](wiki:ja)")
        #expect(Markdown.imSatz("Bild ![[a.png]] im Satz") == "Bild a.png im Satz")
        let url = try #require(URL(string: "wiki:next-plan#Bausteine%202"))
        let link = try #require(Markdown.wikilink(aus: url))
        #expect(link.ziel == "next-plan" && link.abschnitt == "Bausteine 2")
        let umlaut = try #require(URL(string: Markdown.imSatz("[[größe]]").components(separatedBy: "(")[1].dropLast().description))
        #expect(Markdown.wikilink(aus: umlaut)?.ziel == "größe")
        #expect(Markdown.wikilink(aus: URL(string: "https://www.apple.com")!) == nil)
        // Ein Link auf einen Abschnitt derselben Seite.
        let hier = try #require(URL(string: Markdown.imSatz("[[#Teil 2]]").components(separatedBy: "(")[1].dropLast().description))
        let teil = try #require(Markdown.wikilink(aus: hier))
        #expect(teil.ziel == "" && teil.abschnitt == "Teil 2")
    }
}

@Suite("S-067 Mermaid aus dem Wiki")
struct MermaidWikiTests {
    @Test func `S-067 Kästchen im Pfeil, Beschriftung am Pfeil, Ketten und Formen werden gelesen`() throws {
        let d = try Mermaid.lesen("""
        flowchart TD
            a["Eingang"] --> b["Vorschlag"]
            b -->|ja| c(Wiki-Seite) --> e{Fertig}
            b --- d[Verworfen]
            k["Text mit --> darin"]
        """)
        #expect(d.kaesten.map(\.id) == ["a", "b", "c", "e", "d", "k"])
        #expect(d.kaesten.map(\.text) == ["Eingang", "Vorschlag", "Wiki-Seite", "Fertig", "Verworfen", "Text mit --> darin"])
        #expect(d.pfeile.map { "\($0.von)>\($0.nach)" } == ["a>b", "b>c", "c>e", "b>d"])
    }

    @Test func `S-067 Untergruppen, Pfeile mit Text und Strichpunkte`() throws {
        let d = try Mermaid.lesen("""
        graph TD
            subgraph Eingang
            A -- ja --> B;
            end
            style A fill:#f9f
            B & C --> D
        """)
        #expect(d.kaesten.map(\.id) == ["A", "B", "C", "D"])
        #expect(d.pfeile.map { "\($0.von)>\($0.nach)" } == ["A>B", "B>D", "C>D"])
    }
}
