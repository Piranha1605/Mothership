import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-075 Gliederung und Wortzahl")
struct GliederungTests {
    static let text = """
    ---
    title: Router
    tags: [netz]
    ---

    # Router im Flur

    Ein Satz mit fünf Wörtern.

    ## Anschlüsse
    ```
    # kein Titel im Code
    ```
    $$
    # auch keiner
    $$
    <!--
    # versteckt
    -->
    ### WLAN-Name
    Zweite Zeile\r
    ## Anschlüsse
    """

    @Test func `S-075 Überschriften aus dem Text, ohne Code, Formeln und Kommentare, mit Zeile und Block`() {
        let punkte = Gliederung.punkte(Self.text)
        #expect(punkte.map(\.text) == ["Router im Flur", "Anschlüsse", "WLAN-Name", "Anschlüsse"])
        #expect(punkte.map(\.ebene) == [1, 2, 3, 2])
        // Zeile im ganzen Text (mit Kopfzeile, ab 0), damit der Editor dorthin springt.
        let zeilen = Self.text.components(separatedBy: "\n")
        for punkt in punkte { #expect(zeilen[punkt.zeile].hasSuffix(punkt.text)) }
        // Block in den gelesenen Blöcken, damit das Lesen dorthin springt.
        let bloecke = Markdown.bloecke(Kopfzeile.ohneKopf(Self.text))
        for punkt in punkte {
            guard case .ueberschrift(_, let text) = bloecke[punkt.block] else { Issue.record("kein Titel bei \(punkt.block)"); continue }
            #expect(text == punkt.text)
        }
        #expect(Gliederung.punkte("Nur ein Satz.").isEmpty)
        // Text ohne Kopfzeile, der mit einer Trennlinie beginnt: nicht noch einmal etwas abschneiden.
        let ohneKopf = "---\n# Eins\n---\n## Zwei"
        #expect(Gliederung.punkte(ohneKopf, mitKopf: false).map(\.text) == ["Eins", "Zwei"])
        #expect(Gliederung.punkte(ohneKopf, mitKopf: false).map(\.block) == [1, 3])
        #expect(Textmenge.zaehlen(ohneKopf, mitKopf: false).woerter == 2)
    }

    @Test func `S-075 Wörter und Zeichen ohne Kopfzeile`() {
        let menge = Textmenge.zaehlen("---\ntitle: Viele Wörter hier\n---\n\n# Hallo Welt\n\nGrüße, liebe Nachbarn!")
        #expect(menge.woerter == 5)
        // Zeichen ohne Zeilenumbrüche: „# Hallo Welt“ (12) + „Grüße, liebe Nachbarn!“ (22).
        #expect(menge.zeichen == 34)
        #expect(Textmenge.zaehlen("") == Textmenge(woerter: 0, zeichen: 0))
    }
}
