import AppKit
import TagwerkKit

/// Wiki Schritt 2 (M10): pflegen, schnell öffnen, Gliederung, Tags, Lesezeichen, Graph, Versionen, Zusammenführen und die
/// Suche, auf dem Test-Wiki in /tmp. Ausgelagert aus SelfTest+Wiki.swift; aufgerufen von `version8`.
extension SelfTest {
    /// S-073: umbenennen, verschieben, löschen, je mit ⌘Z; ⌘Z überschreibt nie, was inzwischen geändert wurde.
    static func pflegen(model: AppModel) async {
        let wiki = model.wiki
        guard let ordner = wiki.ordner else { return check("S-073 das Test-Wiki ist da", false) }
        let fm = FileManager.default
        /// Alle Markdown-Dateien des Test-Wikis mit Text (für den Vergleich vorher/nachher, Byte für Byte).
        func stand() -> [String: String] {
            var alle: [String: String] = [:]
            for pfad in fm.enumerator(atPath: ordner.path)?.compactMap({ $0 as? String }) ?? [] where pfad.hasSuffix(".md") {
                alle[pfad] = try? String(contentsOf: ordner.appendingPathComponent(pfad), encoding: .utf8)
            }
            return alle
        }
        func lesen(_ pfad: String) -> String { (try? String(contentsOf: ordner.appendingPathComponent(pfad), encoding: .utf8)) ?? "" }
        let rueck = UndoManager()
        rueck.groupsByEvent = false
        await wiki.laden()
        let anfang = stand()
        let router = "wiki/systeme/router-im-flur.md"

        wiki.gewaehlt = router
        rueck.beginUndoGrouping(); wiki.umbenennen("Router im Hausflur", undo: rueck); rueck.endUndoGrouping()
        await lange { wiki.gruppen.flatMap(\.eintraege).contains { $0.titel == "Router im Hausflur" } }
        check("S-073 Umbenennen ändert Titel und Dateinamen, die Auswahl folgt",
              fm.fileExists(atPath: ordner.appendingPathComponent("wiki/systeme/router-im-hausflur.md").path)
                  && !fm.fileExists(atPath: ordner.appendingPathComponent(router).path) && wiki.gewaehlt == "wiki/systeme/router-im-hausflur.md")
        check("S-073 Umbenennen zieht Links und die Zeile im Inhaltsverzeichnis nach",
              lesen("wiki/systeme/netz/fritzbox-6490-cable-quelle.md").contains("[[router-im-hausflur]]")
                  && lesen("index.md").contains("[[router-im-hausflur]]") && !lesen("index.md").contains("[[router-im-flur]]"))
        rueck.undo()
        await lange { stand() == anfang }
        check("S-073 ⌘Z nach dem Umbenennen stellt alle Dateien Byte für Byte wieder her", stand() == anfang)

        await wiki.laden()
        wiki.gewaehlt = router
        rueck.beginUndoGrouping(); wiki.verschieben(nach: WikiThema(ordner: "next", titel: "neXt"), undo: rueck); rueck.endUndoGrouping()
        let verschoben = "wiki/next/router-im-flur.md"
        await lange { fm.fileExists(atPath: ordner.appendingPathComponent(verschoben).path) }
        check("S-073 Verschieben legt die Seite ins neue Thema, Thema-Tag und Inhaltsverzeichnis folgen, eigene Tags bleiben",
              Kopfzeile.lesen(lesen(verschoben))?.tags == ["next", "netzwerk", "flur"] && lesen("index.md").components(separatedBy: "## Systeme")[0].contains("[[router-im-flur]]")
                  && wiki.gewaehlt == verschoben,
              "Tags \(Kopfzeile.lesen(lesen(verschoben))?.tags ?? []), gewählt \(wiki.gewaehlt ?? "-")")
        rueck.undo()
        await lange { stand() == anfang }
        check("S-073 ⌘Z nach dem Verschieben stellt alles wieder her", stand() == anfang)

        await wiki.laden()
        wiki.gewaehlt = router
        check("S-073 die Rückfrage nennt die Seiten, die auf die Seite verweisen", wiki.verweiseAufGewaehlte >= 2)
        rueck.beginUndoGrouping(); wiki.loeschen(undo: rueck); rueck.endUndoGrouping()
        await lange { !fm.fileExists(atPath: ordner.appendingPathComponent(router).path) }
        check("S-073 Löschen legt die Seite in den Papierkorb und nimmt die Zeile aus dem Inhaltsverzeichnis",
              !lesen("index.md").contains("[[router-im-flur]]") && WikiModell.papierkorbImPruefLauf.last?.contains("Router im Flur") == true)
        rueck.undo()
        await lange { stand() == anfang }
        check("S-073 ⌘Z nach dem Löschen holt die Seite und ihre Zeile zurück", stand() == anfang)

        // Hat jemand eine betroffene Datei inzwischen geändert, nimmt ⌘Z nichts zurück.
        await wiki.laden()
        wiki.gewaehlt = router
        rueck.beginUndoGrouping(); wiki.umbenennen("Router oben", undo: rueck); rueck.endUndoGrouping()
        let neu = "wiki/systeme/router-oben.md"
        await lange { fm.fileExists(atPath: ordner.appendingPathComponent(neu).path) }
        try? Data((lesen(neu) + "Von Claude Code.\n").utf8).write(to: ordner.appendingPathComponent(neu), options: .atomic)
        rueck.undo()
        try? await Task.sleep(for: .milliseconds(300))
        check("S-073 ⌘Z überschreibt nie, was inzwischen geändert wurde",
              fm.fileExists(atPath: ordner.appendingPathComponent(neu).path) && lesen(neu).contains("Von Claude Code."))
        // Aufräumen: zurück zum alten Namen.
        await wiki.laden()
        wiki.gewaehlt = neu
        wiki.umbenennen("Router im Flur", undo: nil)
        await lange { fm.fileExists(atPath: ordner.appendingPathComponent(router).path) }
        await wiki.laden()

        // Geht ein Schritt mittendrin nicht (ein Ordner gesperrt), wird alles Getane zurückgedreht.
        let vorStand = stand()
        let gesperrt = ordner.appendingPathComponent("wiki/vorlagen")
        try? fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: gesperrt.path)
        wiki.gewaehlt = router
        wiki.umbenennen("Router gesperrt", undo: rueck)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gesperrt.path)
        check("S-073 scheitert ein Schritt mittendrin, bleibt alles, wie es war (keine halben Links)", stand() == vorStand)

        // ⌘Z nach dem Löschen überschreibt keine Datei, die inzwischen jemand neu angelegt hat.
        await wiki.laden()
        wiki.gewaehlt = router
        rueck.beginUndoGrouping(); wiki.loeschen(undo: rueck); rueck.endUndoGrouping()
        await lange { !fm.fileExists(atPath: ordner.appendingPathComponent(router).path) }
        try? Data("Neu von Claude Code\n".utf8).write(to: ordner.appendingPathComponent(router))
        rueck.undo()
        try? await Task.sleep(for: .milliseconds(300))
        check("S-073 ⌘Z nach dem Löschen lässt eine neu angelegte Datei stehen", lesen(router) == "Neu von Claude Code\n")
        // Das Test-Wiki ganz auf den Anfangsstand (Daten in „updated“ ändern sich beim Hin und Zurück zu Recht).
        for pfad in stand().keys where anfang[pfad] == nil { try? fm.removeItem(at: ordner.appendingPathComponent(pfad)) }
        for (pfad, text) in anfang { try? Data(text.utf8).write(to: ordner.appendingPathComponent(pfad), options: .atomic) }
        await wiki.laden()
        check("S-073 nach den Prüfungen steht das Test-Wiki wieder wie am Anfang", stand() == anfang)
    }

    /// S-074: „Schnell öffnen“ von einer anderen Seite aus über das echte Menü, „fritz“ tippen, Return.
    static func schnellOeffnen(model: AppModel) async {
        let wiki = model.wiki
        await wiki.laden()
        let vorher = model.sidebar
        model.sidebar = .kalender
        wiki.gewaehlt = "wiki/systeme/router-im-flur.md"
        wiki.gewaehlt = "wiki/next/next-plan.md"
        let punkt = MenuBarProbe.item(in: "Gehe zu") { $0.title == "Schnell öffnen …" }
        check("S-074 Gehe zu > Schnell öffnen … geht auch von der Seite Kalender aus", MenuBarProbe.choose(punkt))
        try? await Task.sleep(for: .milliseconds(300))
        check("S-074 „Schnell öffnen“ wechselt zur Seite Wiki und öffnet das Feld",
              model.sidebar == .wiki && wiki.schnellOeffnenOffen, String(describing: model.sidebar))
        check("S-074 leeres Feld: die zuletzt geöffnete Seite steht oben, nicht die offene",
              wiki.schnellTreffer("").first?.pfad == "wiki/systeme/router-im-flur.md",
              wiki.schnellTreffer("").first?.pfad ?? "-")
        let treffer = wiki.schnellTreffer("fritz")
        check("S-074 „fritz“ findet die FRITZ!Box-Seiten", !treffer.isEmpty && treffer.allSatisfy { $0.titel.localizedCaseInsensitiveContains("fritz") },
              treffer.map(\.titel).joined(separator: ", "))
        if let erste = treffer.first {
            wiki.schnellOeffnen(erste)
            try? await Task.sleep(for: .milliseconds(300))
            check("S-074 Return zeigt die Seite im Wiki und schließt das Feld",
                  wiki.gewaehlt == erste.pfad && wiki.gewaehlteSeite != nil && !wiki.schnellOeffnenOffen)
        }
        check("S-074 Groß/klein egal: „ROUTER IM FLUR“ findet den Router",
              wiki.schnellTreffer("ROUTER IM FLUR").first?.pfad == "wiki/systeme/router-im-flur.md")
        model.sidebar = vorher
    }

    /// S-075: die Gliederung in Info; ein Klick springt beim Lesen und beim Bearbeiten zur Überschrift.
    static func gliederung(model: AppModel) async {
        let wiki = model.wiki
        let vorher = model.sidebar
        model.sidebar = .wiki
        wiki.gewaehlt = "wiki/vorlagen/markdown-muster.md"
        try? await Task.sleep(for: .milliseconds(800))
        let punkte = wiki.gliederung
        check("S-075 die Gliederung zeigt die Überschriften der Seite", punkte.map(\.text) == ["Markdown-Muster", "Listen", "Tabelle und Code", "Formel"]
              && punkte.map(\.ebene) == [1, 2, 2, 3], punkte.map(\.text).joined(separator: ", "))
        check("S-075 Wörter und Zeichen stehen unter der Seite",
              wiki.textmenge.woerter > 20 && WikiStatusLeiste.text(wiki.textmenge).contains("Wörter"), WikiStatusLeiste.text(wiki.textmenge))
        /// Die Rolle der Seite in der Mitte: die längste, die sich schieben lässt.
        func rolle() -> NSScrollView? {
            func alle(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(alle) }
            return Hauptfenster.fenster?.contentView.map(alle)?
                .filter { ($0.documentView?.frame.height ?? 0) > $0.contentView.bounds.height + 40 && !($0.documentView is NSTableView) && !($0.documentView is NSOutlineView) }
                .max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }
        }
        // Ein niedriges Fenster, damit die Seite sich schieben lässt.
        let rahmen = Hauptfenster.fenster?.frame
        if var klein = rahmen, let fenster = Hauptfenster.fenster {
            klein.size.height = fenster.frameRect(forContentRect: NSRect(origin: .zero, size: fenster.contentMinSize)).height
            fenster.setFrame(klein, display: true)
            try? await Task.sleep(for: .milliseconds(600))
        }
        let oben = rolle()?.contentView.bounds.minY ?? -1
        if let formel = punkte.last {
            let neuGelesen = wiki.vonAussenGeladen
            wiki.springen(zu: formel)
            // Die Animation braucht unter Last länger: bis zu zwei Sekunden warten.
            var jetzt = oben
            for _ in 0..<20 where jetzt <= oben + 40 {
                try? await Task.sleep(for: .milliseconds(100))
                jetzt = rolle()?.contentView.bounds.minY ?? -1
            }
            check("S-075 Klick auf eine Überschrift scrollt beim Lesen dorthin", wiki.sprungBlock == nil && jetzt > oben + 40,
                  "\(oben) → \(jetzt), von außen neu gelesen: \(wiki.vonAussenGeladen - neuGelesen)")
            wiki.bearbeitenBeginnen()
            try? await Task.sleep(for: .milliseconds(600))
            wiki.springen(zu: formel)
            try? await Task.sleep(for: .milliseconds(600))
            let feld = Snapshot.wikiTextfeld()
            let zeile = feld.map { ($0.string as NSString).lineRange(for: $0.selectedRange()) }.map { (feld!.string as NSString).substring(with: $0) }
            check("S-075 Klick auf eine Überschrift setzt beim Bearbeiten die Einfügemarke in ihre Zeile",
                  zeile?.hasPrefix("### Formel") == true && wiki.sprungZeile == nil, zeile ?? "-")
            wiki.bearbeitenBeenden()
            try? await Task.sleep(for: .milliseconds(300))
        }
        if let rahmen { Hauptfenster.fenster?.setFrame(rahmen, display: true) }
        model.sidebar = vorher
    }

    /// S-076: die Tags der Liste; ein Klick zeigt genau die Seiten mit diesem Tag, Thema-Tags stehen nicht doppelt.
    static func tags(model: AppModel) async {
        let wiki = model.wiki
        await wiki.laden()
        check("S-076 der Abschnitt Tags zeigt die eigenen Tags mit ihrer Zahl, ohne die Themen",
              wiki.tags.map(\.name) == ["backup", "flur", "netzwerk", "planung"] && wiki.tags.map(\.anzahl) == [1, 1, 2, 1],
              wiki.tags.map { "\($0.name) \($0.anzahl)" }.joined(separator: ", "))
        wiki.tagFilter = "netzwerk"
        let gezeigt = wiki.gruppen.flatMap(\.eintraege).map(\.pfad).sorted()
        check("S-076 Klick auf ein Tag zeigt genau die Seiten mit diesem Tag",
              gezeigt == ["wiki/systeme/netz/fritzbox-6490-cable-quelle.md", "wiki/systeme/router-im-flur.md"], gezeigt.joined(separator: ", "))
        wiki.filter = "router"
        check("S-076 Tag und Filter zusammen", wiki.gruppen.flatMap(\.eintraege).map(\.pfad) == ["wiki/systeme/router-im-flur.md"])
        wiki.filter = ""
        wiki.tagFilter = nil
        check("S-076 ohne Tag wieder alle Seiten", wiki.gruppen.flatMap(\.eintraege).count == wiki.wiki?.seiten.count)
    }

    /// S-077: anheften, „Neustart“ (aus der Datei neu gelesen), Umbenennen und ⌘Z ziehen mit, Löschen blendet aus.
    static func lesezeichen(model: AppModel) async {
        let wiki = model.wiki
        await wiki.laden()
        let router = "wiki/systeme/router-im-flur.md", nas = "wiki/systeme/nas-im-keller.md"
        check("S-077 die Lesezeichen liegen in Motherships Datenordner (im Prüflauf in /tmp), nie im Wiki",
              WikiModell.lesezeichenDatei.path.hasPrefix("/tmp/") || WikiModell.lesezeichenDatei.path.hasPrefix("/private/tmp/"),
              WikiModell.lesezeichenDatei.path)
        wiki.gewaehlt = nas
        wiki.lesezeichenUmschalten()
        wiki.lesezeichenUmschalten(router)
        wiki.lesezeichenVerschieben(von: IndexSet(integer: 1), nach: 0)
        check("S-077 angeheftet, per Ziehen umgestellt", wiki.sichtbareLesezeichen.map(\.pfad) == [router, nas])
        // Neustart: alles vergessen, aus der Datei neu lesen.
        wiki.lesezeichen = []
        wiki.lesezeichenLaden()
        check("S-077 nach dem Neustart sind die Lesezeichen noch da, in ihrer Reihenfolge", wiki.lesezeichen == [router, nas],
              wiki.lesezeichen.joined(separator: ", "))
        // Ein echter Neustart: ein neues Modell mit dem gespeicherten Ordner (beim Start laufen keine Beobachter).
        let frisch = WikiModell(benutzerordner: wiki.benutzerordner, gespeichert: wiki.ordner)
        check("S-077 ein neu gestartetes Wiki hat die Lesezeichen des Ordners", frisch.lesezeichen == [router, nas],
              frisch.lesezeichen.joined(separator: ", "))
        // Ein Eintrag ohne Seite (draußen gelöscht) fällt nach dem ersten Lesen weg.
        frisch.lesezeichenUmschalten("wiki/systeme/gibt-es-nicht.md")
        let dritter = WikiModell(benutzerordner: wiki.benutzerordner, gespeichert: wiki.ordner)
        await dritter.laden()
        check("S-077 Lesezeichen ohne Seite fallen nach dem Lesen des Ordners weg", dritter.lesezeichen == [router, nas],
              dritter.lesezeichen.joined(separator: ", "))
        dritter.wacheStarten(nil)
        let rueck = UndoManager()
        rueck.groupsByEvent = false
        wiki.gewaehlt = router
        rueck.beginUndoGrouping(); wiki.umbenennen("Router im Gang", undo: rueck); rueck.endUndoGrouping()
        let neu = "wiki/systeme/router-im-gang.md"
        await lange { wiki.wiki?.dateien.contains(neu) == true }
        check("S-077 nach dem Umbenennen ist das Lesezeichen noch da, mit neuem Namen",
              wiki.sichtbareLesezeichen.map(\.pfad) == [neu, nas] && wiki.sichtbareLesezeichen.first?.titel == "Router im Gang",
              wiki.sichtbareLesezeichen.map(\.pfad).joined(separator: ", "))
        rueck.undo()
        await lange { wiki.wiki?.dateien.contains(router) == true }
        check("S-077 ⌘Z nach dem Umbenennen: Lesezeichen wieder auf dem alten Namen", wiki.lesezeichen == [router, nas])
        wiki.gewaehlt = nas
        rueck.beginUndoGrouping(); wiki.loeschen(undo: rueck); rueck.endUndoGrouping()
        await lange { wiki.wiki?.dateien.contains(nas) == false }
        check("S-077 eine gelöschte Seite verschwindet aus den Lesezeichen", wiki.sichtbareLesezeichen.map(\.pfad) == [router])
        rueck.undo()
        await lange { wiki.wiki?.dateien.contains(nas) == true }
        check("S-077 ⌘Z nach dem Löschen bringt sie mit ihrem Lesezeichen zurück", wiki.sichtbareLesezeichen.map(\.pfad) == [router, nas])
        wiki.lesezeichenUmschalten(router)
        wiki.lesezeichenUmschalten(nas)
        check("S-077 gelöst: keine Lesezeichen mehr", wiki.sichtbareLesezeichen.isEmpty)
    }

    /// S-078: der Graph: alle Seiten, Umgebung einer Seite, ein Klick öffnet die Seite, nach drei Sekunden steht er still.
    static func graph(model: AppModel) async {
        let wiki = model.wiki
        await wiki.laden()
        guard let daten = wiki.wiki else { check("S-078 ein Wiki ist geladen", false); return }
        let zustand = wiki.graph
        wiki.gewaehlt = "wiki/systeme/router-im-flur.md"
        wiki.graphUmschalten()
        check("S-078 ⌥⌘G zeigt den Graphen statt der Seite, das Menü weiß es", zustand.offen && MenuState.shared.wikiGraphOffen)
        zustand.umgebung = false
        zustand.neu(wiki: daten, um: wiki.gewaehlt)
        let punkte = Set(zustand.graph.knoten.map(\.pfad))
        check("S-078 jede Wiki-Seite ist ein Punkt", daten.seiten.allSatisfy(punkte.contains),
              "\(zustand.graph.knoten.count) Punkte, \(daten.seiten.count) Seiten")
        let vorher = zustand.schritte
        try? await Task.sleep(for: .seconds(3.4))
        let nachDrei = zustand.schritte
        try? await Task.sleep(for: .seconds(1))
        check("S-078 die Anordnung rechnet und steht nach drei Sekunden still",
              nachDrei > vorher && !zustand.rechnet && zustand.schritte == nachDrei, "\(vorher) → \(nachDrei) → \(zustand.schritte)")
        let ganz = zustand.graph.knoten.count
        zustand.umgebung = true
        zustand.neu(wiki: daten, um: wiki.gewaehlt, ohneBewegung: true)
        let nachbarn = Set(zustand.graph.knoten.map(\.pfad))
        check("S-078 Umgebung: die Seite und ihre Nachbarn, weniger als das ganze Wiki",
              nachbarn.contains("wiki/systeme/router-im-flur.md") && nachbarn.count > 1 && nachbarn.count < ganz,
              nachbarn.sorted().joined(separator: ", "))
        check("S-078 Bewegung reduziert: gleich fertig angeordnet, nichts rechnet weiter", !zustand.rechnet)
        // Ein Klick auf einen Punkt: über dieselbe Abbildung wie die Ansicht.
        let abbildung = Abbildung(positionen: zustand.positionen, groesse: CGSize(width: 800, height: 600), zoom: 1, versatz: .zero)
        if let ziel = zustand.graph.knoten.first(where: { $0.pfad != wiki.gewaehlt && daten.seiten.contains($0.pfad) }),
           let ort = abbildung.punkt(ziel.pfad),
           let getroffen = abbildung.knoten(bei: CGPoint(x: ort.x + 2, y: ort.y - 2), in: zustand.graph) {
            wiki.graphOeffnen(getroffen.pfad)
            check("S-078 ein Klick auf einen Punkt öffnet seine Seite und zeigt sie",
                  wiki.gewaehlt == ziel.pfad && !zustand.offen && !MenuState.shared.wikiGraphOffen, wiki.gewaehlt ?? "-")
        } else {
            check("S-078 ein Klick auf einen Punkt trifft ihn", false)
        }
        check("S-078 neben den Punkten trifft ein Klick nichts",
              abbildung.knoten(bei: CGPoint(x: -500, y: -500), in: zustand.graph) == nil)
        // Feintuning 17: Mausrad zum Zeiger, Punkt ziehen, zurücksetzen.
        let groesse = CGSize(width: 800, height: 600)
        if let k = zustand.graph.knoten.first, zustand.positionen[k.pfad] != nil {
            zustand.ganzZeigen()
            let vor = Abbildung(positionen: zustand.positionen, ausdehnung: zustand.ausdehnung, groesse: groesse,
                                zoom: zustand.zoom, versatz: zustand.versatz)
            let ort = vor.punkt(k.pfad)!
            zustand.zoomen(1.5, um: ort, groesse: groesse)
            let nach = Abbildung(positionen: zustand.positionen, ausdehnung: zustand.ausdehnung, groesse: groesse,
                                 zoom: zustand.zoom, versatz: zustand.versatz)
            let jetzt = nach.punkt(k.pfad)!
            check("Feintuning 17 Mausrad zoomt zum Zeiger: der Punkt darunter bleibt stehen",
                  zustand.zoom == 1.5 && abs(jetzt.x - ort.x) < 0.01 && abs(jetzt.y - ort.y) < 0.01, "\(ort) → \(jetzt)")
            let ausdehnung = zustand.ausdehnung
            let alt = zustand.positionen[k.pfad]!
            zustand.verschieben(k.pfad, nach: Kraftlayout.Punkt(x: alt.x + 5000, y: alt.y))
            check("Feintuning 17 einen Punkt ziehen verschiebt nur ihn, die Ansicht bleibt",
                  zustand.positionen[k.pfad]?.x == alt.x + 5000 && zustand.ausdehnung == ausdehnung && !zustand.rechnet)
            zustand.ganzZeigen()
            check("Feintuning 17 zurücksetzen zeigt den ganzen Graphen", zustand.zoom == 1 && zustand.versatz == .zero)
            zustand.zoomen(100, um: ort, groesse: groesse)
            check("Feintuning 17 Zoom bleibt in seinen Grenzen", zustand.zoom == WikiGraphZustand.zoomBereich.upperBound)
            zustand.ganzZeigen()
        } else {
            check("Feintuning 17 der Graph hat Punkte", false)
        }
        zustand.umgebung = false
        wiki.graphUmschalten()
        wiki.bearbeitenBeginnen()
        check("S-078 Bearbeiten schließt den Graphen, das Menü weiß es", wiki.bearbeitet && !zustand.offen && !MenuState.shared.wikiGraphOffen)
        wiki.graphUmschalten()
        check("S-078 während des Bearbeitens bleibt die Seite stehen", !zustand.offen)
        wiki.bearbeitenBeenden()
        await graphWieNext(model: model)
        listeZuklappen(model: model)
        await projektUndSchnellauswahl(model: model)
    }

    /// Feintuning 15: Abschnitte der Liste auf- und zuklappen; beim Filtern alles offen; eine gewählte Seite klappt ihr Thema auf.
    static func listeZuklappen(model: AppModel) {
        let wiki = model.wiki
        let vorher = (wiki.gewaehlt, wiki.zugeklappt, wiki.filter)
        defer { wiki.filter = vorher.2; wiki.zugeklappt = vorher.1; wiki.gewaehlt = vorher.0 }
        guard let gruppe = wiki.gruppen.first(where: { $0.eintraege.count > 0 }), let seite = gruppe.eintraege.first else {
            return check("Feintuning 15 das Wiki hat ein Thema mit Seiten", false)
        }
        wiki.gewaehlt = nil
        wiki.zugeklappt.insert(gruppe.id)
        wiki.zugeklappt.insert("#eingang")
        check("Feintuning 15 ein zugeklapptes Thema ist zu, die anderen offen",
              !wiki.istOffen(gruppe.id) && !wiki.istOffen("#eingang") && wiki.gruppen.filter { $0.id != gruppe.id }.allSatisfy { wiki.istOffen($0.id) })
        wiki.filter = String(seite.titel.prefix(3))
        check("Feintuning 15 beim Filtern ist alles offen", wiki.istOffen(gruppe.id) && wiki.istOffen("#eingang"))
        wiki.filter = ""
        wiki.gewaehlt = seite.pfad
        check("Feintuning 15 eine Seite wählen klappt ihr Thema auf, der Rest bleibt",
              wiki.istOffen(gruppe.id) && !wiki.istOffen("#eingang"))
    }

    /// Feintuning 2: der Graph wie in neXt: Schalter, Brücken, Farben nach Bereich, Inseln anbinden und ausblenden.
    static func graphWieNext(model: AppModel) async {
        let wiki = model.wiki
        let zustand = wiki.graph
        let vorher = zustand.einstellung
        guard let ordner = wiki.ordner, let daten = wiki.wiki else { return check("Feintuning 2 ein Wiki ist geladen", false) }
        zustand.umgebung = false
        zustand.neu(wiki: daten, um: nil, ohneBewegung: true)
        let pfade = Set(zustand.graph.knoten.map(\.pfad))
        check("Feintuning 2 „Nur Wiki“: Seiten, Eingang, Index und Log, nie „files“",
              daten.seiten.allSatisfy(pfade.contains) && pfade.contains("index.md") && pfade.contains("raw/router-handbuch.md")
                && !pfade.contains { $0.hasPrefix("files/") }, pfade.sorted().joined(separator: ", "))
        check("Feintuning 2 der Eingang hat seine Farbe, Seiten nach ihrer Art",
              zustand.graph.knoten.first { $0.pfad == "raw/router-handbuch.md" }?.bereich == .eingang
                && zustand.graph.knoten.contains { $0.istSeite && $0.bereich != .eingang && $0.bereich != .andere })
        check("Feintuning 2 eine Brücke über einen Pfad in Backticks", zustand.graph.kanten.contains { $0.verweis },
              zustand.graph.kanten.filter(\.verweis).map { "\($0.von)→\($0.nach)" }.joined(separator: ", "))
        zustand.einstellung.anhaenge = true
        zustand.neu(wiki: daten, um: nil, ohneBewegung: true)
        check("Feintuning 2 „Anhänge“: das Bild einer Seite ist ein eigener Punkt, kein Klickziel",
              zustand.graph.knoten.contains { !$0.istSeite && $0.pfad.hasSuffix("router.png") })
        zustand.einstellung.anhaenge = false
        zustand.einstellung.waisen = false
        zustand.neu(wiki: daten, um: nil, ohneBewegung: true)
        check("Feintuning 2 ohne „Seiten ohne Links“ hat jeder Punkt eine Linie", zustand.graph.knoten.allSatisfy { $0.grad > 0 })
        zustand.einstellung.waisen = true

        // Eine Insel außerhalb des Wikis: anbinden bringt sie in den Eingang, ausblenden nimmt sie aus dem Graphen.
        let journal = ordner.appendingPathComponent("journal")
        try? FileManager.default.createDirectory(at: journal, withIntermediateDirectories: true)
        try? "# Tagebuch\n\nOhne Links.\n".write(to: journal.appendingPathComponent("heute.md"), atomically: true, encoding: .utf8)
        await wiki.laden()
        guard let mitJournal = wiki.wiki else { return check("Feintuning 2 das Wiki ist neu gelesen", false) }
        zustand.einstellung.nurWiki = false
        zustand.neu(wiki: mitJournal, um: nil, ohneBewegung: true)
        check("Feintuning 2 ohne „Nur Wiki“ ist die Datei außerhalb eine Insel", zustand.inseln.contains { $0.ordner == "journal" },
              zustand.inseln.map(\.ordner).joined(separator: ", "))
        check("Feintuning 2 vor dem Anbinden steht sie nicht im Eingang", !wiki.neueQuellen.contains("journal/heute.md"))
        wiki.anbindungAendern("journal", an: true)
        check("Feintuning 2 angebunden: ihre Datei steht im Eingang", wiki.neueQuellen.contains("journal/heute.md"),
              wiki.neueQuellen.joined(separator: ", "))
        wiki.anbindungAendern("wiki", an: true)
        check("Feintuning 2 das Wiki selbst und raw lassen sich nicht anbinden", zustand.einstellung.angebunden == ["journal"])
        wiki.anbindungAendern("journal", an: false)
        check("Feintuning 2 Anbindung lösen: wieder draußen", !wiki.neueQuellen.contains("journal/heute.md"))
        zustand.einstellung.ausgeblendet.append("journal")
        zustand.neu(wiki: mitJournal, um: nil, ohneBewegung: true)
        check("Feintuning 2 „Im Graphen ausblenden“: der Ordner fehlt im Graphen",
              !zustand.graph.knoten.contains { $0.pfad.hasPrefix("journal/") })
        try? FileManager.default.removeItem(at: journal)
        zustand.einstellung = vorher
        // Änderungen von außen erscheinen nach höchstens zwei Sekunden (S-070): erst danach geht es weiter.
        try? await Task.sleep(for: .seconds(2.5))
        await wiki.laden()
    }

    /// S-079: Sichern hebt die alte Fassung auf (höchstens eine je zehn Minuten), Wiederherstellen und ⌘Z, Umbenennen nimmt
    /// die Versionen mit, eine Änderung von außen hinterlässt eine Version.
    static func versionen(model: AppModel) async {
        let wiki = model.wiki
        await wiki.laden()
        guard let ablage = wiki.versionsablage else { return check("S-079 eine Ablage für Versionen", false) }
        check("S-079 Versionen liegen in Motherships Datenordner (im Prüflauf in /tmp), nie im Wiki",
              ablage.ordner.path.hasPrefix("/tmp/") || ablage.ordner.path.hasPrefix("/private/tmp/"), ablage.ordner.path)
        check("S-079 eine von außen geänderte Seite hinterlässt die Fassung davor als Version",
              ablage.liste("wiki/systeme/von-aussen.md").contains { $0.anlass == .vonAussen })
        let pfad = "wiki/systeme/nas-im-keller.md"
        wiki.gewaehlt = pfad
        func aufPlatte() -> String { wiki.gewaehlteAufPlatte ?? "" }
        let anfang = aufPlatte()
        // Frühere Prüfungen haben die Seite schon gesichert (Takt): ihre Versionen weg, nur im Prüfordner in /tmp.
        try? FileManager.default.removeItem(at: ablage.ordner.appendingPathComponent(pfad))
        let vorher = ablage.liste(pfad).count
        wiki.bearbeitenBeginnen()
        wiki.entwurfGeaendert(wiki.entwurf + "\nErste Änderung für Versionen.\n", sichernPlanen: false)
        wiki.sichern()
        wiki.entwurfGeaendert(wiki.entwurf + "\nZweite Änderung gleich danach.\n", sichernPlanen: false)
        wiki.sichern()
        wiki.bearbeitenBeenden()
        let gesichert = aufPlatte()
        let liste = ablage.liste(pfad)
        check("S-079 Sichern hebt die Fassung davor auf, zweimal in zehn Minuten nur einmal",
              liste.count == vorher + 1 && liste.first.flatMap { ablage.text($0, von: pfad) } == anfang, "\(vorher) → \(liste.count)")
        check("S-079 Ablage > Versionen … geht für die gewählte Seite", wiki.darfVersionen && MenuState.shared.wikiKannVersionen)
        let rueck = UndoManager()
        rueck.groupsByEvent = false
        if let alt = liste.first {
            rueck.beginUndoGrouping()
            let ok = wiki.versionWiederherstellen(alt, undo: rueck)
            rueck.endUndoGrouping()
            check("S-079 „Diese Version wiederherstellen“ schreibt die alte Fassung zurück", ok && aufPlatte() == anfang)
            check("S-079 die Fassung vor dem Wiederherstellen ist selbst eine Version",
                  ablage.liste(pfad).first.map { $0.anlass == .wiederherstellen && ablage.text($0, von: pfad) == gesichert } == true)
            rueck.undo()
            try? await Task.sleep(for: .milliseconds(300))
            check("S-079 ⌘Z nimmt das Wiederherstellen zurück", aufPlatte() == gesichert)
        }
        // Umbenennen: die Versionen ziehen mit, ⌘Z zieht sie zurück.
        let zahl = ablage.liste(pfad).count
        rueck.beginUndoGrouping(); wiki.umbenennen("NAS im Kellerraum", undo: rueck); rueck.endUndoGrouping()
        try? await Task.sleep(for: .milliseconds(500))
        let neuerPfad = wiki.gewaehlt ?? ""
        // Der Text gleicht der neuesten Version (vor dem Wiederherstellen): keine doppelte.
        check("S-079 Umbenennen nimmt die Versionen mit, ohne eine doppelte Fassung",
              neuerPfad != pfad && ablage.liste(pfad).isEmpty && ablage.liste(neuerPfad).count == zahl,
              "\(neuerPfad): \(ablage.liste(neuerPfad).count) statt \(zahl)")
        rueck.undo()
        try? await Task.sleep(for: .milliseconds(500))
        check("S-079 ⌘Z beim Umbenennen bringt die Versionen zurück", ablage.liste(pfad).count == zahl)
        // Wieder wie am Anfang (für die Prüfungen danach).
        if aufPlatte() != anfang, let url = wiki.adresse(pfad) { try? wiki.dateiErsetzen(url, mit: anfang) }
        await wiki.laden()
    }

    /// S-080: „neXt — Ablauf“ in „neXt — Plan“ zusammenführen: Text am Ende, Links nachgezogen, Seite weg, Versionen; ⌘Z.
    static func zusammenfuehren(model: AppModel) async {
        let wiki = model.wiki
        await wiki.laden()
        let b = "wiki/next/next-ablauf.md", a = "wiki/next/next-plan.md"
        guard let ordner = wiki.ordner, let ablage = wiki.versionsablage else { return check("S-080 das Test-Wiki ist da", false) }
        func lesen(_ pfad: String) -> String? { try? String(contentsOf: ordner.appendingPathComponent(pfad), encoding: .utf8) }
        let vorherA = lesen(a), vorherB = lesen(b), vorherIndex = lesen("index.md")
        wiki.gewaehlt = b
        let titelB = wiki.gewaehlteSeite?.titel ?? ""
        check("S-080 Ziele: andere Wiki-Seiten, nicht die gewählte",
              !wiki.zusammenfuehrenZiele("").contains { $0.pfad == b } && wiki.zusammenfuehrenZiele("plan").contains { $0.pfad == a })
        let vorschau = wiki.zusammenfuehrenVorschau(in: a)
        check("S-080 die Vorschau kennt die Links auf die Seite", (vorschau?.links ?? 0) >= 1 && (vorschau?.seiten ?? 0) >= 2,
              "\(vorschau.map { "\($0.seiten) Seiten, \($0.links) Links" } ?? "keine")")
        wiki.lesezeichenUmschalten(b)
        let rueck = UndoManager()
        rueck.groupsByEvent = false
        rueck.beginUndoGrouping()
        let ok = wiki.zusammenfuehren(in: a, undo: rueck)
        rueck.endUndoGrouping()
        await wiki.laden()
        let nachher = lesen(a) ?? ""
        check("S-080 der Text kommt unter seiner Überschrift ans Ende, die Seite ist weg, das Ziel gewählt",
              ok && nachher.contains("\n## \(titelB)\n") && lesen(b) == nil && wiki.gewaehlt == a, wiki.gewaehlt ?? "-")
        check("S-080 kein Link zeigt mehr auf die zusammengeführte Seite, ihre Index-Zeile ist weg",
              wiki.wiki.map { Wikipflege.linksAuf(b, wiki: $0, index: lesen("index.md") ?? "") } == 0
              && lesen("index.md")?.contains("[[next-ablauf") == false)
        check("S-080 das Lesezeichen der zusammengeführten Seite gilt jetzt dem Ziel",
              wiki.lesezeichen.contains(a) && !wiki.lesezeichen.contains(b))
        check("S-080 vorher sind beide Seiten als Version aufgehoben",
              ablage.liste(b).first?.anlass == .zusammenfuehren && ablage.liste(a).first?.anlass == .zusammenfuehren)
        rueck.undo()
        try? await Task.sleep(for: .milliseconds(500))
        check("S-080 ⌘Z bringt beide Seiten und das Inhaltsverzeichnis zurück",
              lesen(a) == vorherA && lesen(b) == vorherB && lesen("index.md") == vorherIndex && wiki.gewaehlt == b,
              "A \(lesen(a) == vorherA), B \(lesen(b) == vorherB), Index \(lesen("index.md") == vorherIndex), gewählt \(wiki.gewaehlt ?? "-"), Hinweis \(wiki.zuruecknehmenHinweis ?? "-")")
        if wiki.lesezeichen.contains(a) { wiki.lesezeichenUmschalten(a) }
        await wiki.laden()
    }

    /// S-081: die Suche in der Werkzeugleiste findet Wiki-Seiten (Umschreibung wie „groesse“), Return öffnet an der Stelle.
    static func suchen(model: AppModel) async {
        let wiki = model.wiki
        await wiki.laden()
        model.sidebar = .startseite
        model.suche.text = "groesse"
        let treffer = model.suchtreffer.wiki
        check("S-081 „groesse“ findet die Seite „Größe & Maße“, Titel zuerst",
              treffer.first?.titel.hasPrefix("Größe") == true && treffer.first?.art == .titel, treffer.map(\.titel).joined(separator: ", "))
        model.erstenSuchtrefferOeffnen()
        check("S-081 Return öffnet die Seite im Wiki und beendet die Suche",
              model.sidebar == .wiki && wiki.gewaehlt == treffer.first?.pfad && !model.suche.aktiv, wiki.gewaehlt ?? "-")
        model.suche.text = "Tabelle und Code"
        let imText = model.suchtreffer.wiki.first
        check("S-081 ein Treffer im Text zeigt die Stelle (ohne Markdown-Zeichen) und kennt seine Zeile",
              imText?.art == .text && imText?.stelle == "Tabelle und Code" && imText?.zeile != nil,
              "\(imText?.titel ?? "-"): \(imText?.stelle ?? "-")")
        // Return öffnet die Seite an der Stelle: erst eine andere Seite, damit das Lesen frisch aufgebaut wird.
        wiki.gewaehlt = "wiki/systeme/router-im-flur.md"
        try? await Task.sleep(for: .milliseconds(500))
        if let imText {
            model.erstenSuchtrefferOeffnen()
            let block = imText.zeile.flatMap { z in wiki.wiki?.texte[imText.pfad].flatMap { Wikisuche.block(z, in: $0) } }
            let ziel = block.flatMap { b in wiki.gewaehlteSeite?.bloecke.indices.contains(b) == true ? wiki.gewaehlteSeite?.bloecke[b] : nil }
            check("S-081 Return öffnet die Seite und springt zum Block mit der Fundstelle",
                  wiki.gewaehlt == imText.pfad && ziel.map { "\($0)".contains("Tabelle und Code") } == true,
                  "\(wiki.gewaehlt ?? "-"), Block \(block.map(String.init) ?? "-")")
            try? await Task.sleep(for: .milliseconds(900))
            check("S-081 das Lesen hat den Sprung ausgeführt", wiki.sprungBlock == nil)
        }
        // Beim Bearbeiten derselben Seite: zur Zeile im Editor.
        if let imText {
            wiki.bearbeitenBeginnen()
            model.suche.text = "Tabelle und Code"
            model.oeffne(.wiki(imText.pfad))
            check("S-081 beim Bearbeiten springt der Treffer zur Zeile im Editor",
                  wiki.sprungZeile.map { wiki.entwurf.components(separatedBy: "\n")[$0].contains("Tabelle und Code") } == true)
            wiki.bearbeitenBeenden()
        }
        model.suche.text = "netzwerk"
        check("S-081 eigene Tags zählen, Thema-Tags nicht", model.suchtreffer.wiki.contains { $0.art == .tag && $0.stelle == "netzwerk" })
        model.suche.text = "systeme"
        check("S-081 ein Thema-Tag bringt keine Treffer als Tag", !model.suchtreffer.wiki.contains { $0.art == .tag })
        model.suche.beenden()
    }
}
