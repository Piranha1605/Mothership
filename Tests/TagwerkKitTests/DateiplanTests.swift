import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-033 Dateiplan")
struct DateiplanTests {
    /// Ein frischer Ordner in /tmp mit Dateien; dazu ein Ordner daneben, den niemand freigegeben hat.
    func aufbauen() throws -> (frei: URL, fremd: URL) {
        let basis = FileManager.default.temporaryDirectory.appending(path: "tagwerk-dateiplan-\(UUID().uuidString)")
        let frei = basis.appending(path: "Downloads"), fremd = basis.appending(path: "Privat")
        for o in [frei, fremd] { try FileManager.default.createDirectory(at: o, withIntermediateDirectories: true) }
        for name in ["Urlaub.jpg", "Rechnung.pdf", "Brief.docx", "Liste.xlsx", ".versteckt", "ohne Endung"] {
            try Data("x".utf8).write(to: frei.appending(path: name))
        }
        try FileManager.default.createDirectory(at: frei.appending(path: "Bilder"), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: frei.appending(path: "Bilder/Urlaub.jpg"))
        try Data("geheim".utf8).write(to: fremd.appending(path: "Tagebuch.txt"))
        // Eine Verknüpfung im freigegebenen Ordner, die nach draußen zeigt.
        try FileManager.default.createSymbolicLink(at: frei.appending(path: "Abkuerzung"), withDestinationURL: fremd)
        return (frei, fremd)
    }

    @Test("S-033 Der Agent fasst nichts außerhalb der freigegebenen Ordner an")
    func nurFreigegeben() throws {
        let (frei, fremd) = try aufbauen()
        let plan = [
            Verschiebung(von: frei.appending(path: "Rechnung.pdf"), nach: frei.appending(path: "PDFs/Rechnung.pdf")),
            // Raus aus dem Ordner, über „..“, über die Verknüpfung, und eine fremde Datei herein: alles fällt weg.
            Verschiebung(von: frei.appending(path: "Brief.docx"), nach: fremd.appending(path: "Brief.docx")),
            Verschiebung(von: frei.appending(path: "Liste.xlsx"), nach: frei.appending(path: "../Privat/Liste.xlsx")),
            Verschiebung(von: frei.appending(path: "Urlaub.jpg"), nach: frei.appending(path: "Abkuerzung/Urlaub.jpg")),
            Verschiebung(von: fremd.appending(path: "Tagebuch.txt"), nach: frei.appending(path: "Tagebuch.txt")),
            Verschiebung(von: frei.appending(path: "Abkuerzung/Tagebuch.txt"), nach: frei.appending(path: "Texte/Tagebuch.txt")),
        ]
        let geprueft = Dateiplan.pruefen(plan, freigaben: [frei])
        #expect(geprueft.map(\.von.lastPathComponent) == ["Rechnung.pdf"])
        #expect(Dateiplan.innerhalb(frei.appending(path: "PDFs/x.pdf"), freigaben: [frei]))
        #expect(!Dateiplan.innerhalb(frei.appending(path: "../Privat/x"), freigaben: [frei]))
        #expect(!Dateiplan.innerhalb(frei.appending(path: "Abkuerzung/x"), freigaben: [frei]))
        // Ein Ordner, der nur so anfängt wie der freigegebene, ist ein anderer.
        #expect(!Dateiplan.innerhalb(URL(fileURLWithPath: frei.path + "2/x"), freigaben: [frei]))
    }

    @Test("S-033 Ohne KI sortiert der Plan nach Art in Unterordner; Versteckte, Ordner und Verknüpfungen bleiben, Namen kollidieren nicht")
    func ohneKI() throws {
        let (frei, _) = try aufbauen()
        let plan = try Dateiplan.ohneKI(ordner: frei)
        let paare = Dictionary(uniqueKeysWithValues: plan.map { ($0.von.lastPathComponent, $0.nach.path.replacingOccurrences(of: frei.path + "/", with: "")) })
        #expect(paare == ["Rechnung.pdf": "PDFs/Rechnung.pdf", "Brief.docx": "Dokumente/Brief.docx", "Liste.xlsx": "Tabellen/Liste.xlsx",
                          "Urlaub.jpg": "Bilder/Urlaub 2.jpg"])
    }

    @Test("S-033 Was die KI vorschlägt, wird nur mit sauberen Ordnernamen und nur für vorhandene Dateien übernommen")
    func ausKI() throws {
        let (frei, _) = try aufbauen()
        let vorschlag = ["Rechnung.pdf": "Finanzen", "Brief.docx": "../../Privat", "Liste.xlsx": "Finanzen/2026", "Gibtsnicht.txt": "X", "Urlaub.jpg": ""]
        let plan = try Dateiplan.ausVorschlag(vorschlag, ordner: frei)
        let paare = Dictionary(uniqueKeysWithValues: plan.map { ($0.von.lastPathComponent, $0.nach.path.replacingOccurrences(of: frei.path + "/", with: "")) })
        #expect(paare == ["Rechnung.pdf": "Finanzen/Rechnung.pdf", "Brief.docx": "Privat/Brief.docx", "Liste.xlsx": "Finanzen 2026/Liste.xlsx"])
    }

    @Test("S-033 Groß und klein zählen gleich: der echte Dateiname, ein vorhandener Ordner, keine Kollision")
    func schreibweise() throws {
        let (frei, _) = try aufbauen()
        try FileManager.default.createDirectory(at: frei.appending(path: "rechnungen"), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: frei.appending(path: "rechnungen/RECHNUNG.PDF"))
        let plan = try Dateiplan.ausVorschlag(["rechnung.pdf": "Rechnungen"], ordner: frei)
        #expect(plan.map { $0.nach.path.replacingOccurrences(of: frei.path + "/", with: "") } == ["rechnungen/Rechnung 2.pdf"])
        #expect(plan.first?.von.lastPathComponent == "Rechnung.pdf")
    }

    @Test("S-033 Die Antwort der KI wird als Zuordnung Datei zu Ordner gelesen, auch mit Text drumherum")
    func kiAntwort() {
        #expect(Dateiplan.vorschlag(aus: #"Hier: {"Rechnung.pdf": "Finanzen", "Urlaub.jpg": "Reisen"} Fertig."#)
                == ["Rechnung.pdf": "Finanzen", "Urlaub.jpg": "Reisen"])
        #expect(Dateiplan.vorschlag(aus: "kein JSON").isEmpty)
        #expect(Dateiplan.vorschlag(aus: #"{"a": 1}"#).isEmpty)
    }
}

/// Fehler 1.5: In einem Projekt- oder Wiki-Ordner (CLAUDE.md, .git, .obsidian …) verschiebt kein Agent etwas.
struct ProjektordnerTests {
    func ordner(_ inhalt: [String]) throws -> URL {
        let o = FileManager.default.temporaryDirectory.appending(path: "projekt-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: o, withIntermediateDirectories: true)
        for n in inhalt {
            if n.hasPrefix(".") && !n.contains(".md") { try FileManager.default.createDirectory(at: o.appending(path: n), withIntermediateDirectories: true) }
            else { try Data().write(to: o.appending(path: n)) }
        }
        return o
    }

    @Test func `Ordner mit Steuerdateien gilt als Projekt`() throws {
        #expect(Dateiplan.projekt(try ordner(["CLAUDE.md", "index.md"])) == "CLAUDE.md")
        #expect(Dateiplan.projekt(try ordner(["AGENTS.md"])) == "AGENTS.md")
        #expect(Dateiplan.projekt(try ordner([".git", "a.txt"])) == ".git")
        #expect(Dateiplan.projekt(try ordner([".obsidian", "Notiz.md"])) == ".obsidian")
        #expect(Dateiplan.projekt(try ordner(["Rechnung.pdf", "Foto.jpg"])) == nil)
    }

    @Test func `eine einzelne heruntergeladene Datei sperrt den Ordner nicht`() throws {
        #expect(Dateiplan.projekt(try ordner(["package.json", "Rechnung.pdf"])) == nil)
    }
}
