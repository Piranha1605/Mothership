import AppKit
import TagwerkKit

/// Version 8 (M9): die Seite Wiki auf dem Test-Wiki in /tmp (`<APP_STORE>-home/neXt`), nie im Ordner der Person.
extension SelfTest {
    static func version8(model: AppModel) async {
        let wiki = model.wiki
        check("S-066 das Test-Wiki liegt in /tmp, nie im Benutzerordner",
              wiki.benutzerordner.standardizedFileURL.path.hasPrefix("/tmp/")
                  || wiki.benutzerordner.standardizedFileURL.path.hasPrefix("/private/tmp/"),
              wiki.benutzerordner.path)
        await wiki.starten()
        check("S-066 ohne Ordner schlägt Mothership das Wiki „neXt“ im Benutzerordner vor",
              wiki.zustand == .keinOrdner && wiki.vorschlag?.lastPathComponent == "neXt" && wiki.ordner == nil)

        let rezepte = wiki.benutzerordner.appendingPathComponent("Rezepte")
        let vorher = (try? FileManager.default.contentsOfDirectory(atPath: rezepte.path))?.sorted()
        await wiki.waehlen(rezepte)
        let nachher = (try? FileManager.default.contentsOfDirectory(atPath: rezepte.path))?.sorted()
        check("S-066 ein Ordner ohne Wiki-Aufbau zeigt den Hinweis und bekommt nichts angelegt",
              wiki.zustand == .keinWiki && wiki.ordner == nil && vorher == nachher && vorher == ["index.md"],
              "\(wiki.zustand) \(nachher ?? [])")

        guard let next = wiki.vorschlag else { return check("S-066 der Vorschlag ist da", false) }
        await wiki.waehlen(next)
        check("S-066 „Diesen Ordner nehmen“ liest das Wiki", wiki.zustand == .bereit && wiki.ordner == next)
        // Später ein Ordner ohne Wiki (etwa über Einstellungen > Wiki > „Ändern …“): das Wiki bleibt, der Fehlgriff wird genannt.
        await wiki.waehlen(rezepte)
        check("S-066 ein falscher Ordner beim Ändern lässt das bisherige Wiki stehen und nennt den Fehlgriff",
              wiki.zustand == .bereit && wiki.ordner == next && !wiki.gruppen.isEmpty && wiki.fehlgriff == rezepte,
              "\(wiki.zustand)")
        check("S-066 die Themen stehen in der Reihenfolge des themen-Blocks",
              wiki.gruppen.map { $0.thema?.titel ?? "-" } == ["neXt", "Systeme und Geräte", "Vorlagen"],
              wiki.gruppen.map { $0.thema?.titel ?? "-" }.joined(separator: ", "))
        check("S-066 die Zahlen je Thema stimmen", wiki.gruppen.map(\.eintraege.count) == [3, 3, 2],
              "\(wiki.gruppen.map(\.eintraege.count))")
        let titel = wiki.gruppen.flatMap(\.eintraege).map(\.titel)
        check("S-066 die Seitentitel kommen aus der Kopfzeile",
              titel.contains("FRITZ!Box 6490 Cable — 192.168.178.1") && titel.contains("Größe & Maße"),
              titel.joined(separator: ", "))

        wiki.filter = "fritz"
        check("S-066 „fritz“ zeigt nur die passende Seite",
              wiki.gruppen.flatMap(\.eintraege).map(\.titel) == ["FRITZ!Box 6490 Cable — 192.168.178.1"])
        wiki.filter = "GROESSE"
        check("S-066 der Filter achtet nicht auf Groß und klein und Umlaute",
              wiki.gruppen.flatMap(\.eintraege).map(\.titel) == ["Größe & Maße"])
        wiki.filter = "gibt es nicht"
        check("S-066 ohne Treffer ist die Liste leer („Keine Seite heißt so“)", wiki.gruppen.isEmpty)
        wiki.filter = ""

        wiki.gewaehlt = "wiki/systeme/netz/fritzbox-6490-cable-quelle.md"
        let seite = wiki.gewaehlteSeite
        check("S-066 eine gewählte Seite zeigt Titel und Text ohne Kopfzeile",
              seite?.titel == "FRITZ!Box 6490 Cable — 192.168.178.1" && seite?.text?.hasPrefix("# FRITZ!Box") == true
                  && seite?.text?.contains("title:") == false)

        // Der Ordner verschwindet (umbenannt, Platte ab): die Seite sagt es und bietet das Wählen an.
        let kopie = wiki.benutzerordner.appendingPathComponent("Kopie")
        try? FileManager.default.copyItem(at: next, to: kopie)
        await wiki.waehlen(kopie)
        try? FileManager.default.removeItem(at: kopie)
        await wiki.laden()
        check("S-066 ist der Wiki-Ordner weg, zeigt die Seite „Der Wiki-Ordner ist nicht mehr da.“",
              wiki.zustand == .fehlt && wiki.gruppen.isEmpty)
        // Der Ordner ist da, lässt sich aber nicht lesen: das sagt die Seite so, nicht „nicht mehr da“.
        try? FileManager.default.copyItem(at: next, to: kopie)
        await wiki.waehlen(kopie)
        try? FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: kopie.path)
        await wiki.laden()
        check("S-066 ein Wiki-Ordner ohne Leserecht zeigt „Mothership kann den Wiki-Ordner nicht lesen.“",
              wiki.zustand == .nichtLesbar, "\(wiki.zustand)")
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: kopie.path)
        try? FileManager.default.removeItem(at: kopie)
        await wiki.waehlen(next)
        check("S-066 ein guter Ordner nimmt den Fehlgriff-Hinweis weg", wiki.fehlgriff == nil && wiki.zustand == .bereit)

        let ablage = NSApp.mainMenu?.item(withTitle: "Ablage")?.submenu?.items ?? []
        check("S-066 Ablage hat „Wiki-Ordner wählen …“ mit ⌥⇧⌘W",
              ablage.contains { $0.title == "Wiki-Ordner wählen …" && $0.keyEquivalent == "w"
                  && $0.keyEquivalentModifierMask == [.command, .option, .shift] })
        let darstellung = NSApp.mainMenu?.item(withTitle: "Darstellung")?.submenu?.items ?? []
        check("S-066 Darstellung hat „Wiki“ mit ⌥⌘9",
              darstellung.contains { $0.title == "Wiki" && $0.keyEquivalent == "9" && $0.keyEquivalentModifierMask == [.command, .option] })
        check("S-066 Einstellungen haben den Reiter Wiki", SettingsTab.allCases.contains(.wiki))
        await lesen(model: model)
    }

    /// S-067: eine Seite lesen, Links folgen, Zurück und Vor, tote Links, Bilder.
    static func lesen(model: AppModel) async {
        let wiki = model.wiki
        let plan = "wiki/next/next-plan.md", ablauf = "wiki/next/next-ablauf.md", muster = "wiki/vorlagen/markdown-muster.md"
        wiki.gewaehlt = muster
        let bloecke = wiki.gewaehlteSeite?.bloecke ?? []
        func hat(_ pruefen: (MarkdownBlock) -> Bool) -> Bool { bloecke.contains(where: pruefen) }
        check("S-067 die Musterseite hat Tabelle, Liste, Aufgaben, Zitat, Code, Formel, Bild und Trennlinie",
              hat { if case .tabelle = $0 { true } else { false } } && hat { if case .liste(_, let p) = $0 { p.contains { $0.ebene == 1 } } else { false } }
                  && hat { if case .liste(_, let p) = $0 { p.contains { $0.erledigt == true } } else { false } }
                  && hat { if case .zitat = $0 { true } else { false } } && hat { if case .code = $0 { true } else { false } }
                  && hat { if case .formel = $0 { true } else { false } } && hat { $0 == .bild("router.png") } && hat { $0 == .trennlinie },
              "\(bloecke.count) Blöcke")
        check("S-067 ein eingebettetes Bild kommt aus raw/assets und lässt sich laden",
              wiki.ziel(von: "router.png") == "raw/assets/router.png"
                  && wiki.adresse("raw/assets/router.png").flatMap(NSImage.init(contentsOf:)) != nil)
        check("S-067 ein fehlendes Bild bleibt ohne Ziel (Platzhalter mit Namen)", wiki.ziel(von: "fehlt.png") == nil)

        wiki.gewaehlt = plan
        wiki.linkOeffnen("next-ablauf", abschnitt: "Ablauf")
        check("S-067 ein Klick auf einen Wikilink öffnet die Zielseite und merkt den Abschnitt",
              wiki.gewaehlt == ablauf && wiki.sprungziel == "Ablauf", wiki.gewaehlt ?? "-")
        wiki.zurueck()
        check("S-067 Zurück führt zur Seite davor", wiki.gewaehlt == plan && wiki.kannVor)
        wiki.vor()
        check("S-067 Vor führt wieder zur Zielseite", wiki.gewaehlt == ablauf && !wiki.kannVor)
        wiki.gewaehlt = muster
        check("S-067 eine neue Seite leert den Vor-Verlauf", !wiki.kannVor && wiki.kannZurueck)

        wiki.gewaehlt = plan
        wiki.linkOeffnen("fehlt-noch")
        check("S-067 ein toter Link öffnet nichts und sagt, dass es die Seite nicht gibt",
              wiki.gewaehlt == plan && wiki.toterLink == "fehlt-noch")
        let gesetzt = WikiBlock.gesetzt("Siehe [[next]], [[fehlt-noch|die fehlende Seite]] und [[next-ablauf]].") { link in
            wiki.ziel(von: link).map { .lebt(titel: wiki.titel(von: $0)) } ?? .tot
        }
        let tot = gesetzt.runs.first { String(gesetzt[$0.range].characters) == "die fehlende Seite" }
        let lebt = gesetzt.runs.first { String(gesetzt[$0.range].characters) == "neXt — Ablauf" }
        check("S-067 ein toter Link ist rot und gestrichelt unterstrichen, ein lebendiger zeigt den Titel der Seite",
              tot?.underlineStyle != nil && tot?.link != nil && lebt?.underlineStyle == nil && lebt?.link != nil
                  && String(gesetzt.characters) == "Siehe neXt, die fehlende Seite und neXt — Ablauf.")
        wiki.gewaehlt = ablauf
        check("S-067 eine andere Seite nimmt den Hinweis zum toten Link weg", wiki.toterLink == nil)
        let mitCode = WikiBlock.gesetzt("Ein `Code` hier") { _ in .tot }
        let codeLauf = mitCode.runs.first { String(mitCode[$0.range].characters) == "Code" }
        check("S-067 Code im Satz steht in fester Schrift", codeLauf?.font != nil,
              "Absicht: \(String(describing: codeLauf?.inlinePresentationIntent))")

        // Ein Link auf einen Abschnitt derselben Seite springt dorthin, ohne die Seite zu wechseln.
        wiki.gewaehlt = plan
        wiki.linkOeffnen("", abschnitt: "Bausteine")
        check("S-067 [[#Abschnitt]] springt in derselben Seite", wiki.gewaehlt == plan && wiki.sprungziel == "Bausteine")
        wiki.sprungziel = nil
        // Eine Seite, die sich nicht als Text lesen lässt: sie bleibt gewählt und sagt es.
        if let ordner = wiki.ordner {
            let kaputt = ordner.appendingPathComponent("wiki/vorlagen/kaputt.md")
            try? Data([0xFF, 0xFE, 0x00, 0xD8, 0x00]).write(to: kaputt)
            await wiki.laden()
            wiki.gewaehlt = "wiki/vorlagen/kaputt.md"
            check("S-067 eine nicht lesbare Seite zeigt „Diese Seite lässt sich nicht öffnen.“",
                  wiki.gewaehlt == "wiki/vorlagen/kaputt.md" && wiki.gewaehlteSeite != nil && wiki.gewaehlteSeite?.text == nil)
            try? FileManager.default.removeItem(at: kaputt)
            await wiki.laden()
            check("S-067 S-070 ist die gewählte Seite weg, sagt die Mitte es, und sie steht nicht im Verlauf",
                  wiki.gewaehlteGeloescht && !wiki.zurueckListe.contains("wiki/vorlagen/kaputt.md"))
        }
        wiki.gewaehlt = plan
        check("S-067 Gehe zu kennt den Stand von Zurück und Vor", MenuState.shared.wikiKannZurueck == wiki.kannZurueck
              && MenuState.shared.wikiKannVor == wiki.kannVor)

        await info(model: model)
        await bearbeiten(model: model)
        let gehezu = NSApp.mainMenu?.item(withTitle: "Gehe zu")?.submenu?.items ?? []
        check("S-067 Gehe zu hat Zurück (⌃⌘Z) und Vor (⌃⌘V)",
              gehezu.contains { $0.title == "Zurück" && $0.keyEquivalent == "z" && $0.keyEquivalentModifierMask == [.command, .control] }
                  && gehezu.contains { $0.title == "Vor" && $0.keyEquivalent == "v" && $0.keyEquivalentModifierMask == [.command, .control] })
    }

    /// S-068: Angaben und Backlinks in Info.
    static func info(model: AppModel) async {
        let wiki = model.wiki
        let router = "wiki/systeme/router-im-flur.md", fritzbox = "wiki/systeme/netz/fritzbox-6490-cable-quelle.md"
        wiki.gewaehlt = router
        let seite = wiki.gewaehlteSeite
        check("S-068 Info zeigt Thema, Art und Daten der Seite",
              seite?.thema?.titel == "Systeme und Geräte" && seite?.kopf?.art == .entity && seite?.kopf?.erstellt == "2026-11-20"
                  && seite?.kopf?.tags == ["systeme", "netzwerk", "flur"])
        check("S-068 die Backlinks nennen alle Seiten, die hierher zeigen, mit Titel",
              seite?.backlinks.map(\.titel).sorted() == ["FRITZ!Box 6490 Cable — 192.168.178.1", "Markdown-Muster", "NAS im Keller"],
              seite?.backlinks.map(\.titel).joined(separator: ", ") ?? "-")
        // Ein Klick auf einen Backlink öffnet die Seite; Info zeigt danach deren Angaben.
        if let ziel = seite?.backlinks.first(where: { $0.pfad == fritzbox }) { wiki.gewaehlt = ziel.pfad }
        let quelle = wiki.gewaehlteSeite
        check("S-068 ein Klick auf einen Backlink öffnet die Seite, Info zeigt ihre Angaben",
              wiki.gewaehlt == fritzbox && quelle?.kopf?.art == .source && quelle?.kopf?.geaendert == "2026-11-28"
                  && quelle?.kopf?.tags == ["systeme", "netz", "netzwerk"])
        let quellen = (quelle?.kopf?.quellen ?? []).map(WikiQuelle.lesen)
        check("S-068 die Quellen der Kopfzeile sind Pfad und Adresse",
              quellen == [.pfad("raw/router-handbuch.md"), .adresse(URL(string: "https://avm.de/service/")!)])
        wiki.quelleOeffnen(.pfad("raw/router-handbuch.md"))
        check("S-068 eine Rohdatei als Quelle öffnet sie zum Lesen", wiki.gewaehlt == "raw/router-handbuch.md"
              && wiki.gewaehlteSeite?.text?.contains("Handbuch") == true)
        wiki.quelleOeffnen(.adresse(URL(string: "https://avm.de/service/")!))
        check("S-068 eine Adresse als Quelle geht an den Browser (im Prüflauf nur gemerkt)",
              Webseite.imPruefLauf.last == URL(string: "https://avm.de/service/"))
        // Nur Dokumente aus dem Wiki öffnen sich, nie ein Skript (im Prüflauf wird nur gemerkt, was sich öffnen würde).
        wiki.quelleOeffnen(.pfad("raw/assets/router.png"))
        wiki.quelleOeffnen(.pfad("raw/setup.command"))
        check("S-068 eine Bildquelle öffnet sich, ein Skript als Quelle nie",
              WikiModell.geoeffnetImPruefLauf.contains("raw/assets/router.png") && !WikiModell.geoeffnetImPruefLauf.contains("raw/setup.command"))
        wiki.zurueck()
        wiki.gewaehlt = "wiki/vorlagen/markdown-muster.md"
        check("S-068 eine Seite ohne Backlinks hat eine leere Liste („Noch keine Seite verweist hierher“)",
              wiki.gewaehlteSeite?.backlinks.isEmpty == true)
    }

    /// S-069: bearbeiten, von selbst sichern, fremde Änderung, Vorschläge, Eingang nur lesen.
    static func bearbeiten(model: AppModel) async {
        let wiki = model.wiki
        let router = "wiki/systeme/router-im-flur.md"
        guard let datei = wiki.adresse(router) else { return check("S-069 das Test-Wiki ist da", false) }
        func aufPlatte() -> String { (try? String(contentsOf: datei, encoding: .utf8)) ?? "" }
        wiki.gewaehlt = router
        let vorher = aufPlatte()
        wiki.bearbeitenBeginnen()
        check("S-069 Bearbeiten öffnet den Text ohne Kopfzeile", wiki.bearbeitet && !wiki.entwurf.contains("title:")
              && wiki.entwurf.contains("# "))
        wiki.entwurfGeaendert(wiki.entwurf + "Neu im Selbsttest.\n")
        await lange { !aufPlatte().isEmpty && aufPlatte().contains("Neu im Selbsttest.") }
        let nachher = aufPlatte()
        let heute = Wikibearbeitung.heute()
        check("S-069 nach einer Sekunde Pause steht der neue Text mit dem heutigen Datum auf der Platte",
              nachher.contains("Neu im Selbsttest.") && nachher.contains("updated: \(heute)") && nachher.contains("created: 2026-11-20")
                  && Kopfzeile.lesen(nachher)?.titel == Kopfzeile.lesen(vorher)?.titel && wiki.gesichertUm != nil)

        // Eine fremde Änderung, während geschrieben wird: Rückfrage, nichts wird still überschrieben.
        wiki.entwurfGeaendert(wiki.entwurf + "Meine zweite Zeile.\n")
        try? Data((aufPlatte() + "Von Claude Code.\n").utf8).write(to: datei, options: .atomic)
        let gesichert = wiki.sichern()
        check("S-069 eine fremde Änderung beim Schreiben führt zur Rückfrage, nichts wird überschrieben",
              !gesichert && wiki.konflikt != nil && aufPlatte().contains("Von Claude Code.") && !aufPlatte().contains("Meine zweite Zeile."))
        wiki.meineBehalten()
        check("S-069 „Meine behalten“ sichert den eigenen Text, die andere Fassung geht als Kopie in den Papierkorb",
              wiki.konflikt == nil && aufPlatte().contains("Meine zweite Zeile.") && !aufPlatte().contains("Von Claude Code.")
                  && WikiModell.papierkorbImPruefLauf.last?.contains("Von Claude Code.") == true)
        wiki.entwurfGeaendert(wiki.entwurf + "Noch eine.\n")
        try? Data((aufPlatte() + "Von Syncthing.\n").utf8).write(to: datei, options: .atomic)
        wiki.sichern()
        wiki.andereFassungUebernehmen()
        check("S-069 „Andere Fassung übernehmen“ bringt den fremden Text in den Editor, der eigene geht in den Papierkorb",
              wiki.konflikt == nil && wiki.entwurf.contains("Von Syncthing.") && !wiki.entwurf.contains("Noch eine.")
                  && WikiModell.papierkorbImPruefLauf.last?.contains("Noch eine.") == true)

        // Vorschläge nach [[ und Return setzt [[name]].
        check("S-069 nach [[rou schlägt Mothership die Router-Seite vor", wiki.vorschlaege("rou").first == "router-im-flur")
        let feld = WikiTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        feld.wiki = wiki
        feld.string = "Siehe [[rou"
        feld.setSelectedRange(NSRange(location: (feld.string as NSString).length, length: 0))
        feld.insertCompletion("router-im-flur", forPartialWordRange: feld.rangeForUserCompletion,
                              movement: NSTextMovement.return.rawValue, isFinal: true)
        check("S-069 Return übernimmt den Vorschlag und schließt den Link", feld.string == "Siehe [[router-im-flur]]", feld.string)
        wiki.bearbeitenBeenden()
        check("S-069 Fertig führt zurück zum Lesen", !wiki.bearbeitet)
        await bearbeitenSicher(model: model)
        await vonAussen(model: model)
        await neueSeite(model: model)
        menueleiste()
        await pflegen(model: model)
        await schnellOeffnen(model: model)
        await gliederung(model: model)
        await tags(model: model)
        await lesezeichen(model: model)
        await graph(model: model)
        await versionen(model: model)
        await zusammenfuehren(model: model)
        await suchen(model: model)
        await dateisuche(model: model)
        await spotlight(model: model)
        await eingang(model: model)
        await artikel(model: model)
        await vorschlaege(model: model)
        await pruefen(model: model)
        await einarbeiten(model: model)
        await kiPruefen(model: model)
        await wikiFragen(model: model)
        await aehnliche(model: model)

        wiki.gewaehlt = "raw/router-handbuch.md"
        wiki.bearbeitenBeginnen()
        check("S-069 Seiten im Eingang lassen sich nicht bearbeiten und sagen warum",
              !wiki.bearbeitet && !wiki.darfBearbeiten && wiki.imEingang)
        let bearbeiten = NSApp.mainMenu?.item(withTitle: "Bearbeiten")?.submenu?.items ?? []
        check("S-069 Bearbeiten > Seite bearbeiten mit ⇧⌘E",
              bearbeiten.contains { $0.title == "Seite bearbeiten" && $0.keyEquivalent == "e" && $0.keyEquivalentModifierMask == [.command, .shift] })
        wiki.gewaehlt = router
    }

    /// S-069 aus der Prüfung: nie in die falsche Datei, nie Text verlieren.
    static func bearbeitenSicher(model: AppModel) async {
        let wiki = model.wiki
        let a = "wiki/systeme/router-im-flur.md", b = "wiki/systeme/nas-im-keller.md"
        guard let dateiA = wiki.adresse(a), let dateiB = wiki.adresse(b) else { return }
        func lesen(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
        let fm = FileManager.default

        // Seitenwechsel während einer Rückfrage: der Editor bleibt bei A, B bleibt unberührt.
        wiki.gewaehlt = a
        wiki.bearbeitenBeginnen()
        wiki.entwurfGeaendert(wiki.entwurf + "Zeile für A.\n")
        try? Data(((lesen(dateiA) ?? "") + "Fremd in A.\n").utf8).write(to: dateiA, options: .atomic)
        let bVorher = lesen(dateiB)
        wiki.gewaehlt = b
        check("S-069 ein Seitenwechsel während der Rückfrage bleibt beim Editor der ersten Seite",
              wiki.gewaehlt == a && wiki.bearbeitet && wiki.konflikt != nil)
        wiki.meineBehalten()
        check("S-069 „Meine behalten“ schreibt in die Seite des Editors, nie in eine andere",
              lesen(dateiA)?.contains("Zeile für A.") == true && lesen(dateiB) == bVorher)

        // Schreiben geht nicht (Ordner gesperrt): der Text bleibt im Editor, unten steht warum.
        let ordner = dateiA.deletingLastPathComponent()
        wiki.entwurfGeaendert(wiki.entwurf + "Gesperrt.\n")
        try? fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: ordner.path)
        wiki.bearbeitenBeenden()
        check("S-069 geht Sichern nicht, bleibt der Editor mit dem Text offen und nennt den Grund",
              wiki.bearbeitet && wiki.entwurf.contains("Gesperrt.") && wiki.schreibfehler != nil)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: ordner.path)
        wiki.sichern()
        check("S-069 danach geht Sichern wieder", wiki.schreibfehler == nil && lesen(dateiA)?.contains("Gesperrt.") == true)

        // Finder-Tags und Windows-Zeilenenden bleiben beim Sichern.
        var werte = URLResourceValues()
        werte.tagNames = ["Wichtig"]
        var mitTag = dateiA
        try? mitTag.setResourceValues(werte)
        wiki.entwurfGeaendert(wiki.entwurf + "Mit Tag.\n")
        wiki.sichern()
        let tags = (try? dateiA.resourceValues(forKeys: [.tagNamesKey]))?.tagNames
        check("S-069 Sichern lässt die Tags des Finders an der Datei", tags == ["Wichtig"], "\(tags ?? [])")

        // Die Datei verschwindet beim Schreiben: eigene Rückfrage; „Wieder anlegen“ legt sie mit dem Text an.
        wiki.entwurfGeaendert(wiki.entwurf + "Nach dem Löschen.\n")
        try? fm.removeItem(at: dateiA)
        wiki.sichern()
        check("S-069 eine gelöschte Seite führt zu „gelöscht oder umbenannt“", wiki.konflikt == .geloescht)
        wiki.meineBehalten()
        check("S-069 „Wieder anlegen“ legt die Seite mit dem eigenen Text wieder an",
              wiki.konflikt == nil && lesen(dateiA)?.contains("Nach dem Löschen.") == true)

        // Beenden mit einer offenen Rückfrage: der Text kommt als Rettungskopie in den Datenordner.
        wiki.entwurfGeaendert(wiki.entwurf + "Vor dem Beenden.\n")
        try? Data(((lesen(dateiA) ?? "") + "Fremd vor dem Beenden.\n").utf8).write(to: dateiA, options: .atomic)
        wiki.sichern()
        wiki.vorDemBeenden()
        let rettung = (try? fm.contentsOfDirectory(at: WikiModell.rettungsordner, includingPropertiesForKeys: nil)) ?? []
        check("S-069 beim Beenden mit Rückfrage kommt der Text als Rettungskopie in den Datenordner (im Prüflauf in /tmp)",
              WikiModell.rettungsordner.path.contains("/tmp/")
                  && rettung.contains { (try? String(contentsOf: $0, encoding: .utf8))?.contains("Vor dem Beenden.") == true })
        wiki.andereFassungUebernehmen()
        wiki.bearbeitenBeenden()
        check("S-069 danach schließt der Editor", !wiki.bearbeitet)
    }

    /// S-070: Änderungen von außen (wie Claude Code oder Syncthing) erscheinen ohne Neustart; eigene Änderungen nicht doppelt.
    static func vonAussen(model: AppModel) async {
        let wiki = model.wiki
        guard let ordner = wiki.ordner else { return check("S-070 das Test-Wiki ist da", false) }
        let fm = FileManager.default
        /// Wartet höchstens zweieinhalb Sekunden; liefert die Sekunden bis dahin (nil: kam nicht).
        func zeit(bis bedingung: () -> Bool) async -> Double? {
            let start = Date()
            while Date().timeIntervalSince(start) < 2.5 {
                if bedingung() { return Date().timeIntervalSince(start) }
                try? await Task.sleep(for: .milliseconds(50))
            }
            return nil
        }
        let neu = ordner.appendingPathComponent("wiki/systeme/von-aussen.md")
        try? Data(Wikiseite.neu(titel: "Von außen angelegt", art: .entity, ordner: "systeme", datum: "2026-12-01",
                                text: "# Von außen\n\nErster Stand.\n").utf8).write(to: neu)
        let angelegt = await zeit { wiki.gruppen.flatMap(\.eintraege).contains { $0.titel == "Von außen angelegt" } }
        check("S-070 eine von außen angelegte Seite steht in höchstens zwei Sekunden in der Liste",
              (angelegt ?? 9) <= 2, "\(angelegt.map { String(format: "%.2f s", $0) } ?? "nie")")

        wiki.gewaehlt = "wiki/systeme/von-aussen.md"
        let text = (try? String(contentsOf: neu, encoding: .utf8)) ?? ""
        try? Data(text.replacingOccurrences(of: "Erster Stand.", with: "Zweiter Stand von Claude Code.").utf8).write(to: neu, options: .atomic)
        let geaendert = await zeit { wiki.gewaehlteSeite?.text?.contains("Zweiter Stand von Claude Code.") == true }
        check("S-070 die offene Seite zeigt eine Änderung von außen in höchstens zwei Sekunden", (geaendert ?? 9) <= 2,
              "\(geaendert.map { String(format: "%.2f s", $0) } ?? "nie")")

        // Eigene Änderung: kein Neuladen, keine Rückfrage.
        wiki.bearbeitenBeginnen()
        wiki.entwurfGeaendert(wiki.entwurf + "Selbst geschrieben.\n")
        wiki.sichern()
        let vorher = wiki.vonAussenGeladen
        try? await Task.sleep(for: .seconds(1.5))
        check("S-070 eine selbst gesicherte Änderung löst kein Neuladen und keine Rückfrage aus",
              wiki.vonAussenGeladen == vorher && wiki.konflikt == nil, "\(wiki.vonAussenGeladen - vorher) Mal neu geladen, wegen \(wiki.zuletztFremd)")
        wiki.bearbeitenBeenden()

        // Syncthing legt eine Konfliktfassung an: keine eigene Seite, die Seite nennt sie.
        let fassung = ordner.appendingPathComponent("wiki/systeme/von-aussen.sync-conflict-20261201-101500-ABCDEFG.md")
        try? Data("Fassung vom anderen Mac\n".utf8).write(to: fassung)
        let erkannt = await zeit { !wiki.konfliktfassungen.isEmpty }
        check("S-070 eine Konfliktfassung von Syncthing wird genannt und ist keine eigene Seite",
              erkannt != nil && !wiki.gruppen.flatMap(\.eintraege).contains { $0.pfad.contains("sync-conflict") })
        try? fm.removeItem(at: fassung)

        try? fm.removeItem(at: neu)
        let geloescht = await zeit { wiki.gewaehlteGeloescht }
        check("S-070 wird die offene Seite von außen gelöscht, sagt die Mitte „Diese Seite wurde gelöscht.“",
              (geloescht ?? 9) <= 2 && !wiki.gruppen.flatMap(\.eintraege).contains { $0.titel == "Von außen angelegt" },
              "Zeit \(geloescht.map { String(format: "%.2f s", $0) } ?? "nie"), gewählt \(wiki.gewaehlt ?? "-"), in Liste \(wiki.gruppen.flatMap(\.eintraege).contains { $0.titel == "Von außen angelegt" }), Ladevorgänge \(wiki.vonAussenGeladen)")
        wiki.vonGeloeschterSeiteZurueck()
        check("S-070 „Zurück“ führt zur Seite davor, die gelöschte steht nicht unter „Vor“",
              wiki.gewaehlt != "wiki/systeme/von-aussen.md" && !wiki.gewaehlteGeloescht && !wiki.vorListe.contains("wiki/systeme/von-aussen.md"))

        // Eine eigene Schreibung zählt nur kurz: setzt jemand danach den alten Text zurück, liest Mothership neu.
        let pfad = "wiki/systeme/router-im-flur.md"
        if let url = wiki.adresse(pfad) {
            wiki.gewaehlt = pfad
            let alt = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            wiki.bearbeitenBeginnen()
            wiki.entwurfGeaendert(wiki.entwurf + "Kurz eigen.\n")
            wiki.sichern()
            wiki.bearbeitenBeenden()
            try? await Task.sleep(for: .seconds(3.2))
            let eigen = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            try? Data(alt.utf8).write(to: url, options: .atomic)
            let zurueck = await zeit { wiki.gewaehlteSeite?.text?.contains("Kurz eigen.") == false }
            try? Data(eigen.utf8).write(to: url, options: .atomic)
            check("S-070 setzt jemand den eigenen Stand zurück, zeigt die Seite das", zurueck != nil)
        }
    }

    /// S-071: eine neue Seite anlegen, über das Fenster und über einen toten Link; ⌘Z nimmt es zurück.
    static func neueSeite(model: AppModel) async {
        let wiki = model.wiki
        guard let ordner = wiki.ordner else { return check("S-071 das Test-Wiki ist da", false) }
        func index() -> String { (try? String(contentsOf: ordner.appendingPathComponent("index.md"), encoding: .utf8)) ?? "" }
        let rueck = UndoManager()
        rueck.groupsByEvent = false
        wiki.gewaehlt = "wiki/systeme/router-im-flur.md"
        wiki.neueSeiteOeffnen()
        check("S-071 „Neue Wiki-Seite“ öffnet mit dem Thema der gewählten Seite", wiki.neueSeite?.thema?.ordner == "systeme")
        wiki.neueSeite?.titel = "Router im Flur"
        if case .vergeben(let da)? = wiki.neueSeitePlan {
            check("S-071 ein vergebener Titel nennt die vorhandene Seite statt eine zweite anzulegen", da == "wiki/systeme/router-im-flur.md")
        } else { check("S-071 ein vergebener Titel nennt die vorhandene Seite statt eine zweite anzulegen", false) }
        wiki.neueSeite?.titel = "Switch im Keller"
        wiki.neueSeite?.art = .entity
        wiki.neueSeite?.satz = "Der Switch für das Netz im Keller"
        let vorher = index()
        rueck.beginUndoGrouping(); let angelegt = wiki.neueSeiteAnlegen(undo: rueck); rueck.endUndoGrouping()
        let pfad = "wiki/systeme/switch-im-keller.md"
        await lange { wiki.gewaehlt == pfad && wiki.bearbeitet }
        let text = (try? String(contentsOf: ordner.appendingPathComponent(pfad), encoding: .utf8)) ?? ""
        check("S-071 „Anlegen“ schreibt die Seite nach den Regeln und öffnet sie zum Bearbeiten",
              angelegt && Kopfzeile.lesen(text)?.tags == ["systeme"] && Kopfzeile.lesen(text)?.art == .entity
                  && Kopfzeile.lesen(text)?.erstellt == Wikibearbeitung.heute() && wiki.bearbeitet && wiki.neueSeite == nil)
        check("S-071 die Seite steht im Inhaltsverzeichnis unter ihrem Thema",
              index().contains("- [[switch-im-keller]] — Der Switch für das Netz im Keller")
                  && index().components(separatedBy: "## Systeme und Geräte")[1].contains("switch-im-keller"))
        wiki.bearbeitenBeenden()
        rueck.undo()
        await lange { !wiki.gruppen.flatMap(\.eintraege).contains { $0.pfad == pfad } }
        check("S-071 ⌘Z nimmt das Anlegen zurück: Datei in den Papierkorb, Zeile aus dem Inhaltsverzeichnis",
              !FileManager.default.fileExists(atPath: ordner.appendingPathComponent(pfad).path) && index() == vorher
                  && WikiModell.papierkorbImPruefLauf.last?.contains("Switch im Keller") == true)

        // Über einen toten Link: die Seite bekommt genau den Namen des Links, der Link lebt danach.
        wiki.gewaehlt = "wiki/next/next-plan.md"
        wiki.linkOeffnen("fehlt-noch")
        wiki.neueSeiteAusLink("fehlt-noch")
        check("S-071 „Seite anlegen …“ an einem toten Link füllt Titel und Namen aus dem Link",
              wiki.neueSeite?.titel == "Fehlt noch" && wiki.neueSeite?.name == "fehlt-noch" && wiki.neueSeite?.thema?.ordner == "next")
        rueck.beginUndoGrouping(); wiki.neueSeiteAnlegen(undo: rueck); rueck.endUndoGrouping()
        await lange { wiki.gewaehlt == "wiki/next/fehlt-noch.md" && wiki.bearbeitet }
        wiki.bearbeitenBeenden()
        wiki.gewaehlt = "wiki/next/next-plan.md"
        check("S-071 danach ist der Link nicht mehr tot", wiki.ziel(von: "fehlt-noch") == "wiki/next/fehlt-noch.md")
        rueck.undo()
        await lange { wiki.ziel(von: "fehlt-noch") == nil }
        // ⌘Z wirft nie Text weg: wurde die neue Seite beschrieben, bleibt sie.
        wiki.neueSeiteOeffnen()
        wiki.neueSeite?.titel = "Beschrieben"
        rueck.beginUndoGrouping(); wiki.neueSeiteAnlegen(undo: rueck); rueck.endUndoGrouping()
        await lange { wiki.gewaehlt?.hasSuffix("/beschrieben.md") == true && wiki.bearbeitet }
        let beschrieben = wiki.gewaehlt ?? "-"
        wiki.entwurfGeaendert(wiki.entwurf + "Wichtiger Text.\n")
        wiki.bearbeitenBeenden()
        rueck.undo()
        check("S-071 ⌘Z nimmt eine schon beschriebene neue Seite nicht zurück und sagt warum",
              FileManager.default.fileExists(atPath: ordner.appendingPathComponent(beschrieben).path)
                  && index().contains("[[beschrieben]]"))
        try? FileManager.default.removeItem(at: ordner.appendingPathComponent(beschrieben))
        try? Data(Inhaltsverzeichnis.entfernen("- [[beschrieben]] — Beschrieben", aus: index()).utf8)
            .write(to: ordner.appendingPathComponent("index.md"), options: .atomic)
        await wiki.laden()
        // Ein toter Link wird lesbar als Titel.
        wiki.gewaehlt = "wiki/next/next-plan.md"
        wiki.neueSeiteAusLink("fehlt-noch")
        check("S-071 aus einem toten Link wird ein lesbarer Titel", wiki.neueSeite?.titel == "Fehlt noch")
        wiki.neueSeite = nil
        let ablage = NSApp.mainMenu?.item(withTitle: "Ablage")?.submenu?.items ?? []
        check("S-071 Ablage hat „Neue Wiki-Seite …“", ablage.contains { $0.title == "Neue Wiki-Seite …" })
    }

    /// S-072: jeder Befehl der Seite Wiki steht in der Menüleiste, jeder mit Kürzel.
    static func menueleiste() {
        func eintraege(_ menue: String) -> [NSMenuItem] { NSApp.mainMenu?.item(withTitle: menue)?.submenu?.items ?? [] }
        let erwartet: [(menue: String, titel: String, taste: String, mit: NSEvent.ModifierFlags)] = [
            ("Darstellung", "Wiki", "9", [.command, .option]),
            ("Ablage", "Wiki-Ordner wählen …", "w", [.command, .option, .shift]),
            ("Bearbeiten", "Seite bearbeiten", "e", [.command, .shift]),
            ("Bearbeiten", "Seite sichern", "s", [.command]),
            ("Gehe zu", "Zurück", "z", [.command, .control]),
            ("Gehe zu", "Vor", "v", [.command, .control]),
            ("Ablage", "Im Finder zeigen", "f", [.command, .option]),
            ("Gehe zu", "Schnell öffnen …", "o", [.command, .shift]),
            ("Bearbeiten", "Als Lesezeichen anheften", "d", [.command, .shift]),
            ("Darstellung", "Graph des Wikis", "g", [.command, .option]),
            ("Ablage", "Versionen …", "v", [.command, .option]),
            ("Darstellung", "Nur Umgebung dieser Seite", "g", [.command, .option, .shift]),
        ]
        let fehlend = erwartet.filter { e in
            !eintraege(e.menue).contains { $0.title == e.titel && $0.keyEquivalent == e.taste && $0.keyEquivalentModifierMask == e.mit }
        }
        check("S-072 jeder Wiki-Befehl steht mit Kürzel in der Menüleiste", fehlend.isEmpty,
              fehlend.map { "\($0.menue) > \($0.titel)" }.joined(separator: ", "))
        // „Neue Wiki-Seite …“ hat ⌘N nur auf der Seite Wiki (sonst gehört ⌘N „Neuer Termin“); das prüft die Klickprobe.
        check("S-072 Ablage hat „Neue Wiki-Seite …“", eintraege("Ablage").contains { $0.title == "Neue Wiki-Seite …" })
        // S-084: die Befehle aus Wiki Schritt 2 ohne festes Kürzel (Kürzel nur auf der Seite Wiki oder bei gewählter Datei).
        let ohneKuerzel = [("Bearbeiten", "Seite umbenennen …"), ("Bearbeiten", "Seite verschieben nach"),
                           ("Bearbeiten", "Mit Seite zusammenführen …"), ("Bearbeiten", "Seite in den Papierkorb legen …"),
                           ("Ablage", "Übersicht")]
        let fehlt = ohneKuerzel.filter { m in !eintraege(m.0).contains { $0.title == m.1 } }
        check("S-084 Umbenennen, Verschieben, Zusammenführen, Papierkorb und Übersicht stehen in der Menüleiste", fehlt.isEmpty,
              fehlt.map { "\($0.0) > \($0.1)" }.joined(separator: ", "))
    }
}
