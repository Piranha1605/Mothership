import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-086 Artikel in den Eingang")
struct ArtikelTests {
    static let seite = """
    <!doctype html><html><head><title>Glasfaser im Haus – Technikblog</title><style>p{color:red}</style>
    <script>var werbung = 1;</script></head><body>
    <header><nav><a href="/">Start</a> <a href="/blog">Blog</a></nav></header>
    <aside class="werbung"><p>Jetzt kaufen! Nur heute.</p></aside>
    <article>
      <h1>Glasfaser im Haus</h1>
      <p>Der Anschluss kommt im <strong>Keller</strong> an und geht über <a href="https://example.com/ftth">FTTH</a> weiter.</p>
      <h2>Was man braucht</h2>
      <ul><li>Ein Glasfasermodem</li><li>Ein Patchkabel &amp; etwas Geduld</li></ul>
      <ol><li>Modem anschließen</li><li>Router verbinden</li></ol>
      <blockquote><p>Glas ist schneller als Kupfer.</p></blockquote>
      <pre><code>ping 192.168.178.1</code></pre>
      <p>Relativer <a href="/hilfe">Link</a> und <em>kursiv</em>.</p>
    </article>
    <footer><p>© Technikblog · Impressum</p></footer>
    </body></html>
    """

    @Test func `S-086 Haupttext: Überschriften, Absätze, Listen, Links; Menü, Werbung und Fußzeile weg`() throws {
        let artikel = try #require(Artikel.lesen(html: Self.seite, adresse: URL(string: "https://blog.example.com/glasfaser")!))
        #expect(artikel.titel == "Glasfaser im Haus")
        let md = artikel.markdown
        #expect(md.contains("# Glasfaser im Haus"))
        #expect(md.contains("Der Anschluss kommt im **Keller** an und geht über [FTTH](https://example.com/ftth) weiter."))
        #expect(md.contains("## Was man braucht"))
        #expect(md.contains("- Ein Glasfasermodem\n- Ein Patchkabel & etwas Geduld"))
        #expect(md.contains("1. Modem anschließen\n2. Router verbinden"))
        #expect(md.contains("> Glas ist schneller als Kupfer."))
        #expect(md.contains("```\nping 192.168.178.1\n```"))
        #expect(md.contains("[Link](https://blog.example.com/hilfe)") && md.contains("*kursiv*"))
        for weg in ["Start", "Jetzt kaufen", "Impressum", "werbung", "color:red"] { #expect(!md.contains(weg), "\(weg)") }
    }

    @Test func `S-086 ohne article: der Block mit dem meisten Text`() throws {
        let html = "<html><body><div id='menu'><a href='/a'>A</a></div><div class='inhalt'><h1>Titel</h1><p>\(String(repeating: "Viel Text. ", count: 30))</p><p>Noch mehr.</p></div><div><p>Kurz.</p></div></body></html>"
        let artikel = try #require(Artikel.lesen(html: html, adresse: URL(string: "https://x.example/a")!))
        #expect(artikel.titel == "Titel" && artikel.markdown.contains("Noch mehr.") && !artikel.markdown.contains("Kurz."))
    }

    @Test func `S-086 Datei im Eingang: Kopfkommentar, markierte Stelle oben, Name aus dem Titel, nie überschreiben`() {
        let datei = Artikel.datei(titel: "Glasfaser im Haus", markdown: "# Glasfaser im Haus\n\nText.\n",
                                  adresse: URL(string: "https://blog.example.com/glasfaser")!, auswahl: "Glas ist schneller\nals Kupfer.",
                                  datum: "2026-12-02", vorhanden: ["raw/glasfaser-im-haus.md", "raw/Glasfaser-im-Haus-2.md"])
        #expect(datei.pfad == "raw/glasfaser-im-haus-3.md")
        #expect(datei.text.hasPrefix("<!-- Abgerufen 2026-12-02 von https://blog.example.com/glasfaser -->\n"))
        #expect(datei.text.contains("> Glas ist schneller\n> als Kupfer.\n\n# Glasfaser im Haus"))
        let ohne = Artikel.datei(titel: "", markdown: "Text.", adresse: URL(string: "https://x.example/")!, auswahl: nil,
                                 datum: "2026-12-02", vorhanden: [])
        #expect(ohne.pfad == "raw/x-example.md" && !ohne.text.contains("> "))
    }

    @Test func `S-086 nur https und keine Adresse auf diesem Mac oder im eigenen Netz`() {
        #expect(Artikel.darfHolen(URL(string: "https://blog.example.com/a")!))
        for verboten in ["http://blog.example.com/a", "file:///etc/hosts", "https://localhost/a", "https://127.0.0.1/a",
                         "https://192.168.178.1/", "https://10.0.0.5/x", "https://fritz.box/", "https://[::1]/", "https://nas.local/"] {
            #expect(!Artikel.darfHolen(URL(string: verboten)!), "\(verboten)")
        }
    }

    @Test func `S-086 der Zweck „Artikel holen“: jeder Rechner im Internet, nie das eigene Netz; neue Quellen nur direkt in raw`() {
        #expect(Zweck.artikel.erlaubt("blog.example.com") && !Zweck.artikel.erlaubt("fritz.box") && !Zweck.artikel.erlaubt("192.168.178.1"))
        #expect(Pfortenweg.fuer(URL(string: "https://blog.example.com/a")!, zweck: .artikel) == .internet(ziel: "blog.example.com"))
        #expect(Pfortenweg.fuer(URL(string: "https://nas.local/a")!, zweck: .artikel) == .abgelehnt(ziel: "nas.local"))
        #expect(Artikel.neueQuelleErlaubt("raw/glasfaser.md"))
        for nein in ["raw/assets/x.md", "wiki/x.md", "raw/../wiki/x.md", "raw/.x.md", "raw/x.txt", "/raw/x.md"] {
            #expect(!Artikel.neueQuelleErlaubt(nein), "\(nein)")
        }
    }

    @Test func `S-086 Adresse aus mothership://eingang mit Schlüssel und markierter Stelle`() {
        let url = URL(string: "mothership://eingang?adresse=https%3A%2F%2Fblog.example.com%2Fa%3Fx%3D1&auswahl=Glas%20ist%20schnell&schluessel=abc")!
        let auftrag = Artikel.auftrag(aus: url)
        #expect(auftrag?.adresse.absoluteString == "https://blog.example.com/a?x=1" && auftrag?.auswahl == "Glas ist schnell"
                && auftrag?.schluessel == "abc")
        #expect(Artikel.auftrag(aus: URL(string: "mothership://anderes?adresse=https%3A%2F%2Fa.example")!) == nil)
        #expect(Artikel.auftrag(aus: URL(string: "mothership://eingang?adresse=file%3A%2F%2F%2Fetc")!) == nil)
    }

    @Test func `S-086 das Lesezeichen für die Leiste trägt den Schlüssel und die markierte Stelle`() {
        let js = Artikel.lesezeichen(schluessel: "k3y")
        #expect(js.hasPrefix("javascript:") && js.contains("mothership://eingang?adresse=") && js.contains("k3y")
                && js.contains("getSelection") && js.contains("encodeURIComponent(location.href)"))
    }

    @Test func `S-086 IP-Adressen in jeder Schreibweise und Punkte am Ende`() {
        for nein in ["0x7f.0.0.1", "0xc0.0xa8.0xb2.1", "0177.0.0.1", "fritz.box..", "nas.local.", "a..example.com", "2130706433"] {
            #expect(!Artikel.rechnerErlaubt(nein), "\(nein)")
        }
        #expect(Artikel.rechnerErlaubt("cafe.de") && Artikel.rechnerErlaubt("example.com."))
    }

    @Test func `S-086 die markierte Stelle hat eine Grenze`() {
        let lang = String(repeating: "a", count: 10_000)
        let url = URL(string: "mothership://eingang?adresse=https%3A%2F%2Fa.example.com&auswahl=\(lang)")!
        #expect(Artikel.auftrag(aus: url)?.auswahl?.count == Artikel.auswahlGrenze)
        #expect(Artikel.lesezeichen(schluessel: "k").contains("Array.from("))
    }

    @Test func `S-086 keine javascript-Links und keine externen Entities`() {
        let html = """
        <?xml version="1.0"?><!DOCTYPE html [<!ENTITY x SYSTEM "https://boese.example.com/x"><!ENTITY y "EINGESETZT">]>
        <html><body><article><h1>Titel</h1><p>Ein Absatz mit genug Text, damit er als Artikel zählt, und mehr Worte dazu &y;.</p>
        <p><a href="javascript:alert(1)">Klick</a> und &x;</p></article></body></html>
        """
        let md = Artikel.lesen(html: html, adresse: URL(string: "https://a.example.com/")!)?.markdown ?? ""
        #expect(md.contains("Ein Absatz") && md.contains("Klick"))
        #expect(!md.contains("javascript:") && !md.contains("boese.example.com"))
    }

    @Test func `S-086 Adressen im eigenen Netz`() {
        for ja in ["127.0.0.1", "10.1.2.3", "172.16.0.1", "172.31.255.255", "192.168.178.1", "169.254.1.1", "100.64.0.1", "0.0.0.0",
                   "::1", "::", "fe80::1", "fd12:3456::1", "::ffff:192.168.1.1", "kein-ip"] {
            #expect(Netzadresse.privat(ja), "\(ja)")
        }
        for nein in ["93.184.216.34", "172.32.0.1", "8.8.8.8", "2606:2800:220:1:248:1893:25c8:1946"] {
            #expect(!Netzadresse.privat(nein), "\(nein)")
        }
        #expect(Netzadresse.zeigtInsEigeneNetz("localhost"))
    }
}
