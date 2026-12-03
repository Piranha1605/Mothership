import AppKit
import PDFKit
import SwiftUI
import TagwerkKit
import UniformTypeIdentifiers

/// Feintuning 13: ein Dokument als PDF oder HTML exportieren. Text und Markdown (auch was im Editor noch nicht gesichert
/// ist), RTF, Word, OpenDocument und HTML; Bilder als PDF. Die Datei selbst bleibt, wie sie ist.
extension DateienModell {
    /// Was Ablage > Exportieren meint: das offene Dokument, sonst die eine gewählte Datei.
    var exportQuelle: URL? {
        if let offen = offenesDokument { return offen }
        guard auswahl.count == 1, let eintrag = gewaehlteEintraege.first, !eintrag.istOrdner else { return nil }
        return eintrag.url
    }

    /// Ablage > Als PDF / HTML exportieren…: Apples Sichern-Fenster neben der Datei, dann die Datei am gewählten Ort.
    func exportieren(_ art: Exportart, quelle: URL? = nil) {
        guard let quelle = quelle ?? exportQuelle else { return melden(String(localized: "Wähle zuerst ein Dokument.")) }
        let auswahl = NSSavePanel()
        auswahl.allowedContentTypes = [art.typ]
        auswahl.nameFieldStringValue = quelle.deletingPathExtension().lastPathComponent
        auswahl.directoryURL = quelle.deletingLastPathComponent()
        auswahl.prompt = String(localized: "Exportieren")
        auswahl.canCreateDirectories = true
        let ende: (NSApplication.ModalResponse) -> Void = { [weak self] antwort in
            guard antwort == .OK, let ziel = auswahl.url else { return }
            Task { @MainActor in
                guard let self, self.exportieren(art, quelle: quelle, nach: ziel) else { return }
                // Liegt die neue Datei im offenen Ordner, erscheint sie gleich.
                if ziel.deletingLastPathComponent().standardizedFileURL == self.ordner.standardizedFileURL { await self.laden() }
            }
        }
        if let fenster = Hauptfenster.fenster { auswahl.beginSheetModal(for: fenster, completionHandler: ende) } else { ende(auswahl.runModal()) }
    }

    /// Schreibt die Datei; bei einem Fehler ein Hinweis. Gibt zurück, ob es ging.
    @discardableResult
    func exportieren(_ art: Exportart, quelle: URL, nach ziel: URL) -> Bool {
        guard imPruefLaufErlaubt([ziel]) else {
            melden(Self.nurTestordner)
            return false
        }
        let titel = quelle.deletingPathExtension().lastPathComponent
        let dokumentart = Dokumentart(endung: quelle.pathExtension)
        do {
            switch (art, dokumentart) {
            case (.html, .markdown):
                try schreiben(Dokumentexport.html(markdown: try text(von: quelle), titel: titel), nach: ziel)
            case (.html, .text):
                try schreiben(Dokumentexport.html(text: try text(von: quelle), titel: titel), nach: ziel)
            case (.html, .formatiert):
                let formatiert = try Self.formatiert(quelle)
                let daten = try formatiert.data(from: NSRange(location: 0, length: formatiert.length),
                                                documentAttributes: [.documentType: NSAttributedString.DocumentType.html,
                                                                     .characterEncoding: String.Encoding.utf8.rawValue,
                                                                     .title: titel])
                try schreiben(String(decoding: daten, as: UTF8.self), nach: ziel)
            case (.pdf, .markdown):
                let html = Dokumentexport.html(markdown: try text(von: quelle), titel: titel)
                try NotizenModell.pdf(try Self.ausHTML(html), nach: ziel)
            case (.pdf, .text):
                let schrift = NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
                let satz = NSMutableAttributedString(string: try text(von: quelle),
                                                     attributes: [.font: schrift, .foregroundColor: NSColor.black])
                try NotizenModell.pdf(satz, nach: ziel)
            case (.pdf, .formatiert):
                try NotizenModell.pdf(NSMutableAttributedString(attributedString: try Self.formatiert(quelle)), nach: ziel)
            case (.pdf, .bild):
                guard let bild = NSImage(contentsOf: quelle), let seite = PDFPage(image: bild) else { throw NotizFehler.unlesbar }
                let pdf = PDFKit.PDFDocument()
                pdf.insert(seite, at: 0)
                let neu = FileManager.default.temporaryDirectory.appendingPathComponent("Mothership-\(UUID().uuidString).pdf")
                defer { try? FileManager.default.removeItem(at: neu) }
                guard pdf.write(to: neu) else { throw NotizFehler.unlesbar }
                try Dateiablage.einsetzen(neu, nach: ziel)
            default:
                melden(String(localized: "„\(quelle.lastPathComponent)“ lässt sich nicht als \(art == .pdf ? "PDF" : "HTML") exportieren."))
                return false
            }
            return true
        } catch {
            melden(String(localized: "„\(quelle.lastPathComponent)“ ließ sich nicht exportieren."))
            return false
        }
    }

    /// Der Text: was im Editor steht, wenn die Datei offen ist, sonst die Datei.
    private func text(von url: URL) throws -> String {
        if let offen = textDokument, Dateimanager.echterPfad(offen.url) == Dateimanager.echterPfad(url) { return offen.text }
        return try Textdatei(daten: Data(contentsOf: url)).text
    }

    private func schreiben(_ html: String, nach ziel: URL) throws {
        let fertig = FileManager.default.temporaryDirectory.appendingPathComponent("Mothership-\(UUID().uuidString).html")
        defer { try? FileManager.default.removeItem(at: fertig) }
        try Data(html.utf8).write(to: fertig)
        try Dateiablage.einsetzen(fertig, nach: ziel)
    }

    /// RTF, Word, OpenDocument, HTML: was Apples Textsystem lesen kann.
    static func formatiert(_ url: URL) throws -> NSAttributedString {
        try NSAttributedString(url: url, options: [:], documentAttributes: nil)
    }

    /// HTML als formatierter Text für den Druck, immer schwarz auf Papier.
    static func ausHTML(_ html: String) throws -> NSMutableAttributedString {
        let gelesen = try NSAttributedString(data: Data(html.utf8),
                                             options: [.documentType: NSAttributedString.DocumentType.html,
                                                       .characterEncoding: String.Encoding.utf8.rawValue],
                                             documentAttributes: nil)
        return NSMutableAttributedString(attributedString: gelesen)
    }
}

/// „Exportieren“ in der Leiste über einem Dokument: dieselben Befehle wie im Menü Ablage.
struct DateienExportMenue: View {
    @Environment(AppModel.self) private var model
    let url: URL

    var body: some View {
        let art = Dokumentart(endung: url.pathExtension)
        Menu("Exportieren", systemImage: "square.and.arrow.up") {
            Button(Exportart.pdf.titel) { model.dateien.exportieren(.pdf, quelle: url) }
                .disabled(!art.alsPDF)
            Button(Exportart.html.titel) { model.dateien.exportieren(.html, quelle: url) }
                .disabled(!art.alsHTML)
        }
        .labelStyle(.iconOnly)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(!art.alsPDF && !art.alsHTML)
        .help("Als PDF oder HTML exportieren (⌥⇧⌘E, ⌥⇧⌘H)")
    }
}
