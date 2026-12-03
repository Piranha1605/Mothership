import AppKit
import PDFKit
import SwiftUI
import TagwerkKit
import Vision

/// Feintuning 13: eine PDF in der Mitte der Seite Dateien, mit Werkzeugen wie in Vorschau: Markieren, Unterstreichen,
/// Durchstreichen, Notiz, Text, Unterschrift; Formulare füllt man direkt aus. Texterkennung macht gescannte Seiten
/// durchsuchbar. Alles mit ⌘Z; ⌘S sichert, Fertig sichert auch.
@Observable
final class PDFDokument {
    let url: URL
    let pdf: PDFKit.PDFDocument
    /// Was ein Klick auf die Seite tut, solange es nicht „Auswählen“ ist.
    var werkzeug: Werkzeug = .auswahl
    /// Die Unterschrift, die der nächste Klick setzt.
    var unterschrift: Unterschrift?
    /// „Notiz“ und „Text“ fragen nach dem Text; dann setzt der Klick ihn.
    var textEntwurf: TextEntwurf?
    /// Der fertige Text für Notiz oder Textfeld, den der nächste Klick setzt.
    var wartenderText: TextEntwurf?
    var miniaturen = false
    private(set) var geaendert = false
    private(set) var erkennt = false
    /// Zählt hoch, wenn sich Seiten geändert haben (Texterkennung), damit die Ansicht neu lädt.
    private(set) var stand = 0
    /// Die aktuelle Seite (ab 0), für die Leiste.
    var seite = 0
    @ObservationIgnored var melden: (String) -> Void = { _ in }
    @ObservationIgnored var erlaubt: ([URL]) -> Bool = { _ in true }
    /// Die Werte der Formularfelder beim Öffnen: geändert ist, was davon abweicht.
    @ObservationIgnored private var formularVorher: [String] = []

    enum Werkzeug: String, CaseIterable, Identifiable {
        case auswahl, markieren, unterstreichen, durchstreichen, notiz, text, unterschrift
        var id: String { rawValue }

        var titel: String {
            switch self {
            case .auswahl: String(localized: "Auswählen")
            case .markieren: String(localized: "Markieren")
            case .unterstreichen: String(localized: "Unterstreichen")
            case .durchstreichen: String(localized: "Durchstreichen")
            case .notiz: String(localized: "Notiz")
            case .text: String(localized: "Text")
            case .unterschrift: String(localized: "Unterschrift")
            }
        }

        var symbol: String {
            switch self {
            case .auswahl: "character.cursor.ibeam"
            case .markieren: "highlighter"
            case .unterstreichen: "underline"
            case .durchstreichen: "strikethrough"
            case .notiz: "note.text"
            case .text: "textformat"
            case .unterschrift: "signature"
            }
        }

        /// Wirkt auf markierten Text (sonst auf einen Klick).
        var aufText: Bool { self == .markieren || self == .unterstreichen || self == .durchstreichen }

        var art: PDFAnnotationSubtype? {
            switch self {
            case .markieren: .highlight
            case .unterstreichen: .underline
            case .durchstreichen: .strikeOut
            default: nil
            }
        }
    }

    struct TextEntwurf: Identifiable, Equatable {
        let id = UUID()
        let werkzeug: Werkzeug
        var text = ""
    }

    init(url: URL, pdf: PDFKit.PDFDocument) {
        self.url = url
        self.pdf = pdf
        formularVorher = formularWerte()
    }

    var seiten: Int { pdf.pageCount }
    var hatFormular: Bool { !formularVorher.isEmpty }
    var formularGeaendert: Bool { formularWerte() != formularVorher }
    var mussSichern: Bool { geaendert || formularGeaendert }

    /// Seiten ohne Text (gescannt): Texterkennung lohnt sich.
    var seitenOhneText: [Int] {
        (0..<pdf.pageCount).filter { (pdf.page(at: $0)?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var beschreibung: String {
        let teile = [String(localized: "Seite \(min(seite + 1, max(seiten, 1))) von \(seiten)")]
            + (hatFormular ? [String(localized: "Formular")] : [])
        return teile.joined(separator: " · ")
    }

    private func formularWerte() -> [String] {
        (0..<pdf.pageCount).flatMap { nummer in
            (pdf.page(at: nummer)?.annotations ?? []).filter { $0.type == "Widget" }.map {
                "\($0.fieldName ?? "")=\($0.widgetStringValue ?? "")|\($0.buttonWidgetState.rawValue)"
            }
        }
    }

    // MARK: Anmerkungen

    /// Markieren, Unterstreichen, Durchstreichen auf `auswahl`: je Zeile eine Anmerkung. Gibt zurück, ob etwas gesetzt wurde.
    @discardableResult
    func markieren(_ auswahl: PDFSelection?, _ werkzeug: Werkzeug, undo: UndoManager?) -> Bool {
        guard let auswahl, let art = werkzeug.art else { return false }
        var neu: [(PDFAnnotation, PDFPage)] = []
        for zeile in auswahl.selectionsByLine() {
            for seite in zeile.pages {
                let rahmen = zeile.bounds(for: seite)
                guard rahmen.width > 0, rahmen.height > 0 else { continue }
                let anmerkung = PDFAnnotation(bounds: rahmen, forType: art, withProperties: nil)
                anmerkung.color = art == .highlight ? NSColor.systemYellow.withAlphaComponent(0.5) : .systemRed
                // Die Punkte der Markierung: links oben, rechts oben, links unten, rechts unten, relativ zum Rahmen.
                anmerkung.quadrilateralPoints = [
                    NSValue(point: NSPoint(x: 0, y: rahmen.height)), NSValue(point: NSPoint(x: rahmen.width, y: rahmen.height)),
                    NSValue(point: NSPoint(x: 0, y: 0)), NSValue(point: NSPoint(x: rahmen.width, y: 0)),
                ]
                neu.append((anmerkung, seite))
            }
        }
        guard !neu.isEmpty else { return false }
        hinzufuegen(neu, name: werkzeug.titel, undo: undo)
        return true
    }

    /// Eine Notiz (gelbes Symbol mit Text) oder ein Textfeld an `punkt` auf `seite`.
    func textSetzen(_ entwurf: TextEntwurf, auf seite: PDFPage, bei punkt: CGPoint, undo: UndoManager?) {
        let text = entwurf.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let anmerkung: PDFAnnotation
        if entwurf.werkzeug == .notiz {
            anmerkung = PDFAnnotation(bounds: CGRect(x: punkt.x - 10, y: punkt.y - 10, width: 20, height: 20), forType: .text, withProperties: nil)
            anmerkung.color = .systemYellow
            anmerkung.iconType = .note
        } else {
            let schrift = NSFont.systemFont(ofSize: 12)
            let groesse = (text as NSString).boundingRect(with: CGSize(width: 260, height: 1_000), options: [.usesLineFragmentOrigin],
                                                          attributes: [.font: schrift]).size
            let breite = ceil(groesse.width) + 12
            let hoehe = ceil(groesse.height) + 8
            anmerkung = PDFAnnotation(bounds: CGRect(x: punkt.x, y: punkt.y - hoehe, width: breite, height: hoehe), forType: .freeText, withProperties: nil)
            anmerkung.font = schrift
            anmerkung.fontColor = .black
            anmerkung.color = .clear
        }
        anmerkung.contents = text
        hinzufuegen([(anmerkung, seite)], name: entwurf.werkzeug.titel, undo: undo)
    }

    /// Die Unterschrift als Tinte (Ink), ihre Mitte bei `punkt`, 160 pt breit.
    func unterschreiben(_ unterschrift: Unterschrift, auf seite: PDFPage, bei punkt: CGPoint, undo: UndoManager?) {
        guard let pfade = unterschrift.pfade(breite: 160) else { return }
        let rahmen = CGRect(x: punkt.x - pfade.groesse.width / 2, y: punkt.y - pfade.groesse.height / 2,
                            width: pfade.groesse.width, height: pfade.groesse.height).insetBy(dx: -4, dy: -4)
        let anmerkung = PDFAnnotation(bounds: rahmen, forType: .ink, withProperties: nil)
        let rand = NSAffineTransform()
        rand.translateX(by: 4, yBy: 4)
        for pfad in pfade.pfade {
            let kopie = pfad.copy() as! NSBezierPath
            kopie.transform(using: rand as AffineTransform)
            anmerkung.add(kopie)
        }
        let linie = PDFBorder()
        linie.lineWidth = 1.5
        anmerkung.border = linie
        anmerkung.color = NSColor(srgbRed: 0.05, green: 0.15, blue: 0.45, alpha: 1)
        hinzufuegen([(anmerkung, seite)], name: String(localized: "Unterschrift"), undo: undo)
    }

    /// Entfernt eine Anmerkung (Rechtsklick) samt ihrem Aufklappfenster; Formularfelder bleiben.
    func entfernen(_ anmerkung: PDFAnnotation, undo: UndoManager?) {
        guard let seite = anmerkung.page, anmerkung.type != "Widget" else { return }
        let weg = [anmerkung] + (anmerkung.popup.map { [$0] } ?? [])
        for a in weg { seite.removeAnnotation(a) }
        geaendert = true
        undo?.registerUndo(withTarget: self) { dokument in
            MainActor.assumeIsolated { dokument.hinzufuegen(weg.map { ($0, seite) }, name: String(localized: "Anmerkung löschen"), undo: undo) }
        }
        undo?.setActionName(String(localized: "Anmerkung löschen"))
    }

    private func hinzufuegen(_ neu: [(PDFAnnotation, PDFPage)], name: String, undo: UndoManager?) {
        for (anmerkung, seite) in neu { seite.addAnnotation(anmerkung) }
        geaendert = true
        undo?.registerUndo(withTarget: self) { dokument in
            MainActor.assumeIsolated {
                for (anmerkung, seite) in neu { seite.removeAnnotation(anmerkung) }
                dokument.geaendert = true
                undo?.registerUndo(withTarget: dokument) { d in
                    MainActor.assumeIsolated { d.hinzufuegen(neu, name: name, undo: undo) }
                }
                undo?.setActionName(name)
            }
        }
        undo?.setActionName(name)
    }

    /// Die Anmerkungen ohne Formularfelder, Links und Aufklappfenster (für Selbsttest und Info).
    var anmerkungen: [PDFAnnotation] {
        (0..<pdf.pageCount).flatMap { (pdf.page(at: $0)?.annotations ?? []).filter { !["Widget", "Link", "Popup"].contains($0.type ?? "") } }
    }

    // MARK: Texterkennung

    /// Erkennt den Text gescannter Seiten (auf diesem Mac, ohne Internet) und legt ihn unsichtbar über das Bild:
    /// die Seite sieht aus wie vorher, lässt sich aber durchsuchen und kopieren. Seiten mit Text bleiben, wie sie sind.
    func texterkennung(undo: UndoManager?) async {
        let nummern = seitenOhneText
        guard !nummern.isEmpty, !erkennt else {
            return melden(String(localized: "Alle Seiten haben schon Text."))
        }
        erkennt = true
        defer { erkennt = false }
        var ersetzt: [(Int, PDFPage, PDFPage)] = []
        for nummer in nummern {
            guard let alt = pdf.page(at: nummer), let bild = Self.bild(alt) else { continue }
            let zeilen = await Self.erkennen(bild)
            guard !zeilen.isEmpty, let neu = Self.seite(alt, mitText: zeilen) else { continue }
            ersetzt.append((nummer, alt, neu))
        }
        guard !ersetzt.isEmpty else {
            return melden(String(localized: "Auf den Seiten ohne Text wurde nichts erkannt."))
        }
        tauschen(ersetzt.map { ($0.0, $0.2) }, undo: undo, zurueck: ersetzt.map { ($0.0, $0.1) })
        melden(String(localized: "Texterkennung fertig: \(ersetzt.count) Seiten sind jetzt durchsuchbar."))
    }

    private func tauschen(_ seiten: [(Int, PDFPage)], undo: UndoManager?, zurueck: [(Int, PDFPage)]) {
        for (nummer, seite) in seiten {
            pdf.removePage(at: nummer)
            pdf.insert(seite, at: nummer)
        }
        geaendert = true
        stand += 1
        undo?.registerUndo(withTarget: self) { dokument in
            MainActor.assumeIsolated { dokument.tauschen(zurueck, undo: undo, zurueck: seiten) }
        }
        undo?.setActionName(String(localized: "Texterkennung"))
    }

    /// Die Seite als Bild, 2× (etwa 144 dpi), weiß hinterlegt.
    static func bild(_ seite: PDFPage) -> CGImage? {
        let rahmen = seite.bounds(for: .mediaBox)
        let faktor: CGFloat = 2
        let breite = Int(rahmen.width * faktor), hoehe = Int(rahmen.height * faktor)
        guard breite > 0, hoehe > 0,
              let ctx = CGContext(data: nil, width: breite, height: hoehe, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.setFillColor(.white)
        ctx.fill(CGRect(x: 0, y: 0, width: breite, height: hoehe))
        ctx.scaleBy(x: faktor, y: faktor)
        seite.draw(with: .mediaBox, to: ctx)
        return ctx.makeImage()
    }

    /// Erkannter Text je Zeile mit Rahmen (0…1, Ursprung unten links wie in PDF).
    static func erkennen(_ bild: CGImage) async -> [(String, CGRect)] {
        await Task.detached(priority: .userInitiated) {
            let anfrage = VNRecognizeTextRequest()
            anfrage.recognitionLevel = .accurate
            anfrage.usesLanguageCorrection = true
            anfrage.recognitionLanguages = ["de-DE", "en-US"]
            try? VNImageRequestHandler(cgImage: bild).perform([anfrage])
            return (anfrage.results ?? []).compactMap { ergebnis in
                guard let text = ergebnis.topCandidates(1).first?.string else { return nil }
                return (text, ergebnis.boundingBox)
            }
        }.value
    }

    /// Eine neue Seite: die alte (mit ihren Anmerkungen) und darüber der erkannte Text, unsichtbar.
    static func seite(_ alt: PDFPage, mitText zeilen: [(String, CGRect)]) -> PDFPage? {
        let rahmen = alt.bounds(for: .mediaBox)
        let daten = NSMutableData()
        var box = rahmen
        guard let verbraucher = CGDataConsumer(data: daten as CFMutableData),
              let ctx = CGContext(consumer: verbraucher, mediaBox: &box, nil) else { return nil }
        ctx.beginPDFPage(nil)
        alt.draw(with: .mediaBox, to: ctx)
        ctx.setTextDrawingMode(.invisible)
        for (text, b) in zeilen {
            let ziel = CGRect(x: rahmen.minX + b.minX * rahmen.width, y: rahmen.minY + b.minY * rahmen.height,
                              width: b.width * rahmen.width, height: b.height * rahmen.height)
            let schrift = CTFontCreateWithName("Helvetica" as CFString, max(ziel.height * 0.85, 1), nil)
            let zeile = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: schrift]))
            let breite = CTLineGetTypographicBounds(zeile, nil, nil, nil)
            ctx.saveGState()
            ctx.textMatrix = .identity
            ctx.translateBy(x: ziel.minX, y: ziel.minY + ziel.height * 0.15)
            if breite > 0 { ctx.scaleBy(x: ziel.width / breite, y: 1) }
            ctx.textPosition = .zero
            CTLineDraw(zeile, ctx)
            ctx.restoreGState()
        }
        ctx.endPDFPage()
        ctx.closePDF()
        return PDFKit.PDFDocument(data: daten as Data)?.page(at: 0)
    }

    // MARK: Sichern

    /// ⌘S: die PDF mit Anmerkungen und Formularwerten sichern. Ohne Änderung passiert nichts.
    @discardableResult
    func sichern() -> Bool {
        guard mussSichern else { return true }
        guard erlaubt([url]) else {
            melden(DateienModell.nurTestordner)
            return false
        }
        let neu = FileManager.default.temporaryDirectory.appendingPathComponent("Mothership-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: neu) }
        guard pdf.write(to: neu) else {
            melden(String(localized: "„\(url.lastPathComponent)“ ließ sich nicht sichern."))
            return false
        }
        do {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: neu)
            geaendert = false
            formularVorher = formularWerte()
            return true
        } catch {
            melden(String(localized: "„\(url.lastPathComponent)“ ließ sich nicht sichern: \(error.localizedDescription)"))
            return false
        }
    }
}

extension DateienModell {
    static func istPDF(_ url: URL) -> Bool { url.pathExtension.lowercased() == "pdf" }

    /// Öffnet die PDF mit den Werkzeugen; geschützt oder unlesbar: mit dem Standardprogramm.
    func pdfOeffnen(_ url: URL) async {
        dokumentSchliessen()
        guard let pdf = PDFKit.PDFDocument(url: url), pdf.pageCount > 0, !pdf.isLocked else {
            return mitProgrammOeffnen(url, programm: nil)
        }
        let dokument = PDFDokument(url: url, pdf: pdf)
        dokument.melden = { [weak self] text in self?.melden(text) }
        dokument.erlaubt = { [weak self] urls in self?.imPruefLaufErlaubt(urls) ?? false }
        pdfDokument = dokument
    }

    /// Menü Bearbeiten > PDF-Werkzeuge: wie die Knöpfe in der Leiste. Notiz und Text fragen zuerst nach dem Text.
    func pdfWerkzeug(_ werkzeug: PDFDokument.Werkzeug) {
        guard let dokument = pdfDokument else { return }
        dokument.werkzeug = werkzeug
        if werkzeug == .notiz || werkzeug == .text { dokument.textEntwurf = .init(werkzeug: werkzeug) }
        // Ist schon Text ausgewählt, wirkt Markieren und Co. gleich darauf.
        if werkzeug.aufText, let ansicht = PDFSeitenAnsicht.aktuell, let auswahl = ansicht.currentSelection, !(auswahl.string ?? "").isEmpty,
           dokument.markieren(auswahl, werkzeug, undo: Hauptfenster.undo) {
            ansicht.clearSelection()
        }
    }

    /// Zurück zum Ordner; Änderungen werden gesichert. Die Datei bleibt gewählt.
    func pdfSchliessen() {
        guard let offen = pdfDokument else { return }
        offen.sichern()
        Hauptfenster.undo?.removeAllActions(withTarget: offen)
        pdfDokument = nil
        if eintraege.contains(where: { $0.url == offen.url }) { auswahl = [offen.url] }
    }
}

/// Über der PDF: Name, Seite, Werkzeuge, Unterschrift, Texterkennung, Export, Sichern, Fertig.
struct DateienPDFLeiste: View {
    @Environment(AppModel.self) private var model
    @Bindable var dokument: PDFDokument
    @State private var unterschriften = Unterschriften.shared

    var body: some View {
        let dateien = model.dateien
        VStack(alignment: .leading, spacing: Space.sm) {
            DokumentKopf(url: dokument.url, bearbeitet: dokument.mussSichern) {
                Button("Sichern") { dokument.sichern() }
                    .disabled(!dokument.mussSichern && !dokument.hatFormular)
                    .help("Mit Anmerkungen und Formularwerten sichern (⌘S)")
                Button("Fertig") { dateien.pdfSchliessen() }
                    .help("Zurück zum Ordner; Änderungen werden gesichert")
            }
            HStack(spacing: Space.sm) {
                Toggle(isOn: $dokument.miniaturen) {
                    Label("Miniaturen", systemImage: "sidebar.left")
                }
                .toggleStyle(.button)
                .labelStyle(.iconOnly)
                .help("Miniaturen der Seiten zeigen oder ausblenden")
                ControlGroup {
                    ForEach(PDFDokument.Werkzeug.allCases.filter { $0 != .unterschrift }) { werkzeug in
                        Toggle(isOn: Binding(get: { dokument.werkzeug == werkzeug },
                                             set: { if $0 { waehlen(werkzeug) } })) {
                            Label(werkzeug.titel, systemImage: werkzeug.symbol)
                        }
                        .help(hilfe(werkzeug))
                    }
                }
                .controlGroupStyle(.navigation)
                .labelStyle(.iconOnly)
                .fixedSize()
                Menu("Unterschrift", systemImage: PDFDokument.Werkzeug.unterschrift.symbol) {
                    ForEach(unterschriften.liste) { eintrag in
                        Button(eintrag.name) {
                            dokument.unterschrift = eintrag
                            dokument.werkzeug = .unterschrift
                        }
                    }
                    if !unterschriften.liste.isEmpty { Divider() }
                    Button("Unterschrift hinzufügen …") { unterschriften.neuOffen = true }
                    if !unterschriften.liste.isEmpty {
                        Menu("Unterschrift löschen") {
                            ForEach(unterschriften.liste) { eintrag in
                                Button(eintrag.name) { unterschriften.loeschen(eintrag) }
                            }
                        }
                    }
                }
                .labelStyle(.iconOnly)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Eine Unterschrift setzen: wählen, dann auf die Stelle klicken")
                Button("Texterkennung", systemImage: "text.viewfinder") {
                    Task { await dokument.texterkennung(undo: Hauptfenster.undo) }
                }
                .labelStyle(.iconOnly)
                .disabled(dokument.erkennt || dokument.seitenOhneText.isEmpty)
                .help(dokument.seitenOhneText.isEmpty ? String(localized: "Alle Seiten haben schon Text")
                      : String(localized: "Gescannte Seiten durchsuchbar machen (Texterkennung auf diesem Mac)"))
                if dokument.erkennt { ProgressView().controlSize(.small) }
                Spacer(minLength: Space.sm)
                Text(dokument.beschreibung)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
    }

    private func waehlen(_ werkzeug: PDFDokument.Werkzeug) {
        model.dateien.pdfWerkzeug(werkzeug)
    }

    private func hilfe(_ werkzeug: PDFDokument.Werkzeug) -> String {
        switch werkzeug {
        case .auswahl: String(localized: "Text auswählen und Formulare ausfüllen")
        case .markieren, .unterstreichen, .durchstreichen: String(localized: "\(werkzeug.titel): Text markieren, schon geschieht es")
        case .notiz: String(localized: "Eine Notiz an eine Stelle heften")
        case .text: String(localized: "Ein Textfeld auf die Seite setzen")
        case .unterschrift: String(localized: "Unterschrift")
        }
    }
}

/// Die PDF mit Miniaturen; ein Klick setzt, was das Werkzeug verlangt.
struct DateienPDFAnsicht: View {
    @Bindable var dokument: PDFDokument
    @State private var unterschriften = Unterschriften.shared

    var body: some View {
        VStack(spacing: 0) {
            DateienPDFLeiste(dokument: dokument)
            Divider()
            HStack(spacing: 0) {
                if dokument.miniaturen {
                    PDFMiniaturen(dokument: dokument)
                        .frame(width: 140)
                    Divider()
                }
                PDFSeiten(dokument: dokument, stand: dokument.stand)
                    .accessibilityLabel("PDF \(dokument.url.lastPathComponent)")
            }
            if let hinweis = klickHinweis {
                Divider()
                Text(hinweis)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(Space.sm)
            }
        }
        .sheet(item: $dokument.textEntwurf) { entwurf in
            PDFTextBlatt(dokument: dokument, entwurf: entwurf)
        }
        .sheet(isPresented: $unterschriften.neuOffen) {
            UnterschriftBlatt { neu in
                dokument.unterschrift = neu
                dokument.werkzeug = .unterschrift
            }
        }
    }

    private var klickHinweis: String? {
        switch dokument.werkzeug {
        case .markieren, .unterstreichen, .durchstreichen: String(localized: "Markiere Text, um ihn zu \(dokument.werkzeug.titel.lowercased()). Escape beendet.")
        case .notiz, .text: dokument.wartenderText != nil ? String(localized: "Klicke auf die Stelle für den Text. Escape beendet.") : nil
        case .unterschrift: dokument.unterschrift == nil ? nil : String(localized: "Klicke auf die Stelle für die Unterschrift. Escape beendet.")
        case .auswahl: nil
        }
    }
}

/// Fragt den Text für eine Notiz oder ein Textfeld.
struct PDFTextBlatt: View {
    let dokument: PDFDokument
    let entwurf: PDFDokument.TextEntwurf
    @Environment(\.dismiss) private var schliessen
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text(entwurf.werkzeug == .notiz ? "Notiz" : "Text").font(.headline)
            TextEditor(text: $text)
                .font(.body)
                .frame(width: 320, height: 96)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(.separator))
            Text("Danach klickst du auf die Stelle in der PDF.")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Abbrechen") {
                    dokument.werkzeug = .auswahl
                    schliessen()
                }
                .keyboardShortcut(.cancelAction)
                Button("Weiter") {
                    var fertig = entwurf
                    fertig.text = text
                    dokument.wartenderText = fertig
                    schliessen()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(Space.lg)
        .fitsContent()
    }
}

/// Miniaturen der Seiten (wie die Seitenleiste in Vorschau).
struct PDFMiniaturen: NSViewRepresentable {
    let dokument: PDFDokument

    func makeNSView(context: Context) -> PDFThumbnailView {
        let ansicht = PDFThumbnailView()
        ansicht.thumbnailSize = CGSize(width: 96, height: 128)
        ansicht.backgroundColor = .clear
        ansicht.pdfView = PDFSeitenAnsicht.aktuell
        return ansicht
    }

    func updateNSView(_ ansicht: PDFThumbnailView, context: Context) {
        if ansicht.pdfView !== PDFSeitenAnsicht.aktuell { ansicht.pdfView = PDFSeitenAnsicht.aktuell }
    }
}

/// Die Seiten. Klicks gehen je nach Werkzeug an das Dokument; Rechtsklick auf eine Anmerkung löscht sie.
struct PDFSeiten: NSViewRepresentable {
    let dokument: PDFDokument
    let stand: Int

    func makeCoordinator() -> Koordinator { Koordinator(dokument: dokument) }

    func makeNSView(context: Context) -> PDFSeitenAnsicht {
        let ansicht = PDFSeitenAnsicht()
        ansicht.document = dokument.pdf
        ansicht.autoScales = true
        ansicht.displayMode = .singlePageContinuous
        ansicht.displaysPageBreaks = true
        ansicht.backgroundColor = .underPageBackgroundColor
        ansicht.dokument = dokument
        PDFSeitenAnsicht.aktuell = ansicht
        context.coordinator.beobachten(ansicht)
        return ansicht
    }

    func updateNSView(_ ansicht: PDFSeitenAnsicht, context: Context) {
        ansicht.dokument = dokument
        if context.coordinator.stand != stand {
            context.coordinator.stand = stand
            let seite = ansicht.currentPage
            ansicht.document = nil
            ansicht.document = dokument.pdf
            if let seite, dokument.pdf.index(for: seite) != NSNotFound { ansicht.go(to: seite) }
        }
    }

    static func dismantleNSView(_ ansicht: PDFSeitenAnsicht, coordinator: Koordinator) {
        if PDFSeitenAnsicht.aktuell === ansicht { PDFSeitenAnsicht.aktuell = nil }
        NotificationCenter.default.removeObserver(coordinator)
    }

    final class Koordinator: NSObject {
        let dokument: PDFDokument
        var stand = 0
        init(dokument: PDFDokument) { self.dokument = dokument }

        func beobachten(_ ansicht: PDFView) {
            NotificationCenter.default.addObserver(self, selector: #selector(seiteGeaendert(_:)), name: .PDFViewPageChanged, object: ansicht)
        }

        @objc func seiteGeaendert(_ notiz: Notification) {
            guard let ansicht = notiz.object as? PDFView, let seite = ansicht.currentPage else { return }
            let nummer = dokument.pdf.index(for: seite)
            MainActor.assumeIsolated { if dokument.seite != nummer { dokument.seite = nummer } }
        }
    }
}

final class PDFSeitenAnsicht: PDFView {
    /// Die gerade sichtbare PDF (für Miniaturen und den Selbsttest).
    nonisolated(unsafe) static weak var aktuell: PDFSeitenAnsicht?
    weak var dokument: PDFDokument?

    override func mouseDown(with event: NSEvent) {
        guard let dokument, dokument.werkzeug != .auswahl, !dokument.werkzeug.aufText else { return super.mouseDown(with: event) }
        let imFenster = convert(event.locationInWindow, from: nil)
        guard let seite = page(for: imFenster, nearest: true) else { return }
        let punkt = convert(imFenster, to: seite)
        switch dokument.werkzeug {
        case .notiz, .text:
            guard let entwurf = dokument.wartenderText else { return }
            dokument.wartenderText = nil
            dokument.textSetzen(entwurf, auf: seite, bei: punkt, undo: Hauptfenster.undo)
            dokument.werkzeug = .auswahl
        case .unterschrift:
            guard let unterschrift = dokument.unterschrift else { return }
            dokument.unterschreiben(unterschrift, auf: seite, bei: punkt, undo: Hauptfenster.undo)
            dokument.werkzeug = .auswahl
        default:
            super.mouseDown(with: event)
        }
    }

    /// Markieren und Co.: wer Text auswählt, markiert ihn beim Loslassen.
    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        guard let dokument, dokument.werkzeug.aufText, let auswahl = currentSelection,
              !(auswahl.string ?? "").isEmpty else { return }
        if dokument.markieren(auswahl, dokument.werkzeug, undo: Hauptfenster.undo) { clearSelection() }
    }

    override func cancelOperation(_ sender: Any?) {
        guard let dokument, dokument.werkzeug != .auswahl else { return super.cancelOperation(sender) }
        dokument.wartenderText = nil
        dokument.werkzeug = .auswahl
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menue = super.menu(for: event) ?? NSMenu()
        let imFenster = convert(event.locationInWindow, from: nil)
        if let seite = page(for: imFenster, nearest: false),
           let anmerkung = seite.annotation(at: convert(imFenster, to: seite)), !["Widget", "Link", "Popup"].contains(anmerkung.type ?? "") {
            let eintrag = NSMenuItem(title: String(localized: "Anmerkung löschen"), action: #selector(anmerkungLoeschen(_:)), keyEquivalent: "")
            eintrag.target = self
            eintrag.representedObject = anmerkung
            menue.insertItem(.separator(), at: 0)
            menue.insertItem(eintrag, at: 0)
        }
        return menue
    }

    @objc private func anmerkungLoeschen(_ eintrag: NSMenuItem) {
        guard let anmerkung = eintrag.representedObject as? PDFAnnotation else { return }
        dokument?.entfernen(anmerkung, undo: Hauptfenster.undo)
    }
}
