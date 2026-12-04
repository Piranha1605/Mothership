import AppKit
import TagwerkKit

/// Bilder des Agenten „Quellen beobachten“: `agenten-quellen-einstellung` (ein neuer Agent mit der Vorlage, unten im
/// Formular die Quellen, das Projekt und die Liste) und `agenten-quellen-ergebnis` (ein Ergebnis aus den Selbsttest-Daten,
/// ein Punkt angehakt). `APP_SNAPSHOT_PAGES=agenten-quellen` macht nur diese. Was die Bilder ändern, legen sie zurück.
extension Snapshot {
    static func quellenBilder(model: AppModel, dir: String, mode: String, only: Set<String>?) async {
        func gewollt(_ name: String) -> Bool { only == nil || only?.contains("agenten-quellen") == true || only?.contains(name) == true }
        guard gewollt("agenten-quellen-einstellung") || gewollt("agenten-quellen-ergebnis") else { return }
        let vorher = model.agenten.liste
        let spalte = model.showsRightColumn
        // Ohne rechte Spalte ist die Form des Agenten die Rollansicht ganz rechts.
        model.showsRightColumn = false
        let agent = TestDaten.quellenAgent()
        model.agenten.liste = Agentenliste([agent])
        model.agenten.gewaehlt = agent.id
        model.sidebar = .agenten

        if gewollt("agenten-quellen-einstellung") {
            try? await Task.sleep(for: .seconds(1))
            if let rollen = Hauptfenster.fenster?.contentView.flatMap(rechteRollansicht) {
                rollen.documentView?.scroll(NSPoint(x: 0, y: rollen.documentView?.bounds.height ?? 0))
            }
            try? await Task.sleep(for: .seconds(0.5))
            capture(to: "\(dir)/agenten-quellen-einstellung-\(mode).png")
        }
        if gewollt("agenten-quellen-ergebnis") {
            let w = TestDaten.wachergebnis()
            model.agenten.wachergebnisMerken(w, fuer: agent.id)
            model.agenten.quellenAuswahl[agent.id] = [w.befunde[0].id]
            try? await Task.sleep(for: .seconds(0.5))
            if let rollen = Hauptfenster.fenster?.contentView.flatMap(rechteRollansicht) {
                rollen.documentView?.scroll(.zero)
            }
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/agenten-quellen-ergebnis-\(mode).png")
        }
        // Löschen nimmt auch Ergebnis und Stand des Agenten mit.
        model.agenten.loeschen(agent.id, undo: nil)
        model.agenten.liste = vorher
        model.showsRightColumn = spalte
    }
}
