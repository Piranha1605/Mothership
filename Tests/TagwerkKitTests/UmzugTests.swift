import Foundation
import Testing
@testable import TagwerkKit

/// S-042: Was Mothership gespeichert hat, zieht zu Mothership um.
struct UmzugTests {
    func ordner(_ name: String) throws -> URL {
        let o = FileManager.default.temporaryDirectory.appendingPathComponent("Umzug-\(UUID().uuidString)/\(name)")
        try FileManager.default.createDirectory(at: o, withIntermediateDirectories: true)
        return o
    }

    @Test func `S-042 der Ordner zieht ganz um, ohne etwas am Ziel zu überschreiben`() throws {
        let alt = try ordner("alt"), neu = try ordner("neu")
        try FileManager.default.createDirectory(at: alt.appendingPathComponent("Notizen/a.rtfd"), withIntermediateDirectories: true)
        try Data("A".utf8).write(to: alt.appendingPathComponent("Notizen/a.rtfd/TXT.rtf"))
        try Data("alt".utf8).write(to: alt.appendingPathComponent("wetter.json"))
        try Data("neu".utf8).write(to: neu.appendingPathComponent("wetter.json"))
        let zahl = try Umzug.ordnerUebernehmen(von: alt, nach: neu)
        #expect(zahl == 1)
        #expect(FileManager.default.fileExists(atPath: neu.appendingPathComponent("Notizen/a.rtfd/TXT.rtf").path))
        #expect(try String(contentsOf: neu.appendingPathComponent("wetter.json"), encoding: .utf8) == "neu")
        #expect(FileManager.default.fileExists(atPath: alt.appendingPathComponent("Notizen/a.rtfd/TXT.rtf").path))
    }

    @Test func `S-042 ein halber Umzug wird beim nächsten Mal fertig, ohne Reste`() throws {
        let alt = try ordner("alt"), neu = try ordner("neu")
        for n in ["a", "b"] { try Data(n.utf8).write(to: alt.appendingPathComponent("\(n).txt")) }
        // Ein abgebrochener Lauf hinterlässt eine halbe Kopie unter dem Arbeitsnamen.
        try Data("halb".utf8).write(to: neu.appendingPathComponent(".umzug-b.txt"))
        try FileManager.default.copyItem(at: alt.appendingPathComponent("a.txt"), to: neu.appendingPathComponent("a.txt"))
        #expect(try Umzug.ordnerUebernehmen(von: alt, nach: neu) == 1)
        let namen = try FileManager.default.contentsOfDirectory(atPath: neu.path).sorted()
        #expect(namen == ["a.txt", "b.txt"])
        #expect(try Umzug.ordnerUebernehmen(von: alt, nach: neu) == 0)
    }

    @Test func `S-042 fehlt der alte Ordner, zieht nichts um`() throws {
        let neu = try ordner("neu")
        #expect(try Umzug.ordnerUebernehmen(von: neu.appendingPathComponent("gibtsnicht"), nach: neu) == 0)
    }

    @Test func `S-042 Einstellungen ziehen um, vorhandene bleiben`() throws {
        let ziel = Einstellungsspeicher()
        ziel.set("neu", forKey: "start.page")
        let alt: [String: Any] = ["start.page": "kalender", "agenten.liste": Data([1, 2]), "mail.postfach": "x",
                                  "NSWindow Frame main": "1 2 3 4"]
        let zahl = Umzug.einstellungenUebernehmen(alt, nach: ziel)
        #expect(zahl == 3)
        #expect(ziel.object(forKey: "start.page") as? String == "neu")
        #expect(ziel.object(forKey: "agenten.liste") as? Data == Data([1, 2]) && ziel.object(forKey: "NSWindow Frame main") as? String == "1 2 3 4")
    }
}

/// S-042, aus der Prüfung: ein Wiederholen nach verweigertem Zugriff bringt alles nach, auch in vorhandene Ordner.
struct UmzugNachholenTests {
    func ordner(_ name: String) throws -> URL {
        let o = FileManager.default.temporaryDirectory.appendingPathComponent("Umzug-\(UUID().uuidString)/\(name)")
        try FileManager.default.createDirectory(at: o, withIntermediateDirectories: true)
        return o
    }

    @Test func `S-042 Notizen kommen auch in einen schon angelegten Notizen-Ordner, Pakete als Ganzes`() throws {
        let alt = try ordner("alt"), neu = try ordner("neu")
        let fm = FileManager.default
        try fm.createDirectory(at: alt.appendingPathComponent("Notizen/a.rtfd"), withIntermediateDirectories: true)
        try Data("A".utf8).write(to: alt.appendingPathComponent("Notizen/a.rtfd/TXT.rtf"))
        try Data("[]".utf8).write(to: alt.appendingPathComponent("Notizen/notizen.json"))
        // Mothership hat beim verweigerten Start schon einen leeren Ordner mit eigenem Verzeichnis angelegt.
        try fm.createDirectory(at: neu.appendingPathComponent("Notizen/b.rtfd"), withIntermediateDirectories: true)
        try Data("[1]".utf8).write(to: neu.appendingPathComponent("Notizen/notizen.json"))
        #expect(try Umzug.ordnerUebernehmen(von: alt, nach: neu) == 1)
        #expect(fm.fileExists(atPath: neu.appendingPathComponent("Notizen/a.rtfd/TXT.rtf").path))
        #expect(try String(contentsOf: neu.appendingPathComponent("Notizen/notizen.json"), encoding: .utf8) == "[1]")
    }

    @Test func `S-042 beim Nachholen gewinnen die Einstellungen von Tagwerk, Fenster bleiben`() throws {
        let ziel = Einstellungsspeicher()
        ziel.set(Data([9]), forKey: "agenten.liste")
        ziel.set("1 1 1 1", forKey: "NSWindow Frame main")
        Umzug.einstellungenUebernehmen(["agenten.liste": Data([1]), "NSWindow Frame main": "2 2 2 2"], nach: ziel, ersetzen: true)
        #expect(ziel.object(forKey: "agenten.liste") as? Data == Data([1]) && ziel.object(forKey: "NSWindow Frame main") as? String == "1 1 1 1")
    }
}
