import AppKit
import CoreText
import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-082 Dateien im Wiki-Ordner durchsuchen", .serialized)
struct DateisucheTests {
    let ordner: URL

    init() throws {
        ordner = FileManager.default.temporaryDirectory.appendingPathComponent("dateisuche-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
    }

    func schreiben(_ pfad: String, _ daten: Data) throws {
        let url = ordner.appendingPathComponent(pfad)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try daten.write(to: url)
    }

    static func pdf(_ text: String) -> Data {
        let daten = NSMutableData()
        var rahmen = CGRect(x: 0, y: 0, width: 300, height: 200)
        let verbraucher = CGDataConsumer(data: daten as CFMutableData)!
        let kontext = CGContext(consumer: verbraucher, mediaBox: &rahmen, nil)!
        kontext.beginPDFPage(nil)
        let zeile = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 12)]))
        kontext.textPosition = CGPoint(x: 20, y: 100)
        CTLineDraw(zeile, kontext)
        kontext.endPDFPage()
        kontext.closePDF()
        return daten as Data
    }

    static func dokument(_ text: String, _ art: NSAttributedString.DocumentType) throws -> Data {
        let s = NSAttributedString(string: text)
        return try s.data(from: NSRange(location: 0, length: s.length), documentAttributes: [.documentType: art])
    }

    @Test func `S-082 Text aus PDF, Word und RTF`() throws {
        try schreiben("files/a.pdf", Self.pdf("Wartungsvertrag Heizung"))
        try schreiben("files/b.docx", try Self.dokument("Angebot für die Gartenmauer", .officeOpenXML))
        try schreiben("files/c.rtf", try Self.dokument("Rezept Zwiebelkuchen", .rtf))
        #expect(Dateitext.lesen(ordner.appendingPathComponent("files/a.pdf"))?.contains("Wartungsvertrag") == true)
        #expect(Dateitext.lesen(ordner.appendingPathComponent("files/b.docx"))?.contains("Gartenmauer") == true)
        #expect(Dateitext.lesen(ordner.appendingPathComponent("files/c.rtf"))?.contains("Zwiebelkuchen") == true)
    }

    @Test func `S-082 Sammeln: privater Ordner, ausgenommene Ordner, Wiki-Seiten, Versionen und Versteckte nie`() throws {
        try schreiben("files/projekt/notiz.txt", Data("eins".utf8))
        try schreiben("raw/handbuch.md", Data("zwei".utf8))
        try schreiben("files/privat/geheim.txt", Data("geheimwort".utf8))
        try schreiben("files/Privat/auch.txt", Data("geheimwort".utf8))
        try schreiben("files/alt/weg.txt", Data("weg".utf8))
        try schreiben("wiki/systeme/router.md", Data("seite".utf8))
        try schreiben(".stversions/x.txt", Data("x".utf8))
        try schreiben("files/.versteckt.txt", Data("x".utf8))
        try schreiben("files/bild.png", Data([0, 1, 2]))
        // Der private Ordner wird nicht einmal aufgelistet: gesperrt, wäre das sonst ein Fehler.
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: ordner.appendingPathComponent("files/privat").path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: ordner.appendingPathComponent("files/privat").path) }
        let gefunden = Dateisammler.sammeln(ordner: ordner, einstellungen: Dateisucheinstellungen(ausnahmen: ["files/alt"]))
        #expect(Set(gefunden.keys) == ["files/projekt/notiz.txt", "raw/handbuch.md"])
        var nurText = Dateisucheinstellungen()
        nurText.arten = [.pdf]
        #expect(Dateisammler.sammeln(ordner: ordner, einstellungen: nurText).isEmpty)
    }

    @Test func `S-082 Suchen: Wortanfänge, alle Wörter, Umlaute und Umschreibung, Name zählt`() throws {
        let index = try Suchindex(datei: ordner.appendingPathComponent("index.sqlite"))
        index.setzen("files/heizung.pdf", text: "Der Wartungsvertrag für die Heizung im Keller", stand: Dateistand(geaendert: 1, groesse: 10))
        index.setzen("files/garten/mauer.docx", text: "Angebot Gartenmauer, Größe 12 Meter", stand: Dateistand(geaendert: 1, groesse: 10))
        index.setzen("raw/büro.txt", text: "Nichts Besonderes", stand: Dateistand(geaendert: 1, groesse: 10))
        #expect(index.suchen("wartung").map(\.pfad) == ["files/heizung.pdf"])
        #expect(index.suchen("vertrag").isEmpty)
        #expect(index.suchen("wartung keller").count == 1)
        #expect(index.suchen("wartung garten").isEmpty)
        #expect(index.suchen("groesse").map(\.pfad) == ["files/garten/mauer.docx"])
        #expect(index.suchen("GRÖSSE").count == 1)
        #expect(index.suchen("buero").map(\.pfad) == ["raw/büro.txt"])
        #expect(index.suchen("mauer").first?.stelle?.contains("Gartenmauer") == true)
        #expect(index.suchen("\"; DROP TABLE dateien; --").isEmpty)
        #expect(index.suchen("wartung").count == 1)
    }

    @Test func `S-082 Nachführen: neue, geänderte, gelöschte Datei`() {
        let index = ["a.txt": Dateistand(geaendert: 1, groesse: 5), "b.txt": Dateistand(geaendert: 1, groesse: 5),
                     "c.txt": Dateistand(geaendert: 1, groesse: 5)]
        let platte = ["a.txt": Dateistand(geaendert: 1, groesse: 5), "b.txt": Dateistand(geaendert: 2, groesse: 5),
                      "d.txt": Dateistand(geaendert: 1, groesse: 5)]
        let plan = Indexabgleich.plan(platte: platte, index: index.mapValues { Indexeintrag(stand: $0, zuGross: false) }, grenze: 100)
        #expect(plan.lesen == ["b.txt", "d.txt"])
        #expect(plan.weg == ["c.txt"])
    }

    @Test func `S-082 Größte Datei geändert: was die Grenze jetzt anders trifft, wird neu gelesen`() {
        let gross = Dateistand(geaendert: 1, groesse: 80), klein = Dateistand(geaendert: 1, groesse: 20)
        let index = ["gross.pdf": Indexeintrag(stand: gross, zuGross: true), "klein.pdf": Indexeintrag(stand: klein, zuGross: false)]
        let platte = ["gross.pdf": gross, "klein.pdf": klein]
        #expect(Indexabgleich.plan(platte: platte, index: index, grenze: 50).lesen.isEmpty)
        #expect(Indexabgleich.plan(platte: platte, index: index, grenze: 100).lesen == ["gross.pdf"])
        #expect(Indexabgleich.plan(platte: platte, index: index, grenze: 10).lesen == ["klein.pdf"])
    }

    @Test func `S-082 Index: neu setzen ersetzt, entfernen, Stand mit Grenze, sehr langer Text`() throws {
        let index = try Suchindex(datei: ordner.appendingPathComponent("index2.sqlite"))
        index.setzen("a.txt", text: "Alte Fassung Apfel", stand: Dateistand(geaendert: 1, groesse: 5))
        index.setzen("a.txt", text: "Neue Fassung Birne", stand: Dateistand(geaendert: 2, groesse: 5))
        #expect(index.suchen("apfel").isEmpty && index.suchen("birne").map(\.pfad) == ["a.txt"])
        index.setzen("b.pdf", text: nil, stand: Dateistand(geaendert: 1, groesse: 900), zuGross: true)
        #expect(index.stand()["b.pdf"] == Indexeintrag(stand: Dateistand(geaendert: 1, groesse: 900), zuGross: true))
        #expect(index.stand()["a.txt"]?.stand.geaendert == 2 && index.stand().count == 2)
        index.entfernen("a.txt")
        #expect(index.suchen("birne").isEmpty && index.stand().count == 1)
        // Ein riesiger Text: gefunden wird er, die Fundstelle bleibt klein.
        let lang = String(repeating: "Füllwort ", count: 400_000) + "Zitrone am Ende"
        index.setzen("c.log", text: "Kiwi vorn " + lang, stand: Dateistand(geaendert: 1, groesse: lang.utf8.count))
        let kiwi = index.suchen("kiwi")
        #expect(kiwi.map(\.pfad) == ["c.log"] && (kiwi.first?.stelle?.count ?? 0) < 200)
    }

    @Test func `S-082 Lesen nur, was wirklich im Ordner liegt: keine Verknüpfung, nie in den privaten Ordner`() throws {
        try schreiben("files/privat/geheim.txt", Data("geheim".utf8))
        try schreiben("files/offen.txt", Data("offen".utf8))
        let link = ordner.appendingPathComponent("files/link.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: ordner.appendingPathComponent("files/privat/geheim.txt"))
        let ordnerLink = ordner.appendingPathComponent("files/umweg")
        try FileManager.default.createSymbolicLink(at: ordnerLink, withDestinationURL: ordner.appendingPathComponent("files/privat"))
        #expect(Dateiregeln.sicher("files/offen.txt", ordner: ordner))
        #expect(!Dateiregeln.sicher("files/link.txt", ordner: ordner))
        #expect(!Dateiregeln.sicher("files/umweg/geheim.txt", ordner: ordner))
        #expect(!Dateiregeln.sicher("files/privat/geheim.txt", ordner: ordner))
        #expect(!Dateiregeln.sicher("../draussen.txt", ordner: ordner))
        #expect(!Dateiregeln.sicher("files/offen.txt", ordner: ordner, ausnahmen: ["files"]))
    }
}
