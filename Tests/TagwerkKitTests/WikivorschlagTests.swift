import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-088 Vorschläge")
struct WikivorschlagTests {
    let dateien = ["wiki/a.md": "A alt", "wiki/b.md": "B alt", "index.md": "# Index\n"]

    var vorschlag: Wikivorschlag {
        Wikivorschlag(titel: "Test", warum: "Weil.", aenderungen: [
            .init(pfad: "wiki/a.md", vorher: "A alt", nachher: "A neu"),
            .init(pfad: "wiki/c.md", vorher: nil, nachher: "C neu"),
            .init(pfad: "index.md", vorher: "# Index\n", nachher: "# Index\n- [[c]]\n"),
        ], log: "## [2026-12-02] ingest | Test")
    }

    @Test func `S-088 anwenden, teilweise anwenden, zurücknehmen`() {
        let alle = Set(vorschlag.aenderungen.map(\.pfad))
        let plan = vorschlag.plan(auswahl: alle, jetzt: dateien)
        let danach = plan.angewendet(auf: dateien)
        #expect(danach["wiki/a.md"] == "A neu" && danach["wiki/c.md"] == "C neu" && danach["index.md"]?.contains("[[c]]") == true)
        #expect(danach["wiki/b.md"] == "B alt")
        // Teilweise: nur die neue Seite.
        let teil = vorschlag.plan(auswahl: ["wiki/c.md"], jetzt: dateien).angewendet(auf: dateien)
        #expect(teil["wiki/a.md"] == "A alt" && teil["wiki/c.md"] == "C neu" && teil["index.md"] == "# Index\n")
        // Zurück: alles wie vorher, die neue Seite wieder weg.
        let vorher = dateien.filter { plan.betroffen.contains($0.key) }
        let zurueck = plan.umkehrung(vorher: vorher).angewendet(auf: danach)
        #expect(zurueck == dateien)
    }

    @Test func `S-088 Konflikt: inzwischen geänderte oder angelegte Seite wird nicht überschrieben`() {
        var jetzt = dateien
        jetzt["wiki/a.md"] = "A von Hand geändert"
        jetzt["wiki/c.md"] = "C von Hand angelegt"
        #expect(vorschlag.konflikte(jetzt: jetzt) == ["wiki/a.md", "wiki/c.md"])
        let plan = vorschlag.plan(auswahl: Set(vorschlag.aenderungen.map(\.pfad)), jetzt: jetzt)
        #expect(plan.schreiben.keys.sorted() == ["index.md"])
        // Eine gelöschte Seite, die der Vorschlag ändern wollte, ist auch ein Konflikt.
        jetzt.removeValue(forKey: "wiki/a.md")
        #expect(vorschlag.konflikte(jetzt: jetzt).contains("wiki/a.md"))
        // Steht schon so da: kein Konflikt, nichts zu tun.
        var gleich = dateien
        gleich["wiki/a.md"] = "A neu"
        #expect(vorschlag.konflikte(jetzt: gleich).isEmpty && vorschlag.schonDa(jetzt: gleich) == ["wiki/a.md"])
    }

    @Test func `S-088 nie Quellen, Dateien, Log oder außerhalb`() {
        let v = Wikivorschlag(titel: "x", warum: "y", aenderungen: [
            .init(pfad: "raw/q.md", vorher: nil, nachher: "x"), .init(pfad: "files/privat/a.md", vorher: nil, nachher: "x"),
            .init(pfad: "log.md", vorher: "", nachher: "x"), .init(pfad: "../aussen.md", vorher: nil, nachher: "x"),
            .init(pfad: "wiki/bild.png", vorher: nil, nachher: "x"), .init(pfad: "wiki/ok.md", vorher: nil, nachher: "x"),
        ])
        #expect(v.aenderungen.map(\.pfad) == ["wiki/ok.md"])
    }

    @Test func `S-088 Log anhängen und Ablage übersteht einen Neustart`() throws {
        #expect(Wikivorschlag.logAngehaengt("## b", an: "# Log\n\n## a\n") == "# Log\n\n## a\n\n## b\n")
        #expect(Wikivorschlag.logAngehaengt("## b", an: "") == "## b\n")
        let ordner = FileManager.default.temporaryDirectory.appendingPathComponent("vorschlaege-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: ordner) }
        let ablage = Vorschlagsablage(ordner: ordner)
        let vorschlag = vorschlag
        var alt = self.vorschlag
        alt.datum = Date(timeIntervalSince1970: 1_700_000_000)
        try ablage.speichern(alt)
        try ablage.speichern(vorschlag)
        try Data("kaputt".utf8).write(to: ordner.appendingPathComponent("x.json"))
        let neu = Vorschlagsablage(ordner: ordner).liste()
        #expect(neu.map(\.id) == [vorschlag.id, alt.id] && neu.first?.aenderungen == vorschlag.aenderungen && neu.first?.log == vorschlag.log)
        ablage.entfernen(alt.id)
        #expect(ablage.liste().map(\.id) == [vorschlag.id])
    }

    @Test func `S-088 Unterschied zeigt Änderungen mit Umfeld`() {
        let alt = (1...20).map { "z\($0)" }.joined(separator: "\n")
        let neu = alt.replacingOccurrences(of: "z10\n", with: "zehn\n")
        let teile = Zeilendiff.ausschnitte(Zeilendiff.vergleichen(alt, neu), umfeld: 2)
        #expect(teile.first == .ausgelassen(7) && teile.last == .ausgelassen(8))
        #expect(teile.contains(.zeile(.weg("z10"))) && teile.contains(.zeile(.neu("zehn"))))
        #expect(Zeilendiff.ausschnitte(Zeilendiff.vergleichen(alt, alt)).isEmpty)
    }

    @Test func `S-088 ein Vorschlag fasst nur Seiten und das Inhaltsverzeichnis an, jeden Pfad einmal`() throws {
        let pfade = ["wiki/a.md", "index.md", "AGENTS.md", "CLAUDE.md", "log.md", "raw/q.md", "files/x.md", ".obsidian/a.md",
                     "wiki/.claude/a.md", "wiki/../raw/q.md", "/etc/a.md", "wiki/b.txt", "wiki//c.md", "wiki/a.md"]
        let v = Wikivorschlag(titel: "t", warum: "w", aenderungen: pfade.enumerated().map { .init(pfad: $0.element, vorher: nil, nachher: "\($0.offset)") })
        #expect(v.aenderungen.map(\.pfad) == ["wiki/a.md", "index.md"] && v.aenderungen[0].nachher == "0")
        // Auch ein gespeicherter Vorschlag (von Hand oder von einer KI geschrieben) geht durch dieselbe Prüfung.
        let json = #"{"id":"\#(UUID().uuidString)","datum":"2026-12-02T10:00:00Z","titel":"t","warum":"w","aenderungen":[{"pfad":"AGENTS.md","nachher":"x"},{"pfad":"wiki/a.md","nachher":"1"},{"pfad":"wiki/a.md","nachher":"2"}]}"#
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        let gelesen = try d.decode(Wikivorschlag.self, from: Data(json.utf8))
        #expect(gelesen.aenderungen.map(\.nachher) == ["1"])
    }
}
