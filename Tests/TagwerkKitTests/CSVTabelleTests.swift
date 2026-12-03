import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-106 CSV-Tabelle")
struct CSVTabelleTests {
    @Test func `S-106 Komma, Anführungszeichen mit "" und Zeilenumbruch im Feld`() throws {
        let text = "Name,Notiz,Preis\r\n\"Müller, Anna\",\"sagt \"\"hallo\"\"\",3.50\r\nBen,\"zwei\r\nZeilen\",12\r\n"
        let tabelle = try CSVTabelle(daten: Data(text.utf8))
        #expect(tabelle.trennzeichen == "," && tabelle.zeilenende == "\r\n" && tabelle.endeMitUmbruch)
        #expect(tabelle.zeilen == [["Name", "Notiz", "Preis"], ["Müller, Anna", "sagt \"hallo\"", "3.50"], ["Ben", "zwei\r\nZeilen", "12"]])
        #expect(tabelle.spaltenname(1) == "Notiz" && tabelle.erste == 1)
    }

    @Test func `S-106 ohne Änderung Byte für Byte gleich, in jedem Zeichensatz`() throws {
        let semikolon = "Artikel;Menge;Preis\nÄpfel;3;1,20\n\"Birnen; reif\";10;0,80"
        let fälle: [Data] = [
            Data(semikolon.utf8),
            Data([0xEF, 0xBB, 0xBF]) + Data(semikolon.utf8),
            semikolon.data(using: .windowsCP1252)!,
            semikolon.data(using: .utf16)!,
            Data("a\tb\rc\td\r".utf8),
        ]
        for daten in fälle {
            let tabelle = try CSVTabelle(daten: daten)
            #expect(!tabelle.geaendert)
            #expect(try tabelle.daten() == daten)
        }
        let latin = try CSVTabelle(daten: semikolon.data(using: .windowsCP1252)!)
        #expect(latin.kodierung == .windowsCP1252 && latin.trennzeichen == ";" && latin.wert(1, 0) == "Äpfel")
        #expect(try CSVTabelle(daten: Data("a\tb\rc\td\r".utf8)).trennzeichen == "\t")
    }

    @Test func `S-106 ändern behält Trennzeichen, Zeichensatz und Zeilenende; zurück auf den alten Wert ist wieder unverändert`() throws {
        let alt = "Artikel;Menge\r\nÄpfel;3\r\n".data(using: .windowsCP1252)!
        var tabelle = try CSVTabelle(daten: alt)
        tabelle.setzen(1, 1, "4")
        tabelle.setzen(1, 3, "neu; mit Semikolon")
        #expect(tabelle.geaendert)
        let neu = try tabelle.daten()
        #expect(String(data: neu, encoding: .windowsCP1252) == "Artikel;Menge\r\nÄpfel;4;;\"neu; mit Semikolon\"\r\n")
        var zurueck = try CSVTabelle(daten: alt)
        zurueck.setzen(1, 1, "4")
        zurueck.setzen(1, 1, "3")
        #expect(try !zurueck.geaendert && zurueck.daten() == alt)
    }

    @Test func `S-106 Zeilen einfügen und löschen; löschen gibt zurück, was ⌘Z braucht`() throws {
        var tabelle = try CSVTabelle(daten: Data("A,B\n1,2\n3,4\n".utf8))
        let neu = tabelle.zeileEinfuegen()
        #expect(neu == 3 && tabelle.zeilen[3] == ["", ""])
        // Vor die Kopfzeile kommt keine Zeile.
        #expect(tabelle.zeileEinfuegen(bei: 0) == 1)
        let weg = tabelle.zeilenLoeschen([1, 2])
        #expect(weg.map(\.index) == [1, 2] && weg[1].zeile == ["1", "2"])
        #expect(tabelle.zeilen == [["A", "B"], ["3", "4"], ["", ""]])
        for (index, zeile) in weg { tabelle.zeileEinsetzen(zeile, bei: index) }
        #expect(tabelle.zeilen[1] == ["", ""] && tabelle.zeilen[2] == ["1", "2"])
    }

    @Test func `S-106 sortieren: Zahlen als Zahlen (auch mit Dezimalkomma), Text wie im Finder, leere zuletzt; die Datei bleibt`() throws {
        let tabelle = try CSVTabelle(daten: Data("Name;Preis\nDatei 10;1.200,50\nDatei 2;9,5\n;\nändern;20\n".utf8))
        #expect(tabelle.reihenfolge(nach: 1) == [2, 4, 1, 3])
        #expect(tabelle.reihenfolge(nach: 1, aufsteigend: false) == [1, 4, 2, 3])
        #expect(tabelle.reihenfolge(nach: 0) == [4, 2, 1, 3])
        #expect(!tabelle.geaendert)
        #expect(CSVTabelle.buchstaben(0) == "A" && CSVTabelle.buchstaben(25) == "Z" && CSVTabelle.buchstaben(27) == "AB")
    }

    @Test func `S-106 ein Datum ist keine Zahl und sortiert nach Datum (auch 2026-11-03)`() throws {
        #expect(!CSVTabelle.istZahl("20.11.2026", trenner: ";") && !CSVTabelle.istZahl("2026-11-03", trenner: ","))
        #expect(CSVTabelle.istZahl("1.234,50", trenner: ";") && CSVTabelle.istZahl("-7,85", trenner: ";") && CSVTabelle.istZahl("1,234.5", trenner: ","))
        #expect(!CSVTabelle.istZahl("1.2.3", trenner: ",") && !CSVTabelle.istZahl("+", trenner: ","))
        let tabelle = try CSVTabelle(daten: Data("Datum;Wert\n20.11.2026;a\n3.12.2025;b\n05.11.2026;c\n".utf8))
        #expect(tabelle.reihenfolge(nach: 0) == [2, 3, 1])
        let iso = try CSVTabelle(daten: Data("Date,Value\n2026-11-20,a\n2025-12-03,b\n".utf8))
        #expect(iso.reihenfolge(nach: 0) == [2, 1])
    }

    @Test func `S-106 Ziffern anderer Schriften: kein Absturz beim Sortieren`() throws {
        let tabelle = try CSVTabelle(daten: Data("Datum;Wert\n１２.０３.２０２６;a\n٣.١٢.٢٠٢٥;b\n01.01.2026;c\n".utf8))
        #expect(CSVTabelle.datum("１２.０３.２０２６") == nil && CSVTabelle.datum("01.01.2026") == 20260101)
        #expect(tabelle.reihenfolge(nach: 0).count == 3)
    }

    @Test func `S-106 eine leere Datei: die erste neue Zeile ist zu sehen (keine Kopfzeile)`() throws {
        var tabelle = try CSVTabelle(daten: Data())
        #expect(tabelle.zeilen.isEmpty && !tabelle.kopfzeile)
        let neu = tabelle.zeileEinfuegen()
        #expect(neu == 0 && tabelle.erste == 0 && tabelle.reihenfolge(nach: 0) == [0])
    }

    @Test func `S-106 eine Binärdatei ist keine Tabelle`() {
        #expect(throws: CSVTabelle.Fehler.unlesbar) { try CSVTabelle(daten: Data([0x00, 0xFF, 0x00, 0xD8, 0x00])) }
    }
}
