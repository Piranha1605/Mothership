import AppKit
import TagwerkKit

/// S-085: der Eingang des Test-Wikis: neue Quellen oben in der Liste, „Quellseite anlegen …“ von Hand, ⌘Z.
extension SelfTest {
    static func eingang(model: AppModel) async {
        let wiki = model.wiki
        guard let ordner = wiki.ordner else { return check("S-085 das Test-Wiki ist da", false) }
        let artikel = "raw/artikel-glasfaser.md", datenblatt = "raw/datenblatt-switch.pdf", skript = "raw/setup.command"
        check("S-085 der Eingang zeigt die Rohdateien, die keine Seite nennt; genannte und Bilder unter assets nicht",
              wiki.hatEingang && wiki.neueQuellen == [artikel, datenblatt, skript], wiki.neueQuellen.joined(separator: ", "))
        check("S-085 Titel einer Quelle aus ihrer Überschrift, sonst der Dateiname",
              wiki.quellenTitel(artikel) == "Glasfaser im Haus" && wiki.quellenTitel(datenblatt) == "datenblatt-switch")

        // Eine Quelle wählen: nur lesen, Ablage > Quellseite anlegen … geht.
        wiki.gewaehlt = artikel
        await lange { MenuState.shared.wikiNeueQuelle }
        wiki.bearbeitenBeginnen()
        check("S-085 eine Quelle wählen zeigt sie nur zum Lesen; „Quellseite anlegen …“ geht",
              wiki.imEingang && !wiki.bearbeitet && wiki.gewaehlteIstNeueQuelle && MenuState.shared.wikiNeueQuelle)

        // Quellseite anlegen: Art Quelle, Titel aus der Datei, Pfad im Text und in der Kopfzeile.
        let rueck = UndoManager()
        rueck.groupsByEvent = false
        wiki.quellseiteAnlegen()
        let neu = wiki.neueSeite
        check("S-085 „Quellseite anlegen …“ öffnet „Neue Wiki-Seite“ mit Art Quelle, Titel und Pfad der Rohdatei",
              neu?.art == .source && neu?.titel == "Glasfaser im Haus" && neu?.quelle == artikel)
        rueck.beginUndoGrouping(); let angelegt = wiki.neueSeiteAnlegen(undo: rueck); rueck.endUndoGrouping()
        await lange { wiki.bearbeitet && wiki.gewaehlt?.hasSuffix("/glasfaser-im-haus.md") == true }
        let pfad = wiki.gewaehlt ?? "-"
        let text = (try? String(contentsOf: ordner.appendingPathComponent(pfad), encoding: .utf8)) ?? ""
        check("S-085 die Quellseite nennt die Rohdatei in der Kopfzeile und im Text",
              angelegt && Kopfzeile.lesen(text)?.quellen == [artikel] && Kopfzeile.lesen(text)?.art == .source
                  && text.contains("Quelle: `\(artikel)`"), pfad)
        wiki.bearbeitenBeenden()
        await lange { wiki.neueQuellen == [datenblatt, skript] }
        check("S-085 danach ist die Quelle nicht mehr neu", wiki.neueQuellen == [datenblatt, skript], wiki.neueQuellen.joined(separator: ", "))
        rueck.undo()
        await lange { wiki.neueQuellen.count == 3 }
        check("S-085 ⌘Z nimmt die Quellseite zurück, die Quelle ist wieder neu", wiki.neueQuellen == [artikel, datenblatt, skript]
              && !FileManager.default.fileExists(atPath: ordner.appendingPathComponent(pfad).path))

        // Eine Quelle, die kein Text ist: ein Dokument öffnet im passenden Programm, ein Skript nie.
        WikiModell.quellenGeoeffnetImPruefLauf = []
        wiki.quelleOeffnen(datenblatt)
        wiki.quelleOeffnen(skript)
        check("S-085 ein Datenblatt öffnet im passenden Programm, ein Skript aus dem Eingang nie",
              WikiModell.quellenGeoeffnetImPruefLauf == [datenblatt] && !wiki.quelleDarfOeffnen(skript),
              WikiModell.quellenGeoeffnetImPruefLauf.joined(separator: ", "))
        // Ablage > Quellseite anlegen … steht in der Menüleiste und geht nur bei einer neuen Quelle (wie das offene Menü).
        let punkt = { MenuBarProbe.item(in: "Ablage") { $0.title == "Quellseite anlegen …" } }
        wiki.gewaehlt = datenblatt
        await lange { MenuState.shared.wikiNeueQuelle }
        await lange { MenuBarProbe.isEnabled(punkt()) == true }
        let anBeiQuelle = MenuBarProbe.isEnabled(punkt()) == true
        wiki.gewaehlt = "wiki/systeme/router-im-flur.md"
        await lange { !MenuState.shared.wikiNeueQuelle }
        await lange { MenuBarProbe.isEnabled(punkt()) == false }
        check("S-085 Ablage > Quellseite anlegen … steht in der Menüleiste, geht nur bei einer neuen Quelle",
              anBeiQuelle && MenuBarProbe.isEnabled(punkt()) == false, "Quelle \(anBeiQuelle), Seite \(String(describing: MenuBarProbe.isEnabled(punkt())))")
    }
}
