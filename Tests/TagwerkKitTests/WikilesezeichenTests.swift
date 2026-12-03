import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-077 Lesezeichen")
struct WikilesezeichenTests {
    @Test func `S-077 anheften, lösen, umbenennen zieht mit, Reihenfolge, je Wiki-Ordner gespeichert`() throws {
        var liste = Wikilesezeichen.umschalten([], "wiki/a.md")
        liste = Wikilesezeichen.umschalten(liste, "wiki/b.md")
        liste = Wikilesezeichen.umschalten(liste, "wiki/c.md")
        #expect(liste == ["wiki/a.md", "wiki/b.md", "wiki/c.md"])
        #expect(Wikilesezeichen.umschalten(liste, "wiki/b.md") == ["wiki/a.md", "wiki/c.md"])
        // Ziehen: c ganz nach oben (wie List.onMove: Ziel ist der Platz vor dem Eintrag).
        #expect(Wikilesezeichen.verschieben(liste, von: IndexSet(integer: 2), nach: 0) == ["wiki/c.md", "wiki/a.md", "wiki/b.md"])
        #expect(Wikilesezeichen.verschieben(liste, von: IndexSet(integer: 0), nach: 3) == ["wiki/b.md", "wiki/c.md", "wiki/a.md"])
        // Umbenennen und Verschieben (S-073): das Lesezeichen bleibt an seinem Platz, mit neuem Pfad.
        #expect(Wikilesezeichen.umziehen(liste, ["wiki/b.md": "wiki/x/b2.md"]) == ["wiki/a.md", "wiki/x/b2.md", "wiki/c.md"])
        // Gezeigt werden nur Seiten, die es gibt.
        #expect(Wikilesezeichen.sichtbar(liste, seiten: ["wiki/a.md", "wiki/c.md"]) == ["wiki/a.md", "wiki/c.md"])

        // Je Wiki-Ordner, in einer Datei in Motherships Datenordner.
        let datei = FileManager.default.temporaryDirectory.appendingPathComponent("lesezeichen-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: datei) }
        try Wikilesezeichen.sichern(liste, fuer: "/Users/x/neXt", in: datei)
        try Wikilesezeichen.sichern(["wiki/z.md"], fuer: "/Users/x/anderes", in: datei)
        #expect(Wikilesezeichen.laden(fuer: "/Users/x/neXt", aus: datei) == liste)
        #expect(Wikilesezeichen.laden(fuer: "/Users/x/anderes", aus: datei) == ["wiki/z.md"])
        #expect(Wikilesezeichen.laden(fuer: "/Users/x/neu", aus: datei).isEmpty)
    }
}
