import AppKit
import TagwerkKit

/// Bilder der Seite Wiki (S-066) mit dem Test-Wiki in /tmp: `wiki-leer` (kein Ordner, kein Vorschlag), `wiki-vorschlag`
/// (neXt im Benutzerordner gefunden), `wiki-kein-wiki` (gewählter Ordner ohne Wiki), `wiki-liste` (Themen, eine Seite gewählt),
/// `wiki-schmal` (kleinstes Fenster mit rechter Spalte). `settings-wiki` entsteht in der Schleife der Einstellungen.
/// `APP_SNAPSHOT_PAGES=wiki` macht nur diese.
extension Snapshot {
    static func wikiBilder(model: AppModel, dir: String, mode: String, only: Set<String>?) async {
        let namen = ["wiki-leer", "wiki-vorschlag", "wiki-kein-wiki", "wiki-liste", "wiki-schmal",
                     "wiki-seite", "wiki-seite-diagramm", "wiki-toter-link", "wiki-info", "wiki-info-ohne-backlinks",
                     "wiki-bearbeiten", "wiki-vorschlaege", "wiki-konflikt", "wiki-eingang-nur-lesen",
                     "wiki-geloescht", "wiki-syncthing", "wiki-neue-seite", "wiki-neue-seite-vergeben", "projekt-neu",
                     "wiki-umbenennen", "wiki-verschieben", "wiki-loeschen", "wiki-schnell-oeffnen", "wiki-gliederung", "wiki-tags", "wiki-lesezeichen",
                     "wiki-graph", "wiki-graph-umgebung", "wiki-graph-spalte", "wiki-versionen", "wiki-zusammenfuehren", "search-results-wiki",
                     "search-results-dateien", "search-results-dateien-index", "wiki-eingang", "wiki-eingang-pdf",
                     "wiki-eingang-quellseite", "wiki-eingang-leer", "wiki-artikel-blatt", "internet-artikel-frage", "wiki-eingang-artikel",
                     "wiki-ki-vorschlag", "wiki-ki-vorschlag-leer", "wiki-ki-vorschlag-konflikt",
                     "wiki-pruefen", "wiki-pruefen-ohne-fund", "wiki-eingang-arbeitet", "wiki-pruefen-ki", "wiki-pruefen-ki-vorschlag", "chat-wiki", "chat-wiki-ohne-ki", "wiki-info-aehnlich"]
        func gewollt(_ name: String) -> Bool { only == nil || only?.contains("wiki") == true || only?.contains(name) == true }
        guard namen.contains(where: gewollt) || only?.contains("settings") == true else { return }
        let wiki = model.wiki
        let fm = FileManager.default
        let next = wiki.benutzerordner.appendingPathComponent("neXt")
        // Außerhalb des Benutzerordners, sonst fände der Vorschlag es weiter.
        let weg = wiki.benutzerordner.deletingLastPathComponent().appendingPathComponent(wiki.benutzerordner.lastPathComponent + "-neXt-weg")
        model.sidebar = .wiki
        wiki.ordnerVergessenImTest()

        if gewollt("wiki-leer") {
            try? fm.moveItem(at: next, to: weg)
            await wiki.starten()
            try? await Task.sleep(for: .seconds(0.8))
            capture(to: "\(dir)/wiki-leer-\(mode).png")
            try? fm.moveItem(at: weg, to: next)
        }
        if gewollt("wiki-vorschlag") {
            await wiki.starten()
            try? await Task.sleep(for: .seconds(0.8))
            capture(to: "\(dir)/wiki-vorschlag-\(mode).png")
        }
        if gewollt("wiki-kein-wiki") {
            await wiki.waehlen(wiki.benutzerordner.appendingPathComponent("Rezepte"))
            try? await Task.sleep(for: .seconds(0.8))
            capture(to: "\(dir)/wiki-kein-wiki-\(mode).png")
        }
        await wiki.waehlen(next)
        // S-068: Info rechts mit Angaben, Quellen und Backlinks; eine Seite ohne Backlinks.
        if gewollt("wiki-info") || gewollt("wiki-info-ohne-backlinks") {
            let spalte = (model.showsRightColumn, model.rechteSpalte)
            model.showsRightColumn = true
            model.rechteSpalte = .info
            wiki.gewaehlt = "wiki/systeme/netz/fritzbox-6490-cable-quelle.md"
            try? await Task.sleep(for: .seconds(1))
            if gewollt("wiki-info") { capture(to: "\(dir)/wiki-info-\(mode).png") }
            wiki.gewaehlt = "wiki/vorlagen/markdown-muster.md"
            try? await Task.sleep(for: .seconds(1))
            if gewollt("wiki-info-ohne-backlinks") { capture(to: "\(dir)/wiki-info-ohne-backlinks-\(mode).png") }
            (model.showsRightColumn, model.rechteSpalte) = spalte
        }
        wiki.gewaehlt = "wiki/systeme/netz/fritzbox-6490-cable-quelle.md"
        try? await Task.sleep(for: .seconds(0.8))
        if gewollt("wiki-liste") { capture(to: "\(dir)/wiki-liste-\(mode).png") }
        // S-067: die Musterseite, das Diagramm, ein toter Link.
        if gewollt("wiki-seite") {
            wiki.gewaehlt = "wiki/vorlagen/markdown-muster.md"
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/wiki-seite-\(mode).png")
        }
        if gewollt("wiki-seite-diagramm") {
            wiki.gewaehlt = "wiki/next/next-ablauf.md"
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/wiki-seite-diagramm-\(mode).png")
        }
        if gewollt("wiki-toter-link") {
            wiki.gewaehlt = "wiki/next/next-plan.md"
            wiki.linkOeffnen("fehlt-noch")
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/wiki-toter-link-\(mode).png")
            wiki.toterLink = nil
        }
        // S-069: der Editor, die Vorschläge nach [[, die Rückfrage bei fremder Änderung, der Eingang nur zum Lesen.
        if ["wiki-bearbeiten", "wiki-vorschlaege", "wiki-konflikt"].contains(where: gewollt) {
            let pfad = "wiki/next/next-plan.md"
            wiki.gewaehlt = pfad
            wiki.bearbeitenBeginnen()
            try? await Task.sleep(for: .seconds(1))
            if gewollt("wiki-bearbeiten") { capture(to: "\(dir)/wiki-bearbeiten-\(mode).png") }
            // Die Liste des Mac selbst wartet auf eine Taste und lässt sich im Hintergrund nicht schließen: das Bild zeigt den
            // getippten Link ohne Liste (die Liste prüft die Person von Hand).
            if gewollt("wiki-vorschlaege"), let feld = Self.wikiTextfeld() {
                feld.setSelectedRange(NSRange(location: (feld.string as NSString).length, length: 0))
                feld.insertText("\nSiehe [[ro", replacementRange: feld.selectedRange())
                try? await Task.sleep(for: .seconds(1))
                capture(to: "\(dir)/wiki-vorschlaege-\(mode).png")
                feld.undoManager?.undo()
            }
            if gewollt("wiki-konflikt"), let url = wiki.adresse(pfad) {
                wiki.entwurfGeaendert(wiki.entwurf + "\nMeine Zeile.")
                let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                try? Data((text + "Von Claude Code.\n").utf8).write(to: url, options: .atomic)
                wiki.sichern()
                // Die Rückfrage hängt als Blatt am Fenster; sie braucht einen Moment, bis sie gezeichnet ist.
                try? await Task.sleep(for: .seconds(2))
                // Wie bei den anderen Rückfragen: das Blatt selbst zeichnen (screencapture sieht es im Hintergrund leer).
                if let blatt = Hauptfenster.fenster?.attachedSheet { zeichnen(blatt, nach: "\(dir)/wiki-konflikt-\(mode).png") }
                wiki.andereFassungUebernehmen()
                try? await Task.sleep(for: .seconds(0.5))
            }
            wiki.bearbeitenBeenden()
        }
        // S-070: eine von außen gelöschte Seite; eine Konfliktfassung von Syncthing.
        if (gewollt("wiki-geloescht") || gewollt("wiki-syncthing")), let ordner = wiki.ordner {
            let seite = ordner.appendingPathComponent("wiki/systeme/kurz-da.md")
            let fassung = ordner.appendingPathComponent("wiki/systeme/kurz-da.sync-conflict-20261201-101500-ABCDEFG.md")
            try? Data(Wikiseite.neu(titel: "Kurz da", art: .entity, ordner: "systeme", datum: "2026-12-01", text: "# Kurz da\n").utf8)
                .write(to: seite)
            try? Data("Fassung vom anderen Mac\n".utf8).write(to: fassung)
            await wiki.laden()
            wiki.gewaehlt = "wiki/systeme/kurz-da.md"
            try? await Task.sleep(for: .seconds(1))
            if gewollt("wiki-syncthing") { capture(to: "\(dir)/wiki-syncthing-\(mode).png") }
            try? FileManager.default.removeItem(at: fassung)
            try? FileManager.default.removeItem(at: seite)
            await wiki.laden()
            try? await Task.sleep(for: .seconds(1))
            if gewollt("wiki-geloescht") { capture(to: "\(dir)/wiki-geloescht-\(mode).png") }
        }
        // S-071: das Fenster „Neue Wiki-Seite“, leer und mit einem vergebenen Titel.
        if gewollt("wiki-neue-seite") || gewollt("wiki-neue-seite-vergeben") {
            wiki.gewaehlt = "wiki/systeme/router-im-flur.md"
            wiki.neueSeiteOeffnen()
            wiki.neueSeite?.titel = "Switch im Keller"
            wiki.neueSeite?.satz = "Der Switch für das Netz im Keller"
            try? await Task.sleep(for: .seconds(1))
            if gewollt("wiki-neue-seite"), let blatt = Hauptfenster.fenster?.attachedSheet {
                zeichnen(blatt, nach: "\(dir)/wiki-neue-seite-\(mode).png")
            }
            wiki.neueSeite?.titel = "Router im Flur"
            try? await Task.sleep(for: .seconds(0.6))
            if gewollt("wiki-neue-seite-vergeben"), let blatt = Hauptfenster.fenster?.attachedSheet {
                zeichnen(blatt, nach: "\(dir)/wiki-neue-seite-vergeben-\(mode).png")
            }
            wiki.neueSeite = nil
            try? await Task.sleep(for: .seconds(0.5))
        }
        // Feintuning 12: das Fenster „Neues Projekt“.
        if gewollt("projekt-neu") {
            model.projektEntwurf = ProjektEntwurf(name: "Gartenhaus bauen", ziel: "Bis Mai steht das Haus")
            try? await Task.sleep(for: .seconds(1))
            if let blatt = Hauptfenster.fenster?.attachedSheet {
                zeichnen(blatt, nach: "\(dir)/projekt-neu-\(mode).png")
            }
            model.projektEntwurf = nil
            try? await Task.sleep(for: .seconds(0.5))
        }
        // S-085: der Eingang oben in der Liste: eine Quelle gewählt (nur lesen), eine PDF, das Fenster „Quellseite anlegen“,
        // und leer (eine Seite nennt alle Quellen; sie wird danach wieder entfernt).
        if ["wiki-eingang", "wiki-eingang-pdf", "wiki-eingang-quellseite", "wiki-eingang-leer"].contains(where: gewollt) {
            let tempo = 1.0
            wiki.gewaehlt = "raw/artikel-glasfaser.md"
            try? await Task.sleep(for: .seconds(tempo))
            if gewollt("wiki-eingang") { capture(to: "\(dir)/wiki-eingang-\(mode).png") }
            if gewollt("wiki-eingang-quellseite") {
                wiki.quellseiteAnlegen()
                try? await Task.sleep(for: .seconds(tempo))
                if let blatt = Hauptfenster.fenster?.attachedSheet { zeichnen(blatt, nach: "\(dir)/wiki-eingang-quellseite-\(mode).png") }
                wiki.neueSeite = nil
                try? await Task.sleep(for: .seconds(0.5))
            }
            if gewollt("wiki-eingang-pdf") {
                wiki.gewaehlt = "raw/datenblatt-switch.pdf"
                try? await Task.sleep(for: .seconds(tempo))
                capture(to: "\(dir)/wiki-eingang-pdf-\(mode).png")
            }
            if gewollt("wiki-eingang-leer"), let ordner = wiki.ordner {
                let seite = ordner.appendingPathComponent("wiki/next/alle-quellen.md")
                let nennt = wiki.neueQuellen.map { "`\($0)`" }.joined(separator: "\n")
                try? "---\ntitle: Alle Quellen\ntype: source\n---\n\n\(nennt)\n".write(to: seite, atomically: true, encoding: .utf8)
                for _ in 0..<40 where !wiki.neueQuellen.isEmpty { try? await Task.sleep(for: .seconds(0.2)) }
                wiki.gewaehlt = "wiki/systeme/router-im-flur.md"
                try? await Task.sleep(for: .seconds(tempo))
                capture(to: "\(dir)/wiki-eingang-leer-\(mode).png")
                try? FileManager.default.removeItem(at: seite)
                for _ in 0..<40 where wiki.neueQuellen.isEmpty { try? await Task.sleep(for: .seconds(0.2)) }
            }
        }
        // S-086: das Fenster „Artikel in den Eingang“, die Frage „Artikel holen“ beim ersten Mal, der Artikel im Eingang.
        if ["wiki-artikel-blatt", "internet-artikel-frage", "wiki-eingang-artikel"].contains(where: gewollt), let ordner = wiki.ordner {
            if gewollt("wiki-artikel-blatt") {
                model.artikel.offen = .init(adresse: "https://blog.example.com/switch",
                                            auswahl: String(localized: "Er braucht keinen eigenen Namen im Netz."))
                try? await Task.sleep(for: .seconds(1))
                if let blatt = Hauptfenster.fenster?.attachedSheet { zeichnen(blatt, nach: "\(dir)/wiki-artikel-blatt-\(mode).png") }
                model.artikel.offen = nil
                try? await Task.sleep(for: .seconds(0.5))
            }
            let pforte = model.internet.pforte
            pforte.setzen(.artikel, .nieGefragt)
            let holen = Task { await model.artikelHolen(URL(string: "https://blog.example.com/switch")!, auswahl: nil) }
            try? await Task.sleep(for: .seconds(2.5))
            if gewollt("internet-artikel-frage") {
                if let glas = NSApp.windows.first(where: { $0.isVisible && String(describing: type(of: $0)).contains("GlassEffect") }) {
                    capture(to: "\(dir)/internet-artikel-frage-\(mode).png", window: glas)
                } else { print("SNAPSHOT no alert for internet-artikel-frage") }
            }
            model.internet.beantworten(true)
            let pfad = await holen.value
            try? await Task.sleep(for: .seconds(1))
            if gewollt("wiki-eingang-artikel") { capture(to: "\(dir)/wiki-eingang-artikel-\(mode).png") }
            if let pfad { try? FileManager.default.removeItem(at: ordner.appendingPathComponent(pfad)) }
            model.hinweis = nil
            await wiki.laden()
        }
        // S-088: die Vorschläge leer, ein Vorschlag mit Unterschieden (eine Änderung abgewählt), einer mit Konflikt.
        if ["wiki-ki-vorschlag", "wiki-ki-vorschlag-leer", "wiki-ki-vorschlag-konflikt"].contains(where: gewollt),
           let ablage = wiki.vorschlagsablage, let ordner = wiki.ordner {
            if gewollt("wiki-ki-vorschlag-leer") {
                wiki.vorschlagZeigen(nil)
                try? await Task.sleep(for: .seconds(1))
                capture(to: "\(dir)/wiki-ki-vorschlag-leer-\(mode).png")
            }
            if let vorschlag = TestDaten.wikiVorschlag(wiki) {
                var zweiter = vorschlag
                zweiter.id = UUID()
                zweiter.datum = vorschlag.datum.addingTimeInterval(-3600)
                zweiter.titel = String(localized: "Tags im Thema „Vorlagen“ gerichtet")
                zweiter.aenderungen = [vorschlag.aenderungen[2]]
                zweiter.log = nil
                wiki.vorschlagAblegen(zweiter)
                wiki.vorschlagAblegen(vorschlag)
                wiki.vorschlagZeigen(vorschlag.id)
                wiki.vorschlagAenderungUmschalten(vorschlag.aenderungen[2].pfad)
                try? await Task.sleep(for: .seconds(1.2))
                if gewollt("wiki-ki-vorschlag") { capture(to: "\(dir)/wiki-ki-vorschlag-\(mode).png") }
                if gewollt("wiki-ki-vorschlag-konflikt") {
                    let seite = vorschlag.aenderungen[1].pfad
                    let alt = vorschlag.aenderungen[1].vorher ?? ""
                    try? Data((alt + "\nVon Hand ergänzt.\n").utf8).write(to: ordner.appendingPathComponent(seite))
                    wiki.vorschlagJetztLesen()
                    try? await Task.sleep(for: .seconds(1.2))
                    capture(to: "\(dir)/wiki-ki-vorschlag-konflikt-\(mode).png")
                    try? Data(alt.utf8).write(to: ordner.appendingPathComponent(seite))
                }
                ablage.entfernen(vorschlag.id)
                ablage.entfernen(zweiter.id)
                wiki.vorschlaegeLaden()
            }
            wiki.gewaehlt = "wiki/systeme/router-im-flur.md"
            await wiki.laden()
        }
        // S-090: die KI arbeitet eine Quelle aus dem Eingang ein (Funken an der Zeile, oben „Abbrechen“).
        if gewollt("wiki-eingang-arbeitet") {
            let ki = model.agentenTestKI
            let alt = ki.dauer
            ki.antwort = TestDaten.einarbeitenGut
            ki.dauer = .seconds(5)
            wiki.kiFuerWiki = { ki }
            wiki.gewaehlt = "raw/artikel-glasfaser.md"
            wiki.quelleVerarbeiten()
            try? await Task.sleep(for: .seconds(1.2))
            capture(to: "\(dir)/wiki-eingang-arbeitet-\(mode).png")
            wiki.eingangAufgabe?.cancel()
            wiki.eingangAufgabe = nil
            wiki.eingangInArbeit = nil
            ki.dauer = alt
            wiki.kiFuerWiki = { [weak model] in model?.neuerAnbieter(fuer: .wiki) }
            wiki.gewaehlt = "wiki/systeme/router-im-flur.md"
        }
        // S-089: die Prüfung mit Funden (eine Seite mit Fehlern dazu) und ohne Fund.
        if ["wiki-pruefen", "wiki-pruefen-ohne-fund", "wiki-pruefen-ki", "wiki-pruefen-ki-vorschlag", "chat-wiki", "chat-wiki-ohne-ki", "wiki-info-aehnlich"].contains(where: gewollt), let ordner = wiki.ordner {
            let probe = ordner.appendingPathComponent("wiki/systeme/kabel-im-keller.md")
            let text = TestDaten.e("---\ntitle: \"Kabel im Keller\"\ntype: concept\ncreated: 2026-12-01\ntags: [netz]\nsources: []\n---\n\n# Kabel im Keller\n\nVom [[router-im-flur]] zum [[verteiler]].\n",
                         "---\ntitle: \"Cables in the Basement\"\ntype: concept\ncreated: 2026-12-01\ntags: [network]\nsources: []\n---\n\n# Cables in the Basement\n\nFrom the [[router-im-flur]] to the [[verteiler]].\n")
            try? Data(text.utf8).write(to: probe)
            await wiki.laden()
            wiki.gewaehlt = "wiki/systeme/router-im-flur.md"
            wiki.pruefenZeigen()
            await wiki.pruefen()
            try? await Task.sleep(for: .seconds(1))
            if gewollt("wiki-pruefen") { capture(to: "\(dir)/wiki-pruefen-\(mode).png") }
            // S-091: die KI prüft (unten Fortschritt und „Abbrechen“), danach ihr Vorschlag mit dem Befund.
            if gewollt("wiki-pruefen-ki") || gewollt("wiki-pruefen-ki-vorschlag") {
                let ki = model.agentenTestKI
                let alt = (ki.antwort, ki.dauer)
                ki.antwort = TestDaten.kiPruefenWiderspruch
                ki.dauer = .seconds(2)
                wiki.kiFuerWiki = { ki }
                wiki.mitKIPruefen()
                try? await Task.sleep(for: .seconds(1))
                if gewollt("wiki-pruefen-ki") { capture(to: "\(dir)/wiki-pruefen-ki-\(mode).png") }
                while wiki.kiPruefungLaeuft { try? await Task.sleep(for: .milliseconds(100)) }
                try? await Task.sleep(for: .seconds(1))
                if gewollt("wiki-pruefen-ki-vorschlag") { capture(to: "\(dir)/wiki-pruefen-ki-vorschlag-\(mode).png") }
                if let ablage = wiki.vorschlagsablage {
                    for v in wiki.vorschlaege where v.quelle == nil { ablage.entfernen(v.id) }
                    wiki.vorschlaegeLaden()
                }
                (ki.antwort, ki.dauer) = alt
                wiki.kiFuerWiki = { [weak model] in model?.neuerAnbieter(fuer: .wiki) }
                wiki.nebenansicht = .pruefen
            }
            try? fm.removeItem(at: probe)
            await wiki.laden()
            await wiki.pruefen()
            if gewollt("wiki-pruefen-ohne-fund"), let ergebnis = wiki.pruefung {
                // Das Test-Wiki hat absichtlich ein paar Funde; die leere Ansicht zeigt dieselben Zahlen ohne sie.
                wiki.pruefung = Wikipruefung.Ergebnis(funde: [], dateien: ergebnis.dateien, seiten: ergebnis.seiten, links: ergebnis.links)
                try? await Task.sleep(for: .seconds(1))
                capture(to: "\(dir)/wiki-pruefen-ohne-fund-\(mode).png")
            }
            wiki.pruefung = nil
            wiki.nebenansicht = nil
            await wiki.laden()
        }
        // S-092: „Wiki fragen“ im Chat: mit KI (Links, Belege, „Als Seite sichern“) und ohne KI (die passenden Seiten).
        if gewollt("chat-wiki") || gewollt("chat-wiki-ohne-ki") {
            let ki = model.agentenTestKI
            let alt = (ki.antwort, ki.dauer)
            ki.antwort = TestDaten.wikiFragenAntwort
            ki.dauer = .milliseconds(30)
            model.rechteSpalteZeigen(.chat)
            for (name, anbieter) in [("chat-wiki", ki as KIAnbieter?), ("chat-wiki-ohne-ki", nil)] where gewollt(name) {
                model.chat.neuerChat()
                model.chat.wikiModus = true
                model.chat.wikiFragen("Wo steht der Router?", kontext: { wiki.frageKontext($0) }, anbieter: anbieter, claude: false)
                for _ in 0..<30 where model.chat.beschaeftigt { try? await Task.sleep(for: .milliseconds(100)) }
                try? await Task.sleep(for: .seconds(0.8))
                capture(to: "\(dir)/\(name)-\(mode).png")
            }
            model.chat.neuerChat()
            (ki.antwort, ki.dauer) = alt
        }
        // S-093: Info mit „Ähnliche Seiten“.
        if gewollt("wiki-info-aehnlich") {
            model.rechteSpalteZeigen(.info)
            for kandidat in (wiki.wiki?.seiten ?? []).sorted() where kandidat.hasPrefix("wiki/systeme/") {
                wiki.gewaehlt = kandidat
                await wiki.aehnlicheRechnen()
                if !wiki.aehnliche.isEmpty { break }
            }
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/wiki-info-aehnlich-\(mode).png")
        }
        // S-073: umbenennen (Fenster), nach dem Verschieben (Info zeigt das neue Thema), Rückfrage vor dem Löschen.
        if ["wiki-umbenennen", "wiki-verschieben", "wiki-loeschen"].contains(where: gewollt) {
            let pfad = "wiki/systeme/router-im-flur.md"
            wiki.gewaehlt = pfad
            if gewollt("wiki-umbenennen") {
                wiki.umbenennenOffen = true
                try? await Task.sleep(for: .seconds(1))
                if let blatt = Hauptfenster.fenster?.attachedSheet { zeichnen(blatt, nach: "\(dir)/wiki-umbenennen-\(mode).png") }
                wiki.umbenennenOffen = false
                try? await Task.sleep(for: .seconds(0.5))
            }
            if gewollt("wiki-loeschen") {
                wiki.loeschenFrage = true
                try? await Task.sleep(for: .seconds(1))
                if let blatt = Hauptfenster.fenster?.attachedSheet { zeichnen(blatt, nach: "\(dir)/wiki-loeschen-\(mode).png") }
                wiki.loeschenFrage = false
                try? await Task.sleep(for: .seconds(0.5))
            }
            if gewollt("wiki-verschieben") {
                let rueck = UndoManager()
                let spalte = (model.showsRightColumn, model.rechteSpalte)
                model.showsRightColumn = true
                model.rechteSpalte = .info
                wiki.verschieben(nach: WikiThema(ordner: "next", titel: "neXt"), undo: rueck)
                try? await Task.sleep(for: .seconds(1.2))
                capture(to: "\(dir)/wiki-verschieben-\(mode).png")
                rueck.undo()
                try? await Task.sleep(for: .seconds(0.8))
                (model.showsRightColumn, model.rechteSpalte) = spalte
            }
        }
        // S-077: zwei Lesezeichen oben in der Liste.
        if gewollt("wiki-lesezeichen") {
            let vorher = wiki.lesezeichen
            wiki.lesezeichenUmschalten("wiki/next/next-plan.md")
            wiki.lesezeichenUmschalten("wiki/systeme/router-im-flur.md")
            wiki.gewaehlt = "wiki/next/next-plan.md"
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/wiki-lesezeichen-\(mode).png")
            for pfad in wiki.lesezeichen where !vorher.contains(pfad) { wiki.lesezeichenUmschalten(pfad) }
            try? await Task.sleep(for: .seconds(0.4))
        }
        // S-078: der Graph des ganzen Wikis und die Umgebung einer Seite, fertig angeordnet.
        // Feintuning 2: mit der rechten Spalte auf Info zeigt sie die Schalter, Farben und Inseln des Graphen.
        for (name, umgebung) in [("wiki-graph", false), ("wiki-graph-umgebung", true), ("wiki-graph-spalte", false)] where gewollt(name) {
            let spalte = (model.showsRightColumn, model.rechteSpalte)
            if name == "wiki-graph-spalte" { model.showsRightColumn = true; model.rechteSpalte = .info }
            defer { (model.showsRightColumn, model.rechteSpalte) = spalte }
            wiki.gewaehlt = "wiki/systeme/router-im-flur.md"
            wiki.graph.umgebung = umgebung
            wiki.graphUmschalten()
            try? await Task.sleep(for: .seconds(0.5))
            wiki.graph.neu(wiki: wiki.wiki, um: wiki.gewaehlt, ohneBewegung: true)
            try? await Task.sleep(for: .seconds(0.8))
            capture(to: "\(dir)/\(name)-\(mode).png")
            wiki.graphUmschalten()
            wiki.graph.umgebung = false
            try? await Task.sleep(for: .seconds(0.3))
        }
        // S-079: Versionen einer Seite: zwei ältere Fassungen, die neuere gewählt, Unterschiede markiert.
        if gewollt("wiki-versionen"), let ablage = wiki.versionsablage {
            let pfad = "wiki/systeme/nas-im-keller.md"
            wiki.gewaehlt = pfad
            let jetzt = wiki.gewaehlteAufPlatte ?? ""
            var zeilen = jetzt.components(separatedBy: "\n")
            zeilen.insert(String(localized: "Eine Zeile, die es jetzt nicht mehr gibt."), at: max(zeilen.count - 2, 0))
            let aelter = zeilen.joined(separator: "\n")
            ablage.sichern(aelter + "\n" + String(localized: "Noch ein Gedanke von damals.") + "\n", von: pfad, anlass: .vonAussen, jetzt: .now - 3 * 86_400)
            ablage.sichern(aelter, von: pfad, anlass: .tippen, jetzt: .now - 2 * 3_600)
            wiki.versionenOffen = true
            try? await Task.sleep(for: .seconds(1))
            if let blatt = Hauptfenster.fenster?.attachedSheet { zeichnen(blatt, nach: "\(dir)/wiki-versionen-\(mode).png") }
            wiki.versionenOffen = false
            try? await Task.sleep(for: .seconds(0.5))
            try? FileManager.default.removeItem(at: ablage.ordner)
        }
        // S-080: „neXt — Ablauf“ mit einer anderen Seite zusammenführen, Ziel gewählt, Vorschau darunter.
        if gewollt("wiki-zusammenfuehren") {
            wiki.gewaehlt = "wiki/next/next-plan.md"
            wiki.gewaehlt = "wiki/next/next-ablauf.md"
            wiki.zusammenfuehrenOffen = true
            try? await Task.sleep(for: .seconds(1))
            if let blatt = Hauptfenster.fenster?.attachedSheet { zeichnen(blatt, nach: "\(dir)/wiki-zusammenfuehren-\(mode).png") }
            wiki.zusammenfuehrenOffen = false
            try? await Task.sleep(for: .seconds(0.5))
        }
        // S-081: Treffer der Suche mit einer Gruppe Wiki (Titel, Tag und Text).
        if gewollt("search-results-wiki") {
            model.sidebar = .startseite
            model.suche.text = "netz"
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/search-results-wiki-\(mode).png")
            model.suche.beenden()
            model.sidebar = .wiki
            try? await Task.sleep(for: .seconds(0.4))
        }
        // S-082: Treffer in Dateien (PDF, Word) neben Wiki-Seiten; dann mit dem Fortschritt, während der Index gebaut wird.
        if gewollt("search-results-dateien") || gewollt("search-results-dateien-index") {
            let ende = Date().addingTimeInterval(15)
            while wiki.dateien.stand != .bereit, Date() < ende { try? await Task.sleep(for: .milliseconds(200)) }
            model.sidebar = .startseite
            model.suche.text = TestDaten.e("Keller", "basement")
            try? await Task.sleep(for: .seconds(1))
            if gewollt("search-results-dateien") { capture(to: "\(dir)/search-results-dateien-\(mode).png") }
            if gewollt("search-results-dateien-index") {
                wiki.dateien.fortschrittImPruefLauf(120, von: 3400)
                try? await Task.sleep(for: .seconds(0.6))
                capture(to: "\(dir)/search-results-dateien-index-\(mode).png")
                wiki.dateien.abgleichen()
            }
            model.suche.beenden()
            model.sidebar = .wiki
            try? await Task.sleep(for: .seconds(0.4))
        }
        // S-076: Liste nach einem Tag gefiltert, Info mit klickbaren Tags.
        if gewollt("wiki-tags") {
            let spalte = (model.showsRightColumn, model.rechteSpalte)
            model.showsRightColumn = true
            model.rechteSpalte = .info
            wiki.gewaehlt = "wiki/systeme/router-im-flur.md"
            wiki.tagFilter = "netzwerk"
            try? await Task.sleep(for: .seconds(1.2))
            capture(to: "\(dir)/wiki-tags-\(mode).png")
            wiki.tagFilter = nil
            (model.showsRightColumn, model.rechteSpalte) = spalte
            try? await Task.sleep(for: .seconds(0.4))
        }
        // S-075: Info mit der Gliederung, unten Wörter und Zeichen.
        if gewollt("wiki-gliederung") {
            let spalte = (model.showsRightColumn, model.rechteSpalte)
            model.showsRightColumn = true
            model.rechteSpalte = .info
            wiki.gewaehlt = "wiki/vorlagen/markdown-muster.md"
            try? await Task.sleep(for: .seconds(1.2))
            capture(to: "\(dir)/wiki-gliederung-\(mode).png")
            (model.showsRightColumn, model.rechteSpalte) = spalte
            try? await Task.sleep(for: .seconds(0.4))
        }
        // S-074: „Schnell öffnen“ mit leerem Feld (zuletzt geöffnete Seiten oben).
        if gewollt("wiki-schnell-oeffnen") {
            wiki.schnellOeffnenOffen = true
            try? await Task.sleep(for: .seconds(1))
            if let blatt = Hauptfenster.fenster?.attachedSheet { zeichnen(blatt, nach: "\(dir)/wiki-schnell-oeffnen-\(mode).png") }
            wiki.schnellOeffnenOffen = false
            try? await Task.sleep(for: .seconds(0.5))
        }
        if gewollt("wiki-eingang-nur-lesen") {
            wiki.gewaehlt = "raw/router-handbuch.md"
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/wiki-eingang-nur-lesen-\(mode).png")
        }
        wiki.gewaehlt = "wiki/systeme/netz/fritzbox-6490-cable-quelle.md"
        if gewollt("wiki-schmal"), let fenster = Hauptfenster.fenster {
            let vorher = fenster.frame
            let spalte = model.showsRightColumn
            model.showsRightColumn = true
            var rahmen = vorher
            rahmen.size.width = fenster.frameRect(forContentRect: NSRect(origin: .zero, size: fenster.contentMinSize)).width
            fenster.setFrame(rahmen, display: true)
            try? await Task.sleep(for: .seconds(0.8))
            capture(to: "\(dir)/wiki-schmal-\(mode).png")
            fenster.setFrame(vorher, display: true)
            model.showsRightColumn = spalte
            try? await Task.sleep(for: .seconds(0.4))
        }
    }

    /// Das Textfeld des Wiki-Editors im Hauptfenster.
    static func wikiTextfeld() -> WikiTextView? {
        func suchen(_ view: NSView) -> WikiTextView? {
            if let feld = view as? WikiTextView { return feld }
            for unter in view.subviews { if let feld = suchen(unter) { return feld } }
            return nil
        }
        return Hauptfenster.fenster?.contentView.flatMap(suchen)
    }
}
