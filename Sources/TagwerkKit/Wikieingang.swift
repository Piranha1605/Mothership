import Foundation

// S-085: der Eingang des Wikis (`raw/`). Neu ist eine Rohdatei, die keine Wiki-Seite nennt: ihren Pfad in Backticks im
// Text (wie das Prüfskript des Wikis), in `sources:` der Kopfzeile oder als Link. Bilder unter `raw/assets/` gehören zu
// Seiten und zählen nicht. Pfade zählen ohne `./` oder `/` davor und ohne Groß und klein (die Platte des Mac unterscheidet
// sie nicht).

public enum Wikieingang {
    /// Die Rohdateien, die noch keine Wiki-Seite nennt, nach Pfad sortiert.
    /// Feintuning 2: `angebunden` sind Ordner außerhalb von `wiki/`, die im Graphen ans Wiki angebunden wurden; ihre Dateien
    /// zählen wie Rohdateien.
    public static func neueQuellen(_ wiki: Wiki, angebunden: [String] = []) -> [String] {
        let roh = wiki.dateien.filter { istQuelle($0, angebunden: angebunden) }
        guard !roh.isEmpty else { return [] }
        var genannt = Set<String>()
        for pfad in wiki.seiten {
            guard let text = wiki.texte[pfad] else { continue }
            genannt.formUnion((Kopfzeile.lesen(text)?.quellen ?? []).map(normal))
            genannt.formUnion(inBackticks(text, angebunden: angebunden))
            genannt.formUnion(inLinks(text, seite: pfad, angebunden: angebunden))
        }
        return roh.filter { !genannt.contains(normal($0)) }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Eine Datei des Eingangs: unter `raw/`, nicht unter `raw/assets/`, keine Konfliktfassung von Syncthing, nichts
    /// Verstecktes und kein Steuerzeichen im Namen.
    public static func istQuelle(_ pfad: String, angebunden: [String] = []) -> Bool {
        ((istRoh(pfad) && !pfad.lowercased().hasPrefix("raw/assets/")) || istAngebunden(pfad, angebunden))
            && !Syncthing.istKonfliktfassung(pfad)
            && !pfad.split(separator: "/").contains { $0.hasPrefix(".") }
            && !pfad.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    /// Feintuning 2: liegt in einem angebundenen Ordner (nie unter `wiki/` oder `files/`).
    public static func istAngebunden(_ pfad: String, _ ordner: [String]) -> Bool {
        let p = normal(pfad)
        guard !p.hasPrefix("wiki/"), !p.hasPrefix("files/") else { return false }
        return ordner.contains { o in let n = normal(o); return !n.isEmpty && p.hasPrefix(n + "/") }
    }

    /// Ein Ordner lässt sich anbinden: nicht die Wurzel, nicht `wiki/` (das ist schon das Wiki), nicht `raw/` (schon der
    /// Eingang), nicht `files/`.
    public static func anbindbar(_ ordner: String) -> Bool {
        let n = normal(ordner)
        return !n.isEmpty && !["wiki", "raw", "files"].contains(where: { n == $0 || n.hasPrefix($0 + "/") })
    }

    /// Liegt unter `raw/` (Groß und klein gleich).
    public static func istRoh(_ pfad: String) -> Bool { pfad.lowercased().hasPrefix("raw/") }

    /// Ein Pfad zum Vergleichen: ohne `./` oder `/` davor, klein, Umlaute in einer Form.
    static func normal(_ pfad: String) -> String {
        var p = Substring(pfad.trimmingCharacters(in: .whitespaces))
        while p.hasPrefix("./") { p = p.dropFirst(2) }
        while p.hasPrefix("/") { p = p.dropFirst() }
        return String(p).precomposedStringWithCanonicalMapping.lowercased()
    }

    /// Pfade unter `raw/` in einfachen Backticks auf einer Zeile (`raw/x.md`), schon zum Vergleichen aufbereitet.
    static func inBackticks(_ text: String, angebunden: [String] = []) -> Set<String> {
        var pfade = Set<String>()
        text.enumerateLines { zeile, _ in
            guard zeile.contains("`") else { return }
            let teile = zeile.split(separator: "`", omittingEmptySubsequences: false)
            // Innen liegen die Teile 1, 3, 5 …, solange danach noch ein Backtick kommt.
            for i in stride(from: 1, to: teile.count - 1, by: 2) {
                let p = normal(String(teile[i]))
                if p.hasPrefix("raw/") || istAngebunden(p, angebunden) { pfade.insert(p) }
            }
        }
        return pfade
    }

    /// Pfade unter `raw/` als Wikilink (`[[raw/x.md]]`) oder Markdown-Link (`[Text](../../raw/x.pdf)`, relativ zur Seite).
    static func inLinks(_ text: String, seite: String, angebunden: [String] = []) -> Set<String> {
        var pfade = Set<String>()
        func zaehlt(_ p: String) -> Bool { p.hasPrefix("raw/") || istAngebunden(p, angebunden) }
        for link in Verlinkung.finden(text) {
            let p = normal(link.ziel)
            if zaehlt(p) { pfade.insert(p) }
        }
        let klein = text.lowercased()
        guard klein.contains("raw/") || angebunden.contains(where: { klein.contains(normal($0) + "/") }) else { return pfade }
        let ns = text as NSString
        let ordner = (seite as NSString).deletingLastPathComponent
        for treffer in markdownLink.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let ziel = ns.substring(with: treffer.range(at: 1))
            guard !ziel.contains(":") else { continue }
            let roh = ziel.removingPercentEncoding ?? ziel
            let voll = roh.hasPrefix("/") ? roh : ordner + "/" + roh
            let p = normal(URL(fileURLWithPath: "/" + voll).standardizedFileURL.path)
            if zaehlt(p) { pfade.insert(p) }
        }
        return pfade
    }

    private static let markdownLink = try! NSRegularExpression(pattern: #"\]\(<?([^)\s>]+)>?(?:\s+"[^"]*")?\)"#)

    /// Der Titel für die Quellseite: die erste Überschrift der Rohdatei (nicht in Code), sonst ihr Name ohne Endung.
    /// Liest höchstens die ersten 200 Zeilen.
    public static func titel(pfad: String, text: String?) -> String {
        var gefunden: String?
        if let text {
            var imCode = false, zeilen = 0
            text.enumerateLines { zeile, stopp in
                zeilen += 1
                if zeilen > 200 { stopp = true; return }
                let z = zeile.trimmingCharacters(in: .whitespacesAndNewlines)
                if z.hasPrefix("```") || z.hasPrefix("~~~") { imCode.toggle(); return }
                guard !imCode, z.hasPrefix("# ") else { return }
                let t = z.dropFirst(2).trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { gefunden = t; stopp = true }
            }
        }
        return gefunden ?? ((pfad as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    /// Der Text, mit dem eine Quellseite ihre Rohdatei nennt (so findet das Prüfskript sie).
    public static func quellenText(pfad: String) -> String { "Quelle: `\(pfad)`\n" }

    /// Der Eintrag für `sources:` der Kopfzeile, in doppelten Anführungszeichen (YAML).
    public static func quellenEintrag(_ pfad: String) -> String {
        "\"" + pfad.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
