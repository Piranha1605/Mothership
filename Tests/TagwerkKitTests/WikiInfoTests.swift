import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-068 Info zu einer Wiki-Seite")
struct WikiInfoTests {
    @Test func `S-068 Backlinks vollständig, ohne Selbstverweis und ohne Treffer in Code`() {
        let texte = [
            "wiki/systeme/router.md": "Ich bin [[router]]. Siehe [[nas]].",
            "wiki/systeme/nas.md": "Am [[router|Router]] und [[router#Ports]].",
            "wiki/systeme/netz/fritzbox.md": "Hinter dem [[router]].",
            "wiki/next/plan.md": "```\n[[router]]\n```\nund `[[router]]`",
            "raw/notiz.md": "[[router]]",
            "index.md": "- [[router]] — Router",
        ]
        let wiki = Wiki(themen: [], dateien: Array(texte.keys).sorted(), texte: texte)
        #expect(wiki.backlinks("wiki/systeme/router.md") == ["wiki/systeme/nas.md", "wiki/systeme/netz/fritzbox.md"])
        #expect(wiki.backlinks("wiki/next/plan.md") == [])
    }

    @Test func `S-068 Quellen aus der Kopfzeile: Wikilink, Adresse, Pfad oder Text`() {
        #expect(WikiQuelle.lesen("[[next-testfaelle]]") == .wikilink("next-testfaelle"))
        #expect(WikiQuelle.lesen("[[next-plan|Plan]]") == .wikilink("next-plan"))
        #expect(WikiQuelle.lesen("https://www.apple.com/de/") == .adresse(URL(string: "https://www.apple.com/de/")!))
        #expect(WikiQuelle.lesen("raw/router-handbuch.md") == .pfad("raw/router-handbuch.md"))
        #expect(WikiQuelle.lesen("`raw/router handbuch.md`") == .pfad("raw/router handbuch.md"))
        #expect(WikiQuelle.lesen("Gespräch mit Anna") == .text("Gespräch mit Anna"))
    }

    @Test func `S-068 Quellen ohne Ordner: Datei mit Endung ist ein Pfad, Sätze bleiben Text`() {
        #expect(WikiQuelle.lesen("handbuch.pdf") == .pfad("handbuch.pdf"))
        #expect(WikiQuelle.lesen("Version 1.5 von neXt") == .text("Version 1.5 von neXt"))
    }

    @Test func `S-068 Nur Dokumente aus dem Wiki öffnen, nie Programme oder Skripte`() {
        let dateien = ["raw/assets/router.png", "raw/handbuch.pdf", "raw/notiz.txt", "raw/setup.command", "raw/start.sh",
                       "raw/Hilfe.app/Contents/Info.plist", "raw/tabelle.xlsx", "raw/makro.scpt"]
        #expect(Wikidatei.darfOeffnen("raw/assets/router.png", dateien: dateien))
        #expect(Wikidatei.darfOeffnen("raw/handbuch.pdf", dateien: dateien))
        #expect(Wikidatei.darfOeffnen("raw/notiz.txt", dateien: dateien))
        #expect(Wikidatei.darfOeffnen("raw/tabelle.xlsx", dateien: dateien))
        #expect(!Wikidatei.darfOeffnen("raw/setup.command", dateien: dateien))
        #expect(!Wikidatei.darfOeffnen("raw/start.sh", dateien: dateien))
        #expect(!Wikidatei.darfOeffnen("raw/makro.scpt", dateien: dateien))
        #expect(!Wikidatei.darfOeffnen("raw/Hilfe.app", dateien: dateien))
        #expect(!Wikidatei.darfOeffnen("raw/fehlt.pdf", dateien: dateien))
    }

    @Test func `S-068 Backlinks im Test-Wiki auf der Platte, einmal für alle Seiten`() throws {
        let fm = FileManager.default
        let ordner = fm.temporaryDirectory.appendingPathComponent("Mothership-Backlinks-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: ordner) }
        let seiten = [
            "wiki/systeme/router.md": "Ich bin [[router]], siehe [[nas]].",
            "wiki/systeme/nas.md": "Am [[router|Router]].",
            "wiki/next/plan.md": "```\n[[router]]\n```\n[[nas#Platz]]",
        ]
        for (pfad, text) in seiten {
            let url = ordner.appendingPathComponent(pfad)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        try "x".write(to: ordner.appendingPathComponent("AGENTS.md"), atomically: true, encoding: .utf8)
        let wiki = try Wiki.lesen(ordner: ordner)
        let verzeichnis = wiki.backlinkVerzeichnis()
        #expect(verzeichnis["wiki/systeme/router.md"] == ["wiki/systeme/nas.md"])
        #expect(verzeichnis["wiki/systeme/nas.md"] == ["wiki/next/plan.md", "wiki/systeme/router.md"])
        #expect(verzeichnis["wiki/next/plan.md"] ?? [] == [])
        for seite in wiki.seiten { #expect((verzeichnis[seite] ?? []) == wiki.backlinks(seite)) }
    }
}
