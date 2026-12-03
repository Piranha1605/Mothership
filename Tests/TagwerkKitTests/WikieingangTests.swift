import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-085 Eingang des Wikis")
struct WikieingangTests {
    static func wiki(_ texte: [String: String], dateien extra: [String] = []) -> Wiki {
        Wiki(themen: [], dateien: (Array(texte.keys) + extra).sorted(), texte: texte)
    }

    @Test func `S-085 neu ist eine Rohdatei, die keine Seite nennt; assets zählt nicht`() {
        let wiki = Self.wiki([
            "wiki/quellen/handbuch.md": "---\ntype: source\nsources: []\n---\n\nQuelle: `raw/handbuch.md`\n",
            "wiki/systeme/router.md": "---\ntype: entity\nsources: [\"raw/datenblatt.pdf\"]\n---\n\nText.\n",
            "raw/handbuch.md": "# Handbuch\n",
            "raw/artikel.md": "# Artikel\n",
            "raw/Notiz mit Leerzeichen.md": "x",
        ], dateien: ["raw/datenblatt.pdf", "raw/assets/bild.png", "raw/artikel.sync-conflict-20261201-120000-ABCDEFG.md"])
        #expect(Wikieingang.neueQuellen(wiki) == ["raw/artikel.md", "raw/Notiz mit Leerzeichen.md"])
    }

    @Test func `S-085 ein Pfad ohne Backticks oder nur in einer Rohdatei zählt nicht als genannt`() {
        let wiki = Self.wiki([
            "wiki/a.md": "Siehe raw/eins.md ohne Backticks.\n",
            "raw/zwei.md": "Verweis auf `raw/eins.md`\n",
            "raw/eins.md": "x",
        ])
        #expect(Wikieingang.neueQuellen(wiki) == ["raw/eins.md", "raw/zwei.md"])
        let genannt = Self.wiki(["wiki/a.md": "`raw/eins.md`, `raw/zwei.md`", "raw/eins.md": "x", "raw/zwei.md": "y"])
        #expect(Wikieingang.neueQuellen(genannt).isEmpty)
    }

    @Test func `S-085 Titel einer Quelle: erste Überschrift, sonst der Dateiname`() {
        #expect(Wikieingang.titel(pfad: "raw/router-handbuch.md", text: "<!-- Abgerufen -->\n# FRITZ!Box Handbuch\n\nText") == "FRITZ!Box Handbuch")
        #expect(Wikieingang.titel(pfad: "raw/router-handbuch.md", text: "ohne Überschrift") == "router-handbuch")
        #expect(Wikieingang.titel(pfad: "raw/datenblatt.pdf", text: nil) == "datenblatt")
    }

    @Test func `S-085 die Quellseite nennt den Pfad der Rohdatei in Backticks`() {
        #expect(Wikieingang.quellenText(pfad: "raw/artikel.md") == "Quelle: `raw/artikel.md`\n")
    }

    @Test func `S-085 eine Quellseite nennt ihre Rohdatei in der Kopfzeile und im Text, danach ist sie nicht mehr neu`() {
        let thema = WikiThema(ordner: "quellen", titel: "Quellen")
        let wiki = Wiki(themen: [thema], dateien: ["raw/artikel.md"], texte: ["raw/artikel.md": "# Artikel\n"])
        guard case .anlegen(let pfad, let text, _, _, _) = Wikineu.plan(titel: "Glasfaser im Haus", thema: thema, art: .source, satz: "",
                                                                        datum: "2026-12-02", quelle: "raw/artikel.md", wiki: wiki, index: "# Index\n")
        else { Issue.record("kein Plan"); return }
        #expect(pfad == "wiki/quellen/glasfaser-im-haus.md")
        #expect(Kopfzeile.lesen(text)?.quellen == ["raw/artikel.md"] && Kopfzeile.lesen(text)?.art == .source)
        #expect(text.contains("Quelle: `raw/artikel.md`"))
        #expect(Wikieingang.neueQuellen(wiki.mitText(pfad, text)).isEmpty)
    }

    @Test func `S-085 eine Quellseite, die wie ihre Rohdatei heißt, bekommt den nächsten freien Namen`() {
        let thema = WikiThema(ordner: "quellen", titel: "Quellen")
        let wiki = Wiki(themen: [thema], dateien: ["raw/router-notizen.md"], texte: ["raw/router-notizen.md": "ohne Überschrift"])
        let titel = Wikieingang.titel(pfad: "raw/router-notizen.md", text: wiki.texte["raw/router-notizen.md"])
        guard case .anlegen(let pfad, _, _, _, _) = Wikineu.plan(titel: titel, thema: thema, art: .source, satz: "", datum: "2026-12-02",
                                                               quelle: "raw/router-notizen.md", wiki: wiki, index: "# Index\n")
        else { Issue.record("vergeben"); return }
        #expect(pfad == "wiki/quellen/router-notizen-2.md")
        // Ohne Quelle bleibt der Name vergeben.
        #expect(Wikineu.plan(titel: titel, thema: thema, art: .concept, satz: "", datum: "2026-12-02", wiki: wiki, index: "")
                == .vergeben("raw/router-notizen.md"))
    }

    @Test func `S-085 genannt zählt auch mit ./, als Link, in anderer Schreibweise und mit Windows-Zeilenenden`() {
        let wiki = Self.wiki([
            "wiki/a/eins.md": "Quelle: `./raw/eins.md`\r\nund `raw/Zwei.md`\r\n",
            "wiki/a/drei.md": "---\nsources: [\"/raw/drei.md\"]\n---\nSiehe [[raw/vier.md]] und [PDF](../../raw/fuenf%20a.pdf).\n",
            "wiki/a/offen.md": "`raw/sechs.md\r\n`raw/sieben.md` mit Leerzeichen: `raw/Notiz mit Leerzeichen.md`\n",
            "raw/eins.md": "x", "raw/zwei.md": "x", "raw/drei.md": "x", "raw/vier.md": "x", "raw/sechs.md": "x", "raw/sieben.md": "x",
            "raw/Notiz mit Leerzeichen.md": "x",
        ], dateien: ["raw/fuenf a.pdf"])
        #expect(Wikieingang.neueQuellen(wiki) == ["raw/sechs.md"])
    }

    @Test func `S-085 Titel ohne Wagenrücklauf und nicht aus Code`() {
        #expect(Wikieingang.titel(pfad: "raw/a.md", text: "# Titel\r\nText\r\n") == "Titel")
        #expect(Wikieingang.titel(pfad: "raw/a.md", text: "```sh\n# Kommentar\n```\n# Echt\n") == "Echt")
    }

    @Test func `S-085 ein Pfad mit Steuerzeichen ist keine Quelle; der Eintrag in sources ist gültiges YAML`() {
        #expect(!Wikieingang.istQuelle("raw/zeile\nneu.md"))
        #expect(Wikieingang.quellenEintrag("raw/a\\b\"c.md") == #""raw/a\\b\"c.md""#)
    }

    @Test func `S-085 aus dem Eingang öffnen nur bekannte Dokumente, kein HTML und keine Webloc`() {
        let dateien = ["raw/seite.html", "raw/link.webloc", "raw/start.terminal", "raw/handbuch.pdf"]
        #expect(!Wikidatei.darfOeffnen("raw/seite.html", dateien: dateien))
        #expect(!Wikidatei.darfOeffnen("raw/link.webloc", dateien: dateien))
        #expect(!Wikidatei.darfOeffnen("raw/start.terminal", dateien: dateien))
        #expect(Wikidatei.darfOeffnen("raw/handbuch.pdf", dateien: dateien))
    }

    @Test func `Feintuning 2 ein angebundener Ordner zählt wie der Eingang, bis eine Seite seine Datei nennt`() {
        let texte = [
            "wiki/a.md": "---\ntitle: A\n---\nQuelle: `journal/genannt.md`",
            "journal/neu.md": "Neu.",
            "journal/genannt.md": "Schon verarbeitet.",
            "notizen/x.md": "Nicht angebunden.",
        ]
        let wiki = Wiki(themen: [], dateien: texte.keys.sorted(), texte: texte)
        #expect(Wikieingang.neueQuellen(wiki).isEmpty)
        #expect(Wikieingang.neueQuellen(wiki, angebunden: ["journal"]) == ["journal/neu.md"])
        #expect(Wikieingang.istQuelle("journal/neu.md", angebunden: ["journal"]))
        #expect(!Wikieingang.istQuelle("wiki/a.md", angebunden: ["wiki"]))
        #expect(Wikieingang.anbindbar("journal") && !Wikieingang.anbindbar("wiki/thema") && !Wikieingang.anbindbar("raw")
                && !Wikieingang.anbindbar("") && !Wikieingang.anbindbar("files/privat"))
    }
}
