import Foundation

/// S-077: Lesezeichen im Wiki: angeheftete Seiten in eigener Reihenfolge, je Wiki-Ordner in Motherships Datenordner
/// (nie im Wiki, damit Syncthing sie nicht verteilt).
public enum Wikilesezeichen {
    /// Anheften oder lösen; neue kommen ans Ende.
    public static func umschalten(_ liste: [String], _ pfad: String) -> [String] {
        liste.contains(pfad) ? liste.filter { $0 != pfad } : liste + [pfad]
    }

    /// Neue Reihenfolge nach dem Ziehen (wie `List.onMove`: `ziel` ist der Platz vor dem Eintrag mit diesem Index).
    public static func verschieben(_ liste: [String], von quelle: IndexSet, nach ziel: Int) -> [String] {
        let bewegt = quelle.sorted().map { liste[$0] }
        var rest = liste.enumerated().filter { !quelle.contains($0.offset) }.map(\.element)
        let einfuegen = ziel - quelle.filter { $0 < ziel }.count
        rest.insert(contentsOf: bewegt, at: min(max(einfuegen, 0), rest.count))
        return rest
    }

    /// Nach Umbenennen oder Verschieben: dasselbe Lesezeichen mit neuem Pfad.
    public static func umziehen(_ liste: [String], _ umzuege: [String: String]) -> [String] {
        liste.map { umzuege[$0] ?? $0 }
    }

    /// Nur Seiten, die es gibt (eine gelöschte Seite verschwindet; ⌘Z bringt sie mit ihrem Lesezeichen zurück).
    public static func sichtbar(_ liste: [String], seiten: Set<String>) -> [String] {
        liste.filter { seiten.contains($0) }
    }

    public static func laden(fuer wiki: String, aus datei: URL) -> [String] {
        alle(datei)[wiki] ?? []
    }

    public static func sichern(_ liste: [String], fuer wiki: String, in datei: URL) throws {
        var alle = alle(datei)
        alle[wiki] = liste.isEmpty ? nil : liste
        try FileManager.default.createDirectory(at: datei.deletingLastPathComponent(), withIntermediateDirectories: true)
        let kodierer = JSONEncoder()
        kodierer.outputFormatting = [.prettyPrinted, .sortedKeys]
        try kodierer.encode(alle).write(to: datei, options: .atomic)
    }

    private static func alle(_ datei: URL) -> [String: [String]] {
        (try? Data(contentsOf: datei)).flatMap { try? JSONDecoder().decode([String: [String]].self, from: $0) } ?? [:]
    }
}
