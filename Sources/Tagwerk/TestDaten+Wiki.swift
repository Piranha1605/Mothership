import AppKit
import CoreText
import Foundation
import TagwerkKit

/// S-066: ein Benutzerordner in /tmp mit einem kleinen Test-Wiki „neXt“ (drei Themen, wie das Wiki der Person aufgebaut,
/// aber ausgedachte Seiten) und einem Ordner ohne Wiki. Wird bei jedem Prüflauf neu angelegt; nie außerhalb von /tmp.
extension TestDaten {
    static func wikiBenutzerordner(_ pfad: String) -> URL {
        let heim = URL(fileURLWithPath: pfad, isDirectory: true)
        let standard = heim.standardizedFileURL.path
        guard standard.hasPrefix("/tmp/") || standard.hasPrefix("/private/tmp/") else { return heim }
        let fm = FileManager.default
        try? fm.removeItem(at: heim)
        let wiki = heim.appendingPathComponent("neXt")
        func schreiben(_ relativ: String, _ text: String) {
            let ziel = wiki.appendingPathComponent(relativ)
            try? fm.createDirectory(at: ziel.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? text.write(to: ziel, atomically: true, encoding: .utf8)
        }
        schreiben("AGENTS.md", """
        # Schema

        ### Themen
        ```themen
        next|neXt
        systeme|\(e("Systeme und Geräte", "Systems and Devices"))
        vorlagen|\(e("Vorlagen", "Templates"))
        ```
        """)
        for seite in wikiSeiten {
            var text = Wikiseite.neu(titel: seite.titel, art: seite.art, ordner: seite.ordner, datum: "2026-11-20", text: seite.text)
            // S-068: eine Quellseite mit Quellen in der Kopfzeile (Rohdatei und Adresse) und einem späteren Änderungsdatum.
            if seite.art == .source {
                text = Kopfzeile.setzen("sources", "[\"raw/router-handbuch.md\", \"https://avm.de/service/\"]", in: text)
                text = Kopfzeile.setzen("updated", "2026-11-28", in: text)
            }
            // S-076: eigene Tags neben den Thema-Tags (dem Ordner), für den Abschnitt „Tags“.
            if let eigene = wikiTags[seite.name] {
                let alle = seite.ordner.split(separator: "/").map(String.init) + eigene
                text = Kopfzeile.setzen("tags", "[\(alle.joined(separator: ", "))]", in: text)
            }
            schreiben("wiki/\(seite.ordner)/\(seite.name).md", text)
        }
        var index = "# Index\n"
        let reihenfolge = [e("neXt", "neXt"), e("Systeme und Geräte", "Systems and Devices"), e("Vorlagen", "Templates")]
        for seite in wikiSeiten {
            index = Inhaltsverzeichnis.einfuegen(Inhaltsverzeichnis.zeile(name: seite.name, satz: seite.titel),
                                                 abschnitt: seite.abschnitt, in: index, reihenfolge: reihenfolge)
        }
        schreiben("index.md", index)
        schreiben("log.md", "# Log\n\n## [2026-11-20] setup | Test-Wiki\n")
        schreiben("raw/router-handbuch.md", "<!-- Abgerufen 2026-11-20 -->\n# Handbuch\n")
        // S-068: ein Skript im Wiki-Ordner; Mothership darf es nie ausführen.
        schreiben("raw/setup.command", "#!/bin/sh\necho nie\n")
        // S-067: ein Bild für `![[router.png]]` (gezeichnet, nicht aus dem Netz).
        let bild = NSImage(size: NSSize(width: 320, height: 160), flipped: false) { rahmen in
            NSColor.systemTeal.setFill()
            NSBezierPath(roundedRect: rahmen, xRadius: 16, yRadius: 16).fill()
            ("Router" as NSString).draw(at: NSPoint(x: 24, y: 64), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 32),
                                                                                      .foregroundColor: NSColor.white])
            return true
        }
        if let tiff = bild.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? fm.createDirectory(at: wiki.appendingPathComponent("raw/assets"), withIntermediateDirectories: true)
            try? png.write(to: wiki.appendingPathComponent("raw/assets/router.png"))
        }
        // S-082: Dateien für die Suche: eine PDF im Eingang, ein Word-Dokument im Lager, ein privater Ordner (nie gelesen).
        func daten(_ relativ: String, _ inhalt: Data?) {
            guard let inhalt else { return }
            let ziel = wiki.appendingPathComponent(relativ)
            try? fm.createDirectory(at: ziel.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? inhalt.write(to: ziel)
        }
        daten("files/eingang/kabelmodem-anleitung.pdf",
              testPDF(e("Werkseinstellung des Kabelmodems zurücksetzen", "Reset the cable modem to factory settings")))
        let angebot = NSAttributedString(string: e("Angebot für den Glasfaseranschluss im Keller", "Quote for the fibre line in the basement"))
        daten("files/lager/angebot-glasfaser.docx",
              try? angebot.data(from: NSRange(location: 0, length: angebot.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]))
        // S-085: zwei neue Quellen im Eingang (noch von keiner Seite genannt): ein Artikel und ein Datenblatt.
        schreiben("raw/artikel-glasfaser.md", e("<!-- Abgerufen 2026-12-01 -->\n# Glasfaser im Haus\n\nWie der Anschluss vom Keller in die Wohnung kommt.\n",
                                                 "<!-- Fetched 2026-12-01 -->\n# Fibre in the House\n\nHow the line gets from the basement to the flat.\n"))
        daten("raw/datenblatt-switch.pdf", testPDF(e("Datenblatt Switch, acht Anschlüsse", "Switch data sheet, eight ports")))
        schreiben("files/privat/kabelmodem-privat.txt", "Kabelmodem privat, nie in der Suche\n")
        // Ein Ordner, der wie ein Wiki aussieht, aber keins ist (kein `wiki/`).
        try? fm.createDirectory(at: heim.appendingPathComponent("Rezepte"), withIntermediateDirectories: true)
        try? "# Rezepte\n".write(to: heim.appendingPathComponent("Rezepte/index.md"), atomically: true, encoding: .utf8)
        return heim
    }

    /// S-082: eine kleine PDF mit einer Zeile Text (gezeichnet, nicht aus dem Netz).
    static func testPDF(_ text: String) -> Data? {
        let daten = NSMutableData()
        var rahmen = CGRect(x: 0, y: 0, width: 420, height: 200)
        guard let verbraucher = CGDataConsumer(data: daten as CFMutableData),
              let kontext = CGContext(consumer: verbraucher, mediaBox: &rahmen, nil) else { return nil }
        kontext.beginPDFPage(nil)
        let zeile = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 14)]))
        kontext.textPosition = CGPoint(x: 24, y: 100)
        CTLineDraw(zeile, kontext)
        kontext.endPDFPage()
        kontext.closePDF()
        return daten as Data
    }

    struct WikiTestseite {
        let ordner, name, titel, abschnitt: String
        let art: WikiArt
        let text: String
    }

    /// S-076: eigene Tags je Seite (zu den Thema-Tags aus dem Ordner).
    static let wikiTags: [String: [String]] = [
        "fritzbox-6490-cable-quelle": ["netzwerk"],
        "router-im-flur": ["netzwerk", "flur"],
        "nas-im-keller": ["backup"],
        "next-plan": ["planung"],
    ]

    static var wikiSeiten: [WikiTestseite] {
        let systeme = e("Systeme und Geräte", "Systems and Devices")
        return [
            WikiTestseite(ordner: "systeme/netz", name: "fritzbox-6490-cable-quelle", titel: "FRITZ!Box 6490 Cable — 192.168.178.1",
                          abschnitt: systeme, art: .source,
                          text: e("# FRITZ!Box 6490 Cable\n\nKabelrouter im Keller, siehe [[router-im-flur]].\n\nQuelle: `raw/router-handbuch.md`\n",
                                  "# FRITZ!Box 6490 Cable\n\nCable router in the basement, see [[router-im-flur]].\n\nSource: `raw/router-handbuch.md`\n")),
            WikiTestseite(ordner: "systeme", name: "router-im-flur", titel: e("Router im Flur", "Router in the Hall"),
                          abschnitt: systeme, art: .entity,
                          text: e("# Router im Flur\n\nHängt an der [[fritzbox-6490-cable-quelle]].\n\n| Gerät | Ort |\n| --- | --- |\n| Router | Flur |\n",
                                  "# Router in the Hall\n\nConnected to the [[fritzbox-6490-cable-quelle]].\n\n| Device | Place |\n| --- | --- |\n| Router | Hall |\n")),
            WikiTestseite(ordner: "systeme", name: "nas-im-keller", titel: e("NAS im Keller", "NAS in the Basement"),
                          abschnitt: systeme, art: .entity,
                          text: e("# NAS im Keller\n\nSichert die Macs, erreichbar über den [[router-im-flur]].\n",
                                  "# NAS in the Basement\n\nBacks up the Macs, reached through the [[router-im-flur]].\n")),
            WikiTestseite(ordner: "next", name: "next-plan", titel: e("neXt — Plan", "neXt — Plan"),
                          abschnitt: "neXt", art: .analysis,
                          text: e("# Plan\n\n- [x] Wiki lesen\n- [ ] Wiki bearbeiten\n\nSiehe [[next]], [[groesse-und-masse]] und [[fehlt-noch|die fehlende Seite]].\n\n## Bausteine\n\nDie [[next-ablauf#Ablauf]] zeigt den Weg.\n",
                                  "# Plan\n\n- [x] Read the wiki\n- [ ] Edit the wiki\n\nSee [[next]], [[groesse-und-masse]] and [[fehlt-noch|the missing page]].\n\n## Bausteine\n\nThe [[next-ablauf#Flow]] shows the way.\n")),
            WikiTestseite(ordner: "next", name: "next", titel: "neXt", abschnitt: "neXt", art: .entity,
                          text: e("# neXt\n\nDas Wiki, siehe [[next-plan]].\n", "# neXt\n\nThe wiki, see [[next-plan]].\n")),
            WikiTestseite(ordner: "next", name: "next-ablauf", titel: e("neXt — Ablauf", "neXt — Flow"),
                          abschnitt: "neXt", art: .concept,
                          text: e("# Ablauf\n\nSo kommt Wissen ins Wiki, siehe [[next-plan]]:\n\n```mermaid\nflowchart TD\n    a[\"Eingang\"] --> b[\"Vorschlag\"]\n    b --> c[\"Wiki-Seite\"]\n    b --> d[\"Verworfen\"]\n```\n\nEin Ablauf, den Mothership nicht zeichnet:\n\n```mermaid\nsequenceDiagram\n    A->>B: Hallo\n```\n",
                                  "# Flow\n\nHow knowledge gets into the wiki, see [[next-plan]]:\n\n```mermaid\nflowchart TD\n    a[\"Inbox\"] --> b[\"Suggestion\"]\n    b --> c[\"Wiki page\"]\n    b --> d[\"Discarded\"]\n```\n\nA flow Mothership does not draw:\n\n```mermaid\nsequenceDiagram\n    A->>B: Hello\n```\n")),
            WikiTestseite(ordner: "vorlagen", name: "markdown-muster", titel: e("Markdown-Muster", "Markdown Sample"),
                          abschnitt: e("Vorlagen", "Templates"), art: .concept,
                          text: e("""
                          # Markdown-Muster

                          Ein Satz mit **fett**, *kursiv*, ~~durchgestrichen~~ und `Code`. Siehe [[router-im-flur]], [[next-plan|den Plan]] und [Apple](https://www.apple.com).

                          ## Listen

                          - Router
                            - im Flur
                          - NAS
                          1. erstens
                          2. zweitens
                          - [x] Wiki lesen
                          - [ ] Wiki bearbeiten

                          > Ein Zitat über zwei Zeilen,
                          > wie in der Musterdatei.

                          ![[router.png]]

                          ---

                          ## Tabelle und Code

                          | Gerät | Ort | Preis |
                          | :--- | :---: | ---: |
                          | Router | Flur | 99 € |
                          | NAS | Keller | 300 € |

                          ```swift
                          let wiki = "neXt"
                          ```

                          ### Formel

                          $$
                          E = mc^2
                          $$

                          ![[fehlt.png]]

                          """, """
                          # Markdown Sample

                          A sentence with **bold**, *italic*, ~~struck~~ and `code`. See [[router-im-flur]], [[next-plan|the plan]] and [Apple](https://www.apple.com).

                          ## Lists

                          - Router
                            - in the hall
                          - NAS
                          1. first
                          2. second
                          - [x] Read the wiki
                          - [ ] Edit the wiki

                          > A quote over two lines,
                          > as in the sample file.

                          ![[router.png]]

                          ---

                          ## Table and Code

                          | Device | Place | Price |
                          | :--- | :---: | ---: |
                          | Router | Hall | 99 € |
                          | NAS | Basement | 300 € |

                          ```swift
                          let wiki = "neXt"
                          ```

                          ### Formula

                          $$
                          E = mc^2
                          $$

                          ![[fehlt.png]]

                          """)),
            WikiTestseite(ordner: "vorlagen", name: "groesse-und-masse", titel: e("Größe & Maße", "Size & Measures"),
                          abschnitt: e("Vorlagen", "Templates"), art: .concept,
                          text: e("# Größe & Maße\n\nVorlage für [[next-plan]].\n", "# Size & Measures\n\nTemplate for [[next-plan]].\n")),
        ]
    }
}
