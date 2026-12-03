import AppKit
import PDFKit
import TagwerkKit

/// Selbsttest Feintuning 13: Dokumente auf der Seite Dateien (Editor, Export, PDF-Werkzeuge), nur in /tmp.
/// Läuft mit `APP_SELFTEST_NUR=dateien` nach dem Dateimanager.
extension SelfTest {
    static func dokumente(model: AppModel) async {
        let dateien = model.dateien
        let fm = FileManager.default
        let pfad = dateien.heim.standardizedFileURL.path
        guard pfad.hasPrefix("/tmp/") || pfad.hasPrefix("/private/tmp/") else { return check("F13 nur in /tmp", false, pfad) }
        let ordner = dateien.heim.appending(path: "F13 Dokumente", directoryHint: .isDirectory)
        try? fm.removeItem(at: ordner)
        try? fm.createDirectory(at: ordner, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: ordner) }
        let md = ordner.appending(path: "Garten.md")
        let txt = ordner.appending(path: "Liste.txt")
        try? Data("# Gartenplan\n\nErst **umgraben**, dann säen.\n".utf8).write(to: md)
        try? Data([0x47, 0x72, 0xFC, 0xDF, 0x65, 0x0A]).write(to: txt) // „Grüße“ in Windows-1252
        let docx = ordner.appending(path: "Brief.docx")
        let brief = NSAttributedString(string: "Sehr geehrte Damen und Herren", attributes: [.font: NSFont.systemFont(ofSize: 12)])
        if let daten = try? brief.data(from: NSRange(location: 0, length: brief.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]) {
            try? daten.write(to: docx)
        }
        let bild = ordner.appending(path: "Foto.png")
        try? textbild("Foto", groesse: CGSize(width: 200, height: 100))?.png?.write(to: bild)
        let mitText = ordner.appending(path: "Vertrag.pdf")
        pdfMitText("Vertrag über das Gartenhaus", nach: mitText)
        let scan = ordner.appending(path: "Scan.pdf")
        if let b = textbild("Rechnung Nummer 4711", groesse: CGSize(width: 1_190, height: 400)), let seite = PDFPage(image: b) {
            let pdf = PDFKit.PDFDocument()
            pdf.insert(seite, at: 0)
            pdf.write(to: scan)
        }
        let formular = ordner.appending(path: "Formular.pdf")
        pdfMitFormular(nach: formular)

        model.sidebar = .dateien
        await dateien.oeffnen(ordner)
        await warten { dateien.eintraege.count == 7 }
        func eintrag(_ name: String) -> Dateimanager.Eintrag? { dateien.eintraege.first { $0.name == name } }
        let menu = MenuState.shared

        // Editor
        guard let mdEintrag = eintrag("Garten.md") else { return check("F13 die Testdateien sind da", false, dateien.eintraege.map(\.name).joined(separator: ", ")) }
        await dateien.oeffnen(eintrag: mdEintrag)
        func gleich(_ a: URL?, _ b: URL) -> Bool { a.map(Dateimanager.echterPfad) == Dateimanager.echterPfad(b) }
        check("F13 Doppelklick öffnet Markdown im Editor", gleich(dateien.textDokument?.url, md) && menu.dateienText && menu.dateienMarkdown && menu.dateienAlsPDF && menu.dateienAlsHTML)
        check("F13 die Leiste sagt, was es ist", dateien.textDokument?.beschreibung == String(localized: "Markdown · 4 Zeilen · UTF-8"), dateien.textDokument?.beschreibung ?? "-")
        // Die Menüleiste zieht nach; unter Last dauert das einen Moment.
        await warten { menu.tabelleSichertMitS }
        check("F13 ⌘S gehört dem Dokument", menu.tabelleSichertMitS && !menu.dateienTabelle,
              "Dateiseite \(menu.aufDateiseite), Schreibfenster \(menu.schreibfensterVorne), Text \(menu.dateienText)")
        dateien.textDokument?.vorschau = true
        check("F13 Markdown-Vorschau (⌃⌘P) ist im Menü abgehakt", menu.dateienVorschau)
        dateien.textDokument?.vorschau = false
        dateien.textDokument?.ersetzen("# Gartenplan\n\nErst **umgraben**, dann säen. Neu: Tomaten.\n")
        check("F13 eine Änderung ist „Bearbeitet“", dateien.textDokument?.geaendert == true)
        // Export nimmt, was im Editor steht, auch ungesichert.
        let html = ordner.appending(path: "Garten.html")
        check("F13 Markdown als HTML exportieren", dateien.exportieren(.html, quelle: md, nach: html))
        let htmlText = (try? String(contentsOf: html, encoding: .utf8)) ?? ""
        check("F13 das HTML hat Überschrift, Fett und den ungesicherten Satz",
              htmlText.contains("<h1>Gartenplan</h1>") && htmlText.contains("<strong>umgraben</strong>") && htmlText.contains("Tomaten"))
        let mdPDF = ordner.appending(path: "Garten.pdf")
        check("F13 Markdown als PDF exportieren", dateien.exportieren(.pdf, quelle: md, nach: mdPDF))
        check("F13 die PDF enthält den Text", (PDFKit.PDFDocument(url: mdPDF)?.string ?? "").contains("Gartenplan"))
        dateien.textSchliessen()
        check("F13 Fertig sichert und zeigt wieder den Ordner, die Datei bleibt gewählt",
              dateien.textDokument == nil && !menu.dateienText && dateien.auswahl.count == 1 && gleich(dateien.auswahl.first, md)
              && ((try? String(contentsOf: md, encoding: .utf8)) ?? "").contains("Tomaten"))

        if let t = eintrag("Liste.txt") {
            await dateien.oeffnen(eintrag: t)
            check("F13 Windows-1252 wird erkannt", dateien.textDokument?.datei.zeichensatz == "Windows-1252" && dateien.textDokument?.text == "Grüße\n")
            dateien.textDokument?.ersetzen("Grüße und €\n")
            check("F13 Sichern behält den Zeichensatz", dateien.textDokument?.sichern() == true
                  && (try? Data(contentsOf: txt)) == Data([0x47, 0x72, 0xFC, 0xDF, 0x65, 0x20, 0x75, 0x6E, 0x64, 0x20, 0x80, 0x0A]))
            dateien.textDokument?.ersetzen("日本\n")
            model.hinweis = nil
            check("F13 ein Zeichen, das der Zeichensatz nicht kennt: Hinweis statt Datenverlust",
                  dateien.textDokument?.sichern() == false && model.hinweis?.contains("Windows-1252") == true
                  && (try? Data(contentsOf: txt))?.last == 0x0A, model.hinweis ?? "-")
            dateien.textDokument?.ersetzen("Grüße und €\n")
            await dateien.zurueck()
            check("F13 Zurück (⌘[) schließt das Dokument", dateien.textDokument == nil && dateien.ordner.standardizedFileURL == ordner.standardizedFileURL)
        }

        // Export anderer Arten
        dateien.auswahl = Set([eintrag("Brief.docx")?.url].compactMap { $0 })
        check("F13 Word: als PDF und HTML im Menü", menu.dateienAlsPDF && menu.dateienAlsHTML)
        check("F13 Word als PDF", dateien.exportieren(.pdf, quelle: docx, nach: ordner.appending(path: "Brief.pdf"))
              && (PDFKit.PDFDocument(url: ordner.appending(path: "Brief.pdf"))?.string ?? "").contains("Damen"))
        check("F13 Word als HTML", dateien.exportieren(.html, quelle: docx, nach: ordner.appending(path: "Brief.html"))
              && ((try? String(contentsOf: ordner.appending(path: "Brief.html"), encoding: .utf8)) ?? "").contains("Damen"))
        dateien.auswahl = Set([eintrag("Foto.png")?.url].compactMap { $0 })
        check("F13 ein Bild nur als PDF", menu.dateienAlsPDF && !menu.dateienAlsHTML)
        check("F13 Bild als PDF", dateien.exportieren(.pdf, quelle: bild, nach: ordner.appending(path: "Foto.pdf"))
              && PDFKit.PDFDocument(url: ordner.appending(path: "Foto.pdf"))?.pageCount == 1)
        model.hinweis = nil
        check("F13 ein Bild nicht als HTML", !dateien.exportieren(.html, quelle: bild, nach: ordner.appending(path: "Foto.html")) && model.hinweis != nil)
        check("F13 im Prüflauf nie außerhalb von /tmp", !dateien.exportieren(.html, quelle: md, nach: URL(fileURLWithPath: NSHomeDirectory()).appending(path: "F13-nie.html"))
              && !fm.fileExists(atPath: NSHomeDirectory() + "/F13-nie.html"))
        dateien.auswahl = []

        // PDF-Werkzeuge
        let undo = UndoManager()
        undo.groupsByEvent = false
        func gruppe(_ arbeit: () -> Void) { undo.beginUndoGrouping(); arbeit(); undo.endUndoGrouping() }
        await dateien.pdfOeffnen(mitText)
        guard let pdf = dateien.pdfDokument else { return check("F13 PDF öffnet mit den Werkzeugen", false) }
        check("F13 PDF öffnet mit den Werkzeugen", menu.dateienPDF && pdf.seiten == 1 && !pdf.hatFormular && pdf.seitenOhneText.isEmpty)
        check("F13 eine PDF exportiert man nicht noch einmal als PDF", !menu.dateienAlsPDF && !menu.dateienAlsHTML)
        let fund = pdf.pdf.findString("Gartenhaus", withOptions: []).first
        gruppe { pdf.markieren(fund, .markieren, undo: undo) }
        check("F13 Markieren setzt eine Markierung", pdf.anmerkungen.map(\.type) == ["Highlight"] && pdf.mussSichern, pdf.anmerkungen.compactMap(\.type).joined(separator: ","))
        undo.undo()
        check("F13 ⌘Z nimmt sie zurück", pdf.anmerkungen.isEmpty)
        undo.redo()
        check("F13 ⇧⌘Z setzt sie wieder", pdf.anmerkungen.count == 1)
        guard let seite = pdf.pdf.page(at: 0) else { return }
        gruppe { pdf.textSetzen(.init(werkzeug: .notiz, text: "Prüfen"), auf: seite, bei: CGPoint(x: 100, y: 100), undo: undo) }
        gruppe { pdf.textSetzen(.init(werkzeug: .text, text: "Gesehen"), auf: seite, bei: CGPoint(x: 300, y: 300), undo: undo) }
        let unterschrift = Unterschrift(name: "Test", striche: [[CGPoint(x: 0, y: 40), CGPoint(x: 30, y: 0), CGPoint(x: 60, y: 40)], [CGPoint(x: 70, y: 20), CGPoint(x: 120, y: 20)]])
        gruppe { pdf.unterschreiben(unterschrift, auf: seite, bei: CGPoint(x: 200, y: 150), undo: undo) }
        check("F13 Notiz, Textfeld und Unterschrift", pdf.anmerkungen.compactMap(\.type).sorted() == ["FreeText", "Highlight", "Ink", "Text"],
              pdf.anmerkungen.compactMap(\.type).joined(separator: ","))
        check("F13 die Unterschrift ist 160 pt breit", abs((pdf.anmerkungen.first { $0.type == "Ink" }?.bounds.width ?? 0) - 168) < 1)
        if let notiz = pdf.anmerkungen.first(where: { $0.type == "Text" }) {
            gruppe { pdf.entfernen(notiz, undo: undo) }
            check("F13 Anmerkung löschen (Rechtsklick)", pdf.anmerkungen.count == 3)
            undo.undo()
            check("F13 ⌘Z holt sie zurück", pdf.anmerkungen.count == 4)
        }
        dateien.pdfSchliessen()
        let wieder = PDFKit.PDFDocument(url: mitText)
        let gesichert = (wieder?.page(at: 0)?.annotations ?? []).compactMap(\.type).sorted()
        check("F13 Fertig sichert die Anmerkungen in die PDF", gesichert == ["FreeText", "Highlight", "Ink", "Text"], gesichert.joined(separator: ","))
        check("F13 der Text der PDF bleibt", (wieder?.string ?? "").contains("Gartenhaus"))

        // Formular
        await dateien.pdfOeffnen(formular)
        if let f = dateien.pdfDokument {
            check("F13 ein Formular wird erkannt", f.hatFormular && !f.mussSichern)
            f.pdf.page(at: 0)?.annotations.first { $0.fieldName == "Name" }?.widgetStringValue = "Erika Muster"
            check("F13 ein ausgefülltes Feld ist eine Änderung", f.mussSichern)
            dateien.pdfSchliessen()
            let wert = PDFKit.PDFDocument(url: formular)?.page(at: 0)?.annotations.first { $0.fieldName == "Name" }?.widgetStringValue
            check("F13 der Wert steht nach dem Sichern in der PDF", wert == "Erika Muster", wert ?? "-")
        }

        // Texterkennung
        await dateien.pdfOeffnen(scan)
        if let s = dateien.pdfDokument {
            check("F13 eine gescannte Seite hat keinen Text", s.seitenOhneText == [0])
            undo.beginUndoGrouping()
            await s.texterkennung(undo: undo)
            undo.endUndoGrouping()
            let erkannt = s.pdf.page(at: 0)?.string ?? ""
            check("F13 Texterkennung macht die Seite durchsuchbar", erkannt.contains("4711") && s.seitenOhneText.isEmpty, erkannt)
            check("F13 und die Suche findet das Wort", !s.pdf.findString("Rechnung", withOptions: .caseInsensitive).isEmpty)
            undo.undo()
            check("F13 ⌘Z nimmt die Texterkennung zurück", s.seitenOhneText == [0])
            undo.redo()
            dateien.pdfSchliessen()
            check("F13 die durchsuchbare Seite ist gesichert", (PDFKit.PDFDocument(url: scan)?.string ?? "").contains("4711"))
        }

        // Unterschriften liegen in Motherships Datenordner (im Prüflauf neben APP_STORE).
        let liste = Unterschriften.shared
        liste.leeren()
        liste.hinzufuegen(unterschrift)
        let ablage = (ProcessInfo.processInfo.environment["APP_STORE"] ?? "") + ".unterschriften.json"
        check("F13 eine Unterschrift wird gesichert, im Prüflauf in /tmp", liste.liste.count == 1 && fm.fileExists(atPath: ablage)
              && (ablage.hasPrefix("/tmp/") || ablage.hasPrefix("/private/tmp/")), ablage)
        check("F13 ein zweiter Name zählt weiter", liste.freierName("Test") == "Test 2")
        liste.leeren()
        check("F13 Unterschrift löschen", liste.liste.isEmpty)
        await dateien.oeffnen(dateien.heim)
    }

    /// Ein Bild mit schwarzem Text auf Weiß (für Bild-Export und Texterkennung).
    static func textbild(_ text: String, groesse: CGSize) -> NSImage? {
        let bild = NSImage(size: groesse)
        bild.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: groesse).fill()
        let schrift = NSFont.systemFont(ofSize: groesse.height * 0.25, weight: .medium)
        (text as NSString).draw(at: NSPoint(x: groesse.height * 0.2, y: groesse.height * 0.35), withAttributes: [.font: schrift, .foregroundColor: NSColor.black])
        bild.unlockFocus()
        return bild
    }

    /// Eine A4-PDF mit echtem Text.
    static func pdfMitText(_ text: String, nach url: URL) {
        var box = CGRect(x: 0, y: 0, width: 595, height: 842) // grid: ok A4 in Punkt
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
        ctx.beginPDFPage(nil)
        let zeile = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: CTFontCreateWithName("Helvetica" as CFString, 18, nil)]))
        ctx.textPosition = CGPoint(x: 72, y: 760)
        CTLineDraw(zeile, ctx)
        ctx.endPDFPage()
        ctx.closePDF()
    }

    /// Eine PDF mit einem Textfeld „Name“.
    private static func pdfMitFormular(nach url: URL) {
        pdfMitText("Anmeldung", nach: url)
        guard let pdf = PDFKit.PDFDocument(url: url), let seite = pdf.page(at: 0) else { return }
        let feld = PDFAnnotation(bounds: CGRect(x: 72, y: 700, width: 240, height: 24), forType: .widget, withProperties: nil)
        feld.widgetFieldType = .text
        feld.fieldName = "Name"
        feld.widgetStringValue = ""
        seite.addAnnotation(feld)
        pdf.write(to: url)
    }
}
