import AppKit
import TagwerkKit

/// S-093: „Ähnliche Seiten“ in Info: noch nicht verlinkte Seiten, „Verlinken“ setzt den Link unter „Verwandt“, ⌘Z nimmt
/// ihn zurück.
extension SelfTest {
    static func aehnliche(model: AppModel) async {
        let wiki = model.wiki
        guard let ordner = wiki.ordner else { return check("S-093 das Test-Wiki ist da", false) }
        await wiki.laden()
        // Die Seiten des Test-Wikis sind dicht verlinkt: die erste Seite (nach Pfad), die ähnliche hat.
        var pfad = ""
        for kandidat in (wiki.wiki?.seiten ?? []).sorted() where kandidat.hasPrefix("wiki/") {
            wiki.gewaehlt = kandidat
            await wiki.aehnlicheRechnen()
            if !wiki.aehnliche.isEmpty { pfad = kandidat; break }
        }
        let url = ordner.appendingPathComponent(pfad)
        let liste = wiki.aehnliche
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let verlinkt = Set(Wikipruefung.links(text).map { Wikipruefung.stamm($0) })
        let zurueck = liste.filter { andere in
            let t = wiki.wiki?.texte[andere] ?? ""
            return Wikipruefung.links(t).map { Wikipruefung.stamm($0) }.contains(Wikipruefung.stamm(pfad))
        }
        check("S-093 Info nennt ähnliche Seiten, keine schon verlinkte (in keiner Richtung)",
              !pfad.isEmpty && liste.count <= 5 && !liste.contains(pfad) && liste.allSatisfy { !verlinkt.contains(Wikipruefung.stamm($0)) }
                  && zurueck.isEmpty, "\(pfad): \(liste.joined(separator: ", "))")
        guard let ziel = liste.first else { return }
        let rueck = UndoManager()
        rueck.groupsByEvent = false
        wiki.aehnlicheVerlinken(ziel, undo: rueck)
        let danach = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        check("S-093 Verlinken setzt den Link unter „Verwandt“; die Seite fällt aus der Liste",
              danach.contains("## Verwandt\n\n- [[\(Wikipruefung.stamm(ziel))]]") && !wiki.aehnliche.contains(ziel))
        await lange { wiki.wiki?.texte[pfad] == danach }
        await wiki.aehnlicheRechnen()
        check("S-093 nach dem Neuladen bleibt die verlinkte Seite draußen", !wiki.aehnliche.contains(ziel), wiki.aehnliche.joined(separator: ", "))
        rueck.undo()
        check("S-093 ⌘Z nimmt den Link zurück", (try? String(contentsOf: url, encoding: .utf8)) == text)
        await wiki.laden()
    }
}
