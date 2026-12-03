import AppKit
import Foundation

/// Eine Notiz als HTML: eine einzige Datei, Bilder und Diagramme als eingebettete Bilder, Häkchen als ☐ und ☑.
@MainActor
public enum Notizexport {
    /// `diagrammbild` liefert für einen Diagramm-Anhang ein PNG (die App zeichnet es, Tests geben Bytes).
    public static func html(_ text: NSAttributedString, titel: String,
                            diagrammbild: (NSTextAttachment) -> Data?) throws -> String {
        let kopie = NSMutableAttributedString(attributedString: text)
        // Ein Platzhalter, den kein Text der Person zufällig enthält.
        let marke = "TAGWERK" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        var bilder: [(platzhalter: String, html: String)] = []
        var anhaenge: [(NSRange, NSTextAttachment)] = []
        kopie.enumerateAttribute(.attachment, in: NSRange(location: 0, length: kopie.length)) { wert, r, _ in
            if let anhang = wert as? NSTextAttachment { anhaenge.append((r, anhang)) }
        }
        // Von hinten, damit die Stellen davor stimmen.
        for (r, anhang) in anhaenge.reversed() {
            var ersatz = ""
            if let an = Textformat.istHaekchen(anhang) {
                ersatz = an ? "☑" : "☐"
            } else if let einbettung = bild(anhang, diagrammbild) {
                let platzhalter = "\(marke)X\(bilder.count)X"
                bilder.append((platzhalter, "<img src=\"data:\(einbettung.art);base64,\(einbettung.daten.base64EncodedString())\" "
                               + "alt=\"\(einbettung.alt)\" style=\"max-width: 100%;\">"))
                ersatz = platzhalter
            }
            var attribute = kopie.attributes(at: r.location, effectiveRange: nil)
            attribute.removeValue(forKey: .attachment)
            kopie.replaceCharacters(in: r, with: NSAttributedString(string: ersatz, attributes: attribute))
        }
        let daten = try kopie.data(from: NSRange(location: 0, length: kopie.length),
                                   documentAttributes: [.documentType: NSAttributedString.DocumentType.html,
                                                        .characterEncoding: String.Encoding.utf8.rawValue,
                                                        .title: titel])
        guard var html = String(data: daten, encoding: .utf8) else { throw NotizFehler.unlesbar }
        for bild in bilder { html = html.replacingOccurrences(of: bild.platzhalter, with: bild.html) }
        return html
    }

    /// Ein eingebettetes Bild: die Bytes, ihre Art („image/png“) und der Ersatztext.
    struct Einbettung {
        let daten: Data
        let art: String
        let alt: String
    }

    /// Ein Bild für das HTML: Diagramme über `diagrammbild`, Bilder aus ihrer Datei. PNG, JPEG und GIF zeigt jeder
    /// Browser; alles andere (HEIC, TIFF …) wird zu PNG. Nil, wenn der Anhang kein Bild ist.
    private static func bild(_ anhang: NSTextAttachment, _ diagrammbild: (NSTextAttachment) -> Data?) -> Einbettung? {
        if let daten = diagrammbild(anhang) { return Einbettung(daten: daten, art: "image/png", alt: String(localized: "Diagramm")) }
        guard let daten = anhang.fileWrapper?.regularFileContents ?? anhang.image?.tiffRepresentation else { return nil }
        let endung = ((anhang.fileWrapper?.preferredFilename ?? anhang.fileWrapper?.filename ?? "") as NSString).pathExtension.lowercased()
        switch endung {
        case "png": return Einbettung(daten: daten, art: "image/png", alt: String(localized: "Bild"))
        case "jpg", "jpeg": return Einbettung(daten: daten, art: "image/jpeg", alt: String(localized: "Bild"))
        case "gif": return Einbettung(daten: daten, art: "image/gif", alt: String(localized: "Bild"))
        default:
            guard let rep = NSImage(data: daten)?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)),
                  let png = rep.representation(using: .png, properties: [:]) else { return nil }
            return Einbettung(daten: png, art: "image/png", alt: String(localized: "Bild"))
        }
    }
}
