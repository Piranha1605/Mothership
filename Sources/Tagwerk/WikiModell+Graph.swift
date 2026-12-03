import Foundation
import TagwerkKit

/// S-078: der Graph statt der Seite in der Mitte; ein Klick auf einen Punkt öffnet die Seite.
extension WikiModell {
    /// Der Graph lässt sich zeigen, wenn ein Wiki da ist und gerade nicht bearbeitet wird.
    var darfGraph: Bool { zustand == .bereit && !bearbeitet }

    /// Graph zeigen oder wieder die Seite (Werkzeugleiste, Darstellung > Graph des Wikis ⌥⌘G).
    func graphUmschalten() {
        if graph.offen { graph.schliessen() } else if darfGraph { nebenansicht = nil; graph.offen = true }
        MenuState.shared.wikiGraphOffen = graph.offen
    }

    /// Ein Punkt im Graphen: die Seite wählen und zeigen.
    func graphOeffnen(_ pfad: String) {
        gewaehlt = pfad
        graph.schliessen()
        MenuState.shared.wikiGraphOffen = false
    }
}

/// S-081: die Wiki-Seiten für die Suche in der Werkzeugleiste, einmal vereinfacht, bis sich das Wiki ändert.
extension WikiModell {
    var suchseiten: [WikiSuchseite] {
        if let suchCache { return suchCache }
        guard let wiki else { return [] }
        let seiten = wiki.seiten.map { pfad in
            let text = wiki.texte[pfad] ?? ""
            return WikiSuchseite(pfad: pfad, titel: alleEintraege[pfad]?.titel ?? (pfad as NSString).lastPathComponent,
                                 tags: Kopfzeile.lesen(text)?.tags ?? [], text: text)
        }
        suchCache = seiten
        return seiten
    }
}
