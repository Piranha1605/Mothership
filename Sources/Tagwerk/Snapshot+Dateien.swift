import AppKit
import TagwerkKit

/// Bilder der Seite Dateien (S-095 bis S-100) mit dem Test-Benutzerordner in /tmp: `dateien-liste` (Dokumente als Liste),
/// `dateien-ohne-zugriff` (ein Ordner ohne Rechte), `dateien-symbole` (Fotos als Symbole mit Vorschaubildern), `dateien-info` (Info eines Ordners), `dateien-oeffnen-mit`
/// (Info einer Textdatei mit „Öffnen mit“), `dateien-umbenennen` (Name zum Bearbeiten), `dateien-endung-frage`,
/// `dateien-ersetzen-frage` (Ersetzen / Beide behalten / Stoppen), `dateien-fortschritt` (Leiste beim Kopieren),
/// `dateien-schmal` (S-101: kleinstes Fenster, Symbole mit Info),
/// `dateien-spalten` (S-102: Dokumente > Fotos mit Vorschau), `dateien-galerie` (S-103: Fotos, das zweite Bild groß),
/// `dateien-suche` (S-104: Treffer für „Rechnung“ mit Suchort), `dateien-tags` (S-105: ein Tag in den Orten, Info mit Tags),
/// `dateien-csv` (S-106: eine CSV als Tabelle, nach Betrag sortiert, eine Zelle geändert),
/// `dateien-ki-fragen` (S-107: eine Datei gewählt, im Chat die Frage dazu und „Gelesen“),
/// `dateien-text` und `dateien-markdown-vorschau` (Feintuning 13: Markdown im Editor und als Vorschau),
/// `dateien-pdf` (eine PDF mit Markierung, Notiz und Unterschrift, Miniaturen offen), `dateien-unterschrift` (Unterschrift hinzufügen).
/// `APP_SNAPSHOT_PAGES=dateien` macht alle.
extension Snapshot {
    static func dateienBilder(model: AppModel, dir: String, mode: String, only: Set<String>?) async {
        let namen = ["dateien-liste", "dateien-ohne-zugriff", "dateien-symbole", "dateien-info", "dateien-oeffnen-mit", "dateien-umbenennen", "dateien-endung-frage", "dateien-ersetzen-frage", "dateien-fortschritt", "dateien-schmal", "dateien-spalten", "dateien-galerie", "dateien-suche", "dateien-tags", "dateien-csv", "dateien-ki-fragen", "dateien-text", "dateien-markdown-vorschau", "dateien-pdf", "dateien-unterschrift"]
        func gewollt(_ name: String) -> Bool { only == nil || only?.contains("dateien") == true || only?.contains(name) == true }
        guard namen.contains(where: gewollt) else { return }
        let dateien = model.dateien
        model.sidebar = .dateien
        model.rechteSpalte = .info
        try? await Task.sleep(for: .seconds(0.5))
        await dateien.starten()

        if gewollt("dateien-liste") {
            await dateien.oeffnen(dateien.heim.appending(path: "Documents"))
            dateien.auswahl = Set(dateien.eintraege.filter { $0.name.hasSuffix("2.pdf") }.map(\.url))
            try? await Task.sleep(for: .seconds(0.8))
            capture(to: "\(dir)/dateien-liste-\(mode).png")
        }
        if gewollt("dateien-ohne-zugriff") {
            await dateien.oeffnen(dateien.heim.appending(path: TestDaten.e("Gesperrt", "Locked")))
            try? await Task.sleep(for: .seconds(0.8))
            capture(to: "\(dir)/dateien-ohne-zugriff-\(mode).png")
        }
        if gewollt("dateien-symbole") {
            dateien.ansicht = .symbole
            await dateien.oeffnen(dateien.heim.appending(path: "Documents/\(TestDaten.e("Fotos", "Photos"))"))
            dateien.auswahl = Set(dateien.eintraege.prefix(1).map(\.url))
            try? await Task.sleep(for: .seconds(2))
            capture(to: "\(dir)/dateien-symbole-\(mode).png")
            dateien.ansicht = .liste
        }
        // S-098: Info zu einem Ordner (Größe im Hintergrund gerechnet); S-097: Info einer Textdatei mit „Öffnen mit“.
        for (name, gewollteDatei) in [("dateien-info", TestDaten.e("Fotos", "Photos")), ("dateien-oeffnen-mit", TestDaten.e("Übersicht Urlaub.txt", "Holiday plan.txt"))]
        where gewollt(name) {
            await dateien.oeffnen(dateien.heim.appending(path: "Documents"))
            dateien.auswahl = Set(dateien.eintraege.filter { $0.name == gewollteDatei }.map(\.url))
            try? await Task.sleep(for: .seconds(1.5))
            capture(to: "\(dir)/\(name)-\(mode).png")
        }
        // S-099: der Name einer Datei zum Bearbeiten; die Frage nach der neuen Endung.
        if gewollt("dateien-umbenennen") || gewollt("dateien-endung-frage") {
            await dateien.oeffnen(dateien.heim.appending(path: "Documents"))
            let rechnung = dateien.eintraege.first { $0.name.hasSuffix("2.pdf") }
            dateien.auswahl = Set([rechnung?.url].compactMap { $0 })
            if gewollt("dateien-umbenennen") {
                dateien.umbenennenBeginnen()
                try? await Task.sleep(for: .seconds(1))
                capture(to: "\(dir)/dateien-umbenennen-\(mode).png")
                dateien.umbenennen = nil
            }
            if gewollt("dateien-endung-frage"), let rechnung {
                dateien.endungFrage = DateienModell.EndungFrage(url: rechnung.url, neu: TestDaten.e("Rechnung 2.txt", "Invoice 2.txt"),
                                                                alt: "pdf", neuEndung: "txt")
                try? await Task.sleep(for: .seconds(1))
                capture(to: "\(dir)/dateien-endung-frage-\(mode).png")
                dateien.endungFrage = nil
                try? await Task.sleep(for: .seconds(0.5))
            }
        }
        // S-100: die Frage bei einem belegten Namen; die Leiste, während kopiert wird.
        if gewollt("dateien-ersetzen-frage") || gewollt("dateien-fortschritt") {
            await dateien.oeffnen(dateien.heim.appending(path: "Documents"))
            dateien.auswahl = []
            if gewollt("dateien-ersetzen-frage") {
                dateien.kollisionFrage = DateienModell.KollisionFrage(namen: [TestDaten.e("Rechnung 2.pdf", "Invoice 2.pdf")], art: .kopieren)
                try? await Task.sleep(for: .seconds(1))
                capture(to: "\(dir)/dateien-ersetzen-frage-\(mode).png")
                dateien.kollisionFrage = nil
                try? await Task.sleep(for: .seconds(0.5))
            }
            if gewollt("dateien-fortschritt") {
                dateien.fortschritt = DateienModell.Fortschritt(art: .kopieren, objekte: 120, fertig: 47, bytes: 1_000, erledigt: 390)
                try? await Task.sleep(for: .seconds(1))
                capture(to: "\(dir)/dateien-fortschritt-\(mode).png")
                dateien.fortschritt = nil
            }
        }
        // S-102: Spalten, Dokumente > Fotos, das erste Bild mit Vorschau.
        if gewollt("dateien-spalten") {
            await dateien.oeffnen(dateien.heim.appending(path: "Documents"))
            dateien.ansicht = .spalten
            dateien.auswahl = Set(dateien.eintraege.filter { $0.name == TestDaten.e("Fotos", "Photos") }.map(\.url))
            await dateien.spalteRechts()
            try? await Task.sleep(for: .seconds(1.5))
            capture(to: "\(dir)/dateien-spalten-\(mode).png")
            dateien.ansicht = .liste
        }
        if gewollt("dateien-galerie") {
            await dateien.oeffnen(dateien.heim.appending(path: "Documents/\(TestDaten.e("Fotos", "Photos"))"))
            dateien.ansicht = .galerie
            dateien.auswahl = Set(dateien.eintraege.dropFirst().prefix(1).map(\.url))
            try? await Task.sleep(for: .seconds(2))
            capture(to: "\(dir)/dateien-galerie-\(mode).png")
            dateien.ansicht = .liste
        }
        if gewollt("dateien-suche") {
            await dateien.oeffnen(dateien.heim.appending(path: "Documents"))
            dateien.suchtext = TestDaten.e("Rechnung", "Invoice")
            await dateien.sucheJetzt()
            dateien.auswahl = Set(dateien.eintraege.prefix(1).map(\.url))
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/dateien-suche-\(mode).png")
            dateien.suchtext = ""
            await dateien.sucheJetzt()
        }
        if gewollt("dateien-tags"), let farbe = DateienModell.farbTags.first?.name {
            await dateien.oeffnen(dateien.heim.appending(path: "Documents"))
            let rechnungen = dateien.eintraege.filter { $0.name.hasSuffix(".pdf") }.map(\.url)
            dateien.tagUmschalten(farbe, fuer: rechnungen, undo: nil)
            dateien.tagUmschalten(TestDaten.e("Steuer", "Tax"), fuer: Array(rechnungen.prefix(1)), undo: nil)
            await dateien.tagZeigen(farbe)
            dateien.auswahl = Set(dateien.eintraege.prefix(1).map(\.url))
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/dateien-tags-\(mode).png")
            for url in rechnungen { try? Dateimanager.tagsSetzen([], an: url) }
            await dateien.tagZeigen(nil)
        }
        if gewollt("dateien-csv") {
            let ordner = dateien.heim.appending(path: "Documents")
            let datei = ordner.appending(path: TestDaten.e("Haushaltsbuch.csv", "Budget.csv"))
            let zeilen = TestDaten.e(
                "Datum;Kategorie;Beschreibung;Betrag\r\n03.11.2026;Lebensmittel;Wochenmarkt;23,40\r\n05.11.2026;Wohnen;Strom November;68,00\r\n08.11.2026;Freizeit;Kino;24,00\r\n12.11.2026;Lebensmittel;Bäckerei Müller;7,85\r\n15.11.2026;Mobilität;Deutschlandticket;58,00\r\n20.11.2026;Wohnen;Miete Dezember;890,00\r\n",
                "Date,Category,Description,Amount\n2026-11-03,Groceries,Farmers market,23.40\n2026-11-05,Home,Electricity November,68.00\n2026-11-08,Leisure,Cinema,24.00\n2026-11-12,Groceries,Corner bakery,7.85\n2026-11-15,Transport,Monthly pass,58.00\n2026-11-20,Home,Rent December,890.00\n")
            try? zeilen.data(using: .windowsCP1252)?.write(to: datei)
            await dateien.oeffnen(ordner)
            // Die URL so, wie die Liste sie gelesen hat (/tmp und /private/tmp), damit Info die Datei zeigt.
            dateien.auswahl = Set(dateien.eintraege.filter { $0.name == datei.lastPathComponent }.map(\.url))
            await dateien.oeffnenGewaehlte()
            if let tabelle = dateien.tabelle {
                tabelle.sortierung = [CSVSortierung(spalte: 3, order: .reverse)]
                tabelle.setzen(.init(zeile: 3, spalte: 3), TestDaten.e("26,00", "26.00"), undo: nil)
                tabelle.auswahl = [3]
            }
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/dateien-csv-\(mode).png")
            dateien.tabelle = nil
            try? FileManager.default.removeItem(at: datei)
        }
        if gewollt("dateien-ki-fragen") {
            model.ki.standVorgeben(.verfuegbar)
            await dateien.oeffnen(dateien.heim.appending(path: "Documents"))
            let datei = dateien.eintraege.filter { $0.name.hasSuffix(".txt") }.prefix(1).map(\.url)
            dateien.auswahl = Set(datei)
            model.dateienKIFragen()
            model.agentenTestKI.antwort = TestDaten.e("Laut „Übersicht Urlaub.txt“ fährt der erste Zug um 7:12 Uhr ab Musterstadt.",
                                                       "According to the file, the first train leaves at 7:12.")
            model.chatSenden(TestDaten.e("Wann fährt der erste Zug?", "When does the first train leave?"))
            await model.chat.dateienLesen?.value
            for _ in 0..<60 where model.chat.beschaeftigt { try? await Task.sleep(for: .milliseconds(100)) }
            try? await Task.sleep(for: .seconds(0.8))
            capture(to: "\(dir)/dateien-ki-fragen-\(mode).png")
            model.chat.neuerChat()
            model.rechteSpalte = .info
        }
        // Feintuning 13: Markdown im Editor und als Vorschau.
        if gewollt("dateien-text") || gewollt("dateien-markdown-vorschau") {
            let ordner = dateien.heim.appending(path: "Documents/\(TestDaten.e("Projekte", "Projects"))")
            let datei = ordner.appending(path: "\(TestDaten.e("Garten", "Garden")).md")
            let vorher = try? Data(contentsOf: datei)
            let text = TestDaten.e(
                "# Garten\n\nIm Frühjahr kommt das **Hochbeet** dazu. Die Erde liefert der Gartenmarkt.\n\n## Nächste Schritte\n\n- [x] Platz ausmessen\n- [ ] Holz bestellen\n- [ ] Erde und Kompost\n\n| Pflanze | Reihe | Abstand |\n| --- | --- | ---: |\n| Tomaten | 1 | 60 cm |\n| Salat | 2 | 25 cm |\n\n> Wässern am besten morgens.\n",
                "# Garden\n\nIn spring the **raised bed** joins in. The garden centre delivers the soil.\n\n## Next steps\n\n- [x] Measure the spot\n- [ ] Order wood\n- [ ] Soil and compost\n\n| Plant | Row | Spacing |\n| --- | --- | ---: |\n| Tomatoes | 1 | 60 cm |\n| Lettuce | 2 | 25 cm |\n\n> Best watered in the morning.\n")
            try? Data(text.utf8).write(to: datei)
            await dateien.oeffnen(ordner)
            dateien.auswahl = Set(dateien.eintraege.filter { $0.name == datei.lastPathComponent }.map(\.url))
            await dateien.oeffnenGewaehlte()
            try? await Task.sleep(for: .seconds(1))
            if gewollt("dateien-text") { capture(to: "\(dir)/dateien-text-\(mode).png") }
            dateien.textDokument?.vorschau = true
            try? await Task.sleep(for: .seconds(0.8))
            if gewollt("dateien-markdown-vorschau") { capture(to: "\(dir)/dateien-markdown-vorschau-\(mode).png") }
            dateien.textDokument = nil
            try? vorher?.write(to: datei)
        }
        // Feintuning 13: eine PDF mit Werkzeugen.
        if gewollt("dateien-pdf") || gewollt("dateien-unterschrift") {
            let ordner = dateien.heim.appending(path: "Documents")
            let datei = ordner.appending(path: TestDaten.e("Mietvertrag Gartenhaus.pdf", "Garden shed lease.pdf"))
            SelfTest.pdfMitText(TestDaten.e("Mietvertrag über das Gartenhaus im Hof", "Lease for the garden shed in the yard"), nach: datei)
            await dateien.oeffnen(ordner)
            dateien.auswahl = Set(dateien.eintraege.filter { $0.name == datei.lastPathComponent }.map(\.url))
            await dateien.oeffnenGewaehlte()
            if let pdf = dateien.pdfDokument, let seite = pdf.pdf.page(at: 0) {
                pdf.miniaturen = true
                pdf.markieren(pdf.pdf.findString(TestDaten.e("Gartenhaus", "garden shed"), withOptions: []).first, .markieren, undo: nil)
                pdf.textSetzen(.init(werkzeug: .text, text: TestDaten.e("Bis 15. Januar zurück", "Return by 15 January")), auf: seite, bei: CGPoint(x: 72, y: 720), undo: nil)
                let unterschrift = Unterschrift(name: "Test", striche: [
                    [CGPoint(x: 0, y: 40), CGPoint(x: 12, y: 5), CGPoint(x: 22, y: 38), CGPoint(x: 34, y: 8), CGPoint(x: 46, y: 36)],
                    [CGPoint(x: 52, y: 30), CGPoint(x: 70, y: 18), CGPoint(x: 90, y: 30), CGPoint(x: 110, y: 22), CGPoint(x: 140, y: 28)],
                ])
                pdf.unterschreiben(unterschrift, auf: seite, bei: CGPoint(x: 160, y: 600), undo: nil)
            }
            try? await Task.sleep(for: .seconds(1.2))
            if gewollt("dateien-pdf") { capture(to: "\(dir)/dateien-pdf-\(mode).png") }
            if gewollt("dateien-unterschrift") {
                Unterschriften.shared.neuOffen = true
                try? await Task.sleep(for: .seconds(1))
                if let blatt = Hauptfenster.fenster?.attachedSheet { zeichnen(blatt, nach: "\(dir)/dateien-unterschrift-\(mode).png") }
                Unterschriften.shared.neuOffen = false
                try? await Task.sleep(for: .seconds(0.5))
            }
            // Ohne Sichern schließen: die Datei wird gleich gelöscht.
            dateien.pdfDokument = nil
            try? FileManager.default.removeItem(at: datei)
        }
        // S-101: das kleinste Fenster mit rechter Spalte, Symbole und Info zu einem Bild.
        if gewollt("dateien-schmal"), let fenster = Hauptfenster.fenster {
            let vorher = fenster.frame
            let spalte = model.showsRightColumn
            model.showsRightColumn = true
            var rahmen = vorher
            rahmen.size.width = fenster.frameRect(forContentRect: NSRect(origin: .zero, size: fenster.contentMinSize)).width
            fenster.setFrame(rahmen, display: true)
            dateien.ansicht = .symbole
            await dateien.oeffnen(dateien.heim.appending(path: "Documents/\(TestDaten.e("Fotos", "Photos"))"))
            dateien.auswahl = Set(dateien.eintraege.prefix(1).map(\.url))
            try? await Task.sleep(for: .seconds(2))
            capture(to: "\(dir)/dateien-schmal-\(mode).png")
            dateien.ansicht = .liste
            fenster.setFrame(vorher, display: true)
            model.showsRightColumn = spalte
            try? await Task.sleep(for: .seconds(0.4))
        }
        await dateien.oeffnen(dateien.heim)
    }
}
