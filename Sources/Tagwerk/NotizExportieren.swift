import AppKit
import PDFKit
import SwiftUI
import TagwerkKit
import UniformTypeIdentifiers

/// Eine Notiz als PDF oder HTML exportieren (S-020). Diagramme erscheinen als Bild, immer hell wie auf Papier.
enum Exportart {
    case pdf, html

    /// Eine A4-Seite in Punkt.
    static let a4 = NSSize(width: 595, height: 842) // grid: ok Papiermaß, kein Abstand
    /// Rand rundum, 2 cm.
    static let rand: CGFloat = 56

    var typ: UTType { self == .pdf ? .pdf : .html }
    var titel: String { self == .pdf ? String(localized: "Als PDF exportieren…") : String(localized: "Als HTML exportieren…") }
}

extension NotizenModell {
    /// Ablage > Als … exportieren…: Apples Sichern-Fenster, dann die Datei am gewählten Ort.
    func exportieren(_ art: Exportart, id: UUID? = nil) {
        guard let id = id ?? gewaehlt, let info = liste.first(where: { $0.id == id }) else {
            return melden(String(localized: "Wähle zuerst eine Notiz."))
        }
        jetztSichern()
        let fenster = Hauptfenster.fenster
        let auswahl = NSSavePanel()
        auswahl.allowedContentTypes = [art.typ]
        auswahl.nameFieldStringValue = info.titel
        auswahl.prompt = String(localized: "Exportieren")
        auswahl.canCreateDirectories = true
        let ende: (NSApplication.ModalResponse) -> Void = { [weak self] antwort in
            guard antwort == .OK, let url = auswahl.url else { return }
            self?.exportieren(art, id: id, nach: url)
        }
        if let fenster { auswahl.beginSheetModal(for: fenster, completionHandler: ende) } else { ende(auswahl.runModal()) }
    }

    /// Schreibt die Datei; bei einem Fehler ein Hinweis. Gibt zurück, ob es ging.
    @discardableResult
    func exportieren(_ art: Exportart, id: UUID, nach url: URL) -> Bool {
        guard let info = liste.first(where: { $0.id == id }) else { return false }
        let text = NSMutableAttributedString(attributedString: text(id))
        do {
            switch art {
            case .html:
                let html = try Notizexport.html(text, titel: info.titel) { anhang in
                    DiagrammAnhang.diagramm(anhang).flatMap { DiagrammAnhang.bild($0, dunkel: false).png }
                }
                // Ohne „atomic“: das schreibt daneben, und in der Sandbox darf Mothership nur die gewählte Datei schreiben.
                let fertig = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).html")
                defer { try? FileManager.default.removeItem(at: fertig) }
                try Data(html.utf8).write(to: fertig)
                try Dateiablage.einsetzen(fertig, nach: url)
            case .pdf:
                try Self.pdf(text, nach: url)
            }
            return true
        } catch {
            melden(String(localized: "Die Notiz konnte nicht exportiert werden."))
            return false
        }
    }

    /// Setzt den Text auf A4-Seiten mit Rand und druckt ihn in eine PDF-Datei, ohne Druckfenster. Erst in Motherships
    /// Zwischenordner, dann ans Ziel: geht der Druck schief, bleibt eine alte Datei am Ziel unverändert.
    private static func pdf(_ text: NSMutableAttributedString, nach url: URL) throws {
        let neu = FileManager.default.temporaryDirectory.appendingPathComponent("Mothership-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: neu) }
        try drucken(text, nach: neu)
        try Dateiablage.einsetzen(neu, nach: url)
    }

    private static func drucken(_ text: NSMutableAttributedString, nach url: URL) throws {
        let info = NSPrintInfo(dictionary: [.jobSavingURL: url])
        info.jobDisposition = .save
        info.paperSize = Exportart.a4
        for rand in [\NSPrintInfo.leftMargin, \.rightMargin, \.topMargin, \.bottomMargin] { info[keyPath: rand] = Exportart.rand }
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        Haekchenbild.ausrichten(text)
        DiagrammAnhang.zeichnen(text)
        let feld = NSTextView(usingTextLayoutManager: false)
        feld.frame = NSRect(x: 0, y: 0, width: info.paperSize.width - 2 * Exportart.rand, height: 1)
        feld.appearance = NSAppearance(named: .aqua)
        feld.isVerticallyResizable = true
        feld.textContainer?.widthTracksTextView = true
        feld.textStorage?.setAttributedString(text)
        feld.layoutManager?.ensureLayout(for: feld.textContainer!)
        feld.sizeToFit()
        let druck = NSPrintOperation(view: feld, printInfo: info)
        druck.showsPrintPanel = false
        druck.showsProgressPanel = false
        guard druck.run(), FileManager.default.fileExists(atPath: url.path) else { throw NotizFehler.unlesbar }
    }
}

extension NSImage {
    /// Das Bild als PNG.
    var png: Data? {
        guard let tiff = tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}
