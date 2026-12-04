import Foundation

/// S-087: Claude über das eigene Abo der Person, über das Programm Claude Code auf diesem Mac. Mothership ruft es ohne
/// Werkzeuge, ohne Einstellungen, ohne MCP und ohne gespeicherte Sitzung auf, in einem leeren Arbeitsordner; Schlüssel aus
/// der Umgebung fallen weg, damit das Abo zählt und nie ein API-Schlüssel.
public enum ClaudeAbo {
    /// Wohin Claude Code die Anfragen schickt (für Leuchte und Protokoll).
    public static let ziel = "api.anthropic.com"

    /// Die üblichen Orte von Claude Code, dazu die Ordner aus dem PATH. Kein fester Pfad eines bestimmten Mac.
    public static func orte(home: String, pfad: String?) -> [String] {
        var orte = ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.claude/local/claude"]
        for ordner in (pfad ?? "").split(separator: ":") where !ordner.isEmpty {
            let ort = String(ordner) + "/claude"
            if !orte.contains(ort) { orte.append(ort) }
        }
        return orte
    }

    /// Der erste Ort, an dem ein ausführbares Claude Code liegt; nil ohne.
    public static func finden(_ orte: [String], ausfuehrbar: (String) -> Bool) -> String? {
        orte.first(where: ausfuehrbar)
    }

    /// Was `claude auth status --json` über die Anmeldung sagt. Mothership liest nur diese zwei Felder.
    public struct Anmeldung: Equatable, Sendable {
        public var angemeldet: Bool
        /// Über das Abo (claude.ai), nicht über einen API-Schlüssel oder eine Cloud.
        public var ueberAbo: Bool
        public init(angemeldet: Bool, ueberAbo: Bool) { self.angemeldet = angemeldet; self.ueberAbo = ueberAbo }
    }

    public static func anmeldung(json: Data) -> Anmeldung? {
        struct Stand: Decodable { let loggedIn: Bool?; let authMethod: String? }
        // Claude Code schreibt manchmal Zeilen vor das JSON: das erste `{` bis zum letzten `}`.
        guard let text = String(data: json, encoding: .utf8), let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"),
              let stand = try? JSONDecoder().decode(Stand.self, from: Data(text[a...b].utf8)) else { return nil }
        let angemeldet = stand.loggedIn ?? false
        return Anmeldung(angemeldet: angemeldet, ueberAbo: angemeldet && (stand.authMethod ?? "").lowercased().contains("claude.ai"))
    }

    /// Die Argumente für eine Antwort im Strom. Die Frage kommt über stdin, die Anweisungen kommen über `anweisungen(datei:)`.
    public static let stromArgumente = ["-p", "--output-format", "stream-json", "--include-partial-messages", "--verbose",
                                        "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--disable-slash-commands",
                                        "--no-session-persistence"]

    /// Die Argumente für eine Prüfung mit Lesewerkzeugen (Agent „Quellen beobachten“): nur `Read`, `Grep` und `Glob`,
    /// kein Bash, kein Schreiben, kein Web; die Antwort als ein JSON-Objekt (`antwortText(_:)`). Der Arbeitsordner ist
    /// die Projektkopie, um den Prozess liegt zusätzlich die `Claudesperre`. Abgeglichen mit `claude --help` von
    /// Claude Code 2.1.334: alle Schalter gibt es dort so (`--allowedTools` auch als `--allowed-tools`). Dazu
    /// `--restricted` (auch in 2.1.319): beschränkt die Dateiwerkzeuge auf den Arbeitsordner, ohne Befehle und Web.
    /// `--allowedTools` bleibt, damit Lesen im Arbeitsordner ohne Rückfrage geht (im Modus `-p` fragt niemand).
    public static let leseArgumente = ["-p", "--output-format", "json", "--tools", "Read,Grep,Glob", "--allowedTools", "Read,Grep,Glob",
                                       "--restricted", "--strict-mcp-config", "--setting-sources", "", "--disable-slash-commands",
                                       "--no-session-persistence"]

    /// Die Argumente für eine Vorauswahl (Agent „Quellen beobachten“): ganz ohne Werkzeuge, die Antwort als ein
    /// JSON-Objekt (`antwortText(_:)`).
    public static let auswahlArgumente = ["-p", "--output-format", "json", "--tools", "", "--strict-mcp-config", "--setting-sources", "",
                                          "--disable-slash-commands", "--no-session-persistence"]

    /// Das Skript für „Bei Claude anmelden …“: öffnet im Terminal die Anmeldung von Claude Code mit dem Abo
    /// (`auth login --claudeai`), damit die Person nichts eintippen muss. `ort`: wo Claude Code liegt.
    public static func anmeldeSkript(ort: String) -> String {
        let pfad = "'" + ort.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
        let bitte = String(localized: "Melde dich mit deinem Claude-Abo an. Der Browser öffnet sich dafür.")
        let fertig = String(localized: "Fertig. Du kannst dieses Fenster schließen und in Mothership auf „Erneut prüfen“ klicken.")
        func echo(_ text: String) -> String { "echo '" + text.replacingOccurrences(of: "'", with: #"'\''"#) + "'" }
        return """
        #!/bin/sh
        clear
        \(echo(bitte))
        echo
        env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN \(pfad) auth login --claudeai
        echo
        \(echo(fertig))

        """
    }

    /// Die Argumente, mit denen Mothership vor jeder Frage in der `Claudesperre` die Anmeldung auffrischt: ein kurzer Lauf
    /// ohne Sperre, ohne Werkzeuge, in einem leeren Ordner, mit dem kleinsten Modell. In der Sperre kann Claude Code eine
    /// erneuerte Anmeldung nicht im Schlüsselbund speichern; dort bliebe die alte, die nach dem Erneuern nicht mehr gilt,
    /// und Claude Code wäre danach abgemeldet. Ist die Anmeldung fällig, erneuert dieser Lauf sie und speichert sie richtig.
    public static let auffrischArgumente = ["-p", "--output-format", "json", "--model", "haiku", "--tools", "", "--strict-mcp-config",
                                            "--setting-sources", "", "--disable-slash-commands", "--no-session-persistence"]

    /// Die Frage dazu (über stdin). Der Anfang erkennt das Schein-Claude im Selbsttest.
    public static let auffrischFrage = "QUELLEN-ANMELDUNG: Antworte nur mit OK."

    /// Der Antworttext aus `--output-format json` (Feld `result`); nil, wenn Claude Code einen Fehler meldet oder die
    /// Ausgabe kein Ergebnis enthält.
    public static func antwortText(_ json: Data) -> String? {
        let objekt: Any?
        if let ganz = try? JSONSerialization.jsonObject(with: json) {
            objekt = ganz
        } else if let text = String(data: json, encoding: .utf8), let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}") {
            // Zeilen vor dem JSON (wie bei `auth status`): das erste `{` bis zum letzten `}`.
            objekt = try? JSONSerialization.jsonObject(with: Data(text[a...b].utf8))
        } else {
            objekt = nil
        }
        // Mit `--verbose` kommt eine Liste aller Nachrichten; das Ergebnis ist die letzte vom Typ `result`.
        let ergebnis = (objekt as? [String: Any]) ?? (objekt as? [[String: Any]])?.last { $0["type"] as? String == "result" }
        guard let ergebnis, ergebnis["type"] as? String == "result", let text = ergebnis["result"] as? String else { return nil }
        if (ergebnis["is_error"] as? Bool) == true || ((ergebnis["subtype"] as? String).map { $0 != "success" } ?? false) { return nil }
        return text
    }

    /// Die Anweisungen aus einer Datei, die nur die Person lesen kann (nicht auf der Befehlszeile, die jedes Programm des
    /// Mac sieht, und ohne deren Längengrenze).
    public static func anweisungen(datei: String) -> [String] { ["--system-prompt-file", datei] }

    /// Die Umgebung für Claude Code: ohne Schlüssel und ohne Umleitung zu einer anderen Cloud, sonst wie die des Mac.
    /// `ort`: wo Claude Code liegt; sein Ordner und die üblichen Ordner kommen in den PATH (ein Programm aus dem Dock
    /// hat nur einen kurzen PATH, und Claude Code über Homebrew braucht `node`).
    public static func umgebung(_ alt: [String: String], ort: String? = nil) -> [String: String] {
        var alt = alt
        if let ort {
            let ordner = (ort as NSString).deletingLastPathComponent
            var teile = (alt["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin").split(separator: ":").map(String.init)
            for neu in [ordner, "/opt/homebrew/bin", "/usr/local/bin"].reversed() where !teile.contains(neu) { teile.insert(neu, at: 0) }
            alt["PATH"] = teile.joined(separator: ":")
        }
        let weg: Set<String> = ["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_BASE_URL", "CLAUDE_CODE_USE_BEDROCK",
                                "CLAUDE_CODE_USE_VERTEX", "CLAUDE_CODE_USE_FOUNDRY", "AWS_BEARER_TOKEN_BEDROCK", "CLAUDE_CODE_OAUTH_TOKEN_FILE"]
        return alt.filter { !weg.contains($0.key) && !$0.key.hasPrefix("ANTHROPIC_") }
    }

    /// Ein Stück aus dem Strom von Claude Code.
    public enum Stueck: Equatable, Sendable {
        /// Ein neues Stück Antworttext.
        case text(String)
        /// Die ganze Antwort (am Ende); nur genutzt, wenn vorher kein Text kam.
        case ende(String)
        /// Claude Code meldet einen Fehler (nicht angemeldet, Grenze des Abos erreicht …).
        case fehler(String)
    }

    /// Liest eine Zeile des Stroms (`--output-format stream-json --include-partial-messages`); nil bei allem anderen.
    public static func lesen(zeile: String) -> Stueck? {
        guard let daten = zeile.data(using: .utf8),
              let objekt = try? JSONSerialization.jsonObject(with: daten) as? [String: Any] else { return nil }
        switch objekt["type"] as? String {
        case "stream_event":
            guard let ereignis = objekt["event"] as? [String: Any], ereignis["type"] as? String == "content_block_delta",
                  let delta = ereignis["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
                  let text = delta["text"] as? String else { return nil }
            return .text(text)
        case "result":
            let fehler = (objekt["is_error"] as? Bool) == true || ((objekt["subtype"] as? String).map { $0 != "success" } ?? false)
            let text = objekt["result"] as? String ?? ""
            return fehler ? .fehler(text) : .ende(text)
        default:
            return nil
        }
    }

    /// Die Frage mit dem bisherigen Gespräch (jede Anfrage ist eine neue Sitzung; der Verlauf reist im Text mit).
    public static func gespraech(_ verlauf: [(frage: String, antwort: String)], frage: String) -> String {
        guard !verlauf.isEmpty else { return frage }
        let bisher = verlauf.map { "Ich: \($0.frage)\n\nDu: \($0.antwort)" }.joined(separator: "\n\n")
        return "Bisheriges Gespräch:\n\n\(bisher)\n\nNeue Frage:\n\n\(frage)"
    }
}

/// S-087: was nie zu Claude hinausgeht: Text aus dem privaten Ordner, Geheimnisse (Schlüssel, Passwörter) und Wiki-Seiten,
/// die in der Kopfzeile `cloud: false` tragen. Geprüft vor jeder Anfrage; abgewiesen wird die ganze Anfrage.
public enum Cloudsperre {
    public enum Grund: Equatable, Sendable {
        case privaterOrdner(String)
        case geheimnis
        case nichtFuerDieCloud(String)

        public var satz: String {
            switch self {
            case .privaterOrdner: String(localized: "Diese Anfrage enthält Text aus dem privaten Ordner. Sie geht nicht zu Claude.")
            case .geheimnis: String(localized: "Diese Anfrage enthält etwas, das wie ein Schlüssel oder Passwort aussieht. Sie geht nicht zu Claude.")
            case .nichtFuerDieCloud(let pfad):
                String(localized: "„\((pfad as NSString).lastPathComponent)“ ist als „nicht für die Cloud“ markiert. Die Anfrage geht nicht zu Claude.")
            }
        }
    }

    /// `quellen`: woher Teile der Anfrage stammen (Pfad relativ zum Wiki-Ordner, Text der Datei).
    public static func pruefen(_ text: String, quellen: [(pfad: String, text: String)] = []) -> Grund? {
        for quelle in quellen {
            let klein = quelle.pfad.lowercased()
            if klein == Dateiregeln.privat || klein.hasPrefix(Dateiregeln.privat + "/")
                || klein.split(separator: "/").contains(where: { ["secrets", "secret", ".env"].contains($0) }) {
                return .privaterOrdner(quelle.pfad)
            }
            if nichtFuerDieCloud(quelle.text) { return .nichtFuerDieCloud(quelle.pfad) }
        }
        if geheimnis(text) || quellen.contains(where: { geheimnis($0.text) }) { return .geheimnis }
        return nil
    }

    /// Die Kopfzeile sagt `cloud: false` (auch `nein`, `no`, `off`).
    static func nichtFuerDieCloud(_ text: String) -> Bool {
        guard let wert = Kopfzeile.felder(text)?["cloud"]?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " \"'")) else { return false }
        return ["false", "nein", "no", "off", "0"].contains(wert)
    }

    private static let muster: [NSRegularExpression] = [
        #"-----BEGIN [A-Z ]*PRIVATE KEY-----"#,
        #"\bsk-ant-[A-Za-z0-9_\-]{10,}"#,
        #"\bsk-(proj-)?[A-Za-z0-9]{20,}"#,
        #"\bgh[pousr]_[A-Za-z0-9]{30,}"#,
        #"\bgithub_pat_[A-Za-z0-9_]{30,}"#,
        #"\bAKIA[0-9A-Z]{16}\b"#,
        #"\bxox[abpr]-[A-Za-z0-9\-]{10,}"#,
        #"\bAIza[0-9A-Za-z_\-]{35}\b"#,
        #"(?im)^.{0,40}?\b(password|passwort|kennwort|pin|api[_ -]?key|secret|token)\s*[:=]\s*\S{4,}"#,
    ].map { try! NSRegularExpression(pattern: $0) }

    /// Etwas, das wie ein Schlüssel, ein Token oder ein Passwort aussieht.
    static func geheimnis(_ text: String) -> Bool {
        let bereich = NSRange(location: 0, length: (text as NSString).length)
        return muster.contains { $0.firstMatch(in: text, range: bereich) != nil }
    }
}
