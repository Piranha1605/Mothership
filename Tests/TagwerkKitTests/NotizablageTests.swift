import AppKit
import Foundation
import Testing
@testable import TagwerkKit

@MainActor
@Suite("S-017 Notizablage")
struct NotizablageTests {
    func ordner() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Mothership-Notiztest-\(UUID().uuidString)")
    }

    /// Ein Text mit allem, was die Format-Leiste kann.
    func formatierterText() -> NSAttributedString {
        let text = NSMutableAttributedString()
        func absatz(_ s: String, _ attribute: [NSAttributedString.Key: Any]) {
            text.append(NSAttributedString(string: s + "\n", attributes: attribute))
        }
        let normal = NSFont.systemFont(ofSize: 13)
        let titel = NSMutableAttributedString(string: "Einkauf für die Feier\n", attributes: [.font: Absatzstil.text.schrift])
        Textformat.stil(titel, NSRange(location: 0, length: 0), .titel)
        text.append(titel)
        let ueber = NSMutableAttributedString(string: "Getränke\n", attributes: [.font: Absatzstil.text.schrift])
        Textformat.stil(ueber, NSRange(location: 0, length: 0), .ueberschrift)
        text.append(ueber)
        text.append(NSAttributedString(string: "Wichtig", attributes: [.font: NSFontManager.shared.convert(normal, toHaveTrait: .boldFontMask)]))
        text.append(NSAttributedString(string: " und ", attributes: [.font: normal]))
        text.append(NSAttributedString(string: "schräg", attributes: [.font: NSFontManager.shared.convert(normal, toHaveTrait: .italicFontMask)]))
        text.append(NSAttributedString(string: " und ", attributes: [.font: normal]))
        absatz("unterstrichen", [.font: normal, .underlineStyle: NSUnderlineStyle.single.rawValue])
        let liste = NSMutableParagraphStyle()
        liste.textLists = [NSTextList(markerFormat: .disc, options: 0)]
        absatz("\t•\tBrot", [.font: normal, .paragraphStyle: liste])
        let tabelle = NSTextTable()
        tabelle.numberOfColumns = 2
        for (spalte, inhalt) in ["Menge", "Ware"].enumerated() {
            let zelle = NSMutableParagraphStyle()
            zelle.textBlocks = [NSTextTableBlock(table: tabelle, startingRow: 0, rowSpan: 1, startingColumn: spalte, columnSpan: 1)]
            absatz(inhalt, [.font: normal, .paragraphStyle: zelle])
        }
        let bild = NSTextAttachment(fileWrapper: FileWrapper(regularFileWithContents: Self.png))
        bild.fileWrapper?.preferredFilename = "Bild.png"
        text.append(NSAttributedString(attachment: bild))
        absatz("", [.font: normal])
        return text
    }

    static let png: Data = {
        let bild = NSImage(size: NSSize(width: 4, height: 4))
        bild.lockFocus(); NSColor.systemBlue.setFill(); NSRect(x: 0, y: 0, width: 4, height: 4).fill(); bild.unlockFocus()
        let rep = NSBitmapImageRep(data: bild.tiffRepresentation!)!
        return rep.representation(using: .png, properties: [:])!
    }()

    @Test("S-017 Eine Notiz übersteht Speichern und Laden mit allen Formatierungen")
    func speichernUndLaden() throws {
        let ort = ordner()
        defer { try? FileManager.default.removeItem(at: ort) }
        let ablage = try Notizablage(ordner: ort)
        let info = try ablage.neu()
        let original = formatierterText()
        try ablage.sichern(info.id, original)

        // Eine neue Ablage auf demselben Ordner, wie nach einem Neustart.
        let wieder = try Notizablage(ordner: ort)
        #expect(wieder.liste.map(\.titel) == ["Einkauf für die Feier"])
        let geladen = try wieder.laden(info.id)
        #expect(geladen.string == original.string)

        func schrift(_ wort: String) -> NSFont? {
            let r = (geladen.string as NSString).range(of: wort)
            return geladen.attribute(.font, at: r.location, effectiveRange: nil) as? NSFont
        }
        func attribut(_ key: NSAttributedString.Key, bei wort: String) -> Any? {
            geladen.attribute(key, at: (geladen.string as NSString).range(of: wort).location, effectiveRange: nil)
        }
        #expect(schrift("Einkauf")?.pointSize == 26)
        #expect(schrift("Getränke")?.pointSize == 20)
        #expect((attribut(.paragraphStyle, bei: "Getränke") as? NSParagraphStyle)?.paragraphSpacingBefore == 12)
        #expect(schrift("Einkauf")?.fontDescriptor.symbolicTraits.contains(.bold) == true)
        #expect(schrift("Wichtig")?.fontDescriptor.symbolicTraits.contains(.bold) == true)
        #expect(schrift("schräg")?.fontDescriptor.symbolicTraits.contains(.italic) == true)
        #expect(attribut(.underlineStyle, bei: "unterstrichen") as? Int == NSUnderlineStyle.single.rawValue)
        #expect((attribut(.paragraphStyle, bei: "Brot") as? NSParagraphStyle)?.textLists.isEmpty == false)
        #expect((attribut(.paragraphStyle, bei: "Ware") as? NSParagraphStyle)?.textBlocks.first is NSTextTableBlock)
        var bilder = 0
        geladen.enumerateAttribute(.attachment, in: NSRange(location: 0, length: geladen.length)) { wert, _, _ in
            if let a = wert as? NSTextAttachment, a.fileWrapper?.regularFileContents == Self.png { bilder += 1 }
        }
        #expect(bilder == 1)
    }

    @Test("S-017 Häkchen überstehen Speichern und Laden, auch mit eigener Zelle wie im Editor")
    func haekchen() throws {
        let ort = ordner()
        defer { try? FileManager.default.removeItem(at: ort) }
        let ablage = try Notizablage(ordner: ort)
        let info = try ablage.neu()
        let text = NSMutableAttributedString(string: "Plan\n")
        // Gesetzt und leer haben verschiedene Bilder, wie in der App (gleiche Bilder legt RTFD zu einer Datei zusammen).
        for an in [true, false] {
            let bild = an ? Self.png : Self.png + Data([0])
            let anhang = Textformat.haekchen(an: an, bild: bild)
            anhang.attachmentCell = NSTextAttachmentCell(imageCell: NSImage(data: Self.png))
            text.append(NSAttributedString(attachment: anhang))
            text.append(NSAttributedString(string: " Punkt\n"))
        }
        try ablage.sichern(info.id, text)
        var gefunden: [Bool] = []
        let geladen = try ablage.laden(info.id)
        geladen.enumerateAttribute(.attachment, in: NSRange(location: 0, length: geladen.length)) { wert, _, _ in
            if let a = wert as? NSTextAttachment, let an = Textformat.istHaekchen(a) { gefunden.append(an) }
        }
        #expect(gefunden == [true, false])
    }

    @Test("S-017 Ist das Verzeichnis kaputt oder weg, baut Mothership es aus den Notizdateien neu auf")
    func verzeichnisNeu() throws {
        let ort = ordner()
        defer { try? FileManager.default.removeItem(at: ort) }
        let ablage = try Notizablage(ordner: ort)
        let a = try ablage.neu()
        try ablage.sichern(a.id, NSAttributedString(string: "Wichtige Notiz\nmit Text"))
        try Data("kaputt".utf8).write(to: ort.appendingPathComponent("notizen.json"))
        let wieder = try Notizablage(ordner: ort)
        #expect(wieder.liste.map(\.titel) == ["Wichtige Notiz"])
        #expect(try wieder.laden(a.id).string == "Wichtige Notiz\nmit Text")
        // Danach steht das Verzeichnis wieder richtig da.
        let nochmal = try Notizablage(ordner: ort)
        #expect(nochmal.liste.map(\.id) == [a.id])
    }

    @Test("S-018 Notizen aus der Zeit vor der Suche bekommen ihren Suchtext beim Start")
    func alterSuchtext() throws {
        let ort = ordner()
        defer { try? FileManager.default.removeItem(at: ort) }
        let ablage = try Notizablage(ordner: ort)
        let a = try ablage.neu()
        try ablage.sichern(a.id, NSAttributedString(string: "Plan\nPreise bis Freitag"))
        // Ein Verzeichnis wie unter Version 2 ohne Suche: ohne „volltext“.
        let url = ort.appendingPathComponent("notizen.json")
        var eintraege = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
        for i in eintraege.indices { eintraege[i].removeValue(forKey: "volltext") }
        try JSONSerialization.data(withJSONObject: eintraege).write(to: url)
        let wieder = try Notizablage(ordner: ort)
        #expect(wieder.liste.first?.volltext == "Plan Preise bis Freitag")
    }

    @Test("S-017 Der Papierkorb hält gelöschte Notizen 30 Tage, dann räumt Mothership sie weg")
    func papierkorb() throws {
        let ort = ordner()
        defer { try? FileManager.default.removeItem(at: ort) }
        let ablage = try Notizablage(ordner: ort)
        let a = try ablage.neu()
        let info = try ablage.loeschen(a.id)
        let imKorb = ort.appendingPathComponent("Papierkorb/\(a.id.uuidString).rtfd")
        _ = try Notizablage(ordner: ort, jetzt: Date().addingTimeInterval(29 * 86_400))
        #expect(FileManager.default.fileExists(atPath: imKorb.path))
        _ = try Notizablage(ordner: ort, jetzt: Date().addingTimeInterval(31 * 86_400))
        #expect(!FileManager.default.fileExists(atPath: imKorb.path))
        #expect(throws: (any Error).self) { try ablage.wiederherstellen(info) }
    }

    @Test("S-017 Nummerierte Listen zählen nach dem Laden weiter")
    func nummern() throws {
        let ort = ordner()
        defer { try? FileManager.default.removeItem(at: ort) }
        let ablage = try Notizablage(ordner: ort)
        let info = try ablage.neu()
        let stil = NSMutableParagraphStyle()
        let liste = NSTextList(markerFormat: NSTextList.MarkerFormat("{decimal}."), options: 0)
        stil.textLists = [liste]
        let text = NSMutableAttributedString(string: "Plan\n")
        for (i, punkt) in ["Brot", "Milch", "Käse"].enumerated() {
            text.append(NSAttributedString(string: "\t\(liste.marker(forItemNumber: i + 1))\t\(punkt)\n",
                                           attributes: [.paragraphStyle: stil]))
        }
        try ablage.sichern(info.id, text)
        #expect(try ablage.laden(info.id).string == "Plan\n\t1.\tBrot\n\t2.\tMilch\n\t3.\tKäse\n")
    }

    @Test("S-017 Die erste Zeile ist der Titel, die Liste zeigt zuletzt geänderte zuerst")
    func titelUndReihenfolge() throws {
        let ort = ordner()
        defer { try? FileManager.default.removeItem(at: ort) }
        let ablage = try Notizablage(ordner: ort)
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let a = try ablage.neu(jetzt: t0)
        let b = try ablage.neu(jetzt: t0.addingTimeInterval(10))
        #expect(ablage.liste.first?.titel == "Neue Notiz")
        try ablage.sichern(a.id, NSAttributedString(string: "\n  Erste Notiz  \nmit Text dahinter"), jetzt: t0.addingTimeInterval(20))
        #expect(ablage.liste.map(\.id) == [a.id, b.id])
        #expect(ablage.liste.first?.titel == "Erste Notiz" && ablage.liste.first?.anfang == "mit Text dahinter")
        try ablage.sichern(b.id, NSAttributedString(string: "Plan\n\t•\tBrot\n\t2.\tMilch\n\u{FFFC} Käse"), jetzt: t0.addingTimeInterval(30))
        #expect(ablage.liste.first?.anfang == "Brot Milch Käse")
        #expect(ablage.liste.first?.volltext == "Plan Brot Milch Käse")
    }

    @Test("S-022 Letzte Notizen: zuletzt geöffnete zuerst, nie geöffnete nach dem letzten Ändern")
    func zuletzt() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        func notiz(_ titel: String, geaendert: Double, geoeffnet: Double?) -> NotizInfo {
            NotizInfo(id: UUID(), titel: titel, anfang: "", erstellt: t0, geaendert: t0.addingTimeInterval(geaendert),
                      geoeffnet: geoeffnet.map { t0.addingTimeInterval($0) })
        }
        let liste = [notiz("A", geaendert: 50, geoeffnet: 10), notiz("B", geaendert: 5, geoeffnet: 90),
                     notiz("C", geaendert: 70, geoeffnet: nil), notiz("D", geaendert: 1, geoeffnet: nil)]
        #expect(Notizablage.zuletztGeoeffnet(liste, anzahl: 3).map(\.titel) == ["B", "C", "A"])
        #expect(Notizablage.zuletztGeoeffnet(liste, anzahl: 9).map(\.titel) == ["B", "C", "A", "D"])
        let kal = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)
        let jetzt = kal.date(from: DateComponents(year: 2026, month: 11, day: 27, hour: 10))!
        #expect(Notizablage.tagWort(jetzt.addingTimeInterval(-3600), jetzt: jetzt, kalender: kal) == "heute")
        #expect(Notizablage.tagWort(kal.date(byAdding: .day, value: -1, to: jetzt)!, jetzt: jetzt, kalender: kal) == "gestern")
        #expect(Notizablage.tagWort(kal.date(from: DateComponents(year: 2026, month: 3, day: 4, hour: 9))!, jetzt: jetzt, kalender: kal) == "4. März")
    }
}
