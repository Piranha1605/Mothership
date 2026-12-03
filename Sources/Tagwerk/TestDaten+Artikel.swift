import Foundation
import TagwerkKit

/// S-086: eine Webseite mit Menü, Werbung und Fußzeile um den Artikel, wie sie das Schein-Netz für „blog.example.com“ liefert.
extension TestDaten {
    nonisolated static var artikelSeite: String {
        let deutsch = !Textsprache.englisch
        let (titel, absatz, punkt1, punkt2, zwischen) = deutsch
            ? ("Switch im Keller einrichten", "Der Switch verteilt das Netz vom Router an das NAS und die Macs. Er braucht keinen eigenen Namen im Netz.",
               "Strom anschließen", "Kabel vom Router stecken", "Was man braucht")
            : ("Setting Up the Basement Switch", "The switch spreads the network from the router to the NAS and the Macs. It needs no name of its own.",
               "Plug in power", "Connect the cable from the router", "What you need")
        return """
        <!doctype html><html><head><title>\(titel) – Technikblog</title></head><body>
        <header><nav><a href="/">Start</a> <a href="/blog">Blog</a></nav></header>
        <aside class="werbung"><p>Jetzt kaufen!</p></aside>
        <article><h1>\(titel)</h1><p>\(absatz)</p><h2>\(zwischen)</h2><ol><li>\(punkt1)</li><li>\(punkt2)</li></ol></article>
        <footer><p>Impressum</p></footer></body></html>
        """
    }
}
