import AppKit
import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-026 Notizaufgaben") @MainActor
struct NotizaufgabenTests {
    let kal = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)
    var jetzt: Date { kal.date(from: DateComponents(year: 2026, month: 11, day: 27, hour: 8))! }

    /// „Einkauf“, zwei Häkchen (eins abgehakt), ein Listenpunkt und gewöhnlicher Text.
    func notiz() -> NSAttributedString {
        let text = NSMutableAttributedString(string: "Einkauf\nBrot\nMilch\nAngebot schreiben\nDas ist nur Text.\n")
        let ns = text.string as NSString
        _ = Textformat.liste(text, ns.range(of: "Angebot schreiben"), .punkte)
        _ = Textformat.liste(text, NSRange(location: ns.range(of: "Brot").location, length: 10), .haekchen, haekchenBild: Data([1]))
        // „Milch“ abhaken: das zweite Häkchen ersetzen.
        var zweites: NSRange?
        var zahl = 0
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { wert, r, _ in
            if wert is NSTextAttachment { zahl += 1; if zahl == 2 { zweites = r } }
        }
        if let zweites {
            text.replaceCharacters(in: zweites, with: NSAttributedString(attachment: Textformat.haekchen(an: true, bild: Data([1]))))
        }
        return text
    }

    @Test("S-026 Ohne KI werden offene Häkchen und Listenpunkte zu Aufgaben, abgehakte und Text nicht")
    func ohneKI() {
        #expect(Notizaufgaben.ohneKI(notiz()).map(\.titel) == ["Brot", "Angebot schreiben"])
        // Schon offene Aufgaben kommen nicht noch einmal.
        #expect(Notizaufgaben.ohneKI(notiz(), vorhanden: [Aufgabe(titel: "brot")]).map(\.titel) == ["Angebot schreiben"])
        // Eingerückter Text mit Tabs ist kein Listenpunkt; nummerierte Listen schon.
        let tabs = NSMutableAttributedString(string: "Titel\n\tA\tB\nEins\nZwei\n")
        _ = Textformat.liste(tabs, (tabs.string as NSString).range(of: "Eins\nZwei"), .nummern)
        #expect(Notizaufgaben.ohneKI(tabs).map(\.titel) == ["Eins", "Zwei"])
    }

    @Test("S-026 Die KI liest die Notiz als Text mit Häkchen und Listenpunkten, gekürzt auf die Grenze")
    func fuerKI() {
        let text = Notizaufgaben.fuerKI(notiz())
        #expect(text.contains("[ ] Brot") && text.contains("[x] Milch") && text.contains("- Angebot schreiben"))
        #expect(text.hasPrefix("Einkauf"))
        let lang = NSAttributedString(string: String(repeating: "Wort ", count: 5000))
        #expect(Notizaufgaben.fuerKI(lang).count <= Notizaufgaben.textGrenze && Notizaufgaben.gekuerzt(lang))
        #expect(!Notizaufgaben.gekuerzt(notiz()))
        // Gekürzt wird an einem Zeilenende, nie mitten in einer Zeile.
        let zeilen = NSAttributedString(string: (1...2000).map { "Zeile \($0)" }.joined(separator: "\n"))
        #expect(Notizaufgaben.fuerKI(zeilen).split(separator: "\n").last?.hasPrefix("Zeile ") == true
                && Notizaufgaben.fuerKI(zeilen).hasSuffix("\n") == false
                && zeilen.string.contains(Notizaufgaben.fuerKI(zeilen).split(separator: "\n").last! + "\n"))
    }

    @Test("S-026 Aus dem, was die KI liest, werden gültige Aufgaben: ohne Doppelte, ohne schon offene, höchstens die Grenze")
    func vorschlaege() {
        let gelesen = [
            Erkennung(art: "aufgabe", titel: "Angebot schicken", datum: "2026-12-04", dringlichkeit: "hoch"),
            Erkennung(art: "termin", titel: "Brot kaufen"),
            Erkennung(art: "aufgabe", titel: "angebot schicken "),
            Erkennung(art: "aufgabe", titel: "Rechnung prüfen"),
            Erkennung(art: "aufgabe", titel: "Alt", datum: "2026-11-01"),
            Erkennung(art: "aufgabe", titel: "Kaputt", datum: "irgendwann"),
            Erkennung(art: "aufgabe", titel: " "),
        ]
        let vorhanden = [Aufgabe(titel: "Rechnung prüfen"), Aufgabe(titel: "Brot kaufen", erledigt: true)]
        let aufgaben = Notizaufgaben.vorschlaege(aus: gelesen, vorhanden: vorhanden, jetzt: jetzt, kalender: kal)
        // Ein vergangenes oder unlesbares Datum macht aus einer Notiz trotzdem eine Aufgabe, nur ohne Datum.
        #expect(aufgaben.map(\.titel) == ["Angebot schicken", "Brot kaufen", "Alt", "Kaputt"])
        #expect(aufgaben[2].faellig == nil && aufgaben[3].faellig == nil)
        #expect(aufgaben.first?.dringlichkeit == .hoch && aufgaben.first?.faellig != nil)
        let viele = (1...40).map { Erkennung(art: "aufgabe", titel: "Punkt \($0)") }
        #expect(Notizaufgaben.vorschlaege(aus: viele, vorhanden: [], jetzt: jetzt, kalender: kal).count == Notizaufgaben.grenze)
    }
}
