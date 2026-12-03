import AppKit
import ImageIO
import TagwerkKit

/// Selbsttest der Seite Dateien (S-095 bis S-100), nur im Test-Benutzerordner in /tmp (nie in den Ordnern der Person).
/// `APP_SELFTEST_NUR=dateien` prüft nur diesen Teil.
extension SelfTest {
    static func dateimanager(model: AppModel) async {
        let dateien = model.dateien
        let pfad = dateien.heim.standardizedFileURL.path
        check("S-095 der Benutzerordner der Seite Dateien liegt in /tmp", pfad.hasPrefix("/tmp/") || pfad.hasPrefix("/private/tmp/"), pfad)
        guard pfad.hasPrefix("/tmp/") || pfad.hasPrefix("/private/tmp/") else { return }
        model.sidebar = .dateien
        await dateien.starten()
        await warten { MenuState.shared.aufDateiseite }
        check("S-095 die Seite Dateien zeigt den Benutzerordner", dateien.zustand == .bereit && dateien.ordner == dateien.heim.standardizedFileURL
              && ["Applications", "Desktop", "Documents", "Downloads"].allSatisfy { name in dateien.eintraege.contains { $0.name == name } },
              dateien.eintraege.map(\.name).joined(separator: ", "))
        check("S-095 das Menü Gehe zu weiß, dass die Seite Dateien offen ist", MenuState.shared.aufDateiseite)
        let orte = dateien.orte(wiki: model.wiki.ordner)
        check("S-095 die Orte: Benutzerordner, Schreibtisch, Dokumente, Downloads, Programme",
              orte.prefix(5).map(\.url.lastPathComponent) == [dateien.heim.lastPathComponent, "Desktop", "Documents", "Downloads", "Applications"])

        let dokumente = dateien.heim.appending(path: "Documents")
        await dateien.oeffnen(dokumente)
        let rechnung = TestDaten.e("Rechnung", "Invoice")
        check("S-095 Dokumente sortiert wie im Finder, ohne Versteckte",
              dateien.eintraege.map(\.name) == [TestDaten.e("Fotos", "Photos"), TestDaten.e("Projekte", "Projects"), "\(rechnung) 2.pdf",
                                                "\(rechnung) 10.pdf", TestDaten.e("Übersicht Urlaub.txt", "Holiday plan.txt")],
              dateien.eintraege.map(\.name).joined(separator: ", "))
        check("S-095 .DS_Store bleibt verborgen", !dateien.eintraege.contains { $0.name.hasPrefix(".") })
        dateien.ordnerZuerst = true
        check("S-095 Ordner zuerst", dateien.eintraege.prefix(2).allSatisfy(\.istOrdner))
        dateien.ordnerZuerst = false
        dateien.sortierung = [KeyPathComparator(\Dateimanager.Eintrag.sortGroesse, order: .reverse)]
        check("S-095 nach Größe absteigend: die größte Datei oben", dateien.eintraege.first?.name == "\(rechnung) 10.pdf",
              dateien.eintraege.map(\.name).joined(separator: ", "))
        dateien.sortierung = [KeyPathComparator(\Dateimanager.Eintrag.name, comparator: .localizedStandard)]

        guard let projekte = dateien.eintraege.first(where: { $0.name == TestDaten.e("Projekte", "Projects") }) else {
            return check("S-095 der Ordner Projekte ist da", false)
        }
        await dateien.oeffnen(eintrag: projekte)
        check("S-095 Doppelklick geht in den Ordner", dateien.ordner.lastPathComponent == projekte.name && dateien.eintraege.count == 2
              && dateien.kannZurueck && !dateien.kannVor)
        check("S-095 die Pfadleiste endet mit dem offenen Ordner",
              Dateimanager.pfadteile(dateien.ordner).suffix(2).map(\.lastPathComponent) == ["Documents", projekte.name])
        await dateien.zurueck()
        check("S-095 Zurück: wieder Dokumente, der Ordner von eben gewählt",
              dateien.ordner.lastPathComponent == "Documents" && dateien.auswahl.map(\.lastPathComponent) == [projekte.name] && dateien.kannVor,
              "\(dateien.ordner.path) \(dateien.auswahl.map(\.lastPathComponent))")
        await dateien.vor()
        check("S-095 Vor: wieder im Ordner", dateien.ordner.lastPathComponent == projekte.name && !dateien.kannVor)
        await dateien.hoch()
        check("S-095 Übergeordneter Ordner: Dokumente, der Ordner von eben gewählt",
              dateien.ordner.lastPathComponent == "Documents" && dateien.auswahl.map(\.lastPathComponent) == [projekte.name])
        // Ein Klick auf einen Teil der Pfadleiste.
        let teile = Dateimanager.pfadteile(dateien.ordner)
        await dateien.oeffnen(teile[teile.count - 2])
        check("S-095 die Pfadleiste führt in den Ordner darüber", dateien.ordner == dateien.heim.standardizedFileURL, dateien.ordner.path)

        let vorher = DateienModell.einstellungenImPruefLauf
        await dateien.oeffnen(dateien.heim.appending(path: TestDaten.e("Gesperrt", "Locked")))
        check("S-095 ein Ordner ohne Zugriff zeigt den Hinweis", dateien.zustand == .ohneZugriff && dateien.eintraege.isEmpty)
        dateien.einstellungenOeffnen()
        check("S-095 „Systemeinstellungen öffnen“ öffnet im Prüflauf nichts, zählt aber", DateienModell.einstellungenImPruefLauf == vorher + 1)
        await dateien.oeffnen(dateien.heim.appending(path: "gibt-es-nicht"))
        check("S-095 ein fehlender Ordner sagt, dass er nicht mehr da ist", dateien.zustand == .fehlt)
        await dateien.oeffnen(dateien.heim)
        check("S-095 zurück im Benutzerordner", dateien.zustand == .bereit)

        await oeffnenUndInfo(model: model)
        await ordnen(model: model)
        await kopierenUndBewegen(model: model)
        await symbole(model: model)
        await spalten(model: model)
        await galerie(model: model)
        await dateienSuchen(model: model)
        await dateienTags(model: model)
        await dateienTabelle(model: model)
        await dateienKIFragen(model: model)
    }

    /// S-100: Kopieren, Bewegen, Kollision, Abbrechen und ⌘Z in einem eigenen Ordner im Test-Benutzerordner.
    static func kopierenUndBewegen(model: AppModel) async {
        let dateien = model.dateien
        let fm = FileManager.default
        let basis = dateien.heim.appending(path: "Kopieren")
        let quelle = basis.appending(path: "Quelle"), ziel = basis.appending(path: "Ziel")
        try? fm.createDirectory(at: quelle.appending(path: "Unterordner"), withIntermediateDirectories: true)
        try? fm.createDirectory(at: ziel, withIntermediateDirectories: true)
        try? Data("neu".utf8).write(to: quelle.appending(path: "a.txt"))
        try? Data("b".utf8).write(to: quelle.appending(path: "b.txt"))
        try? Data("c".utf8).write(to: quelle.appending(path: "Unterordner/c.txt"))
        try? Data("alt".utf8).write(to: ziel.appending(path: "a.txt"))
        defer { try? fm.removeItem(at: basis) }
        let undo = UndoManager()
        undo.groupsByEvent = false
        func gruppe(_ arbeit: () async -> Void) async {
            undo.beginUndoGrouping()
            await arbeit()
            undo.endUndoGrouping()
        }
        func da(_ ordner: URL, _ name: String) -> Bool { fm.fileExists(atPath: ordner.appending(path: name).path) }
        func inhalt(_ url: URL) -> String { (try? String(contentsOf: url, encoding: .utf8)) ?? "-" }
        func waehlen(_ namen: [String]) { dateien.auswahl = Set(dateien.eintraege.filter { namen.contains($0.name) }.map(\.url)) }

        // Kopieren und Einsetzen.
        await dateien.oeffnen(quelle)
        waehlen(["b.txt", "Unterordner"])
        dateien.kopieren()
        check("S-100 ⌘C legt die Dateien in die Zwischenablage (im Prüflauf eine eigene)", Set(dateien.inZwischenablage.map(\.lastPathComponent)) == ["b.txt", "Unterordner"]
              && NSPasteboard.general.name != dateien.zwischenablage.name)
        await dateien.oeffnen(ziel)
        await gruppe { await dateien.einsetzen(bewegen: false, undo: undo) }
        check("S-100 ⌘V kopiert hierher, mit allem im Ordner; die Originale bleiben",
              da(ziel, "b.txt") && da(ziel, "Unterordner/c.txt") && da(quelle, "b.txt") && da(quelle, "Unterordner/c.txt"))
        check("S-100 die Kopien sind danach gewählt", Set(dateien.auswahl.map(\.lastPathComponent)) == ["b.txt", "Unterordner"])
        undo.undo()
        await warten { !da(ziel, "b.txt") }
        check("S-100 ⌘Z legt die Kopien in den Papierkorb", !da(ziel, "b.txt") && !da(ziel, "Unterordner") && da(quelle, "b.txt"))

        // Kollision: Beide behalten, Ersetzen, Stoppen.
        await dateien.oeffnen(quelle)
        waehlen(["a.txt"])
        dateien.kopieren()
        await dateien.oeffnen(ziel)
        for (antwort, text) in [(Dateimanager.Kollisionsantwort.stoppen, "Stoppen"), (.beideBehalten, "Beide behalten"), (.ersetzen, "Ersetzen")] {
            let lauf = Task { @MainActor in
                undo.beginUndoGrouping()
                await dateien.einsetzen(bewegen: false, undo: undo)
                undo.endUndoGrouping()
            }
            await warten { dateien.kollisionFrage != nil }
            check("S-100 ein belegter Name fragt (\(text))", dateien.kollisionFrage?.namen == ["a.txt"])
            dateien.kollisionBeantworten(antwort)
            await lauf.value
            // Erst die nächste Frage, wenn das Hinweisfenster ganz zu ist: AppKit stürzt sonst ab,
            // wenn ein neues Hinweisfenster kommt, während das alte noch zuklappt.
            await warten { Hauptfenster.fenster?.attachedSheet == nil }
            try? await Task.sleep(for: .milliseconds(300))
        }
        check("S-100 Stoppen ändert nichts, Beide behalten gibt eine Nummer, Ersetzen nimmt die neue",
              inhalt(ziel.appending(path: "a.txt")) == "neu" && da(ziel, "a 2.txt") && !da(ziel, "a 3.txt"),
              ((try? fm.contentsOfDirectory(atPath: ziel.path)) ?? []).sorted().joined(separator: ", "))
        undo.undo()
        await warten { inhalt(ziel.appending(path: "a.txt")) == "alt" }
        check("S-100 ⌘Z nach Ersetzen holt die alte Datei aus dem Papierkorb zurück", inhalt(ziel.appending(path: "a.txt")) == "alt")

        // Bewegen mit ⌥⌘V und durch Ziehen auf demselben Laufwerk.
        await dateien.oeffnen(quelle)
        waehlen(["b.txt"])
        dateien.kopieren()
        await dateien.oeffnen(ziel)
        await gruppe { await dateien.einsetzen(bewegen: true, undo: undo) }
        check("S-100 ⌥⌘V bewegt hierher", da(ziel, "b.txt") && !da(quelle, "b.txt"))
        undo.undo()
        await warten { da(quelle, "b.txt") }
        check("S-100 ⌘Z bringt es an seinen Ort zurück", da(quelle, "b.txt") && !da(ziel, "b.txt"))
        // Ziehen: die Übertragung läuft in einer eigenen Aufgabe; die Rückgängig-Gruppe bleibt offen, bis sie fertig ist.
        func ziehen(_ url: URL, auf ordner: URL, wahltaste: Bool) async {
            undo.beginUndoGrouping()
            dateien.abgelegt([url], auf: ordner, wahltaste: wahltaste, undo: undo)
            await warten { da(ordner, url.lastPathComponent) && dateien.fortschritt == nil }
            try? await Task.sleep(for: .milliseconds(100))
            undo.endUndoGrouping()
        }
        await ziehen(quelle.appending(path: "b.txt"), auf: ziel, wahltaste: false)
        check("S-100 Ziehen auf demselben Laufwerk bewegt", da(ziel, "b.txt") && !da(quelle, "b.txt"))
        await ziehen(ziel.appending(path: "b.txt"), auf: quelle, wahltaste: true)
        check("S-100 Ziehen mit ⌥ kopiert", da(ziel, "b.txt") && da(quelle, "b.txt"))
        model.hinweis = nil
        await gruppe { await dateien.uebertragen([quelle], nach: quelle.appending(path: "Unterordner"), art: .bewegen, undo: undo) }
        check("S-100 ein Ordner kann nicht in sich selbst", da(quelle, "Unterordner") && model.hinweis?.contains("sich selbst") == true, model.hinweis ?? "")

        // Durchsicht M12: auch über eine Verknüpfung geöffnet kein Ordner in sich selbst.
        let verknuepfung = basis.appending(path: "Zur Quelle")
        try? fm.createSymbolicLink(at: verknuepfung, withDestinationURL: quelle)
        model.hinweis = nil
        await gruppe { await dateien.uebertragen([quelle], nach: verknuepfung.appending(path: "Unterordner"), art: .kopieren, undo: undo) }
        check("S-100 auch über eine Verknüpfung kann ein Ordner nicht in sich selbst", model.hinweis?.contains("sich selbst") == true
              && !da(quelle, "Unterordner/Quelle"), model.hinweis ?? "")
        // Ersetzen darf nie wegwerfen, was gerade bewegt wird (oder den Ordner, der es enthält).
        try? fm.createDirectory(at: quelle.appending(path: "Tief/Tief"), withIntermediateDirectories: true)
        model.hinweis = nil
        let tief = Task { @MainActor in
            await dateien.uebertragen([quelle.appending(path: "Tief/Tief")], nach: quelle, art: .bewegen, undo: nil)
        }
        await warten { dateien.kollisionFrage != nil }
        dateien.kollisionBeantworten(.ersetzen)
        await tief.value
        check("S-100 Ersetzen wirft nie den Ordner weg, aus dem bewegt wird", da(quelle, "Tief/Tief")
              && model.hinweis?.contains("kann nicht ersetzt werden") == true, model.hinweis ?? "")
        // Ein kopierter Ordner behält seine Angaben (hier ein Tag).
        var werte = URLResourceValues()
        werte.tagNames = ["Probe"]
        var unterordner = quelle.appending(path: "Unterordner")
        try? unterordner.setResourceValues(werte)
        await gruppe { await dateien.uebertragen([unterordner], nach: ziel, art: .kopieren, undo: undo) }
        let kopieTags = (try? ziel.appending(path: "Unterordner").resourceValues(forKeys: [.tagNamesKey]))?.tagNames
        check("S-100 ein kopierter Ordner behält seine Tags", kopieTags == ["Probe"], "\(kopieTags ?? [])")
        undo.undo()
        await warten { !da(ziel, "Unterordner") }
        // Ersetzen geht Objekt für Objekt: abgebrochen, bevor das neue ganz da ist, liegt das alte wieder an seinem Platz.
        try? Data("neu1".utf8).write(to: quelle.appending(path: "e1.txt"))
        try? Data("neu2".utf8).write(to: quelle.appending(path: "e2.txt"))
        try? Data("alt1".utf8).write(to: ziel.appending(path: "e1.txt"))
        try? Data("alt2".utf8).write(to: ziel.appending(path: "e2.txt"))
        dateien.pauseJeDateiImTest = .milliseconds(600)
        let ersetzen = Task { @MainActor in
            await dateien.uebertragen([quelle.appending(path: "e1.txt"), quelle.appending(path: "e2.txt")], nach: ziel, art: .kopieren, undo: nil)
        }
        await warten { dateien.kollisionFrage != nil }
        dateien.kollisionBeantworten(.ersetzen)
        await warten { inhalt(ziel.appending(path: "e1.txt")) == "neu1" }
        dateien.uebertragungAbbrechen()
        await ersetzen.value
        dateien.pauseJeDateiImTest = nil
        check("S-100 abgebrochen beim Ersetzen: die alten Dateien liegen wieder da, nichts im Papierkorb",
              inhalt(ziel.appending(path: "e1.txt")) == "alt1" && inhalt(ziel.appending(path: "e2.txt")) == "alt2",
              "\(inhalt(ziel.appending(path: "e1.txt"))) \(inhalt(ziel.appending(path: "e2.txt")))")
        // Papierkorb mit einer geschützten Datei: die anderen gehen, der Hinweis sagt beides.
        let geschuetzt = ziel.appending(path: "e1.txt")
        try? fm.setAttributes([.immutable: true], ofItemAtPath: geschuetzt.path)
        await dateien.oeffnen(ziel)
        waehlen(["e1.txt", "e2.txt"])
        model.hinweis = nil
        await gruppe { await dateien.inDenPapierkorb(undo: undo) }
        try? fm.setAttributes([.immutable: false], ofItemAtPath: geschuetzt.path)
        check("S-099 Papierkorb: was geschützt ist, bleibt; der Hinweis nennt beides", da(ziel, "e1.txt") && !da(ziel, "e2.txt")
              && model.hinweis?.contains("Papierkorb") == true && model.hinweis?.contains("1 nicht") == true, model.hinweis ?? "")
        undo.undo()
        await warten { da(ziel, "e2.txt") }

        // Abbrechen mitten in vielen Dateien.
        let viele = basis.appending(path: "Viele")
        try? fm.createDirectory(at: viele, withIntermediateDirectories: true)
        let namen = (1...60).map { "Datei \($0).txt" }
        for name in namen { try? Data(repeating: 7, count: 2_000).write(to: viele.appending(path: name)) }
        let nach = basis.appending(path: "Nach")
        try? fm.createDirectory(at: nach, withIntermediateDirectories: true)
        dateien.pauseJeDateiImTest = .milliseconds(40)
        let lauf = Task { @MainActor in
            undo.beginUndoGrouping()
            await dateien.uebertragen(namen.map { viele.appending(path: $0) }, nach: nach, art: .kopieren, undo: undo)
            undo.endUndoGrouping()
        }
        await warten { (dateien.fortschritt?.fertig ?? 0) >= 3 }
        check("S-100 große Mengen zeigen den Fortschritt", (dateien.fortschritt?.objekte ?? 0) == 60 && (dateien.fortschritt?.anteil ?? 0) > 0,
              "\(String(describing: dateien.fortschritt))")
        // S-101: Abbrechen über die Menüleiste (Ablage > Kopieren abbrechen, ⌥⌘.), wie ein Klick auf den Eintrag.
        model.sidebar = .dateien
        check("S-101 das Menü weiß, dass kopiert wird", MenuState.shared.dateienUebertraegt)
        for titel in MenuBarProbe.menuTitles { _ = MenuBarProbe.item(in: titel) { _ in false } }
        if !(await ClickProbe.performMenu(key: ".", modifiers: [.command, .option])) {
            check("S-101 Ablage > Kopieren abbrechen (⌥⌘.) ist in der Menüleiste", false)
            dateien.uebertragungAbbrechen()
        }
        await lauf.value
        dateien.pauseJeDateiImTest = nil
        // Ein später Hinweis eines früheren Schritts darf den Satz zum Abbrechen nicht verdecken.
        await warten { model.hinweis?.contains("Abgebrochen") == true }
        let angekommen = ((try? fm.contentsOfDirectory(atPath: nach.path)) ?? []).count
        check("S-100 Abbrechen hört auf; was angekommen ist, bleibt", angekommen > 0 && angekommen < 60 && dateien.fortschritt == nil
              && model.hinweis?.contains("Abgebrochen") == true && !MenuState.shared.dateienUebertraegt, "\(angekommen) \(model.hinweis ?? "")")
        undo.undo()
        await warten { ((try? fm.contentsOfDirectory(atPath: nach.path)) ?? []).isEmpty }
        check("S-100 ⌘Z nimmt auch eine abgebrochene Übertragung zurück", ((try? fm.contentsOfDirectory(atPath: nach.path)) ?? []).isEmpty)
        await dateien.oeffnen(dateien.heim)
    }

    /// S-099: jede Aktion und ⌘Z in einem eigenen Ordner im Test-Benutzerordner.
    static func ordnen(model: AppModel) async {
        let dateien = model.dateien
        let fm = FileManager.default
        let basis = dateien.heim.appending(path: "Ordnen")
        let nurLesen = basis.appending(path: "Nur lesen")
        try? fm.createDirectory(at: nurLesen, withIntermediateDirectories: true)
        try? Data("Hallo\n".utf8).write(to: basis.appending(path: "Brief.txt"))
        try? Data("x".utf8).write(to: nurLesen.appending(path: "Vertrag.txt"))
        try? fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: nurLesen.path)
        defer {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: nurLesen.path)
            try? fm.removeItem(at: basis)
        }
        let undo = UndoManager()
        undo.groupsByEvent = false
        func schritt(_ arbeit: () async -> Void) async {
            undo.beginUndoGrouping()
            await arbeit()
            undo.endUndoGrouping()
        }
        func da(_ name: String) -> Bool { fm.fileExists(atPath: basis.appending(path: name).path) }
        func url(_ name: String) -> URL? { dateien.eintraege.first { $0.name == name }?.url }
        await dateien.oeffnen(basis)

        await schritt { await dateien.neuerOrdner(undo: undo) }
        check("S-099 Neuer Ordner: „Neuer Ordner“, gewählt, der Name gleich zum Tippen",
              da("Neuer Ordner") && dateien.auswahl.map(\.lastPathComponent) == ["Neuer Ordner"] && dateien.umbenennen?.lastPathComponent == "Neuer Ordner")
        dateien.umbenennen = nil
        await schritt { await dateien.neuerOrdner(undo: undo) }
        check("S-099 ein zweiter heißt „Neuer Ordner 2“", da("Neuer Ordner 2"))
        dateien.umbenennen = nil

        guard let zwei = url("Neuer Ordner 2") else { return check("S-099 der zweite Ordner ist in der Liste", false) }
        await schritt { await dateien.umbenennen(zwei, in: "Belege", undo: undo) }
        check("S-099 Umbenennen", da("Belege") && !da("Neuer Ordner 2") && dateien.auswahl.map(\.lastPathComponent) == ["Belege"])
        undo.undo()
        await warten { da("Neuer Ordner 2") }
        check("S-099 ⌘Z nimmt das Umbenennen zurück", da("Neuer Ordner 2") && !da("Belege"))
        undo.redo()
        await warten { da("Belege") }
        check("S-099 Wiederholen benennt wieder um", da("Belege") && !da("Neuer Ordner 2"))
        await dateien.laden()

        if let belege = url("Belege") {
            await dateien.umbenennen(belege, in: "neuer ordner", undo: undo)
            check("S-099 ein vergebener Name überschreibt nie und sagt warum",
                  da("Belege") && model.hinweis?.contains("bereits vergeben") == true, model.hinweis ?? "")
        }

        guard let brief = url("Brief.txt") else { return check("S-099 Brief.txt ist da", false) }
        await schritt { await dateien.umbenennen(brief, in: "Brief.md", undo: undo) }
        check("S-099 eine neue Endung fragt erst nach", dateien.endungFrage?.neuEndung == "md" && dateien.endungFrage?.alt == "txt" && da("Brief.txt"))
        dateien.endungFrage = nil
        await schritt { await dateien.umbenennen(brief, in: "Brief.md", endungBestaetigt: true, undo: undo) }
        check("S-099 nach „verwenden“ heißt sie „Brief.md“", da("Brief.md") && !da("Brief.txt"))
        undo.undo()
        await warten { da("Brief.txt") }
        check("S-099 ⌘Z holt die alte Endung zurück", da("Brief.txt") && !da("Brief.md"))
        await dateien.laden()

        dateien.auswahl = Set([url("Brief.txt")].compactMap { $0 })
        await schritt { await dateien.duplizieren(undo: undo) }
        await schritt { dateien.auswahl = Set([url("Brief.txt")].compactMap { $0 }); await dateien.duplizieren(undo: undo) }
        check("S-099 Duplizieren: „Brief Kopie.txt“, dann „Brief Kopie 2.txt“", da("Brief Kopie.txt") && da("Brief Kopie 2.txt")
              && dateien.auswahl.map(\.lastPathComponent) == ["Brief Kopie 2.txt"],
              ((try? fm.contentsOfDirectory(atPath: basis.path)) ?? []).sorted().joined(separator: ", ") + " | \(dateien.auswahl.map(\.lastPathComponent)) | \(model.hinweis ?? "")")
        undo.undo()
        await warten { !da("Brief Kopie 2.txt") }
        check("S-099 ⌘Z legt die Kopie in den Papierkorb (nicht endgültig weg)", !da("Brief Kopie 2.txt") && da("Brief Kopie.txt"))
        await dateien.laden()

        dateien.auswahl = Set([url("Belege")].compactMap { $0 })
        await schritt { await dateien.inDenPapierkorb(undo: undo) }
        check("S-099 In den Papierkorb (⌘⌫) ohne Frage, mit Hinweis", !da("Belege") && model.hinweis?.contains("Papierkorb") == true, model.hinweis ?? "")
        let imTestPapierkorb = (dateien.papierkorb as? OrdnerPapierkorb)?.ordner.path ?? ""
        check("S-099 der Papierkorb des Prüflaufs liegt in /tmp", imTestPapierkorb.hasPrefix("/tmp/") || imTestPapierkorb.hasPrefix("/private/tmp/"), imTestPapierkorb)
        undo.undo()
        await warten { da("Belege") }
        check("S-099 ⌘Z holt es aus dem Papierkorb zurück", da("Belege"))
        await dateien.laden()

        await dateien.oeffnen(nurLesen)
        if let vertrag = url("Vertrag.txt") {
            model.hinweis = nil
            await dateien.umbenennen(vertrag, in: "Vertrag alt.txt", undo: undo)
            check("S-099 in einem gesperrten Ordner sagt Mothership, warum es nicht geht",
                  fm.fileExists(atPath: nurLesen.appending(path: "Vertrag.txt").path) && !(model.hinweis ?? "").isEmpty, model.hinweis ?? "-")
        }
        await dateien.oeffnen(dateien.heim)
    }

    /// S-097 und S-098: Übersicht, Öffnen (abgefangen), Öffnen mit, Im Finder zeigen; Info mit Ordnergröße.
    static func oeffnenUndInfo(model: AppModel) async {
        let dateien = model.dateien
        await dateien.oeffnen(dateien.heim.appending(path: "Documents"))
        let rechnung = TestDaten.e("Rechnung", "Invoice")
        guard let pdf = dateien.eintraege.first(where: { $0.name == "\(rechnung) 2.pdf" }),
              let text = dateien.eintraege.first(where: { $0.name.hasSuffix(".txt") }),
              let fotos = dateien.eintraege.first(where: { $0.name == TestDaten.e("Fotos", "Photos") }) else {
            return check("S-097 die Testdateien sind da", false)
        }
        dateien.auswahl = [pdf.url]
        dateien.uebersichtUmschalten()
        check("S-097 Leertaste zeigt die Übersicht der gewählten Datei", dateien.quickLook == pdf.url)
        check("S-097 ⌘Y gehört auf der Seite Dateien der Übersicht", MenuState.shared.uebersichtGeht)
        dateien.uebersichtUmschalten()
        check("S-097 noch einmal Leertaste schließt sie", dateien.quickLook == nil)

        let vorher = DateienModell.geoeffnetImPruefLauf.count
        await dateien.oeffnen(eintrag: pdf)
        check("S-097 Doppelklick öffnet die Datei mit dem Standardprogramm (im Test abgefangen)",
              DateienModell.geoeffnetImPruefLauf.count == vorher + 1 && DateienModell.geoeffnetImPruefLauf.last?.datei == pdf.url
              && DateienModell.geoeffnetImPruefLauf.last?.programm == nil && dateien.ordner.lastPathComponent == "Documents")
        let programme = dateien.programme(fuer: text.url)
        check("S-097 Öffnen mit: das Standardprogramm zuerst, dann die anderen", programme.first?.standard == true
              && programme.dropFirst().allSatisfy { !$0.standard }, programme.map(\.name).joined(separator: ", "))
        if let anderes = programme.last {
            dateien.mitProgrammOeffnen(text.url, programm: anderes.url)
            check("S-097 Öffnen mit einem anderen Programm (im Test abgefangen)", DateienModell.geoeffnetImPruefLauf.last?.programm == anderes.url)
        }
        let finderVorher = FinderZeigen.imPruefLauf.count
        dateien.auswahl = [text.url]
        dateien.imFinderZeigen()
        check("S-097 Im Finder zeigen (im Test abgefangen)", FinderZeigen.imPruefLauf.count == finderVorher + 1 && FinderZeigen.imPruefLauf.last == text.url)
        dateien.auswahl = [fotos.url]
        await dateien.oeffnenGewaehlte()
        check("S-097 Öffnen bei einem Ordner geht hinein", dateien.ordner.lastPathComponent == fotos.name && DateienModell.geoeffnetImPruefLauf.count == vorher + 2)
        await dateien.zurueck()

        // S-098: Info.
        let groesse = await DateienGroesse.ordner(fotos.url)
        let bilder = (try? FileManager.default.contentsOfDirectory(at: fotos.url, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        let erwartet = bilder.reduce(Int64(0)) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        check("S-098 Info rechnet die Größe eines Ordners", groesse?.bytes == erwartet && groesse?.items == bilder.count,
              "\(groesse?.bytes ?? -1) statt \(erwartet)")
        let zusammen = await DateienGroesse.zusammen([pdf.url, fotos.url])
        check("S-098 mehrere gewählt: die Gesamtgröße", zusammen == erwartet + (pdf.groesse ?? 0))
        check("S-098 Info: Größe einer Datei mit Byte", DateienGroesse.text(48_200).contains("48.200") && DateienGroesse.text(23) == 23.formatted(.byteCount(style: .file)))
        model.sidebar = .dateien
        model.rechteSpalte = .info
        dateien.auswahl = [pdf.url]
        check("S-098 Info zeigt die gewählte Datei", dateien.gewaehlteEintraege.map(\.url) == [pdf.url])
        dateien.auswahl = []
    }

    /// S-096: die Symbole-Ansicht mit 500 Testbildern: Mothership bleibt bedienbar, der Speicher bleibt unter der Grenze.
    static func symbole(model: AppModel) async {
        let dateien = model.dateien
        let fm = FileManager.default
        let viele = dateien.heim.appending(path: "Viele Bilder")
        try? fm.createDirectory(at: viele, withIntermediateDirectories: true)
        let farben: [NSColor] = [.systemRed, .systemBlue, .systemGreen, .systemYellow, .systemPurple]
        for n in 0..<500 {
            try? TestDaten.testbild(farbe: farben[n % farben.count], groesse: 512).write(to: viele.appending(path: "Bild \(n + 1).png"))
        }
        defer { try? fm.removeItem(at: viele) }
        Vorschaubilder.shared.leeren()
        let speicherVorher = Speicherverbrauch.jetzt()
        dateien.ansicht = .symbole
        check("S-096 ⌘1 und ⌘2 schalten Symbole und Liste um (Menü weiß davon)", MenuState.shared.dateienAnsicht == .symbole)
        await dateien.oeffnen(viele)
        check("S-096 der Ordner mit 500 Bildern ist offen", dateien.eintraege.count == 500, "\(dateien.eintraege.count)")

        // Während Quick Look alle 500 macht, misst eine Uhr auf dem Hauptfaden, wie lange er am längsten nicht dran kam.
        let uhr = Hauptfadenuhr()
        uhr.starten()
        let beginn = Date()
        let urls = dateien.eintraege.map(\.url)
        let fertig = await withTaskGroup(of: Bool.self) { gruppe in
            for url in urls { gruppe.addTask { await Vorschaubilder.shared.bild(url, kante: 128, skala: 2) != nil } }
            var anzahl = 0
            for await ok in gruppe where ok { anzahl += 1 }
            return anzahl
        }
        let laengstePause = await uhr.anhalten()
        let dauer = Date().timeIntervalSince(beginn)
        let zuwachs = Speicherverbrauch.jetzt() - speicherVorher
        check("S-096 Quick Look macht Vorschaubilder für die Testbilder", fertig >= 490, "\(fertig) von 500 in \(Int(dauer)) s")
        check("S-096 Mothership bleibt bedienbar (der Hauptfaden wartet nie länger als eine halbe Sekunde)", laengstePause < 0.5,
              String(format: "%.2f s", laengstePause))
        let speicher = Vorschaubilder.shared.speicher
        check("S-096 die Vorschaubilder bleiben unter der Grenze", speicher.belegt <= Vorschaubilder.grenze && speicher.anzahl < fertig,
              "\(speicher.belegt / 1_048_576) MB in \(speicher.anzahl) Bildern")
        check("S-096 Mothership wächst dabei um weniger als 300 MB", zuwachs < 300 * 1_048_576, "\(zuwachs / 1_048_576) MB")
        dateien.ansicht = .liste
        await dateien.oeffnen(dateien.heim)
    }
    /// S-103: die Galerie: ← und → blättern; Info liest Maße, Kamera und Aufnahmedatum (ein JPEG mit Exif im Testordner).
    static func galerie(model: AppModel) async {
        let dateien = model.dateien
        await dateien.oeffnen(dateien.heim.appending(path: "Documents/Fotos"))
        dateien.ansicht = .galerie
        dateien.auswahl = []
        check("S-103 ⌘4 zeigt die Galerie (Menü weiß davon)", MenuState.shared.dateienAnsicht == .galerie)
        check("S-103 ohne Auswahl ist das erste Bild groß", dateien.galerieObjekt?.name == dateien.eintraege.first?.name)
        dateien.galerieWeiter(um: 1)
        dateien.galerieWeiter(um: 1)
        check("S-103 → blättert weiter", dateien.galerieObjekt?.name == dateien.eintraege.dropFirst(2).first?.name)
        dateien.galerieWeiter(um: -1)
        check("S-103 ← blättert zurück", dateien.galerieObjekt?.name == dateien.eintraege.dropFirst().first?.name)
        for _ in 0..<20 { dateien.galerieWeiter(um: 1) }
        check("S-103 am Ende bleibt das letzte", dateien.galerieObjekt?.name == dateien.eintraege.last?.name)
        // Ein Bild mit Kamera und Datum (im Testordner, danach wieder weg).
        let ordner = dateien.heim.appending(path: "Galerie")
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: ordner) }
        let jpeg = ordner.appending(path: "Urlaub.jpg")
        if let kontext = CGContext(data: nil, width: 64, height: 48, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
            kontext.setFillColor(NSColor.systemBlue.cgColor)
            kontext.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
            if let bild = kontext.makeImage(), let ziel = CGImageDestinationCreateWithURL(jpeg as CFURL, "public.jpeg" as CFString, 1, nil) {
                CGImageDestinationAddImage(ziel, bild, [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "Apple", kCGImagePropertyTIFFModel: "iPhone 15"],
                                                        kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:08:14 18:05:00"]] as CFDictionary)
                CGImageDestinationFinalize(ziel)
            }
        }
        let angaben = Bildangaben.lesen(jpeg)
        check("S-103 Info liest Maße, Kamera und Aufnahmedatum", angaben?.breite == 64 && angaben?.hoehe == 48
              && angaben?.kamera == "Apple iPhone 15" && angaben?.aufgenommen != nil, "\(String(describing: angaben))")
        check("S-103 eine Textdatei hat keine Bildangaben", Bildangaben.lesen(dateien.heim.appending(path: "Documents/Übersicht Urlaub.txt")) == nil)
        dateien.ansicht = .liste
        dateien.auswahl = []
        await dateien.oeffnen(dateien.heim)
    }

    /// S-104: das Suchfeld auf der Seite Dateien (im Prüflauf der Ersatz für Spotlight im Test-Benutzerordner).
    static func dateienSuchen(model: AppModel) async {
        let dateien = model.dateien
        await dateien.oeffnen(dateien.heim.appending(path: "Documents"))
        check("S-104 im Prüflauf sucht der Ersatz, nie Spotlight", dateien.sucher is OrdnerSucher)
        func namen() -> Set<String> { Set(dateien.eintraege.map(\.name)) }
        dateien.suchtext = "rechnung"
        await dateien.sucheJetzt()
        check("S-104 nach Namen: beide Rechnungen", namen() == ["Rechnung 2.pdf", "Rechnung 10.pdf"], namen().sorted().joined(separator: ", "))
        dateien.suchtext = "Zugzeiten"
        await dateien.sucheJetzt()
        check("S-104 nach Inhalt: die Datei mit dem Wort", namen() == ["Übersicht Urlaub.txt"], namen().sorted().joined(separator: ", "))
        // Treffer verhalten sich wie Objekte im Ordner: wählen, Info, Übersicht.
        dateien.auswahl = Set(dateien.eintraege.map(\.url))
        check("S-104 ein Treffer lässt sich wählen (Info, Übersicht, Öffnen)", dateien.gewaehlteEintraege.count == 1)
        dateien.suchOrt = .ordner
        await dateien.oeffnen(dateien.heim.appending(path: "Downloads"))
        check("S-104 ein anderer Ordner beendet die Suche", !dateien.suchAktiv && dateien.ordner.lastPathComponent == "Downloads")
        dateien.suchtext = "Zugzeiten"
        await dateien.sucheJetzt()
        check("S-104 „Dieser Ordner“ sucht nur im offenen Ordner", dateien.suchAktiv && dateien.eintraege.isEmpty, namen().sorted().joined(separator: ", "))
        dateien.suchOrt = .mac
        await dateien.sucheJetzt()
        check("S-104 „Diesen Mac“ findet es wieder", namen() == ["Übersicht Urlaub.txt"])
        dateien.suchtext = ""
        await dateien.sucheJetzt()
        check("S-104 leeres Suchfeld zeigt den Ordner wieder", !dateien.suchAktiv && dateien.ordner.lastPathComponent == "Downloads"
              && !namen().contains("Übersicht Urlaub.txt"))
        await dateien.oeffnen(dateien.heim)
    }

    /// S-105: Tags an zwei Testdateien vergeben, in den Orten zeigen, mit ⌘Z zurücknehmen. Die Namen der farbigen Tags
    /// kommen vom System (in der Sprache des Mac), darum nie „Rot“ fest im Test.
    static func dateienTags(model: AppModel) async {
        let dateien = model.dateien
        let fm = FileManager.default
        let basis = dateien.heim.appending(path: "Documents/Tagtest")
        try? fm.removeItem(at: basis)
        try? fm.createDirectory(at: basis, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: basis) }
        let a = basis.appending(path: "a.txt"), b = basis.appending(path: "b.txt")
        try? Data("a".utf8).write(to: a)
        try? Data("b".utf8).write(to: b)
        let farben = DateienModell.farbTags
        check("S-105 die sieben farbigen Tags des Finders", farben.count == 7 && farben.allSatisfy { $0.farbe != nil && !$0.name.isEmpty },
              farben.map(\.name).joined(separator: ", "))
        guard let erstes = farben.first?.name else { return }
        let undo = UndoManager()
        undo.groupsByEvent = false
        func gruppe(_ arbeit: () -> Void) { undo.beginUndoGrouping(); arbeit(); undo.endUndoGrouping() }

        gruppe { dateien.tagUmschalten(erstes, fuer: [a], undo: undo) }
        gruppe { dateien.tagUmschalten("Projekt Q", fuer: [a, b], undo: undo) }
        check("S-105 Tags kommen an die Datei (der Finder sieht sie)", Dateimanager.tags(a) == [erstes, "Projekt Q"] && Dateimanager.tags(b) == ["Projekt Q"],
              Dateimanager.tags(a).joined(separator: ", "))
        let roh = getxattr(a.path, "com.apple.metadata:_kMDItemUserTags", nil, 0, 0, 0)
        check("S-105 gespeichert wie im Finder (erweitertes Attribut)", roh > 0)

        // Ein Tag in den Orten: alle Dateien mit dem Tag, die Suche ist aus.
        dateien.suchtext = "irgendwas"
        await dateien.tagZeigen("Projekt Q")
        check("S-105 ein Tag in den Orten zeigt alle Objekte mit dem Tag", Set(dateien.eintraege.map(\.name)) == ["a.txt", "b.txt"]
              && dateien.trefferAktiv && !dateien.suchAktiv, dateien.eintraege.map(\.name).joined(separator: ", "))
        check("S-105 der Titel nennt das Tag", dateien.titel.contains("Projekt Q"), dateien.titel)
        // Haben es alle Gewählten, nimmt derselbe Menüpunkt es weg.
        gruppe { dateien.tagUmschalten("Projekt Q", fuer: [a, b], undo: undo) }
        await dateien.laden()
        check("S-105 haben alle das Tag, nimmt der Menüpunkt es weg", dateien.eintraege.isEmpty && Dateimanager.tags(a) == [erstes])
        undo.undo()
        for _ in 0..<20 where dateien.eintraege.count != 2 { try? await Task.sleep(for: .milliseconds(50)) }
        check("S-105 ⌘Z bringt das Tag zurück (auch in der Liste)", Dateimanager.tags(b) == ["Projekt Q"] && dateien.eintraege.count == 2)
        undo.undo()
        undo.undo()
        check("S-105 ⌘Z bis zum Anfang: keine Tags mehr", Dateimanager.tags(a).isEmpty && Dateimanager.tags(b).isEmpty,
              Dateimanager.tags(a).joined(separator: ", "))
        undo.redo()
        check("S-105 ⇧⌘Z vergibt es wieder", Dateimanager.tags(a) == [erstes])

        // Ein Ort beendet die Anzeige des Tags.
        await dateien.oeffnen(dateien.heim)
        check("S-105 ein Ort beendet die Anzeige des Tags", dateien.tagFilter == nil && !dateien.trefferAktiv)
        // Außerhalb des Testordners nie.
        let draussen = fm.homeDirectoryForCurrentUser.appending(path: "nie-angelegt.txt")
        dateien.tagUmschalten(erstes, fuer: [draussen], undo: nil)
        check("S-105 im Prüflauf nie Tags außerhalb des Testordners", model.hinweis == DateienModell.nurTestordner, model.hinweis ?? "-")
    }

    /// S-106: eine CSV-Datei (Semikolon, Windows-1252, CRLF wie aus deutschem Excel) als Tabelle: sortieren, Zelle ändern,
    /// sichern im selben Format, ⌘Z, Zeilen hinzufügen und löschen, Zurück sichert.
    static func dateienTabelle(model: AppModel) async {
        let dateien = model.dateien
        let fm = FileManager.default
        let basis = dateien.heim.appending(path: "Documents/Tabellentest")
        try? fm.removeItem(at: basis)
        try? fm.createDirectory(at: basis, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: basis) }
        let datei = basis.appending(path: "Ausgaben.csv")
        let text = "Artikel;Menge;Preis\r\nÄpfel;3;1,20\r\n\"Birnen; reif\";10;0,80\r\nBrot;1;3,50\r\n"
        let original = text.data(using: .windowsCP1252)!
        try? original.write(to: datei)
        try? Data([0, 1, 2, 0xFF, 0]).write(to: basis.appending(path: "kaputt.csv"))
        func inhalt() -> String { (try? Data(contentsOf: datei)).flatMap { String(data: $0, encoding: .windowsCP1252) } ?? "-" }

        await dateien.oeffnen(basis)
        let vorher = DateienModell.geoeffnetImPruefLauf.count
        dateien.auswahl = Set(dateien.eintraege.filter { $0.name == "Ausgaben.csv" }.map(\.url))
        await dateien.oeffnenGewaehlte()
        guard let tabelle = dateien.tabelle else { return check("S-106 eine CSV öffnet als Tabelle in Mothership", false) }
        check("S-106 eine CSV öffnet als Tabelle in Mothership (nicht im Standardprogramm)",
              DateienModell.geoeffnetImPruefLauf.count == vorher && dateien.titel == "Ausgaben.csv" && MenuState.shared.dateienTabelle)
        check("S-106 Spalten aus der Kopfzeile, Format erkannt", tabelle.tabelle.spaltenname(2) == "Preis"
              && tabelle.beschreibung.contains("Semikolon") && tabelle.beschreibung.contains("Windows-1252"), tabelle.beschreibung)
        func spalte(_ s: Int) -> [String] { tabelle.reihenfolge.map { tabelle.tabelle.wert($0, s) } }
        tabelle.sortierung = [CSVSortierung(spalte: 2)]
        check("S-106 nach Preis sortiert: Zahlen mit Dezimalkomma als Zahlen", spalte(0) == ["Birnen; reif", "Äpfel", "Brot"], spalte(0).joined(separator: ", "))
        tabelle.sortierung = [CSVSortierung(spalte: 2, order: .reverse)]
        check("S-106 absteigend", spalte(0) == ["Brot", "Äpfel", "Birnen; reif"])
        check("S-106 sortieren ändert die Datei nicht", !tabelle.geaendert)
        tabelle.sortierung = []

        let undo = UndoManager()
        undo.groupsByEvent = false
        func gruppe(_ arbeit: () -> Void) { undo.beginUndoGrouping(); arbeit(); undo.endUndoGrouping() }
        gruppe { tabelle.setzen(.init(zeile: 1, spalte: 1), "4", undo: undo) }
        check("S-106 Zelle ändern: „Bearbeitet“", tabelle.geaendert && tabelle.tabelle.wert(1, 1) == "4")
        tabelle.sichern()
        check("S-106 ⌘S sichert im selben Format (Semikolon, Umlaute, Anführungszeichen, CRLF)",
              inhalt() == "Artikel;Menge;Preis\r\nÄpfel;4;1,20\r\n\"Birnen; reif\";10;0,80\r\nBrot;1;3,50\r\n" && !tabelle.geaendert, inhalt())
        undo.undo()
        tabelle.sichern()
        check("S-106 ⌘Z und sichern: die Datei ist Byte für Byte wie vorher", (try? Data(contentsOf: datei)) == original)

        // Zeile hinzufügen (unter der Auswahl), füllen, löschen, ⌘Z.
        tabelle.auswahl = [1]
        var neu = 0
        gruppe { neu = tabelle.zeileHinzufuegen(undo: undo) }
        gruppe { tabelle.setzen(.init(zeile: neu, spalte: 0), "Kaffee", undo: undo) }
        check("S-106 Zeile hinzufügen unter der Auswahl, sie ist gewählt", neu == 2 && tabelle.auswahl == [2]
              && tabelle.tabelle.wert(2, 0) == "Kaffee" && tabelle.tabelle.zeilen[2].count == 3)
        tabelle.auswahl = [1, 3]
        gruppe { tabelle.zeilenLoeschen(undo: undo) }
        check("S-106 gewählte Zeilen löschen", tabelle.reihenfolge.map { tabelle.tabelle.wert($0, 0) } == ["Kaffee", "Brot"])
        undo.undo()
        check("S-106 ⌘Z setzt die Zeilen an ihren Platz zurück", tabelle.reihenfolge.map { tabelle.tabelle.wert($0, 0) } == ["Äpfel", "Kaffee", "Birnen; reif", "Brot"])
        tabelle.auswahl = [0]
        gruppe { tabelle.zeilenLoeschen(undo: undo) }
        check("S-106 die Kopfzeile lässt sich nicht löschen", tabelle.tabelle.zeilen.first == ["Artikel", "Menge", "Preis"])

        // Ein offenes Feld ohne Return: Sichern nimmt den Text mit (Durchsicht M13).
        tabelle.bearbeitet = .init(zeile: 1, spalte: 2)
        tabelle.entwurf = "1,30"
        gruppe { tabelle.sichern(undo: undo) }
        check("S-106 ⌘S nimmt den Text im offenen Feld mit", tabelle.bearbeitet == nil && inhalt().contains("Äpfel;3;1,30"), inhalt())
        // Zurück verlässt die Tabelle und sichert, auch das offene Feld; die Datei ist gewählt.
        // Wie eine Änderung vorher: ein eigener Schritt, dessen Gruppe die Ereignisschleife schon geschlossen hat.
        // Eine eigene, geschlossene Gruppe. Im Hintergrund schließt die Ereignisschleife ihre Gruppen nicht
        // verlässlich, und aus einer offenen Gruppe räumt der UndoManager nichts ab; darum fasst der Test sie selbst.
        let fensterUndo = Hauptfenster.undo
        await warten(bis: { (fensterUndo?.groupingLevel ?? 0) == 0 })
        let nachEreignis = fensterUndo?.groupsByEvent ?? true
        fensterUndo?.groupsByEvent = false
        fensterUndo?.beginUndoGrouping()
        fensterUndo?.registerUndo(withTarget: tabelle) { _ in }
        fensterUndo?.setActionName("Probe Tabelle")
        fensterUndo?.endUndoGrouping()
        fensterUndo?.groupsByEvent = nachEreignis
        let probeDa = fensterUndo?.undoActionName == "Probe Tabelle"
        tabelle.bearbeitet = .init(zeile: 2, spalte: 1)
        try? await Task.sleep(for: .milliseconds(200))
        // Getippt, ohne Return: so steht es im Feld.
        tabelle.entwurf = "7"
        await dateien.zurueck()
        check("S-106 Verlassen nimmt den Text im offenen Feld mit, ⌘Z gilt danach nicht mehr der Tabelle",
              inhalt().contains("Kaffee;7;") && probeDa && fensterUndo?.undoActionName != "Probe Tabelle",
              "\(inhalt().replacingOccurrences(of: "\r\n", with: " | ")) – ⌘Z \(fensterUndo?.undoActionName ?? "-")")
        check("S-106 Zurück verlässt die Tabelle und sichert wie Pages", dateien.tabelle == nil
              && dateien.gewaehlteEintraege.map(\.name) == ["Ausgaben.csv"], inhalt())
        dateien.auswahl = Set(dateien.eintraege.filter { $0.name == "kaputt.csv" }.map(\.url))
        await dateien.oeffnenGewaehlte()
        check("S-106 keine lesbare Tabelle: dann das Standardprogramm", dateien.tabelle == nil
              && DateienModell.geoeffnetImPruefLauf.last?.0.lastPathComponent == "kaputt.csv")
        await dateien.oeffnen(dateien.heim)
    }

    /// S-107: „KI fragen“ mit gewählten Dateien: die Test-KI bekommt genau diese Datei; der private Ordner, Schlüsseldateien
    /// und Bilder gehen nicht hinaus, jeweils mit Grund; „Immer“ zeigt die Auswahl der Seite Dateien von selbst.
    static func dateienKIFragen(model: AppModel) async {
        let dateien = model.dateien
        let chat = model.chat
        let fm = FileManager.default
        let basis = dateien.heim.appending(path: "Documents/KItest")
        try? fm.removeItem(at: basis)
        try? fm.createDirectory(at: basis.appending(path: "Privat"), withIntermediateDirectories: true)
        let vorher = model.ki.einstellungen
        defer {
            try? fm.removeItem(at: basis)
            model.ki.einstellungen = vorher
            chat.neuerChat()
        }
        try? Data("Zugzeiten: 7:12 ab Musterstadt, 7:42 ab Beispielhausen.".utf8).write(to: basis.appending(path: "notiz.txt"))
        try? Data("Kontostand 1.234 Euro".utf8).write(to: basis.appending(path: "Privat/konto.txt"))
        try? Data("TOKEN=abc".utf8).write(to: basis.appending(path: ".env"))
        try? Data([0x89, 0x50, 0x4E, 0x47]).write(to: basis.appending(path: "bild.png"))
        model.ki.standVorgeben(.verfuegbar)
        model.ki.einstellungen.privateOrdner = [basis.appending(path: "Privat").path(percentEncoded: false)]
        let testKI = model.agentenTestKI
        model.sidebar = .dateien
        await dateien.oeffnen(basis)
        func url(_ name: String) -> URL { basis.appending(path: name) }
        func warten() async {
            await chat.dateienLesen?.value
            for _ in 0..<60 where chat.beschaeftigt { try? await Task.sleep(for: .milliseconds(100)) }
        }

        dateien.auswahl = Set(dateien.eintraege.filter { $0.name == "notiz.txt" }.map(\.url))
        model.dateienKIFragen()
        check("S-107 „KI fragen“ legt die gewählte Datei in den Chat und zeigt ihn", chat.dateien.map(\.lastPathComponent) == ["notiz.txt"]
              && model.rechteSpalte == .chat && model.showsRightColumn)
        let chatsVorher = testKI.neueChats
        model.chatSenden("Wann fährt der Zug?")
        await warten()
        let frage = chat.nachrichten.last { $0.rolle == .person }
        let antwort = chat.nachrichten.last
        check("S-107 die Test-KI bekommt genau diese Datei", testKI.neueChats == chatsVorher + 1 && testKI.rahmen.contains("Zugzeiten: 7:12")
              && testKI.rahmen.contains("### notiz.txt") && !testKI.rahmen.contains("Kontostand"), String(testKI.rahmen.suffix(120)))
        check("S-107 im Chat steht, welche Datei die KI gelesen hat", frage?.gelesen == ["notiz.txt"] && antwort?.rolle == .ki
              && antwort?.gelesen == ["notiz.txt"] && chat.fehler == nil, chat.fehler ?? "-")

        // Privater Ordner, Schlüsseldatei, Bild: abgewiesen, mit Grund, ohne Anfrage an die KI.
        chat.dateien = [url("Privat/konto.txt"), url(".env"), url("bild.png")]
        let chats2 = testKI.neueChats
        model.chatSenden("Was steht da?")
        await warten()
        let fehler = chat.fehler ?? ""
        check("S-107 privater Ordner: abgewiesen mit Grund", fehler.contains("konto.txt") && fehler.contains("privat"), fehler)
        check("S-107 Schlüsseldatei und Bild: abgewiesen mit Grund", fehler.contains(".env") && fehler.contains("bild.png"), fehler)
        check("S-107 nichts davon ging an die KI", testKI.neueChats == chats2 && !testKI.rahmen.contains("Kontostand"))

        // „Immer“: die Auswahl der Seite Dateien geht von selbst mit (nur KI auf dem Mac); Vorgabe: nur nach „KI fragen“.
        chat.dateien = []
        check("S-107 Vorgabe: ohne „KI fragen“ keine Dateien", model.dateienFuerFrage == nil)
        model.ki.einstellungen.dateienZeigen = .immer
        let immer = model.dateienFuerFrage
        check("S-107 „Immer“: die gewählte Datei geht von selbst mit", immer?.automatisch == true && immer?.urls.map(\.lastPathComponent) == ["notiz.txt"])
        model.sidebar = .startseite
        check("S-107 „Immer“ gilt nur auf der Seite Dateien", model.dateienFuerFrage == nil)
        model.sidebar = .dateien
        await dateien.oeffnen(dateien.heim)
    }

    /// S-102: die Spalten-Ansicht im Test-Benutzerordner: → und ← wechseln die Ebene, die Vorschau folgt der Auswahl.
    static func spalten(model: AppModel) async {
        let dateien = model.dateien
        let dokumente = dateien.heim.appending(path: "Documents")
        await dateien.oeffnen(dokumente)
        dateien.ansicht = .spalten
        check("S-102 ⌘3 zeigt Spalten (Menü weiß davon)", MenuState.shared.dateienAnsicht == .spalten)
        func name(_ urls: [URL]) -> [String] { urls.map(\.lastPathComponent) }
        dateien.auswahl = Set(dateien.eintraege.filter { $0.name == "Fotos" }.map(\.url))
        check("S-102 ein gewählter Ordner ist noch keine eigene Spalte", name(dateien.spaltenOrdner) == ["Documents"] && dateien.spaltenVorschau == nil)
        await dateien.spalteRechts()
        let erstes = dateien.eintraege.first?.name
        check("S-102 → geht in den Ordner, dort ist das erste Objekt gewählt", name(dateien.spaltenOrdner) == ["Documents", "Fotos"]
              && dateien.gewaehlteEintraege.map(\.name) == [erstes ?? "-"], name(dateien.spaltenOrdner).joined(separator: " / "))
        check("S-102 die Vorschau zeigt die gewählte Datei", dateien.spaltenVorschau?.name == erstes)
        // ↓ in der Liste der Spalte: die nächste Datei, die Vorschau folgt.
        if let zweites = dateien.eintraege.dropFirst().first {
            dateien.auswahl = [zweites.url]
            check("S-102 die Vorschau folgt der Auswahl", dateien.spaltenVorschau?.name == zweites.name)
        }
        await dateien.spalteRechts()
        check("S-102 → auf einer Datei bleibt in der Spalte", name(dateien.spaltenOrdner) == ["Documents", "Fotos"])
        await dateien.spalteLinks()
        check("S-102 ← geht zurück, der Ordner von eben ist gewählt", name(dateien.spaltenOrdner) == ["Documents"]
              && dateien.gewaehlteEintraege.map(\.name) == ["Fotos"], dateien.gewaehlteEintraege.map(\.name).joined(separator: ", "))
        // Klick in eine Spalte davor: deren Ordner wird der offene, das Geklickte gewählt.
        await dateien.spalteRechts()
        let projekte = dateien.spaltenOrdner.first.map { $0.appending(path: "Projekte") }
        if let projekte { await dateien.spalteWaehlen(projekte, in: dokumente) }
        check("S-102 Klick in die Spalte davor wählt dort", name(dateien.spaltenOrdner) == ["Documents"]
              && dateien.gewaehlteEintraege.map(\.name) == ["Projekte"])
        // Ein Ort außerhalb beginnt die Spalten neu.
        await dateien.oeffnen(dateien.heim.appending(path: "Downloads"))
        check("S-102 ein anderer Ort beginnt die Spalten neu", name(dateien.spaltenOrdner) == ["Downloads"])
        dateien.ansicht = .liste
        dateien.auswahl = []
        await dateien.oeffnen(dateien.heim)
    }
}

/// Misst, wie lange der Hauptfaden am längsten nicht dran kam (alle 20 ms ein Schritt).
@MainActor
final class Hauptfadenuhr {
    private var laeuft = false
    private var laengste: TimeInterval = 0
    private var aufgabe: Task<Void, Never>?

    func starten() {
        laeuft = true
        aufgabe = Task { @MainActor in
            var zuletzt = Date()
            while self.laeuft {
                try? await Task.sleep(for: .milliseconds(20))
                self.laengste = max(self.laengste, Date().timeIntervalSince(zuletzt) - 0.02)
                zuletzt = Date()
            }
        }
    }

    func anhalten() async -> TimeInterval {
        laeuft = false
        await aufgabe?.value
        return laengste
    }
}

/// Wie viel Speicher Mothership gerade belegt (wie „Speicher“ in der Aktivitätsanzeige).
enum Speicherverbrauch {
    static func jetzt() -> Int64 {
        var info = task_vm_info_data_t()
        var anzahl = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let ergebnis = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(anzahl)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &anzahl) }
        }
        return ergebnis == KERN_SUCCESS ? Int64(info.phys_footprint) : 0
    }
}
