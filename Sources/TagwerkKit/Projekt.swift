import Foundation

/// Feintuning 12: ein neues Projekt, schlank wie am 2026-12-01 entschieden („a reicht erst mal“): Name und Ziel,
/// ein Ordner unter `files/projekte` im Wiki-Ordner und eine Wiki-Seite mit dem Überblick im Thema „Projekte“.
public enum Projekt {
    public static let thema = WikiThema(ordner: "projekte", titel: "Projekte")

    public struct Plan: Equatable, Sendable {
        /// Der Ordner für die Dateien des Projekts, relativ zum Wiki-Ordner.
        public let ordner: String
        public let seite: Wikineu.Plan
    }

    /// Nil ohne Namen.
    public static func plan(name: String, ziel: String, datum: String, wiki: Wiki, index: String) -> Plan? {
        let name = name.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        let ziel = ziel.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        let ordner = "files/projekte/\(Wikiname.aus(name))"
        var rumpf = ziel.isEmpty ? "" : "**\(String(localized: "Ziel")):** \(ziel)\n\n"
        rumpf += "## \(String(localized: "Ordner"))\n\n`\(ordner)`\n\n"
        rumpf += "## \(String(localized: "Nächste Schritte"))\n\n- [ ] \n\n"
        rumpf += "## \(String(localized: "Notizen"))\n\n"
        let satz = ziel.isEmpty ? String(localized: "Projekt \(name)") : ziel
        let seite = Wikineu.plan(titel: name, thema: thema, art: .concept, satz: satz, datum: datum, rumpf: rumpf, wiki: wiki, index: index)
        return Plan(ordner: ordner, seite: seite)
    }

    /// Ein kleines Skript, das Terminal ausführt: in den Ordner wechseln und Claude Code starten.
    public static func claudeSkript(ordner: String, claude: String) -> String {
        func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        return "#!/bin/zsh\ncd \(quote(ordner)) && exec \(quote(claude))\n"
    }
}
