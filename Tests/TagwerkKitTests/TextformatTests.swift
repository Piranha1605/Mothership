import AppKit
import Testing
@testable import TagwerkKit

@MainActor
@Suite("S-017 Textformat")
struct TextformatTests {
    let bild = Data([0x89, 0x50, 0x4E, 0x47])

    func absaetze(_ text: NSAttributedString) -> [String] {
        text.string.components(separatedBy: "\n")
    }

    @Test("S-017 Liste und nummerierte Liste schalten sich für die gewählten Absätze ein und wieder aus")
    func listen() {
        let text = NSMutableAttributedString(string: "Einkauf\nBrot\nMilch\nEnde")
        let auswahl = (text.string as NSString).range(of: "Brot\nMil")
        let neu = Textformat.liste(text, auswahl, .punkte)
        #expect(absaetze(text) == ["Einkauf", "\t•\tBrot", "\t•\tMilch", "Ende"])
        #expect((text.attribute(.paragraphStyle, at: neu.location, effectiveRange: nil) as? NSParagraphStyle)?.textLists.count == 1)
        Textformat.liste(text, neu, .nummern)
        #expect(absaetze(text) == ["Einkauf", "\t1.\tBrot", "\t2.\tMilch", "Ende"])
        let wieder = Textformat.liste(text, (text.string as NSString).range(of: "Brot"), .nummern)
        #expect(absaetze(text) == ["Einkauf", "Brot", "\t1.\tMilch", "Ende"])
        #expect(text.attribute(.paragraphStyle, at: wieder.location, effectiveRange: nil).map { ($0 as! NSParagraphStyle).textLists.isEmpty } ?? true)
    }

    @Test("S-017 Häkchen-Liste setzt vor jeden Absatz ein leeres Häkchen, das Mothership wiedererkennt")
    func haekchen() {
        let text = NSMutableAttributedString(string: "Brot\nMilch")
        Textformat.liste(text, NSRange(location: 0, length: text.length), .haekchen, haekchenBild: bild)
        var gefunden: [Bool] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { wert, _, _ in
            if let anhang = wert as? NSTextAttachment, let an = Textformat.istHaekchen(anhang) { gefunden.append(an) }
        }
        #expect(gefunden == [false, false])
        #expect(absaetze(text) == ["\u{FFFC} Brot", "\u{FFFC} Milch"])
        #expect(Textformat.istHaekchen(Textformat.haekchen(an: true, bild: bild)) == true)
        Textformat.liste(text, NSRange(location: 0, length: text.length), .haekchen, haekchenBild: bild)
        #expect(absaetze(text) == ["Brot", "Milch"])
    }

    @Test("S-017 Tabelle einfügen ergibt Spalten × Zeilen Zellen einer Tabelle")
    func tabelle() {
        let tabelle = Textformat.tabelle(spalten: 3, zeilen: 2, attribute: [:])
        var zellen: [(Int, Int)] = []
        tabelle.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: tabelle.length)) { wert, _, _ in
            if let block = (wert as? NSParagraphStyle)?.textBlocks.first as? NSTextTableBlock {
                zellen.append((block.startingRow, block.startingColumn))
            }
        }
        #expect(zellen.count == 6)
        #expect(zellen.map(\.0) == [0, 0, 0, 1, 1, 1] && zellen.map(\.1) == [0, 1, 2, 0, 1, 2])
    }

    @Test("S-017 Stile setzen Größe und Gewicht des Absatzes; Fett und Kursiv schalten um")
    func stileUndMerkmale() {
        let text = NSMutableAttributedString(string: "Plan\nText hier", attributes: [.font: Absatzstil.text.schrift])
        Textformat.stil(text, NSRange(location: 1, length: 0), .titel)
        let titel = text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        #expect(titel?.pointSize == 26 && Textformat.stil(von: titel) == .titel)
        #expect(Textformat.stil(von: text.attribute(.font, at: 6, effectiveRange: nil) as? NSFont) == .text)
        let wort = (text.string as NSString).range(of: "hier")
        Textformat.merkmal(text, wort, .fett)
        #expect((text.attribute(.font, at: wort.location, effectiveRange: nil) as? NSFont)?.fontDescriptor.symbolicTraits.contains(.bold) == true)
        Textformat.merkmal(text, wort, .fett)
        #expect((text.attribute(.font, at: wort.location, effectiveRange: nil) as? NSFont)?.fontDescriptor.symbolicTraits.contains(.bold) == false)
        Textformat.merkmal(text, wort, .kursiv)
        Textformat.stil(text, wort, .ueberschrift)
        let ueber = text.attribute(.font, at: wort.location, effectiveRange: nil) as? NSFont
        #expect(ueber?.pointSize == 20 && ueber?.fontDescriptor.symbolicTraits.contains(.italic) == true)
    }
}
