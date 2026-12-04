import AppKit
import TagwerkKit

/// Klickprobe des Agenten „Quellen beobachten“: ein neuer Agent über Ablage > Neuer Agent (⌃⌘N) bekommt die Erlaubnis auf
/// dem Weg des Schalters; seine Felder zeigen die Vorlage. Dann ein Ergebnis aus den Selbsttest-Daten: ein Häkchen,
/// „Freigeben“ legt eine Aufgabe in „HATS“ im Test-Speicher an (die Rückfrage nach der Liste wird bejaht), ⌘Z über den
/// Rückgängig-Verlauf des Fensters nimmt sie zurück, „Ablehnen“ nimmt einen Punkt weg. SwiftUI-Knöpfe sind keine
/// NSButtons; darum gehen Häkchen und Knöpfe über das Modell, wie in den übrigen Abschnitten der Agenten.
extension ClickProbe {
    /// Die Eingabefelder unter einer Ansicht (SwiftUI-Textfelder sind NSTextFields, Beschriftungen nicht).
    static func textfelder(in view: NSView) -> [NSTextField] {
        ((view as? NSTextField).map { [$0] } ?? []) + view.subviews.flatMap { textfelder(in: $0) }
    }

    static func quellen(model: AppModel, window: NSWindow) async {
        guard await performMenu(key: "n", modifiers: [.command, .control]), let id = model.agenten.gewaehlt,
              let neu = model.agenten.agent(id) else {
            return check("Quellen: Neuer Agent (⌃⌘N) für den Agenten „Quellen beobachten“", false)
        }
        defer { model.agenten.loeschen(id, undo: nil) }
        model.agenten.aendern(AgentenModell.mitQuellen(neu))
        try? await Task.sleep(for: .milliseconds(600))
        // Die Form kann eine Liste sein, die nur sichtbare Zeilen baut: jede Zeile einmal ins Bild rollen und sammeln.
        var felder = Set(textfelder(in: window.contentView ?? NSView()).map(\.stringValue))
        for tabelle in allTables(in: window.contentView ?? NSView()) where tabelle.numberOfRows > 8 {
            for zeile in 0..<tabelle.numberOfRows {
                tabelle.scrollRowToVisible(zeile)
                try? await Task.sleep(for: .milliseconds(40))
                felder.formUnion(textfelder(in: tabelle).map(\.stringValue))
            }
        }
        let vorlage = Beobachtung.vorlage
        check("Quellen: ein neuer Agent mit „Quellen beobachten“ hat die Vorlage und täglich 7:30",
              model.agenten.agent(id)?.beobachtung == vorlage && model.agenten.agent(id)?.start == .taeglich(stunde: 7, minute: 30))
        check("Quellen: die Felder „Projekt“ und „Schwerpunkt“ zeigen die Vorlage",
              felder.contains(vorlage.projekt) && felder.contains(vorlage.schwerpunkt), "\(felder.sorted())")

        // Ergebnis aus den Selbsttest-Daten.
        let w = TestDaten.wachergebnis()
        model.agenten.wachergebnisMerken(w, fuer: id)
        try? await Task.sleep(for: .milliseconds(400))
        let speicher = model.speicher
        func inHATS() async -> Int { ((try? await speicher.aufgaben()) ?? []).filter { $0.liste == "HATS" }.count }
        model.agenten.quellenAuswahl[id] = [w.befunde[0].id]
        try? await Task.sleep(for: .milliseconds(300))
        var gefragt = false
        if case .listeFehlt(let name) = model.quellenFreigeben(id) {
            // Die Ansicht fragt „Liste „HATS“ anlegen?“; „Anlegen und freigeben“ tut genau dies.
            gefragt = name == "HATS"
            if model.quellenListeAnlegen(name) != nil { model.quellenFreigeben(id) }
        }
        try? await Task.sleep(for: .milliseconds(400))
        let angelegt = await inHATS()
        check("Quellen: Häkchen und „Freigeben“ legen nach der Rückfrage 1 Aufgabe in „HATS“ an",
              gefragt && angelegt == 1 && model.agenten.wachergebnisse[id]?.befunde.contains { $0.id == w.befunde[0].id } == false,
              "gefragt \(gefragt), \(angelegt) Aufgaben")
        // Der Menübefehl Rückgängig erreicht ein Fenster im Hintergrund nicht; darum der Verlauf des Fensters (wie S-005).
        check("Quellen: das Fenster kennt „Rückgängig: Punkte freigeben“", window.undoManager?.undoActionName == "Punkte freigeben",
              window.undoManager?.undoActionName ?? "-")
        window.undoManager?.undo()
        try? await Task.sleep(for: .milliseconds(400))
        let zurueck = await inHATS()
        check("Quellen: ⌘Z nimmt die Aufgabe zurück, der Punkt steht wieder da",
              zurueck == 0 && model.agenten.wachergebnisse[id]?.befunde.map(\.id) == w.befunde.map(\.id), "\(zurueck) Aufgaben")

        model.agenten.quellenAuswahl[id] = [w.befunde[1].id]
        try? await Task.sleep(for: .milliseconds(300))
        model.quellenAblehnen(id)
        try? await Task.sleep(for: .milliseconds(300))
        check("Quellen: „Ablehnen“ nimmt den Punkt weg",
              model.agenten.wachergebnisse[id]?.befunde.contains { $0.id == w.befunde[1].id } == false)
    }
}
