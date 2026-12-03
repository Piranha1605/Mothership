import Foundation
import TagwerkKit

/// S-088: ein von Hand gebauter Vorschlag für das Test-Wiki, wie ihn später das Einarbeiten einer Quelle ablegt:
/// eine neue Seite, ein Satz mehr auf einer bestehenden Seite, eine Zeile im Inhaltsverzeichnis und eine im Log.
extension TestDaten {
    static func wikiVorschlag(_ wiki: WikiModell) -> Wikivorschlag? {
        guard let ordner = wiki.ordner else { return nil }
        func lesen(_ pfad: String) -> String? { try? String(contentsOf: ordner.appendingPathComponent(pfad), encoding: .utf8) }
        guard let seite = wiki.wiki?.dateien.first(where: { $0.hasPrefix("wiki/systeme/") && $0.hasSuffix(".md") }),
              let seitenText = lesen(seite), let index = lesen("index.md") else { return nil }
        let titel = e("Glasfaser im Haus", "Fiber in the House")
        let name = "glasfaser-im-haus"
        let neu = Wikiseite.neu(titel: titel, art: .concept, ordner: "systeme", datum: "2026-12-02", text: e(
            "# Glasfaser im Haus\n\nDer Anschluss kommt im Keller an und geht über den Router im Flur ins Haus.\n\n## Quelle\n\n- `raw/artikel-glasfaser.md`\n",
            "# Fiber in the House\n\nThe line arrives in the basement and reaches the house through the router in the hallway.\n\n## Source\n\n- `raw/artikel-glasfaser.md`\n"))
        let ergaenzt = (seitenText.hasSuffix("\n") ? seitenText : seitenText + "\n")
            + e("\nSiehe auch [[\(name)]].\n", "\nSee also [[\(name)]].\n")
        let reihenfolge = [e("neXt", "neXt"), e("Systeme und Geräte", "Systems and Devices"), e("Vorlagen", "Templates")]
        let neuerIndex = Inhaltsverzeichnis.einfuegen(Inhaltsverzeichnis.zeile(name: name, satz: titel),
                                                      abschnitt: e("Systeme und Geräte", "Systems and Devices"), in: index, reihenfolge: reihenfolge)
        return Wikivorschlag(
            titel: e("Quelle „Glasfaser im Haus“ eingearbeitet", "Source “Fiber in the House” added"),
            warum: e("Der Artikel im Eingang beschreibt den Glasfaseranschluss; dazu passt eine eigene Seite, verlinkt vom Router.",
                     "The article in the inbox describes the fiber line; it fits a page of its own, linked from the router."),
            aenderungen: [
                .init(pfad: "wiki/systeme/\(name).md", vorher: nil, nachher: neu),
                .init(pfad: seite, vorher: seitenText, nachher: ergaenzt),
                .init(pfad: "index.md", vorher: index, nachher: neuerIndex),
            ],
            log: "## [2026-12-02] ingest | \(titel)")
    }
}
