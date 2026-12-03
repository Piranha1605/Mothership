import AppKit
import Testing
@testable import TagwerkKit

@MainActor
@Suite("S-020 Notizexport")
struct NotizexportTests {
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3])

    @Test("S-020 Der HTML-Export enthält Text, Formatierung und Diagramme als Bild")
    func html() throws {
        let text = NSMutableAttributedString()
        let titel = NSMutableAttributedString(string: "Plan für Montag\n", attributes: [.font: Absatzstil.text.schrift])
        Textformat.stil(titel, NSRange(location: 0, length: 0), .titel)
        text.append(titel)
        text.append(NSAttributedString(string: "Wichtig", attributes: [.font: NSFontManager.shared.convert(Absatzstil.text.schrift, toHaveTrait: .boldFontMask)]))
        text.append(NSAttributedString(string: " & <eckig> ", attributes: [.font: Absatzstil.text.schrift]))
        text.append(NSAttributedString(string: "schräg\n", attributes: [.font: NSFontManager.shared.convert(Absatzstil.text.schrift, toHaveTrait: .italicFontMask)]))
        let haekchen = NSMutableAttributedString(string: "Brot\nMilch\n", attributes: [.font: Absatzstil.text.schrift])
        Textformat.liste(haekchen, NSRange(location: 0, length: haekchen.length), .haekchen, haekchenBild: png)
        // Das zweite Häkchen ist gesetzt.
        let zweites = (haekchen.string as NSString).range(of: "Milch").location - 2
        haekchen.addAttribute(.attachment, value: Textformat.haekchen(an: true, bild: png), range: NSRange(location: zweites, length: 1))
        text.append(haekchen)
        // Ein TIFF-Bild wird zu PNG, damit jeder Browser es zeigt.
        let tiff = NSImage(size: NSSize(width: 2, height: 2))
        tiff.lockFocus(); NSColor.red.setFill(); NSRect(x: 0, y: 0, width: 2, height: 2).fill(); tiff.unlockFocus()
        let tiffHuelle = FileWrapper(regularFileWithContents: tiff.tiffRepresentation!)
        tiffHuelle.preferredFilename = "Foto.tiff"
        text.append(NSAttributedString(attachment: NSTextAttachment(fileWrapper: tiffHuelle)))
        text.append(NSAttributedString(string: "\n"))
        let huelle = FileWrapper(regularFileWithContents: Data("flowchart TD\n    k1[\"Idee\"]".utf8))
        huelle.preferredFilename = "Diagramm.mmd"
        text.append(NSAttributedString(attachment: NSTextAttachment(fileWrapper: huelle)))
        text.append(NSAttributedString(string: "\n"))

        let html = try Notizexport.html(text, titel: "Plan für Montag") { anhang in
            anhang.fileWrapper?.preferredFilename == "Diagramm.mmd" ? Data([9, 9, 9]) : nil
        }
        #expect(html.hasPrefix("<!DOCTYPE html"))
        // Der sichtbare Text: HTML ohne Auszeichnungen.
        let sichtbar = html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        #expect(html.contains("<title>Plan für Montag</title>"))
        #expect(sichtbar.contains("Plan für Montag") && sichtbar.contains("Wichtig"))
        #expect(html.contains("&amp;") && html.contains("&lt;eckig&gt;"))
        // Fett und kursiv bleiben: Apples HTML schreibt sie als <b> und <i>.
        #expect(html.contains("<b>Wichtig</b>") && html.contains("<i>schräg</i>"))
        #expect(sichtbar.contains("☐ Brot") && sichtbar.contains("☑ Milch"))
        #expect(html.components(separatedBy: "data:image/png;base64,").count == 3)
        #expect(html.contains("<img") && html.contains("data:image/png;base64,\(Data([9, 9, 9]).base64EncodedString())"))
        #expect(!html.contains("flowchart") && !html.contains("file://"))
    }
}
