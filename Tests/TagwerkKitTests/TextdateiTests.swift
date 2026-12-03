import Foundation
import Testing
@testable import TagwerkKit

@Suite("Feintuning 13 Dokumente")
struct TextdateiTests {
    @Test("Zeichensatz und Marke bleiben beim Sichern; Nullbytes sind kein Text")
    func zeichensatz() throws {
        let utf8 = try Textdatei(daten: Data("Grüße\n".utf8))
        #expect(utf8.kodierung == .utf8 && !utf8.bom && utf8.text == "Grüße\n")
        #expect(try utf8.daten() == Data("Grüße\n".utf8))
        let mitMarke = try Textdatei(daten: Data([0xEF, 0xBB, 0xBF]) + Data("a".utf8))
        #expect(mitMarke.bom && mitMarke.text == "a")
        #expect(try mitMarke.daten() == Data([0xEF, 0xBB, 0xBF, 0x61]))
        let windows = try Textdatei(daten: Data([0x47, 0x72, 0xFC, 0xDF, 0x65]))
        #expect(windows.kodierung == .windowsCP1252 && windows.text == "Grüße" && windows.zeichensatz == "Windows-1252")
        var neu = windows
        neu.text = "Grüße €"
        #expect(try neu.daten() == Data([0x47, 0x72, 0xFC, 0xDF, 0x65, 0x20, 0x80]))
        neu.text = "日本"
        #expect(throws: Textdatei.Fehler.zeichensatz) { try neu.daten() }
        let utf16 = try Textdatei(daten: "Hallo".data(using: .utf16)!)
        #expect(utf16.kodierung == .utf16 && utf16.text == "Hallo")
        #expect(throws: Textdatei.Fehler.keinText) { try Textdatei(daten: Data([0x50, 0x4B, 0x03, 0x04, 0x00, 0x00])) }
        #expect(Textdatei(text: "a\nb\n").zeilen == 3)
    }

    @Test("Was Mothership mit einer Datei kann: Markdown und Text bearbeiten, Word nur exportieren, Bilder als PDF")
    func arten() {
        #expect(Dokumentart(endung: "MD") == .markdown && Dokumentart(endung: "md").bearbeitbar)
        #expect(Dokumentart(endung: "swift") == .text && Dokumentart(endung: "txt").alsHTML)
        #expect(Dokumentart(endung: "docx") == .formatiert && !Dokumentart(endung: "docx").bearbeitbar && Dokumentart(endung: "docx").alsPDF)
        #expect(Dokumentart(endung: "xlsx") == .anderes && !Dokumentart(endung: "xlsx").alsPDF)
        #expect(Dokumentart(endung: "heic") == .bild && Dokumentart(endung: "heic").alsPDF && !Dokumentart(endung: "heic").alsHTML)
        #expect(Dokumentart(endung: "pdf") == .pdf && !Dokumentart(endung: "pdf").alsPDF)
    }

    @Test("Markdown als HTML: Überschriften, Listen, Aufgaben, Tabellen, Code, Formatierung im Satz, alles maskiert")
    func html() {
        let md = """
        # Garten <Plan>

        Ein **fetter** und *kursiver* Satz mit `a < b` und [Link](https://example.com) und [[seite|Wiki]].

        - [ ] Beet umgraben
        - [x] Samen kaufen

        | Pflanze | Menge |
        | --- | ---: |
        | Tomate | 4 |

        ```swift
        let x = 1 < 2
        ```
        """
        let html = Dokumentexport.html(markdown: md, titel: "Garten & Co")
        #expect(html.hasPrefix("<!DOCTYPE html>"))
        #expect(html.contains("<title>Garten &amp; Co</title>"))
        #expect(html.contains("<h1>Garten &lt;Plan&gt;</h1>"))
        #expect(html.contains("<strong>fetter</strong>") && html.contains("<em>kursiver</em>"))
        #expect(html.contains("<code>a &lt; b</code>"))
        #expect(html.contains("<a href=\"https://example.com\">Link</a>") && html.contains(" Wiki."))
        #expect(html.contains("☐ Beet umgraben") && html.contains("☑ Samen kaufen"))
        #expect(html.contains("<th>Pflanze</th>") && html.contains("<td style=\"text-align: right\">4</td>"))
        #expect(html.contains("<pre><code>let x = 1 &lt; 2</code></pre>"))
        let text = Dokumentexport.html(text: "a <b>\n", titel: "t")
        #expect(text.contains("<pre>a &lt;b&gt;\n</pre>"))
    }
}
