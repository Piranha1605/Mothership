import Foundation
import TagwerkKit

/// S-093: „Ähnliche Seiten“ in Info: bis zu fünf Seiten, die der gewählten ähneln und noch nicht mit ihr verlinkt sind,
/// gerechnet auf dem Mac ohne KI-Modell (im Hintergrund, nach jeder Änderung neu). „Verlinken“ setzt einen Link unter
/// „Verwandt“; ⌘Z nimmt ihn zurück.
extension WikiModell {
    /// Rechnet die ähnlichen Seiten der gewählten Seite (den Index nur, wenn sich das Wiki geändert hat).
    func aehnlicheRechnen() async {
        guard let pfad = gewaehlt, let wiki else { aehnliche = []; aehnlichFuer = nil; return }
        if aehnlichFuer != pfad { aehnliche = []; aehnlichFuer = pfad }
        let stand = aehnlichStand
        let index: Wikiaehnlich.Index
        if let fertig = aehnlichIndex, aehnlichIndexStand == stand {
            index = fertig
        } else {
            let texte = wiki.texte
            index = await Task.detached(priority: .utility) { Wikiaehnlich.index(texte) }.value
            guard stand == aehnlichStand else { return }
            aehnlichIndex = index
            aehnlichIndexStand = stand
        }
        let liste = Wikiaehnlich.aehnliche(zu: pfad, index: index)
        guard gewaehlt == pfad, stand == aehnlichStand else { return }
        if liste != aehnliche { aehnliche = liste }
    }

    /// „Verlinken“: in der gewählten Seite ein Link auf `ziel` unter „Verwandt“.
    func aehnlicheVerlinken(_ ziel: String, undo: UndoManager?) {
        guard let pfad = gewaehlt, aehnlichFuer == pfad, ziel != pfad, aehnliche.contains(ziel), !bearbeitet, let url = adresse(pfad),
              let alt = try? String(contentsOf: url, encoding: .utf8), !alt.contains("\r") else { return }
        var neu = Wikiaehnlich.verlinken(alt, mit: Wikipruefung.stamm(ziel))
        if Wikipruefung.kopf(neu)?["updated"] != nil { neu = Kopfzeile.setzen("updated", Self.heute, in: neu) }
        var plan = Wikiplan()
        plan.schreiben[pfad] = neu
        let name = String(localized: "Verlinken")
        undo?.beginUndoGrouping()
        defer {
            undo?.setActionName(name)
            undo?.endUndoGrouping()
        }
        guard anwenden(plan, name: name, undo: undo) else { return }
        // Gleich aus der Liste (das Neulesen danach rechnet sie ohnehin neu).
        aehnliche.removeAll { $0 == ziel }
    }
}
