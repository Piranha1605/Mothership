import Foundation
import Testing
@testable import TagwerkKit

@Suite("Feintuning 12 Neues Projekt")
struct ProjektTests {
    @Test("Ein Projekt bekommt einen Ordner unter files/projekte und eine Überblicksseite im Thema Projekte")
    func plan() throws {
        let wiki = Wiki(themen: [WikiThema(ordner: "next", titel: "neXt")], dateien: ["wiki/next/next.md"],
                        texte: ["wiki/next/next.md": Wikiseite.neu(titel: "neXt", art: .entity, ordner: "next", datum: "2026-11-20", text: "# neXt\n")])
        let p = try #require(Projekt.plan(name: "Gartenhaus bauen", ziel: "Bis Mai steht das Haus", datum: "2026-12-03",
                                          wiki: wiki, index: "# Index\n"))
        #expect(p.ordner == "files/projekte/gartenhaus-bauen")
        guard case .anlegen(let pfad, let text, let zeile, let index, _) = p.seite else { Issue.record("kein Plan"); return }
        #expect(pfad == "wiki/projekte/gartenhaus-bauen.md")
        #expect(text.contains("# Gartenhaus bauen\n\n**Ziel:** Bis Mai steht das Haus\n"))
        #expect(text.contains("`files/projekte/gartenhaus-bauen`"))
        #expect(text.contains("## Nächste Schritte"))
        #expect(zeile == "- [[gartenhaus-bauen]] — Bis Mai steht das Haus")
        #expect(index.contains("## Projekte\n\(zeile)"))
    }

    @Test("Ohne Namen kein Projekt; ein Ziel ist freiwillig; ein Name, den es schon gibt, wird gemeldet")
    func grenzen() throws {
        let wiki = Wiki(themen: [], dateien: ["wiki/projekte/gartenhaus.md"], texte: [:])
        #expect(Projekt.plan(name: "  ", ziel: "x", datum: "2026-12-03", wiki: wiki, index: "") == nil)
        let ohneZiel = try #require(Projekt.plan(name: "Umzug", ziel: "", datum: "2026-12-03", wiki: wiki, index: ""))
        guard case .anlegen(_, let text, let zeile, _, _) = ohneZiel.seite else { Issue.record("kein Plan"); return }
        #expect(!text.contains("**Ziel:**"))
        #expect(zeile == "- [[umzug]] — Projekt Umzug")
        let doppelt = try #require(Projekt.plan(name: "Gartenhaus", ziel: "", datum: "2026-12-03", wiki: wiki, index: ""))
        #expect(doppelt.seite == .vergeben("wiki/projekte/gartenhaus.md"))
    }

    @Test("Der Befehl für Claude Code wechselt in den Ordner und startet claude, auch mit Leerzeichen und Hochkomma im Pfad")
    func befehl() {
        let skript = Projekt.claudeSkript(ordner: "/Users/x/Mein Wiki/files/projekte/o'neill", claude: "/opt/homebrew/bin/claude")
        #expect(skript == "#!/bin/zsh\ncd '/Users/x/Mein Wiki/files/projekte/o'\\''neill' && exec '/opt/homebrew/bin/claude'\n")
    }
}
