import AppKit
import TagwerkKit

/// S-066: die Seite Wiki über ⌥⌘9 öffnen und jede Seite der Liste wählen, wie mit der Maus (Test-Wiki in /tmp).
extension ClickProbe {
    static func wiki(model: AppModel, sidebar: NSTableView, window: NSWindow) async {
        let wiki = model.wiki
        model.post.ort = nil
        model.modelle.seite = nil
        model.sidebar = .startseite
        try? await Task.sleep(for: .milliseconds(300))
        if await performMenu(key: "9", modifiers: [.command, .option]) {
            try? await Task.sleep(for: .milliseconds(400))
            check("S-066 ⌥⌘9 öffnet die Seite Wiki", model.sidebar == .wiki)
        } else {
            check("S-066 Darstellung > Wiki (⌥⌘9) ist in der Menüleiste", false)
        }
        guard let next = wiki.ordner ?? wiki.vorschlag else {
            return check("S-066 das Test-Wiki ist da", false)
        }
        await wiki.waehlen(next)
        model.sidebar = .wiki
        try? await Task.sleep(for: .milliseconds(600))
        guard let content = window.contentView,
              // Die Wiki-Liste ist die erste Liste rechts der Seitenleiste (die rechte Spalte liegt weiter rechts).
              let liste = allTables(in: content).filter({ $0 !== sidebar })
                  .min(by: { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }) else {
            return check("S-066 die Liste der Wiki-Seiten ist zu sehen", false)
        }
        // S-089: die erste Zeile ist „Wiki prüfen“.
        let alleZeilen = Array((0..<liste.numberOfRows).filter { selectable(row: $0, in: liste) }.dropFirst())
        let alle = wiki.gruppen.flatMap(\.eintraege).map(\.pfad)
        // S-085: ganz oben die neuen Quellen des Eingangs. S-076: unter den Seiten die Tags; sie filtern die Liste und
        // werden hier nicht als Seiten gewählt.
        let quellen = wiki.neueQuellen
        check("S-066 die Liste hat oben je neue Quelle eine Zeile, dann eine je Seite, darunter je Tag eine",
              alleZeilen.count == quellen.count + alle.count + wiki.tags.count,
              "\(alleZeilen.count) statt \(quellen.count) + \(alle.count) + \(wiki.tags.count)")
        let quellenZeilen = Array(alleZeilen.prefix(quellen.count))
        let zeilen = Array(alleZeilen.dropFirst(quellen.count).prefix(alle.count))
        // S-076: eine Tag-Zeile wählen filtert die Liste; die gewählte Seite bleibt.
        if let tagZeile = alleZeilen.dropFirst(quellen.count + alle.count).first, let tag = wiki.tags.first {
            let seite = wiki.gewaehlt
            await click(row: tagZeile, in: liste)
            check("S-076 Klick auf ein Tag filtert die Liste, die gewählte Seite bleibt",
                  wiki.tagFilter == tag.name && wiki.gewaehlt == seite, "\(wiki.tagFilter ?? "-"), \(wiki.gewaehlt ?? "-")")
            wiki.tagFilter = nil
            try? await Task.sleep(for: .milliseconds(400))
        }
        var erreicht = Set<String>()
        for zeile in zeilen {
            let vorher = wiki.gewaehlt
            await click(row: zeile, in: liste)
            if let gewaehlt = wiki.gewaehlt, gewaehlt != vorher { erreicht.insert(gewaehlt) }
        }
        check("S-066 jede Seite der Liste lässt sich wählen", erreicht == Set(alle),
              "\(erreicht.count) von \(alle.count)")
        check("S-066 die gewählte Seite steht in der Mitte", wiki.gewaehlteSeite != nil)

        // S-077: ein Lesezeichen steht oben in der Liste; ein Klick darauf öffnet seine Seite, die Zeile bleibt markiert.
        let router = "wiki/systeme/router-im-flur.md"
        wiki.gewaehlt = "wiki/next/next.md"
        wiki.lesezeichenUmschalten(router)
        try? await Task.sleep(for: .milliseconds(500))
        if let erste = (0..<liste.numberOfRows).filter({ selectable(row: $0, in: liste) }).dropFirst(wiki.neueQuellen.count + 1).first {
            await click(row: erste, in: liste)
            check("S-077 Klick auf ein Lesezeichen öffnet seine Seite, die Lesezeichen-Zeile bleibt markiert",
                  wiki.gewaehlt == router && liste.selectedRow == erste, "\(wiki.gewaehlt ?? "-"), Zeile \(liste.selectedRow)")
        }
        wiki.lesezeichenUmschalten(router)
        try? await Task.sleep(for: .milliseconds(400))

        // S-078: ⌥⌘G über das echte Menü zeigt den Graphen in der Mitte, noch einmal ⌥⌘G die Seite. Mausklicks erreichen ein
        // Fenster im Hintergrund nicht; den Klick auf einen Punkt prüft der Selbsttest über dieselbe Treffer-Rechnung.
        for titel in MenuBarProbe.menuTitles { _ = MenuBarProbe.item(in: titel) { _ in false } }
        if await performMenu(key: "g", modifiers: [.command, .option]) {
            try? await Task.sleep(for: .milliseconds(800))
            let zustand = wiki.graph
            check("S-078 ⌥⌘G zeigt den Graphen mit allen Seiten", zustand.offen && zustand.flaeche.width > 100
                  && Set(wiki.wiki?.seiten ?? ["-"]).isSubset(of: Set(zustand.graph.knoten.map(\.pfad))),
                  "Fläche \(zustand.flaeche)")
            for titel in MenuBarProbe.menuTitles { _ = MenuBarProbe.item(in: titel) { _ in false } }
            _ = await performMenu(key: "g", modifiers: [.command, .option])
            try? await Task.sleep(for: .milliseconds(400))
            check("S-078 noch einmal ⌥⌘G zeigt wieder die Seite", !zustand.offen && !zustand.rechnet)
        } else {
            check("S-078 Darstellung > Graph des Wikis (⌥⌘G) ist in der Menüleiste", false)
        }

        // S-067: Gehe zu > Zurück und Vor über das echte Menü (⌃⌘Z, ⌃⌘V), nach den Klicks in die Liste.
        let letzte = wiki.gewaehlt
        // SwiftUI frischt Menüpunkte erst beim Öffnen auf: die Menüs einmal „öffnen“ wie beim Klick (wie bei E-Mail).
        func menueAuffrischen() { for titel in MenuBarProbe.menuTitles { _ = MenuBarProbe.item(in: titel) { _ in false } } }
        menueAuffrischen()
        if await performMenu(key: "z", modifiers: [.command, .control]) {
            try? await Task.sleep(for: .milliseconds(300))
            let davor = wiki.gewaehlt
            check("S-067 ⌃⌘Z geht zur Seite davor", davor != nil && davor != letzte)
            menueAuffrischen()
            _ = await performMenu(key: "v", modifiers: [.command, .control])
            try? await Task.sleep(for: .milliseconds(300))
            check("S-067 ⌃⌘V geht wieder vor", wiki.gewaehlt == letzte)
        } else {
            check("S-067 Gehe zu > Zurück (⌃⌘Z) ist in der Menüleiste", false)
        }

        // S-072: Info rechts und Bearbeiten über das echte Menü (⇧⌘E), wieder Fertig mit demselben Kürzel.
        model.showsRightColumn = true
        model.rechteSpalte = .info
        wiki.gewaehlt = "wiki/systeme/router-im-flur.md"
        try? await Task.sleep(for: .milliseconds(400))
        check("S-072 Info zeigt zur gewählten Seite ihre Angaben und Backlinks",
              wiki.gewaehlteSeite?.kopf != nil && !(wiki.gewaehlteSeite?.backlinks.isEmpty ?? true))
        menueAuffrischen()
        if await performMenu(key: "e", modifiers: [.command, .shift]) {
            try? await Task.sleep(for: .milliseconds(500))
            check("S-072 ⇧⌘E öffnet die Seite im Editor", wiki.bearbeitet)
            menueAuffrischen()
            _ = await performMenu(key: "e", modifiers: [.command, .shift])
            try? await Task.sleep(for: .milliseconds(500))
            check("S-072 ⇧⌘E noch einmal: Fertig", !wiki.bearbeitet)
        } else {
            check("S-072 Bearbeiten > Seite bearbeiten (⇧⌘E) ist in der Menüleiste", false)
        }

        // S-073: auf der Seite Wiki öffnet ⌥⌘R „Seite umbenennen“ (sonst gilt es „Notiz umbenennen“).
        wiki.gewaehlt = "wiki/systeme/router-im-flur.md"
        menueAuffrischen()
        if await performMenu(key: "r", modifiers: [.command, .option]) {
            try? await Task.sleep(for: .milliseconds(400))
            check("S-073 ⌥⌘R öffnet auf der Seite Wiki „Seite umbenennen“", wiki.umbenennenOffen)
            wiki.umbenennenOffen = false
            try? await Task.sleep(for: .milliseconds(300))
        } else {
            check("S-073 ⌥⌘R ist auf der Seite Wiki belegt", false)
        }

        // S-071: auf der Seite Wiki legt ⌘N eine Wiki-Seite an (das Fenster öffnet), nicht einen Termin.
        menueAuffrischen()
        if await performMenu(key: "n", modifiers: [.command]) {
            try? await Task.sleep(for: .milliseconds(400))
            check("S-071 ⌘N öffnet auf der Seite Wiki „Neue Wiki-Seite“", wiki.neueSeite != nil && model.entwurf == nil)
            wiki.neueSeite = nil
            try? await Task.sleep(for: .milliseconds(300))
        } else {
            check("S-071 ⌘N ist auf der Seite Wiki belegt", false)
        }

        // S-074: ⇧⌘O öffnet „Schnell öffnen“ auch von einer anderen Seite aus und wechselt zur Seite Wiki.
        model.sidebar = .aufgaben
        try? await Task.sleep(for: .milliseconds(400))
        menueAuffrischen()
        if await performMenu(key: "o", modifiers: [.command, .shift]) {
            try? await Task.sleep(for: .milliseconds(400))
            check("S-074 ⇧⌘O öffnet „Schnell öffnen“ und wechselt zur Seite Wiki", model.sidebar == .wiki && wiki.schnellOeffnenOffen)
            // Pfeil nach unten, Return: die zweite Zeile öffnet; dann Escape schließt ein neu geöffnetes Feld.
            let zweite = wiki.schnellTreffer("").dropFirst().first?.pfad
            if let blatt = Hauptfenster.fenster?.attachedSheet {
                taste(in: blatt, zeichen: String(UnicodeScalar(NSDownArrowFunctionKey)!), code: 125)
                try? await Task.sleep(for: .milliseconds(300))
                taste(in: blatt, zeichen: "\r", code: 36)
                try? await Task.sleep(for: .milliseconds(500))
                check("S-074 ↓ und Return öffnen die zweite Zeile", zweite != nil && wiki.gewaehlt == zweite && !wiki.schnellOeffnenOffen,
                      "\(wiki.gewaehlt ?? "-") statt \(zweite ?? "-"), erste \(wiki.schnellTreffer("").first?.pfad ?? "-")")
            } else {
                check("S-074 das Blatt „Schnell öffnen“ ist da", false)
            }
            wiki.schnellOeffnenOffen = true
            try? await Task.sleep(for: .milliseconds(600))
            if let blatt = Hauptfenster.fenster?.attachedSheet {
                taste(in: blatt, zeichen: "\u{1b}", code: 53)
                try? await Task.sleep(for: .milliseconds(500))
                check("S-074 Escape schließt „Schnell öffnen“", !wiki.schnellOeffnenOffen)
            }
            wiki.schnellOeffnenOffen = false
            try? await Task.sleep(for: .milliseconds(300))
            // Beim Bearbeiten geht es nicht.
            wiki.bearbeitenBeginnen()
            try? await Task.sleep(for: .milliseconds(300))
            menueAuffrischen()
            check("S-074 beim Bearbeiten geht „Schnell öffnen“ nicht",
                  MenuBarProbe.isEnabled(MenuBarProbe.item(in: "Gehe zu") { $0.title == "Schnell öffnen …" }) == false)
            wiki.bearbeitenBeenden()
            try? await Task.sleep(for: .milliseconds(300))
        } else {
            check("S-074 ⇧⌘O ist belegt", false)
        }

        // S-085: eine neue Quelle oben in der Liste wählen, Ablage > Quellseite anlegen … öffnet das Fenster, Escape schließt.
        model.sidebar = .wiki
        try? await Task.sleep(for: .milliseconds(400))
        if let zeile = quellenZeilen.first, let quelle = quellen.first {
            await click(row: zeile, in: liste)
            try? await Task.sleep(for: .milliseconds(300))
            check("S-085 Klick auf eine Quelle im Eingang zeigt sie zum Lesen", wiki.gewaehlt == quelle && wiki.imEingang && !wiki.bearbeitet,
                  wiki.gewaehlt ?? "-")
            menueAuffrischen()
            check("S-085 Ablage > Quellseite anlegen … ist bei einer neuen Quelle an",
                  MenuBarProbe.isEnabled(MenuBarProbe.item(in: "Ablage") { $0.title == "Quellseite anlegen …" }) == true)
            if await performMenu(titel: "Quellseite anlegen …") {
                try? await Task.sleep(for: .milliseconds(600))
                check("S-085 Ablage > Quellseite anlegen … öffnet das Fenster mit Art Quelle",
                      wiki.neueSeite?.quelle == quelle && wiki.neueSeite?.art == .source && Hauptfenster.fenster?.attachedSheet != nil)
                if let blatt = Hauptfenster.fenster?.attachedSheet {
                    taste(in: blatt, zeichen: "\u{1b}", code: 53)
                    try? await Task.sleep(for: .milliseconds(500))
                    check("S-085 Escape schließt „Quellseite anlegen“ ohne anzulegen", wiki.neueSeite == nil && wiki.neueQuellen == quellen,
                          "Fenster \(wiki.neueSeite == nil ? "zu" : "offen"), Quellen \(wiki.neueQuellen.count) statt \(quellen.count)")
                }
                wiki.neueSeite = nil
            } else {
                check("S-085 Ablage > Quellseite anlegen … ist in der Menüleiste", false)
            }
        } else {
            check("S-085 der Eingang steht oben in der Liste", false)
        }

        // S-086: ⌃⌘E öffnet „Artikel in den Eingang“ über das echte Menü, Escape schließt ohne zu holen.
        model.sidebar = .wiki
        wiki.gewaehlt = "wiki/systeme/router-im-flur.md"
        try? await Task.sleep(for: .milliseconds(400))
        menueAuffrischen()
        let protokoll = model.internet.pforte.protokoll.first?.id
        if await performMenu(key: "e", modifiers: [.command, .control]) {
            try? await Task.sleep(for: .milliseconds(600))
            check("S-086 ⌃⌘E öffnet „Artikel in den Eingang“", model.artikel.offen != nil && Hauptfenster.fenster?.attachedSheet != nil)
            if let blatt = Hauptfenster.fenster?.attachedSheet {
                taste(in: blatt, zeichen: "\u{1b}", code: 53)
                try? await Task.sleep(for: .milliseconds(500))
                check("S-086 Escape schließt „Artikel in den Eingang“ ohne zu holen",
                      model.artikel.offen == nil && Hauptfenster.fenster?.attachedSheet == nil && model.internet.pforte.protokoll.first?.id == protokoll)
            }
            model.artikel.offen = nil
        } else {
            check("S-086 Ablage > Artikel in den Eingang … ist in der Menüleiste", false)
        }

        // S-088: ein Vorschlag steht oben in der Liste; ein Klick zeigt ihn, Gehe zu > Vorschläge (⌥⌘J) auch,
        // „Wiki-Vorschlag übernehmen“ über das echte Menü schreibt ihn, ⌘Z nimmt es zurück.
        if let vorschlag = TestDaten.wikiVorschlag(wiki), let ablage = wiki.vorschlagsablage {
            let seite = "wiki/systeme/router-im-flur.md"
            wiki.gewaehlt = seite
            wiki.vorschlagAblegen(vorschlag)
            try? await Task.sleep(for: .milliseconds(600))
            // Die Zeile des Vorschlags unter den ersten wählbaren Zeilen (oben „Wiki prüfen“, darunter die Vorschläge).
            // Ein neuer Abschnitt oben kann die Liste neu aufbauen: sie frisch suchen.
            let liste = window.contentView.flatMap { content in
                allTables(in: content).filter { $0 !== sidebar }
                    .min(by: { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX })
            } ?? liste
            var getroffen: Int?
            for zeile in (0..<liste.numberOfRows).filter({ selectable(row: $0, in: liste) }).prefix(4) {
                wiki.gewaehlt = seite
                await click(row: zeile, in: liste)
                try? await Task.sleep(for: .milliseconds(300))
                if wiki.gezeigterVorschlag?.id == vorschlag.id { getroffen = zeile; break }
            }
            check("S-088 Klick auf einen Vorschlag zeigt ihn statt der Seite", getroffen != nil && wiki.gewaehlt == seite,
                  "Zeilen \(liste.numberOfRows), Ansicht \(String(describing: wiki.nebenansicht)), gewählt \(wiki.gewaehlt ?? "-"); "
                      + (0..<min(6, liste.numberOfRows)).map { r in
                          "\(r):\(liste.delegate?.tableView?(liste, isGroupRow: r) == true ? "G" : "-")\(liste.rowView(atRow: r, makeIfNecessary: true)?.isGroupRowStyle == true ? "S" : "-")\(liste.delegate?.tableView?(liste, shouldSelectRow: r) ?? true ? "W" : "-")"
                      }.joined(separator: " "))
            wiki.gewaehlt = seite
            menueAuffrischen()
            if await performMenu(key: "j", modifiers: [.command, .option]) {
                check("S-088 ⌥⌘J zeigt die Vorschläge", wiki.gezeigterVorschlag?.id == vorschlag.id)
            } else {
                check("S-088 Gehe zu > Vorschläge ist in der Menüleiste", false)
            }
            menueAuffrischen()
            check("S-088 „Wiki-Vorschlag übernehmen“ ist an, solange ein Vorschlag gezeigt wird",
                  MenuBarProbe.isEnabled(MenuBarProbe.item(in: "Bearbeiten") { $0.title == "Wiki-Vorschlag übernehmen" }) == true)
            let neu = vorschlag.aenderungen[0].pfad
            if await performMenu(titel: "Wiki-Vorschlag übernehmen") {
                try? await Task.sleep(for: .milliseconds(600))
                let da = wiki.ordner.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent(neu).path) } ?? false
                check("S-088 Übernehmen über das Menü schreibt den Vorschlag ins Wiki", da && wiki.vorschlaege.isEmpty)
                Hauptfenster.undo?.undo()
                try? await Task.sleep(for: .milliseconds(600))
                let weg = wiki.ordner.map { !FileManager.default.fileExists(atPath: $0.appendingPathComponent(neu).path) } ?? false
                check("S-088 ⌘Z nimmt das Übernehmen zurück", weg && wiki.vorschlaege.count == 1)
            } else {
                check("S-088 „Wiki-Vorschlag übernehmen“ ist in der Menüleiste", false)
            }
            ablage.entfernen(vorschlag.id)
            wiki.vorschlaegeLaden()
            wiki.gewaehlt = seite
            await wiki.laden()
        }

        // S-089: die Zeile „Wiki prüfen“ oben in der Liste und Bearbeiten > Wiki prüfen (⇧⌘K) zeigen die Prüfung.
        wiki.gewaehlt = "wiki/systeme/router-im-flur.md"
        try? await Task.sleep(for: .milliseconds(400))
        if let zeile = (0..<liste.numberOfRows).first(where: { selectable(row: $0, in: liste) }) {
            await click(row: zeile, in: liste)
            try? await Task.sleep(for: .milliseconds(400))
            check("S-089 Klick auf „Wiki prüfen“ zeigt die Prüfung", wiki.nebenansicht == .pruefen,
                  "Ansicht \(String(describing: wiki.nebenansicht))")
        }
        wiki.gewaehlt = "wiki/systeme/router-im-flur.md"
        menueAuffrischen()
        if await performMenu(key: "k", modifiers: [.command, .shift]) {
            try? await Task.sleep(for: .milliseconds(800))
            check("S-089 ⇧⌘K zeigt die Prüfung und prüft", wiki.nebenansicht == .pruefen && wiki.pruefung != nil)
        } else {
            check("S-089 Bearbeiten > Wiki prüfen ist in der Menüleiste", false)
        }
        wiki.gewaehlt = "wiki/systeme/router-im-flur.md"

        // S-091: Bearbeiten > Wiki mit KI prüfen (⌃⇧⌘K) zeigt die Prüfung und startet die KI (oder sagt, dass keine bereit ist).
        menueAuffrischen()
        if await performMenu(key: "k", modifiers: [.command, .shift, .control]) {
            try? await Task.sleep(for: .milliseconds(600))
            let gezeigt = wiki.nebenansicht == .pruefen || { if case .vorschlag = wiki.nebenansicht { true } else { false } }()
            check("S-091 ⌃⇧⌘K zeigt die Prüfung und startet die Prüfung mit KI",
                  gezeigt && (wiki.kiPruefungLaeuft || wiki.kiPruefungFehler != nil || wiki.kiPruefungNichts || wiki.vorschlaege.contains { $0.quelle == nil }),
                  "Ansicht \(String(describing: wiki.nebenansicht)), läuft \(wiki.kiPruefungLaeuft), Fehler \(wiki.kiPruefungFehler ?? "-")")
            wiki.kiPruefenAbbrechen()
            if let ablage = wiki.vorschlagsablage {
                for v in wiki.vorschlaege where v.quelle == nil { ablage.entfernen(v.id) }
                wiki.vorschlaegeLaden()
            }
            wiki.kiPruefungFehler = nil
            wiki.kiPruefungNichts = false
        } else {
            check("S-091 Bearbeiten > Wiki mit KI prüfen ist in der Menüleiste", false)
        }
        wiki.nebenansicht = nil
        wiki.gewaehlt = "wiki/systeme/router-im-flur.md"

        // S-092: Darstellung > Wiki fragen (⌃⌘W): der Chat fragt mit der nächsten Frage das Wiki, mit Fokus im Feld.
        model.showsRightColumn = false
        try? await Task.sleep(for: .milliseconds(400))
        menueAuffrischen()
        if await performMenu(key: "w", modifiers: [.command, .control]) {
            try? await Task.sleep(for: .milliseconds(700))
            check("S-092 ⌃⌘W zeigt den Chat im Modus Wiki fragen, mit Fokus im Feld",
                  model.showsRightColumn && model.chat.wikiModus && model.chat.imFeld,
                  "Spalte \(model.showsRightColumn), Modus \(model.chat.wikiModus), Feld \(model.chat.imFeld)")
            model.chat.wikiModus = false
        } else {
            check("S-092 Darstellung > Wiki fragen (⌃⌘W) ist in der Menüleiste", false)
        }

        // S-079: Ablage > Versionen … (⌥⌘V) über das echte Menü, Escape schließt.
        model.sidebar = .wiki
        wiki.gewaehlt = "wiki/systeme/router-im-flur.md"
        try? await Task.sleep(for: .milliseconds(400))
        menueAuffrischen()
        if await performMenu(key: "v", modifiers: [.command, .option]) {
            try? await Task.sleep(for: .milliseconds(600))
            check("S-079 ⌥⌘V öffnet „Versionen“ der gewählten Seite", wiki.versionenOffen && Hauptfenster.fenster?.attachedSheet != nil)
            if let blatt = Hauptfenster.fenster?.attachedSheet {
                taste(in: blatt, zeichen: "\u{1b}", code: 53)
                try? await Task.sleep(for: .milliseconds(500))
                check("S-079 Escape schließt „Versionen“", !wiki.versionenOffen)
            }
            wiki.versionenOffen = false
            try? await Task.sleep(for: .milliseconds(300))
        } else {
            check("S-079 Ablage > Versionen … (⌥⌘V) ist in der Menüleiste", false)
        }

        // S-082: eine Datei in den Suchtreffern über die Liste wählen, ⌘Y zeigt die Übersicht, noch einmal schließt.
        let dateiEnde = Date().addingTimeInterval(10)
        while wiki.dateien.stand != .bereit, Date() < dateiEnde { try? await Task.sleep(for: .milliseconds(200)) }
        model.suche.text = "Werkseinstellung"
        try? await Task.sleep(for: .milliseconds(900))
        if let content = window.contentView,
           let treffer = allTables(in: content).filter({ $0 !== sidebar })
               .min(by: { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }),
           let zeile = (0..<treffer.numberOfRows).filter({ selectable(row: $0, in: treffer) }).last {
            await click(row: zeile, in: treffer)
            try? await Task.sleep(for: .milliseconds(300))
            check("S-082 Klick auf einen Dateitreffer wählt die Datei", model.suche.gewaehlteDatei == "files/eingang/kabelmodem-anleitung.pdf"
                  && MenuState.shared.dateiGewaehlt, model.suche.gewaehlteDatei ?? "-")
            menueAuffrischen()
            if await performMenu(key: "y", modifiers: [.command]) {
                try? await Task.sleep(for: .milliseconds(300))
                check("S-082 ⌘Y zeigt die Datei in der Übersicht", model.suche.vorschau?.lastPathComponent == "kabelmodem-anleitung.pdf")
                menueAuffrischen()
                _ = await performMenu(key: "y", modifiers: [.command])
                try? await Task.sleep(for: .milliseconds(300))
                check("S-082 noch einmal ⌘Y schließt die Übersicht", model.suche.vorschau == nil)
            } else {
                check("S-082 Ablage > Übersicht (⌘Y) ist in der Menüleiste", false)
            }
        } else {
            check("S-082 die Suche zeigt die Datei als Treffer", false)
        }
        model.suche.beenden()
        try? await Task.sleep(for: .milliseconds(300))
    }

    /// Eine Taste an das Fenster, wie getippt (an den Fokus, nicht als Kürzel).
    static func taste(in fenster: NSWindow, zeichen: String, code: UInt16) {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                           windowNumber: fenster.windowNumber, context: nil, characters: zeichen,
                                           charactersIgnoringModifiers: zeichen, isARepeat: false, keyCode: code) else { return }
        fenster.sendEvent(event)
    }
}
