import AppKit
import Foundation
import Testing
@testable import TagwerkKit

@MainActor
@Suite("S-021 Notizsicherung")
struct NotizsicherungTests {
    func ordner(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Mothership-Sicherung-\(name)-\(UUID().uuidString)")
    }

    @Test("S-021 Sichern und Wiederherstellen ergibt dieselben Notizen")
    func rundreise() throws {
        let ort = ordner("ablage"), paket = ordner("ziel").appendingPathComponent("Notizen.tagwerknotizen")
        defer { try? FileManager.default.removeItem(at: ort); try? FileManager.default.removeItem(at: paket.deletingLastPathComponent()) }
        let ablage = try Notizablage(ordner: ort)
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        var ids: [UUID] = []
        for (i, inhalt) in ["Einkauf\nBrot", "Ideen\nKaffee", "Plan\nMontag"].enumerated() {
            let info = try ablage.neu(jetzt: t0)
            let text = NSMutableAttributedString(string: inhalt, attributes: [.font: Absatzstil.text.schrift])
            Textformat.stil(text, NSRange(location: 0, length: 0), .titel)
            try ablage.sichern(info.id, text, jetzt: t0.addingTimeInterval(Double(i)))
            ids.append(info.id)
        }
        let vorher = ablage.liste
        let texteVorher = try ids.map { try ablage.laden($0).string }
        try FileManager.default.createDirectory(at: paket.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Notizsicherung.sichern(ablage, nach: paket)
        // Die Notizen liegen unter ihrem Titel im Paket und lassen sich ohne Mothership öffnen.
        let dateien = try FileManager.default.contentsOfDirectory(atPath: paket.path).sorted()
        #expect(dateien == ["Einkauf.rtfd", "Ideen.rtfd", "Plan.rtfd", "notizen.json"])

        // Danach: eine Notiz gelöscht, eine geändert (neuer als die Sicherung), eine unverändert.
        _ = try ablage.loeschen(ids[0])
        try ablage.sichern(ids[1], NSAttributedString(string: "Ideen\nNeuer Stand"), jetzt: t0.addingTimeInterval(100))
        #expect(try Notizsicherung.vorschau(paket, fuer: ablage) == Wiederherstellung(neu: 1, ersetzt: 0, gleich: 2))
        let ergebnis = try Notizsicherung.wiederherstellen(paket, in: ablage)
        #expect(ergebnis == Wiederherstellung(neu: 1, ersetzt: 0, gleich: 2))
        #expect(Set(ablage.liste.map(\.id)) == Set(vorher.map(\.id)))
        #expect(try ablage.laden(ids[0]).string == texteVorher[0])
        // Die neuere Fassung in Mothership bleibt.
        #expect(try ablage.laden(ids[1]).string == "Ideen\nNeuer Stand")
        #expect((try ablage.laden(ids[0]).attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize == 26)

        // In eine leere Ablage, wie auf einem neuen Mac: alles kommt zurück, wie es war.
        let neu = try Notizablage(ordner: ordner("neu"))
        defer { try? FileManager.default.removeItem(at: neu.ordner) }
        try Notizsicherung.wiederherstellen(paket, in: neu)
        #expect(neu.liste.map(\.titel) == vorher.map(\.titel))
        #expect(try ids.map { try neu.laden($0).string } == texteVorher)
    }

    @Test("S-021 Eine neuere Fassung aus der Sicherung ersetzt die ältere; die ältere kommt in den Papierkorb")
    func neuereFassung() throws {
        let ort = ordner("ablage"), paket = ordner("ziel")
        defer { try? FileManager.default.removeItem(at: ort); try? FileManager.default.removeItem(at: paket) }
        let ablage = try Notizablage(ordner: ort)
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let info = try ablage.neu(jetzt: t0)
        try ablage.sichern(info.id, NSAttributedString(string: "Plan\nAlt"), jetzt: t0)
        try Notizsicherung.sichern(ablage, nach: paket)
        // Eine zweite Ablage mit derselben Notiz in neuerer Fassung sichert ihrerseits; die erste holt sie.
        let zweite = try Notizablage(ordner: ordner("zweite"))
        defer { try? FileManager.default.removeItem(at: zweite.ordner) }
        try Notizsicherung.wiederherstellen(paket, in: zweite)
        try zweite.sichern(info.id, NSAttributedString(string: "Plan\nNeu"), jetzt: t0.addingTimeInterval(60))
        let paket2 = ordner("ziel2")
        defer { try? FileManager.default.removeItem(at: paket2) }
        try Notizsicherung.sichern(zweite, nach: paket2)
        #expect(try Notizsicherung.wiederherstellen(paket2, in: ablage) == Wiederherstellung(neu: 0, ersetzt: 1, gleich: 0))
        #expect(try ablage.laden(info.id).string == "Plan\nNeu")
        let korb = try FileManager.default.contentsOfDirectory(atPath: ort.appendingPathComponent("Papierkorb").path)
        #expect(korb.count == 1)
        #expect(throws: SicherungsFehler.keineSicherung) { try Notizsicherung.vorschau(ort.appendingPathComponent("gibtsnicht"), fuer: ablage) }
    }

    @Test("S-021 Die Frage und das Ergebnis sagen in Worten, was passiert")
    func worte() {
        #expect(Wiederherstellung(neu: 3, ersetzt: 1, gleich: 0).frage
                == "Aus der Sicherung kommen 3 Notizen dazu, 1 wird durch eine neuere Fassung ersetzt. Deine übrigen Notizen bleiben.")
        #expect(Wiederherstellung(neu: 1, ersetzt: 0, gleich: 4).frage == "Aus der Sicherung kommt 1 Notiz dazu. Deine übrigen Notizen bleiben.")
        #expect(Wiederherstellung(neu: 0, ersetzt: 1, gleich: 0).frage
                == "Aus der Sicherung wird 1 Notiz durch eine neuere Fassung ersetzt. Deine übrigen Notizen bleiben.")
        #expect(Wiederherstellung(neu: 3, ersetzt: 1, gleich: 0).ergebnis == "3 Notizen hinzugefügt, 1 ersetzt.")
        #expect(Wiederherstellung(neu: 0, ersetzt: 0, gleich: 2).ergebnis == "Alle Notizen aus der Sicherung sind schon da.")
    }

    @Test("S-021 Dateinamen im Paket: sicher, eindeutig, nie ein Weg hinaus")
    func dateinamen() {
        var vergeben: Set<String> = []
        #expect(Notizsicherung.dateiname("Plan/Woche: 1", vergeben: &vergeben) == "Plan-Woche- 1.rtfd")
        #expect(Notizsicherung.dateiname("..", vergeben: &vergeben) == "Notiz...rtfd")
        #expect(Notizsicherung.dateiname("Café", vergeben: &vergeben) == "Café.rtfd")
        // Dieselbe Schreibung in anderer Zerlegung (e + Akzent) und in Großbuchstaben gilt als gleich.
        #expect(Notizsicherung.dateiname("Cafe\u{0301}", vergeben: &vergeben) == "Café 2.rtfd")
        #expect(Notizsicherung.dateiname("CAFÉ", vergeben: &vergeben) == "CAFÉ 3.rtfd")
        #expect(Notizsicherung.dateiname(String(repeating: "😀", count: 100), vergeben: &vergeben).utf8.count <= 205)
        #expect(!Notizsicherung.gueltig("../Fremd.rtfd") && !Notizsicherung.gueltig(".versteckt.rtfd") && Notizsicherung.gueltig("Plan.rtfd"))
    }
}
