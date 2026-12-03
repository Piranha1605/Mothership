import Foundation
import TagwerkKit

/// Selbsttest für S-033: ein Dateien-Agent in einem frischen Ordner unter /tmp (nie in Ordnern der Person).
extension SelfTest {
    static func dateienAgent(model: AppModel) async {
        let fm = FileManager.default
        let basis = URL(fileURLWithPath: "/private/tmp/Mothership-dateien-\(UUID().uuidString)")
        let frei = basis.appending(path: "Downloads"), fremd = basis.appending(path: "Privat")
        do {
            for o in [frei, fremd] { try fm.createDirectory(at: o, withIntermediateDirectories: true) }
            for name in ["Rechnung.pdf", "Urlaub.jpg", "Brief.docx"] { try Data("x".utf8).write(to: frei.appending(path: name)) }
            try Data("geheim".utf8).write(to: fremd.appending(path: "Tagebuch.txt"))
            try fm.createSymbolicLink(at: frei.appending(path: "Abkuerzung"), withDestinationURL: fremd)
        } catch {
            return check("S-033 der Prüfordner unter /tmp ließ sich anlegen", false, "\(error)")
        }
        defer { try? fm.removeItem(at: basis) }
        let a = model.agenten
        let ki = model.agentenTestKI
        let id = a.neu()
        guard var agent = a.agent(id) else { return }
        agent.name = "Aufräumer"
        agent.auftrag = "Ordne meine Downloads."
        agent.rechte = [.dateien]
        a.aendern(agent)
        await a.laufen(id)
        check("S-033 ohne freigegebenen Ordner sagt der Agent, was fehlt", a.ergebnisse[id]?.text.contains("noch keinen Ordner") == true)
        guard let lesezeichen = Ordnerfreigabe.lesezeichen(frei) else { return check("S-033 der Ordner lässt sich freigeben", false) }
        agent.ordner = [lesezeichen]
        a.aendern(agent)
        // Die KI schlägt vor, auch einen Weg nach draußen: der wird zu einem Ordner drinnen.
        ki.antwort = #"{"Rechnung.pdf": "Finanzen", "Urlaub.jpg": "Reisen", "Brief.docx": "../../Privat", "Tagebuch.txt": "Raus"}"#
        await a.laufen(id)
        let plan = a.plaene[id] ?? []
        check("S-033 der Agent schlägt vor und verschiebt noch nichts",
              plan.count == 3 && fm.fileExists(atPath: frei.appending(path: "Rechnung.pdf").path)
              && ki.rahmen.contains("Rechnung.pdf") && !ki.rahmen.contains("geheim"),
              "\(plan.map { $0.verschiebung.nach.path })")
        check("S-033 kein Ziel liegt außerhalb des freigegebenen Ordners",
              plan.allSatisfy { $0.verschiebung.nach.path.hasPrefix(frei.path + "/") }
              && plan.first { $0.verschiebung.von.lastPathComponent == "Brief.docx" }?.verschiebung.nach.path == frei.appending(path: "Privat/Brief.docx").path)
        // Brief abwählen, verschieben, zurücklegen.
        if let i = a.plaene[id]?.firstIndex(where: { $0.verschiebung.von.lastPathComponent == "Brief.docx" }) { a.plaene[id]?[i].gewaehlt = false }
        let rueck = UndoManager()
        rueck.groupsByEvent = false
        rueck.beginUndoGrouping(); let n = model.planAusfuehren(id, undo: rueck); rueck.endUndoGrouping()
        check("S-033 „Verschieben“ verschiebt nur die gewählten, in ihre Ordner",
              n == 2 && fm.fileExists(atPath: frei.appending(path: "Finanzen/Rechnung.pdf").path)
              && fm.fileExists(atPath: frei.appending(path: "Reisen/Urlaub.jpg").path) && fm.fileExists(atPath: frei.appending(path: "Brief.docx").path))
        check("S-033 außerhalb der Freigabe ist nichts berührt", fm.fileExists(atPath: fremd.appending(path: "Tagebuch.txt").path)
              && ((try? fm.contentsOfDirectory(atPath: fremd.path)) ?? []) == ["Tagebuch.txt"])
        rueck.undo()
        check("S-033 ⌘Z legt die Dateien zurück und räumt die neuen, leeren Ordner weg",
              fm.fileExists(atPath: frei.appending(path: "Rechnung.pdf").path) && fm.fileExists(atPath: frei.appending(path: "Urlaub.jpg").path)
              && !fm.fileExists(atPath: frei.appending(path: "Finanzen").path) && model.hinweis == "Die Dateien liegen wieder am alten Ort.")
        rueck.redo()
        check("S-033 ⌘⇧Z verschiebt sie wieder", fm.fileExists(atPath: frei.appending(path: "Finanzen/Rechnung.pdf").path))
        rueck.undo()
        // Einen zu weit gefassten Ordner gibt Mothership nicht frei.
        check("S-033 die ganze Platte oder den Benutzerordner gibt Mothership nicht frei",
              Ordnerfreigabe.zuWeit(URL(fileURLWithPath: "/")) != nil && Ordnerfreigabe.zuWeit(frei) == nil)
        // Ohne KI: nach Art der Datei.
        model.ki.einstellungen.an = false
        await a.laufen(id)
        check("S-033 ohne KI ordnet der Agent nach Art der Datei",
              Set((a.plaene[id] ?? []).map { $0.verschiebung.nach.deletingLastPathComponent().lastPathComponent }) == ["PDFs", "Bilder", "Dokumente"]
              && a.ergebnisse[id]?.text.contains("ohne KI") == true)
        model.ki.einstellungen.an = true
        // Fehler 1.5: ein Projekt- oder Wiki-Ordner (hier mit CLAUDE.md) bleibt, wie er ist.
        try? Data("Regeln".utf8).write(to: frei.appending(path: "CLAUDE.md"))
        ki.antwort = #"{"CLAUDE.md": "Info", "Rechnung.pdf": "Finanzen"}"#
        await a.laufen(id)
        check("1.5.1 in einem Projekt- oder Wiki-Ordner schlägt der Agent nichts vor",
              (a.plaene[id] ?? []).isEmpty && a.ergebnisse[id]?.text.contains("Projekt- oder Wiki-Ordner") == true
              && fm.fileExists(atPath: frei.appending(path: "CLAUDE.md").path), a.ergebnisse[id]?.text ?? "")
        a.loeschen(id, undo: nil)
        // Fehler 1.5: ein Morgenüberblick mit „Dateien“ fasst trotzdem den Tag zusammen und ordnet nichts.
        model.agenten.hinzufuegen(Morgenueberblick.agent, vorn: true)
        if var m = a.agent(Morgenueberblick.kennung) {
            m.rechte.insert(.dateien)
            m.ordner = [lesezeichen]
            a.aendern(m)
            model.ki.einstellungen.an = false
            await a.laufen(Morgenueberblick.kennung)
            model.ki.einstellungen.an = true
            check("1.5.1 der Morgenüberblick fasst zusammen, auch wenn „Dateien“ gespeichert ist",
                  a.ergebnisse[Morgenueberblick.kennung]?.text.hasPrefix("Guten Morgen!") == true && (a.plaene[Morgenueberblick.kennung] ?? []).isEmpty,
                  a.ergebnisse[Morgenueberblick.kennung]?.text ?? "")
            a.aendern(Morgenueberblick.agent)
        }
    }
}
