import AppKit
import PDFKit
import TagwerkKit

/// S-101: die Seite Dateien über ⌥⌘0 öffnen, jeden Ort und jede Zeile der Liste wählen wie mit der Maus, die Ansicht
/// über das Menü wechseln, Info, Umbenennen und Bewegen mit ⌘Z, alles im Test-Benutzerordner in /tmp.
extension ClickProbe {
    static func dateien(model: AppModel, sidebar: NSTableView, window: NSWindow) async {
        let dateien = model.dateien
        // SwiftUI frischt Menüpunkte erst beim Öffnen auf: die Menüs einmal „öffnen“ wie beim Klick.
        func menueAuffrischen() { for titel in MenuBarProbe.menuTitles { _ = MenuBarProbe.item(in: titel) { _ in false } } }
        guard dateien.testlauf, dateien.heim.path.hasPrefix("/private/tmp/") || dateien.heim.path.hasPrefix("/tmp/") else {
            return check("S-101 die Klickprobe der Seite Dateien läuft nur im Testordner in /tmp", false, dateien.heim.path)
        }
        model.sidebar = .startseite
        try? await Task.sleep(for: .milliseconds(300))
        if await performMenu(key: "0", modifiers: [.command, .option]) {
            try? await Task.sleep(for: .milliseconds(500))
            check("S-095 ⌥⌘0 öffnet die Seite Dateien", model.sidebar == .dateien)
        } else {
            check("S-095 Gehe zu > Dateien (⌥⌘0) ist in der Menüleiste", false)
        }
        model.sidebar = .dateien
        dateien.ansicht = .liste
        await dateien.oeffnen(dateien.heim)
        try? await Task.sleep(for: .milliseconds(500))

        // Die Klickprobe läuft immer auf Deutsch. Links die Orte, daneben die Liste (nach ihrer Lage im Fenster).
        guard let content = window.contentView else { return check("S-095 das Fenster hat Inhalt", false) }
        let tabellen = allTables(in: content).filter { $0 !== sidebar }
            .sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
        guard tabellen.count >= 2 else {
            return check("S-095 Orte und Liste sind zu sehen", false, "\(tabellen.count) Listen")
        }
        let orteListe = tabellen[0]

        // S-095: jeder Ort öffnet seinen Ordner.
        let orte = dateien.orte(wiki: model.wiki.ordner).map { $0.url.standardizedFileURL.path }
        let ortZeilen = (0..<orteListe.numberOfRows).filter { selectable(row: $0, in: orteListe) }
        // S-105: dazu die farbigen Tags.
        let tagZeilen = DateienModell.farbTags.count
        check("S-095 die Orte haben je Ort eine Zeile (und je Tag)", ortZeilen.count == orte.count + tagZeilen,
              "\(ortZeilen.count) statt \(orte.count + tagZeilen)")
        var erreicht = Set<String>()
        for zeile in ortZeilen {
            await click(row: zeile, in: orteListe)
            try? await Task.sleep(for: .milliseconds(300))
            erreicht.insert(dateien.ordner.standardizedFileURL.path)
        }
        check("S-095 jeder Ort öffnet seinen Ordner", Set(orte).isSubset(of: erreicht), "\(Set(orte).intersection(erreicht).count) von \(orte.count)")
        check("S-105 die Zeile eines Tags zeigt das Tag", dateien.tagFilter != nil, "kein Tag gewählt")
        await dateien.oeffnen(dateien.heim)

        // S-095: jede Zeile der Liste wählt ihr Objekt. Die Liste neu suchen: das leere Tag „Grau“ zeigte statt ihrer
        // den Hinweis, und SwiftUI baut die Liste danach neu.
        await dateien.oeffnen(dateien.heim.appending(path: "Documents"))
        try? await Task.sleep(for: .milliseconds(500))
        guard let liste = dateiListe(window: window, sidebar: sidebar, zeilen: dateien.eintraege.count) else {
            return check("S-095 die Liste ist zu sehen", false)
        }
        let zeilen = (0..<liste.numberOfRows).filter { selectable(row: $0, in: liste) }
        check("S-095 die Liste hat je Objekt eine Zeile", zeilen.count == dateien.eintraege.count,
              "\(zeilen.count) statt \(dateien.eintraege.count) (\(dateien.eintraege.map(\.name).joined(separator: ", ")); Tag \(dateien.tagFilter ?? "-"), Suche \(dateien.suchtext))")
        var gewaehlt = Set<URL>()
        for zeile in zeilen {
            await click(row: zeile, in: liste)
            if dateien.auswahl.count == 1, let url = dateien.auswahl.first { gewaehlt.insert(url) }
        }
        check("S-095 jede Zeile der Liste lässt sich wählen", gewaehlt == Set(dateien.eintraege.map(\.url)),
              "\(gewaehlt.count) von \(dateien.eintraege.count)")

        // S-095: Gehe zu > Schreibtisch (⇧⌘D), dann Zurück (⌃⌘Z) über das echte Menü.
        menueAuffrischen()
        if await performMenu(key: "d", modifiers: [.command, .shift]) {
            try? await Task.sleep(for: .milliseconds(400))
            check("S-095 ⇧⌘D öffnet den Schreibtisch", dateien.ordner.lastPathComponent == "Desktop", dateien.ordner.lastPathComponent)
            menueAuffrischen()
            _ = await performMenu(key: "z", modifiers: [.command, .control])
            try? await Task.sleep(for: .milliseconds(400))
            check("S-095 ⌃⌘Z geht zum Ordner davor", dateien.ordner.lastPathComponent == "Documents", dateien.ordner.lastPathComponent)
        } else {
            check("S-095 Gehe zu > Schreibtisch (⇧⌘D) ist in der Menüleiste", false)
        }

        // S-096: Darstellung > Als Symbole (⌘1) und Als Liste (⌘2).
        menueAuffrischen()
        if await performMenu(key: "1", modifiers: [.command]) {
            try? await Task.sleep(for: .milliseconds(400))
            check("S-096 ⌘1 zeigt die Symbole", dateien.ansicht == .symbole)
            menueAuffrischen()
            _ = await performMenu(key: "2", modifiers: [.command])
            try? await Task.sleep(for: .milliseconds(400))
            check("S-096 ⌘2 zeigt wieder die Liste", dateien.ansicht == .liste)
        } else {
            check("S-096 Darstellung > Als Symbole (⌘1) ist in der Menüleiste", false)
        }

        // S-098: Info rechts zeigt das gewählte Objekt.
        // Die URLs so, wie die Liste sie gelesen hat (/tmp und /private/tmp sind sonst verschieden).
        func objekt(_ name: String) -> URL? { dateien.eintraege.first { $0.name == name }?.url }
        guard let rechnung = objekt("Rechnung 2.pdf"), let urlaub = objekt("Übersicht Urlaub.txt") else {
            return check("S-098 die Testdateien liegen in Dokumente", false, dateien.eintraege.map(\.name).joined(separator: ", "))
        }
        model.showsRightColumn = true
        model.rechteSpalte = .info
        dateien.auswahl = [rechnung]
        try? await Task.sleep(for: .milliseconds(400))
        check("S-098 Info zeigt das gewählte Objekt", dateien.gewaehlteEintraege.map(\.url) == [rechnung])

        // S-099: Ablage > Umbenennen öffnet das Namensfeld an Ort und Stelle; Escape-Gleichwert: zurücksetzen.
        menueAuffrischen()
        if await performMenu(titel: String(localized: "Umbenennen")) {
            try? await Task.sleep(for: .milliseconds(300))
            check("S-099 Ablage > Umbenennen öffnet das Namensfeld", dateien.umbenennen == rechnung)
            dateien.umbenennen = nil
        } else {
            check("S-099 Ablage > Umbenennen ist in der Menüleiste", false)
        }

        // S-100: kopieren (Test-Zwischenablage), in Downloads „Objekte hierher bewegen“ (⌥⌘V), dann ⌘Z.
        let downloads = dateien.heim.appending(path: "Downloads")
        let ziel = downloads.appending(path: urlaub.lastPathComponent)
        let fm = FileManager.default
        dateien.auswahl = [urlaub]
        dateien.kopieren()
        await dateien.oeffnen(downloads)
        menueAuffrischen()
        if await performMenu(key: "v", modifiers: [.command, .option]) {
            for _ in 0..<20 where !fm.fileExists(atPath: ziel.path) { try? await Task.sleep(for: .milliseconds(150)) }
            check("S-100 ⌥⌘V bewegt das kopierte Objekt hierher", fm.fileExists(atPath: ziel.path) && !fm.fileExists(atPath: urlaub.path))
            Hauptfenster.undo?.undo()
            for _ in 0..<20 where !fm.fileExists(atPath: urlaub.path) { try? await Task.sleep(for: .milliseconds(150)) }
            check("S-100 ⌘Z bringt es zurück", fm.fileExists(atPath: urlaub.path) && !fm.fileExists(atPath: ziel.path))
        } else {
            check("S-100 Bearbeiten > Objekte hierher bewegen (⌥⌘V) ist in der Menüleiste", false)
        }
        dateien.zwischenablage.clearContents()
        dateien.auswahl = []
        await dateienTeil2(model: model, window: window, sidebar: sidebar, menueAuffrischen: menueAuffrischen)
        await dateien.oeffnen(dateien.heim)
    }

    /// Die Liste der Seite Dateien, wie sie jetzt im Fenster steht: rechts von den Orten, mit je einer Zeile pro Objekt.
    static func dateiListe(window: NSWindow, sidebar: NSTableView, zeilen: Int) -> NSTableView? {
        guard let content = window.contentView else { return nil }
        let tabellen = allTables(in: content).filter { $0 !== sidebar && $0.window != nil }
            .sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
        return tabellen.dropFirst().filter { $0.numberOfRows == zeilen }.max { $0.bounds.width < $1.bounds.width }
    }

    /// S-108: Spalten und Galerie (⌘3, ⌘4), die Suche über ⌘F und Tippen, eine CSV über ⌘O als Tabelle mit ⌥⌘↓, ⌘S
    /// und Zurück, „KI fragen“ (⌥⌘K) mit der gewählten Datei. Alles über die echte Menüleiste und die Liste.
    static func dateienTeil2(model: AppModel, window: NSWindow, sidebar: NSTableView, menueAuffrischen: () -> Void) async {
        let dateien = model.dateien
        let fm = FileManager.default
        let dokumente = dateien.heim.appending(path: "Documents")
        await dateien.oeffnen(dokumente)

        // Darstellung > Als Spalten (⌘3), Als Galerie (⌘4), zurück Als Liste (⌘2).
        for (taste, ansicht, name) in [("3", DateienModell.Ansicht.spalten, "Spalten"), ("4", .galerie, "Galerie"), ("2", .liste, "Liste")] {
            menueAuffrischen()
            if await performMenu(key: taste, modifiers: [.command]) {
                try? await Task.sleep(for: .milliseconds(400))
                check("S-108 ⌘\(taste) zeigt \(name)", dateien.ansicht == ansicht)
            } else {
                check("S-108 Darstellung > Als \(name) (⌘\(taste)) ist in der Menüleiste", false)
            }
        }

        // ⌘F setzt den Fokus ins Suchfeld der Seite; Tippen sucht, Löschen zeigt den Ordner wieder.
        menueAuffrischen()
        if await performMenu(key: "f", modifiers: [.command]) {
            try? await Task.sleep(for: .milliseconds(400))
            if let feld = window.firstResponder as? NSTextView, feld.delegate is NSSearchField {
                feld.insertText("Rechnung", replacementRange: NSRange(location: NSNotFound, length: 0))
                for _ in 0..<20 where !dateien.eintraege.contains(where: { $0.name == "Rechnung 2.pdf" }) || !dateien.suchAktiv {
                    try? await Task.sleep(for: .milliseconds(150))
                }
                check("S-104 Tippen ins Suchfeld zeigt die Treffer", dateien.suchAktiv && dateien.titel.contains("Rechnung")
                      && dateien.eintraege.contains { $0.name == "Rechnung 2.pdf" }, dateien.eintraege.map(\.name).joined(separator: ", "))
                feld.selectAll(nil)
                feld.deleteBackward(nil)
                for _ in 0..<20 where dateien.suchAktiv { try? await Task.sleep(for: .milliseconds(150)) }
                check("S-104 leeres Suchfeld zeigt den Ordner wieder", !dateien.suchAktiv)
                window.makeFirstResponder(nil)
            } else {
                check("S-104 ⌘F setzt auf der Seite Dateien den Fokus ins Suchfeld", false)
            }
        }
        await dateien.oeffnen(dokumente)

        // Eine CSV: in der Liste wählen, Ablage > Öffnen (⌘O), Zeile hinzufügen (⌥⌘↓), Tabelle sichern (⌘S), Zurück (⌃⌘Z).
        let csv = dokumente.appending(path: "Probe.csv")
        try? Data("Name;Wert\nA;1\n".utf8).write(to: csv)
        defer { try? fm.removeItem(at: csv) }
        await dateien.laden()
        try? await Task.sleep(for: .milliseconds(500))
        guard let liste = dateiListe(window: window, sidebar: sidebar, zeilen: dateien.eintraege.count),
              let zeile = dateien.eintraege.firstIndex(where: { $0.name == "Probe.csv" }) else {
            return check("S-106 die CSV steht in der Liste", false)
        }
        await click(row: zeile, in: liste)
        menueAuffrischen()
        _ = await performMenu(key: "o", modifiers: [.command])
        for _ in 0..<20 where dateien.tabelle == nil { try? await Task.sleep(for: .milliseconds(100)) }
        check("S-106 ⌘O öffnet die CSV als Tabelle", dateien.tabelle?.url.lastPathComponent == "Probe.csv",
              "gewählt \(dateien.gewaehlteEintraege.map(\.name)), Zeile \(zeile) von \(liste.numberOfRows), Menü gewählt \(MenuState.shared.dateienGewaehlt), geöffnet \(DateienModell.geoeffnetImPruefLauf.last?.0.lastPathComponent ?? "-"), Hinweis \(model.hinweis ?? "-")")
        if dateien.tabelle != nil {
            try? await Task.sleep(for: .milliseconds(300))
            menueAuffrischen()
            let ok = await performMenu(titel: String(localized: "Zeile hinzufügen"))
            check("S-106 Bearbeiten > Zeile hinzufügen fügt eine Zeile an", ok && dateien.tabelle?.tabelle.zeilen.count == 3)
            // Mehrere Einträge haben ⌘S (Wiki, Mail); die echte Taste durch die Menüleiste zeigt, dass „Tabelle sichern“ sie bekommt.
            menueAuffrischen()
            if let taste = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                            windowNumber: window.windowNumber, context: nil, characters: "s",
                                            charactersIgnoringModifiers: "s", isARepeat: false, keyCode: 1) {
                _ = NSApp.mainMenu?.performKeyEquivalent(with: taste)
            }
            try? await Task.sleep(for: .milliseconds(400))
            let inhalt = (try? String(contentsOf: csv, encoding: .utf8)) ?? "-"
            check("S-106 ⌘S sichert die Tabelle im selben Format", inhalt == "Name;Wert\nA;1\n;\n", inhalt)
            menueAuffrischen()
            _ = await performMenu(key: "z", modifiers: [.command, .control])
            try? await Task.sleep(for: .milliseconds(300))
            check("S-106 Zurück (⌃⌘Z) verlässt die Tabelle", dateien.tabelle == nil)
        }

        // Feintuning 13: Markdown im Editor (⌘O, ⌃⌘P, ⌘S, ⌃⌘Z) und eine PDF mit Werkzeugen (⌃⌘H, ⌘S).
        func echteTaste(_ zeichen: String, _ code: UInt16) {
            if let taste = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                            windowNumber: window.windowNumber, context: nil, characters: zeichen,
                                            charactersIgnoringModifiers: zeichen, isARepeat: false, keyCode: code) {
                _ = NSApp.mainMenu?.performKeyEquivalent(with: taste)
            }
        }
        let md = dokumente.appending(path: "Probe.md")
        try? Data("# Probe\n".utf8).write(to: md)
        let pdfDatei = dokumente.appending(path: "Probe.pdf")
        SelfTest.pdfMitText("Probe für die Werkzeuge", nach: pdfDatei)
        defer {
            try? fm.removeItem(at: md)
            try? fm.removeItem(at: pdfDatei)
        }
        await dateien.laden()
        try? await Task.sleep(for: .milliseconds(500))
        if let liste = dateiListe(window: window, sidebar: sidebar, zeilen: dateien.eintraege.count),
           let zeile = dateien.eintraege.firstIndex(where: { $0.name == "Probe.md" }) {
            await click(row: zeile, in: liste)
            menueAuffrischen()
            _ = await performMenu(key: "o", modifiers: [.command])
            for _ in 0..<20 where dateien.textDokument == nil { try? await Task.sleep(for: .milliseconds(100)) }
            check("F13 ⌘O öffnet Markdown im Editor", dateien.textDokument?.url.lastPathComponent == "Probe.md")
            if let text = dateien.textDokument {
                try? await Task.sleep(for: .milliseconds(300))
                menueAuffrischen()
                let ok = await performMenu(key: "p", modifiers: [.command, .control])
                check("F13 Darstellung > Markdown-Vorschau (⌃⌘P) zeigt die Vorschau", ok && text.vorschau)
                _ = await performMenu(key: "p", modifiers: [.command, .control])
                text.ersetzen("# Probe\n\nNeu\n")
                try? await Task.sleep(for: .milliseconds(200))
                menueAuffrischen()
                echteTaste("s", 1)
                try? await Task.sleep(for: .milliseconds(400))
                check("F13 ⌘S sichert das Dokument", ((try? String(contentsOf: md, encoding: .utf8)) ?? "-") == "# Probe\n\nNeu\n")
                menueAuffrischen()
                _ = await performMenu(key: "z", modifiers: [.command, .control])
                try? await Task.sleep(for: .milliseconds(300))
                check("F13 Zurück (⌃⌘Z) verlässt den Editor", dateien.textDokument == nil)
            }
        } else {
            check("F13 die Markdown-Datei steht in der Liste", false)
        }
        await dateien.laden()
        try? await Task.sleep(for: .milliseconds(500))
        if let liste = dateiListe(window: window, sidebar: sidebar, zeilen: dateien.eintraege.count),
           let zeile = dateien.eintraege.firstIndex(where: { $0.name == "Probe.pdf" }) {
            await click(row: zeile, in: liste)
            menueAuffrischen()
            _ = await performMenu(key: "o", modifiers: [.command])
            for _ in 0..<20 where dateien.pdfDokument == nil { try? await Task.sleep(for: .milliseconds(100)) }
            check("F13 ⌘O öffnet die PDF mit den Werkzeugen", dateien.pdfDokument?.url.lastPathComponent == "Probe.pdf")
            if let pdf = dateien.pdfDokument {
                try? await Task.sleep(for: .milliseconds(500))
                PDFSeitenAnsicht.aktuell?.setCurrentSelection(pdf.pdf.findString("Werkzeuge", withOptions: []).first, animate: false)
                menueAuffrischen()
                let ok = await performMenu(key: "h", modifiers: [.command, .control])
                check("F13 Bearbeiten > PDF-Werkzeuge > Markieren (⌃⌘H) markiert die Auswahl", ok && pdf.anmerkungen.count == 1)
                menueAuffrischen()
                echteTaste("s", 1)
                try? await Task.sleep(for: .milliseconds(400))
                let gesichert = PDFKit.PDFDocument(url: pdfDatei)?.page(at: 0)?.annotations.compactMap(\.type) ?? []
                check("F13 ⌘S sichert die Markierung in die PDF", gesichert == ["Highlight"], gesichert.joined(separator: ","))
                pdf.werkzeug = .auswahl
                menueAuffrischen()
                _ = await performMenu(key: "z", modifiers: [.command, .control])
                try? await Task.sleep(for: .milliseconds(300))
                check("F13 Zurück (⌃⌘Z) verlässt die PDF", dateien.pdfDokument == nil)
            }
        } else {
            check("F13 die PDF steht in der Liste", false)
        }

        // Darstellung > KI fragen (⌥⌘K) mit der gewählten Datei.
        await dateien.laden()
        try? await Task.sleep(for: .milliseconds(500))
        if let liste = dateiListe(window: window, sidebar: sidebar, zeilen: dateien.eintraege.count), let zeile = dateien.eintraege.firstIndex(where: { $0.name == "Übersicht Urlaub.txt" }) {
            await click(row: zeile, in: liste)
            menueAuffrischen()
            if await performMenu(key: "k", modifiers: [.command, .option]) {
                try? await Task.sleep(for: .milliseconds(300))
                check("S-107 ⌥⌘K legt die gewählte Datei in den Chat", model.chat.dateien.map(\.lastPathComponent) == ["Übersicht Urlaub.txt"]
                      && model.rechteSpalte == .chat)
            } else {
                check("S-107 Darstellung > KI fragen (⌥⌘K) ist in der Menüleiste", false)
            }
            model.chat.neuerChat()
            model.rechteSpalte = .info
        }
    }
}
