import Foundation
import TagwerkKit

/// Feintuning 12: ein neues Projekt im Wiki: Ordner unter `files/projekte` und eine Überblicksseite.
extension WikiModell {
    /// Der Ordner des Projekts, wenn die gewählte Seite der Überblick eines Projekts ist (relativ zum Wiki-Ordner).
    var projektOrdner: String? {
        guard let pfad = gewaehlt, pfad.hasPrefix("wiki/\(Projekt.thema.ordner)/"), pfad.hasSuffix(".md") else { return nil }
        return "files/projekte/\(((pfad as NSString).lastPathComponent as NSString).deletingPathExtension)"
    }

    func projektPlan(name: String, ziel: String) -> Projekt.Plan? {
        guard let wiki else { return nil }
        return Projekt.plan(name: name, ziel: ziel, datum: Wikibearbeitung.heute(), wiki: wiki, index: indexText())
    }

    /// Legt Ordner und Seite an und zeigt die Seite. ⌘Z nimmt die Seite zurück (der leere Ordner bleibt).
    @discardableResult
    func projektAnlegen(name: String, ziel: String, undo: UndoManager?) -> Bool {
        guard zustand == .bereit, !bearbeitet, let plan = projektPlan(name: name, ziel: ziel),
              case .anlegen = plan.seite, let ordner = adresse(plan.ordner) else { return false }
        do {
            try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        } catch {
            schreibfehler = String(localized: "Der Ordner des Projekts ließ sich nicht anlegen: \(error.localizedDescription)")
            return false
        }
        neueSeite = NeueSeite(titel: name, thema: Projekt.thema, art: .concept, satz: ziel, index: indexText(), projekt: true)
        let geklappt = neueSeiteAnlegen(undo: undo)
        // Ging es nicht, bleibt das Fenster „Neue Wiki-Seite“ zu: der Fehler steht im Fenster „Neues Projekt“.
        if !geklappt { neueSeite = nil }
        return geklappt
    }
}
