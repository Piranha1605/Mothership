import Foundation

/// Agent „Quellen beobachten“: die Sperre des Betriebssystems um Claude Code (Profil für `/usr/bin/sandbox-exec`).
/// Zweite Sperre neben den Lesewerkzeugen (`ClaudeAbo.leseArgumente`), weil die Texte der Pull Requests von Fremden
/// stammen und eingeschleuste Anweisungen enthalten können.
public enum Claudesperre {
    /// Was `erlaubtLesen` nicht freigeben darf.
    public enum Fehler: Error, Equatable, Sendable {
        /// Claude Code (oder sein `node`) liegt so, dass ein ganzer Ordner wie der Home-Ordner frei würde.
        case zuWeit(String)

        public var satz: String {
            switch self {
            case .zuWeit(let pfad):
                String(localized: "Claude Code liegt so, dass die Sperre den ganzen Ordner „\(pfad)“ freigeben müsste. Installiere Claude Code von claude.com/code (Ort ~/.local/bin/claude).")
            }
        }
    }

    /// Ordner in `~/.claude`, die Claude Code zum Laufen nicht lesen muss, die aber fremde Inhalte tragen: Verläufe
    /// anderer Sitzungen (`projects`, `history.jsonl`, `sessions` mit Schlüsseln laufender Sitzungen, `session-env`),
    /// frühere Dateistände (`file-history`), Aufgaben und Pläne (`todos`, `plans`), Umgebungen der Shell
    /// (`shell-snapshots`), Sicherungen von `.claude.json` (`backups`), Eingefügtes (`paste-cache`) und Protokolle (`debug`).
    static let privatInClaude = ["projects", "history.jsonl", "sessions", "session-env", "file-history", "todos", "plans",
                                 "shell-snapshots", "backups", "paste-cache", "debug"]

    /// Was in `~/.claude` nicht geschrieben werden darf, weil spätere Sitzungen der Person (ohne Sperre, mit Bash) es als
    /// Anweisung, Einstellung oder Code laden:
    /// - Einstellungen und Anweisungen: `settings.json`, `settings.local.json`, `settings.json.bak`, `CLAUDE.md`, `rules`,
    ///   `keybindings.json`, `output-styles`, `.claude.json` (Konfiguration mit `CLAUDE_CONFIG_DIR`, MCP-Server sind Befehle),
    ///   `remote-settings.json*`, `policy-limits.json*` (verwaltete Einstellungen und Grenzen).
    /// - Code und Erweiterungen: `skills`, `plugins`, `agents`, `commands`, `hooks`, `dev-mods`, `shell-snapshots` (wird vor
    ///   jedem Bash-Befehl eingelesen), `session-env` (Umgebung der Sitzungen).
    /// - MCP: `mcp-needs-auth-cache.json`, `state` (Urteile über gefundene MCP-Server).
    /// - Fremde Werkzeuge: `orca-agent-view.json`; `ide` (Verbindungen zu Editoren, die spätere Sitzungen öffnen).
    /// - Claude Code selbst, wenn es dort liegt: `local` (`~/.claude/local/claude`, ein Ort aus `ClaudeAbo.orte`).
    /// - Was spätere Sitzungen als Inhalt laden: `projects` (Verläufe und Gedächtnis `memory/MEMORY.md`), `plans`, `todos`,
    ///   `file-history` (Wiederherstellen), `backups` (Sicherungen von `.claude.json`), `history.jsonl` (Eingabeverlauf).
    /// Schreibbar bleiben Laufdaten wie `sessions`, `cache`, `telemetry`, `debug`, `paste-cache` und Neues.
    static let wirktSpaeter = ["settings.json", "settings.local.json", "settings.json.bak", "CLAUDE.md", "rules", "keybindings.json",
                               "output-styles", ".claude.json", "remote-settings.json", "remote-settings.json.synced-at",
                               "policy-limits.json", "policy-limits.json.signature.json", "policy-limits.json.stamp.json",
                               "skills", "plugins", "agents", "commands", "hooks", "dev-mods", "shell-snapshots", "session-env",
                               "mcp-needs-auth-cache.json", "state", "orca-agent-view.json",
                               "projects", "plans", "todos", "file-history", "backups", "history.jsonl", "local", "ide"]

    /// Der Name des Parameters, mit dem `sandbox-exec -D` dem Profil den eigenen Temp-Ordner des Laufs gibt (aufgelöster
    /// Pfad, siehe `echterPfad`). Ohne ihn startet das Profil nicht.
    public static let tmpParameter = "MOTHERSHIP_LAUF_TMP"

    /// Geräte, auf die Claude Code schreiben darf (Ausgabe verwerfen, Terminal, Laufzeit von Node).
    static let geraete = #"(literal "/dev/null") (literal "/dev/zero") (literal "/dev/dtracehelper") (regex "^/dev/tty") (regex "^/dev/fd/")"#

    /// Die Namen neben `~/.claude.json`, die Claude Code schreiben darf: die Datei selbst, `.lock` (auch als Ordner),
    /// `.backup` und `.tmp.<…>` (atomares Schreiben). Als regulärer Ausdruck für SBPL.
    static func claudeJSONMuster(_ datei: String) -> String {
        let sonderzeichen = Set("\\^$.|?*+()[]{}")
        let pfad = datei.map { sonderzeichen.contains($0) ? "\\\($0)" : String($0) }.joined()
        return "^" + pfad + #"(\.lock(/.*)?|\.backup|\.tmp\.[^/]+)?$"#
    }

    /// Das Profil (SBPL). In SBPL gilt bei mehreren passenden Regeln die spätere; deshalb steht jede Ausnahme nach der
    /// Regel, die sie einschränkt (im Selbsttest `quellen` mit dem echten `sandbox-exec` belegt).
    /// - Lesen: nichts unter `/Users`, `/Volumes` und dem Home-Ordner, außer in der Kopie und in `erlaubtLesen`
    ///   (was Claude Code selbst zum Laufen braucht, siehe `erlaubtLesen(ort:home:pfad:)`); darin wieder gesperrt die
    ///   Verläufe in `~/.claude` (`privatInClaude`). Ein Eintrag, der einen ganzen Ordner wie `/`, `/Users` oder den
    ///   Home-Ordner (oder einen darüber) freigäbe, fällt weg.
    ///   Eine Ausnahme: die Datei `~/Library/Keychains/login.keychain-db` (nur diese, als `literal`). Claude Code liest
    ///   darin seine Anmeldung mit dem Abo; ohne sie antwortet es „Not logged in · Please run /login“.
    /// - Schreiben: nirgends, außer in `~/.claude`, in `~/.claude.json` samt `.lock`, `.backup` und `.tmp.<…>`
    ///   (`claudeJSONMuster`; Claude Code schreibt dort seinen Stand), im eigenen Temp-Ordner des Laufs (Parameter
    ///   `tmpParameter`, `ClaudeLauf` legt ihn je Lauf an und setzt `TMPDIR`) und auf Geräten (`geraete`). In `~/.claude`
    ///   wieder gesperrt, was spätere Sitzungen laden (`wirktSpaeter`), und der Ordner `~/.claude` selbst (kein Umbenennen
    ///   oder Ersetzen). Nie beschreibbar: Claude Code selbst (alles aus `erlaubtLesen` außer `~/.claude` und
    ///   `~/.claude.json`) und die Kopie. Damit bleiben auch `/opt/homebrew`, `/usr/local`, `/private/tmp` und der
    ///   Temp-Ordner von Mothership zu. `wirktSpaeter` ist eine Sperrliste: was eine künftige Fassung in `~/.claude` neu
    ///   lädt, wäre schreibbar, bis es auf der Liste steht.
    /// - Netz: hinaus nur TCP auf Port 443 und die Namensauflösung (Socket von mDNSResponder).
    /// Offene Lücken: Die verschlüsselte Datenbank des Schlüsselbunds (`login.keychain-db`) ist für das Lesewerkzeug von
    /// Claude lesbar. Sie ist verschlüsselt, aber eine Datei, die Claude an Anthropic schicken könnte.
    /// SBPL kann nicht nach Rechnernamen filtern, erlaubt ist damit jeder Rechner auf Port 443, nicht nur
    /// `api.anthropic.com`. Lesbar bleiben Systemordner und Ordner außerhalb von `/Users` mit Daten der Person
    /// (`/private/tmp`, `/private/var/folders`, `/opt/homebrew/etc`); `~/.claude.json` ist lesbar (Claude Code braucht es).
    /// `~/.claude.json` bleibt auch schreibbar (Claude Code schreibt es bei jedem Lauf); darüber ließen sich MCP-Server
    /// (Befehle) für spätere Sitzungen eintragen. Dagegen hilft nur die erste Sperre (kein Schreibwerkzeug). Schreibt eine
    /// künftige Fassung von Claude Code außerhalb von `~/.claude`, `~/.claude.json` und `TMPDIR` (etwa nach `/private/tmp`
    /// oder `~/Library/Caches`), startet sie in der Sperre womöglich nicht; das zeigt erst ein Lauf mit dem echten Claude Code.
    /// Liegt Claude Code in einem großen Ordner (z. B. `~/Downloads/claude`), wird dieser ganze Ordner lesbar; gesperrt
    /// sind nur `/`, `/Users`, `/Volumes` und der Home-Ordner samt Ordnern darüber.
    /// Apple Events und Dienste von launchd bleiben erreichbar: `(deny appleevent-send)` und Sperren der zugehörigen
    /// mach-Dienste hielten `osascript` an den Finder in der Probe nicht auf. Dagegen hilft nur die erste Sperre
    /// (Claude Code ohne Bash und ohne Werkzeuge, die Programme starten).
    /// Pfade stehen wie gegeben und zusätzlich aufgelöst darin (`/tmp` → `/private/tmp`, denn die Sperre prüft echte
    /// Pfade; eine Verknüpfung zu Claude Code muss selbst lesbar sein) und sind in SBPL-Strings entschärft.
    public static func profil(kopie: String, home: String, erlaubtLesen: [String]) -> String {
        // Der Pfad wie gegeben (eine Verknüpfung muss selbst lesbar sein) und, wenn anders, aufgelöst.
        func beide(_ pfad: String) -> [String] { echterPfad(pfad) == pfad ? [pfad] : [pfad, echterPfad(pfad)] }
        func regeln(_ pfade: [String]) -> String {
            var ohneDoppelte: [String] = []
            for pfad in pfade.flatMap(beide) where !ohneDoppelte.contains(pfad) { ohneDoppelte.append(pfad) }
            return ohneDoppelte.map { "(subpath \(sbpl($0)))" }.joined(separator: " ")
        }
        var gesperrt = ["/Users", "/Volumes"]
        let heim = echterPfad(home)
        if !gesperrt.contains(where: { heim == $0 || heim.hasPrefix($0 + "/") }) { gesperrt.append(home) }
        let frei = [kopie] + erlaubtLesen.filter { !zuWeit($0, home: home) }
        let claude = home + "/.claude"
        // Der Ordner `~/.claude` selbst: sonst ließe er sich umbenennen und durch einen eigenen ersetzen, an allen
        // Sperren darin vorbei.
        let ordnerSelbst = beide(claude).map { "(literal \(sbpl($0)))" }.joined(separator: " ")
        let claudeJSON = beide(home + "/.claude.json").map { "(regex \(sbpl(claudeJSONMuster($0))))" }.joined(separator: " ")
        // Die Anmeldung mit dem Abo liegt im Schlüsselbund der Anmeldung; ohne diese eine Datei antwortet Claude Code
        // „Not logged in“. Nur diese Datei (`literal`), nicht der Ordner und keine andere Schlüsselbunddatei.
        let schluesselbund = beide(home + "/Library/Keychains/login.keychain-db").map { "(literal \(sbpl($0)))" }.joined(separator: " ")
        let tmp = "(subpath (param \(sbpl(tmpParameter))))"
        // Claude Code selbst (Programm, Verknüpfungen, Paket- und Node-Ordner): nie beschreibbar, auch wenn es in
        // `~/.claude` liegt. `~/.claude` und `~/.claude.json` stehen auch in `erlaubtLesen`, sind aber keine Programme.
        let programme = erlaubtLesen.filter { !zuWeit($0, home: home) && $0 != claude && $0 != home + "/.claude.json" }
        let programmSperre = programme.isEmpty ? "" : "\n(deny file-write* \(regeln(programme)))"
        return """
        (version 1)
        (allow default)
        (deny file-read* \(regeln(gesperrt)))
        (allow file-read* \(regeln(frei)) \(tmp))
        (deny file-read* \(regeln(privatInClaude.map { claude + "/" + $0 })))
        (allow file-read* \(schluesselbund))
        (deny file-write*)
        (allow file-write* \(regeln([claude])) \(claudeJSON) \(tmp) \(geraete))
        (deny file-write* \(ordnerSelbst) \(regeln(wirktSpaeter.map { claude + "/" + $0 })))\(programmSperre)
        (deny file-write* \(regeln([kopie])))
        (deny network-outbound)
        (allow network-outbound (remote tcp "*:443"))
        (allow network-outbound (remote unix-socket (path-literal "/private/var/run/mDNSResponder")))
        """
    }

    /// Ein Pfad, der zu viel freigäbe: `/`, `/Users`, `/Volumes`, der Home-Ordner oder ein Ordner darüber (auch aufgelöst).
    static func zuWeit(_ pfad: String, home: String) -> Bool {
        let wurzeln = ["/", "/Users", "/Volumes", home, echterPfad(home)]
        return [pfad, echterPfad(pfad)].contains { p in
            let p = p.count > 1 && p.hasSuffix("/") ? String(p.dropLast()) : p
            return p.isEmpty || wurzeln.contains { $0 == p || $0.hasPrefix(p == "/" ? "/" : p + "/") }
        }
    }

    /// Was Claude Code außer der Kopie lesen darf: `<home>/.claude`, `<home>/.claude.json`, `ort` und jede Verknüpfung
    /// auf dem Weg zum Programm (sonst scheitert schon der Start), dessen Ordner und Paketordner (`.app` oder Paket unter
    /// `node_modules`) und, wenn Claude Code über Node läuft, der Ordner von `node`. `pfad`: der PATH, mit dem Claude
    /// Code startet (`ClaudeAbo.umgebung(…)["PATH"]`). Wirft `Fehler.zuWeit`, wenn dabei ein ganzer Ordner wie der
    /// Home-Ordner frei würde (z. B. Claude Code direkt in `~/claude` oder `node` in `~/bin/node`).
    /// Startet Claude Code über ein Shell-Skript, das woandershin springt, sieht diese Liste das Ziel nicht; Claude Code
    /// startet dann in der Sperre nicht (sicher, aber nur mit dem allgemeinen Fehler).
    public static func erlaubtLesen(ort: String, home: String, pfad: String?) throws -> [String] {
        var frei = ["\(home)/.claude", "\(home)/.claude.json"]
        func dazu(_ p: String) throws {
            if zuWeit(p, home: home) { throw Fehler.zuWeit(p) }
            if !frei.contains(p) { frei.append(p) }
        }
        let fm = FileManager.default
        // Jede Verknüpfung auf dem Weg (höchstens 10), dann das Programm selbst.
        var schritt = ort
        for _ in 0..<10 {
            try dazu(schritt)
            guard let ziel = try? fm.destinationOfSymbolicLink(atPath: schritt) else { break }
            schritt = ziel.hasPrefix("/") ? ziel : ((schritt as NSString).deletingLastPathComponent as NSString).appendingPathComponent(ziel)
        }
        let programm = echterPfad(ort)
        try dazu(programm)
        try dazu((programm as NSString).deletingLastPathComponent)
        if let paket = paketordner(programm) { try dazu(paket) }
        if let node = node(programm: programm, pfad: pfad) {
            // Der Ordner über `bin` (z. B. `~/.nvm/versions/node/v22`), damit auch die Bibliotheken von Node lesbar sind.
            let bin = (node as NSString).deletingLastPathComponent
            try dazu((bin as NSString).lastPathComponent == "bin" ? (bin as NSString).deletingLastPathComponent : bin)
        }
        return frei
    }

    /// Startet `ort` (aufgelöst) als Skript, das nicht über Node läuft (etwa ein Shell-Skript, das woandershin springt)?
    /// Dann sieht `erlaubtLesen` das eigentliche Programm nicht, und Claude Code startet in der Sperre womöglich nicht.
    /// `pfad`: der PATH, mit dem Claude Code startet.
    public static func startetUeberSkript(_ ort: String, pfad: String?) -> Bool {
        let programm = echterPfad(ort)
        guard let datei = FileHandle(forReadingAtPath: programm) else { return false }
        defer { try? datei.close() }
        let anfang = (try? datei.read(upToCount: 2)) ?? Data()
        return anfang == Data("#!".utf8) && node(programm: programm, pfad: pfad) == nil
    }

    /// Der Paketordner eines Programms: das `.app`-Paket oder das Paket unter `node_modules` (auch `@bereich/name`).
    static func paketordner(_ programm: String) -> String? {
        let teile = programm.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if let app = teile.firstIndex(where: { $0.hasSuffix(".app") }) { return teile[...app].joined(separator: "/") }
        guard let module = teile.lastIndex(of: "node_modules"), module + 1 < teile.count - 1 else { return nil }
        let ende = teile[module + 1].hasPrefix("@") && module + 2 < teile.count - 1 ? module + 2 : module + 1
        return teile[...ende].joined(separator: "/")
    }

    /// `node`, wenn das Programm ein Skript für Node ist (`#!/usr/bin/env node` oder `#!/…/node`); aufgelöst.
    static func node(programm: String, pfad: String?) -> String? {
        guard let datei = FileHandle(forReadingAtPath: programm) else { return nil }
        defer { try? datei.close() }
        let anfang = (try? datei.read(upToCount: 256)) ?? Data()
        guard anfang.starts(with: Data("#!".utf8)),
              let zeile = String(decoding: anfang, as: UTF8.self).split(separator: "\n").first else { return nil }
        let worte = zeile.dropFirst(2).split(separator: " ").map(String.init)
        guard let erstes = worte.first else { return nil }
        if (erstes as NSString).lastPathComponent == "node" { return echterPfad(erstes) }
        guard (erstes as NSString).lastPathComponent == "env", worte.dropFirst().contains("node") else { return nil }
        for ordner in (pfad ?? "").split(separator: ":") {
            let kandidat = String(ordner) + "/node"
            if FileManager.default.isExecutableFile(atPath: kandidat) { return echterPfad(kandidat) }
        }
        return nil
    }

    /// Der Pfad ohne Verknüpfungen (`realpath`). Gibt es ihn (noch) nicht, wird der nächste vorhandene Ordner darüber
    /// aufgelöst und der Rest angehängt (`/tmp/neu/a.json` → `/private/tmp/neu/a.json`); sonst unverändert.
    public static func echterPfad(_ pfad: String) -> String {
        if let echt = realpath(pfad, nil) {
            defer { free(echt) }
            return String(cString: echt)
        }
        let ordner = (pfad as NSString).deletingLastPathComponent
        guard pfad.hasPrefix("/"), !ordner.isEmpty, ordner != pfad else { return pfad }
        return (echterPfad(ordner) as NSString).appendingPathComponent((pfad as NSString).lastPathComponent)
    }

    /// Ein Pfad als SBPL-String: in Anführungszeichen, `\` und `"` entschärft.
    static func sbpl(_ pfad: String) -> String {
        "\"" + pfad.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
