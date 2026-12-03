import AppKit
import Foundation
import Testing
@testable import TagwerkKit

@MainActor
@Suite("S-040 eigener Name einer Notiz")
struct NotiznameTests {
    func ordner(_ name: String = "ablage") -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Mothership-Notizname-\(UUID().uuidString)/\(name)")
    }

    @Test func `S-040 ein eigener Name schlägt die erste Zeile, auch nach dem Weiterschreiben`() throws {
        let ablage = try Notizablage(ordner: ordner())
        let info = try ablage.neu()
        try ablage.sichern(info.id, NSAttributedString(string: "Planung\nAnforderungen"))
        let umbenannt = try ablage.umbenennen(info.id, "Ablauf Projekt")
        #expect(umbenannt.titel == "Ablauf Projekt" && umbenannt.eigenerName == "Ablauf Projekt")
        #expect(umbenannt.anfang.hasPrefix("Planung"))
        let weiter = try ablage.sichern(info.id, NSAttributedString(string: "Planung neu\nAnforderungen"))
        #expect(weiter.titel == "Ablauf Projekt")
    }

    @Test func `S-040 ein leerer Name macht wieder die erste Zeile zum Namen`() throws {
        let ablage = try Notizablage(ordner: ordner())
        let info = try ablage.neu()
        try ablage.sichern(info.id, NSAttributedString(string: "Planung\nAnforderungen"))
        try ablage.umbenennen(info.id, "Ablauf")
        let zurueck = try ablage.umbenennen(info.id, "   ")
        #expect(zurueck.titel == "Planung" && zurueck.eigenerName == nil && zurueck.anfang == "Anforderungen")
    }

    @Test func `S-040 eine Notiz nur mit Diagramm lässt sich benennen`() throws {
        let ablage = try Notizablage(ordner: ordner())
        let info = try ablage.neu()
        #expect(info.titel == Notizablage.ohneTitel)
        #expect(try ablage.umbenennen(info.id, "Software-Ablauf").titel == "Software-Ablauf")
    }

    @Test func `S-040 der Name überlebt Neustart, Sicherung und Wiederherstellen`() throws {
        let ort = ordner()
        let ablage = try Notizablage(ordner: ort)
        let info = try ablage.neu()
        try ablage.sichern(info.id, NSAttributedString(string: "Planung"))
        try ablage.umbenennen(info.id, "Ablauf")
        #expect(try Notizablage(ordner: ort).info(info.id)?.titel == "Ablauf")
        let paket = ort.deletingLastPathComponent().appendingPathComponent("Sicherung.tagwerknotizen")
        try Notizsicherung.sichern(ablage, nach: paket)
        let andere = try Notizablage(ordner: ordner("andere"))
        try Notizsicherung.wiederherstellen(paket, in: andere)
        #expect(andere.info(info.id)?.titel == "Ablauf" && andere.info(info.id)?.eigenerName == "Ablauf")
    }
}

@MainActor
@Suite("S-040 eigener Name steht auch in der Notizdatei")
struct NotiznameDateiTests {
    @Test func `S-040 ohne Verzeichnis baut die Ablage den Namen aus der Datei wieder auf`() throws {
        let ort = FileManager.default.temporaryDirectory.appendingPathComponent("Mothership-Notizname-\(UUID().uuidString)")
        let ablage = try Notizablage(ordner: ort)
        let info = try ablage.neu()
        try ablage.sichern(info.id, NSAttributedString(string: "Planung\nAnforderungen"))
        try ablage.umbenennen(info.id, "Ablauf")
        try ablage.sichern(info.id, NSAttributedString(string: "Planung\nAnforderungen und Design"))
        try FileManager.default.removeItem(at: ort.appendingPathComponent("notizen.json"))
        let neu = try Notizablage(ordner: ort)
        #expect(neu.info(info.id)?.titel == "Ablauf" && neu.info(info.id)?.eigenerName == "Ablauf")
    }

    @Test func `S-040 Umbenennen zählt als Änderung, damit eine Sicherung den Namen zurückbringt`() throws {
        let ort = FileManager.default.temporaryDirectory.appendingPathComponent("Mothership-Notizname-\(UUID().uuidString)")
        let ablage = try Notizablage(ordner: ort.appendingPathComponent("a"))
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let info = try ablage.neu(jetzt: t0)
        try ablage.sichern(info.id, NSAttributedString(string: "Planung"), jetzt: t0)
        try ablage.umbenennen(info.id, "Ablauf", jetzt: t0.addingTimeInterval(60))
        #expect(ablage.info(info.id)?.geaendert == t0.addingTimeInterval(60))
    }
}
