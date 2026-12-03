import Foundation
import TagwerkKit

/// S-080: die gewählte Seite in eine andere zusammenführen; Links ziehen nach, die gewählte geht in den Papierkorb, ⌘Z.
extension WikiModell {
    /// Seiten, in die die gewählte zusammengeführt werden kann (nur Wiki-Seiten, nicht sie selbst), passend zur Eingabe.
    func zusammenfuehrenZiele(_ eingabe: String) -> [WikiEintrag] {
        let seiten = alleEintraege.values.filter { $0.pfad != gewaehlt && $0.pfad.hasPrefix("wiki/") && Wikischutz.erlaubt($0.pfad) }
        return Schnelloeffnen.treffer(eingabe, seiten: Array(seiten), zuletzt: zuletztGeoeffnet.filter { $0 != gewaehlt },
                                      hoechstens: 50)
    }

    /// Was das Zusammenführen in `ziel` ändern würde; nil, wenn es nicht geht.
    func zusammenfuehrenPlan(in ziel: String) -> Wikiplan? {
        guard darfPflegen, let gewaehlt, let wiki,
              case .success(let plan) = Wikipflege.zusammenfuehren(gewaehlt, in: ziel, wiki: wiki, index: indexText(),
                                                                  datum: Wikibearbeitung.heute()) else { return nil }
        return plan
    }

    /// Für die Vorschau: wie viele Seiten sich ändern und wie viele Links danach auf das Ziel zeigen; nil, wenn es nicht geht.
    func zusammenfuehrenVorschau(in ziel: String) -> (seiten: Int, links: Int)? {
        guard zusammenfuehrenPlan(in: ziel) != nil, let gewaehlt, let wiki else { return nil }
        return Wikipflege.zusammenfuehrenVorschau(gewaehlt, in: ziel, wiki: wiki, index: indexText())
    }

    @discardableResult
    func zusammenfuehren(in ziel: String, undo: UndoManager?) -> Bool {
        guard darfPflegen, let gewaehlt, let frisch = frischesWiki(),
              case .success(let plan) = Wikipflege.zusammenfuehren(gewaehlt, in: ziel, wiki: frisch, index: indexText(),
                                                                  datum: Wikibearbeitung.heute()) else { return false }
        zusammenfuehrenOffen = false
        guard anwenden(plan, name: String(localized: "Zusammenführen"), undo: undo, anlass: .zusammenfuehren) else { return false }
        // Ein Lesezeichen auf der zusammengeführten Seite gilt danach dem Ziel.
        if lesezeichen.contains(gewaehlt) {
            if lesezeichen.contains(ziel) { lesezeichenUmschalten(gewaehlt) } else { lesezeichenUmziehen([gewaehlt: ziel]) }
        }
        // Die zusammengeführte Seite ist weg: das Ziel zeigen.
        self.gewaehlt = ziel
        return true
    }
}
