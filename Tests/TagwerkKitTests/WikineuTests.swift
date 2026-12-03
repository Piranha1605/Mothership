import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-071 Neue Wiki-Seite")
struct WikineuTests {
    static let themen = [WikiThema(ordner: "next", titel: "neXt"), WikiThema(ordner: "systeme", titel: "Systeme und Geräte"),
                         WikiThema(ordner: "vorlagen", titel: "Vorlagen")]
    static let index = "# Index\n\n## neXt\n- [[next]] — neXt\n\n## Vorlagen\n- [[muster]] — Muster\n"

    @Test func `S-071 Neue Seite: Datei, Kopfzeile und Index-Zeile stimmen, das Wiki besteht die Regeln`() throws {
        let fm = FileManager.default
        let ordner = fm.temporaryDirectory.appendingPathComponent("Mothership-Neu-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: ordner) }
        let start = ["wiki/next/next.md": Wikiseite.neu(titel: "neXt", art: .entity, ordner: "next", datum: "2026-11-20",
                                                        text: "# neXt\n\nSiehe [[router-im-flur]] und [[muster]].\n"),
                     "wiki/vorlagen/muster.md": Wikiseite.neu(titel: "Muster", art: .concept, ordner: "vorlagen", datum: "2026-11-20",
                                                              text: "Zu [[next]].\n")]
        let wiki = Wiki(themen: Self.themen, dateien: Array(start.keys).sorted(), texte: start)
        let plan = Wikineu.plan(titel: "Router im Flur", thema: Self.themen[1], art: .entity, satz: "Router im Flur, hängt an der Box",
                                datum: "2026-12-02", wiki: wiki, index: Self.index)
        guard case .anlegen(let pfad, let text, let zeile, let index, let abschnittNeu) = plan else { Issue.record("kein Plan: \(plan)"); return }
        #expect(abschnittNeu)
        #expect(pfad == "wiki/systeme/router-im-flur.md")
        #expect(text == Wikiseite.neu(titel: "Router im Flur", art: .entity, ordner: "systeme", datum: "2026-12-02",
                                      text: "# Router im Flur\n\n"))
        #expect(zeile == "- [[router-im-flur]] — Router im Flur, hängt an der Box")
        // Der neue Abschnitt kommt in der Reihenfolge der Themen: zwischen neXt und Vorlagen.
        #expect(index == "# Index\n\n## neXt\n- [[next]] — neXt\n\n## Systeme und Geräte\n\(zeile)\n\n## Vorlagen\n- [[muster]] — Muster\n")
        // Auf der Platte angelegt besteht das Wiki die Regeln: Kopfzeile, Tags = Ordner, Index-Eintrag, eingehender Link.
        for (p, t) in start.merging([pfad: text], uniquingKeysWith: { a, _ in a }) {
            let url = ordner.appendingPathComponent(p)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try t.write(to: url, atomically: true, encoding: .utf8)
        }
        try index.write(to: ordner.appendingPathComponent("index.md"), atomically: true, encoding: .utf8)
        let gelesen = try Wiki.lesen(ordner: ordner)
        let seite = try #require(gelesen.texte[pfad])
        let kopf = try #require(Kopfzeile.lesen(seite))
        #expect(kopf.tags == ["systeme"] && kopf.art == .entity && kopf.erstellt == "2026-12-02" && kopf.geaendert == "2026-12-02")
        #expect(gelesen.backlinks(pfad) == ["wiki/next/next.md"])
        #expect(Verlinkung.finden(index).map(\.ziel).contains("router-im-flur"))
        // Ohne Satz steht der Titel im Inhaltsverzeichnis; ein Name aus einem toten Link bleibt, wie er war.
        guard case .anlegen(let p2, _, let z2, _, let neu2) = Wikineu.plan(titel: "Fehlt noch", thema: Self.themen[0], art: .concept, satz: " ",
                                                                  datum: "2026-12-02", name: "fehlt-noch", wiki: wiki, index: Self.index)
        else { Issue.record("kein Plan"); return }
        #expect(p2 == "wiki/next/fehlt-noch.md" && z2 == "- [[fehlt-noch]] — Fehlt noch" && !neu2)
    }

    @Test func `S-071 Titel schon vergeben: Hinweis statt zweiter Datei`() {
        let texte = ["wiki/next/next.md": "x", "raw/router-im-flur.md": "roh"]
        let wiki = Wiki(themen: Self.themen, dateien: Array(texte.keys), texte: texte)
        #expect(Wikineu.plan(titel: "neXt", thema: Self.themen[1], art: .entity, satz: "", datum: "2026-12-02", wiki: wiki,
                             index: Self.index) == .vergeben("wiki/next/next.md"))
        // Groß und klein zählen gleich (die Platte des Mac unterscheidet sie nicht).
        let gross = Wiki(themen: Self.themen, dateien: ["wiki/next/Switch-im-Keller.md"], texte: [:])
        #expect(Wikineu.plan(titel: "Switch im Keller", thema: Self.themen[1], art: .entity, satz: "", datum: "2026-12-02", wiki: gross,
                             index: Self.index) == .vergeben("wiki/next/Switch-im-Keller.md"))
        // Auch eine gleichnamige Markdown-Datei im Eingang belegt den Namen (Namen sind im ganzen Wiki eindeutig).
        #expect(Wikineu.plan(titel: "Router im Flur", thema: Self.themen[1], art: .entity, satz: "", datum: "2026-12-02", wiki: wiki,
                             index: Self.index) == .vergeben("raw/router-im-flur.md"))
    }

    @Test func `S-071 Zurücknehmen nimmt die Zeile wieder heraus, der Rest bleibt`() {
        let zeile = "- [[neu]] — Neu"
        let mit = Inhaltsverzeichnis.einfuegen(zeile, abschnitt: "neXt", in: Self.index)
        #expect(Inhaltsverzeichnis.entfernen(zeile, aus: mit) == Self.index)
        #expect(Inhaltsverzeichnis.entfernen("- [[gibt-es-nicht]] — x", aus: Self.index) == Self.index)
        // Hat jemand den Satz der Zeile geändert, wird sie am Link erkannt.
        let geaendert = mit.replacingOccurrences(of: zeile, with: "- [[neu]] — anders beschrieben")
        #expect(Inhaltsverzeichnis.entfernen(zeile, aus: geaendert) == Self.index)
        // Ein Abschnitt, den es vorher schon (leer) gab, bleibt.
        let leer = "# Index\n\n## neXt\n\n## Vorlagen\n- [[muster]] — Muster\n"
        let darin = Inhaltsverzeichnis.einfuegen(zeile, abschnitt: "neXt", in: leer)
        #expect(Inhaltsverzeichnis.entfernen(zeile, aus: darin, abschnittMitnehmen: false) == leer)
        // Ein Abschnitt, der nur für die Seite entstand, geht mit.
        let neu = Inhaltsverzeichnis.einfuegen(zeile, abschnitt: "Systeme und Geräte", in: Self.index,
                                              reihenfolge: Self.themen.map(\.titel))
        #expect(Inhaltsverzeichnis.entfernen(zeile, aus: neu, abschnittMitnehmen: true) == Self.index)
        // Am Ende angehängt: wieder heraus, ohne leere Zeilen zu hinterlassen.
        let hinten = Inhaltsverzeichnis.einfuegen(zeile, abschnitt: "Archiv", in: Self.index)
        #expect(Inhaltsverzeichnis.entfernen(zeile, aus: hinten, abschnittMitnehmen: true) == Self.index)
    }
}
