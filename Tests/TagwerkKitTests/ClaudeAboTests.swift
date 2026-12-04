import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-087 Claude über das Abo")
struct ClaudeAboTests {
    @Test func `S-087 Claude Code finden: mehrere Orte, keiner, nicht ausführbar`() {
        let orte = ClaudeAbo.orte(home: "/Users/x", pfad: "/usr/bin:/opt/homebrew/bin:/Users/x/bin")
        #expect(orte.first == "/Users/x/.local/bin/claude")
        #expect(orte.contains("/Users/x/bin/claude") && orte.filter { $0 == "/opt/homebrew/bin/claude" }.count == 1)
        #expect(ClaudeAbo.finden(orte) { $0 == "/opt/homebrew/bin/claude" || $0 == "/Users/x/bin/claude" } == "/opt/homebrew/bin/claude")
        #expect(ClaudeAbo.finden(orte) { _ in false } == nil)
        #expect(ClaudeAbo.finden([]) { _ in true } == nil)
    }

    @Test func `S-087 Anmeldung: über das Abo, über einen Schlüssel, nicht angemeldet, kaputt`() {
        let abo = Data(#"{"loggedIn": true, "authMethod": "claude.ai", "email": "x@example.com"}"#.utf8)
        #expect(ClaudeAbo.anmeldung(json: abo) == .init(angemeldet: true, ueberAbo: true))
        let schluessel = Data(#"{"loggedIn": true, "authMethod": "api_key"}"#.utf8)
        #expect(ClaudeAbo.anmeldung(json: schluessel) == .init(angemeldet: true, ueberAbo: false))
        #expect(ClaudeAbo.anmeldung(json: Data(#"Hinweis\n{"loggedIn": false}"#.utf8)) == .init(angemeldet: false, ueberAbo: false))
        #expect(ClaudeAbo.anmeldung(json: Data("kein json".utf8)) == nil)
    }

    @Test func `S-087 ohne Werkzeuge, ohne Einstellungen, ohne Sitzung; Schlüssel aus der Umgebung fallen weg`() {
        let a = ClaudeAbo.stromArgumente + ClaudeAbo.anweisungen(datei: "/tmp/x/anweisungen.txt")
        #expect(a.starts(with: ["-p", "--output-format", "stream-json"]))
        #expect(a.contains("--no-session-persistence") && a.contains("--strict-mcp-config") && !a.contains("--bare"))
        if let i = a.firstIndex(of: "--tools") { #expect(a[i + 1] == "") } else { Issue.record("--tools fehlt") }
        #expect(a.suffix(2) == ["--system-prompt-file", "/tmp/x/anweisungen.txt"] && !a.contains("--system-prompt"))
        let env = ClaudeAbo.umgebung(["HOME": "/Users/x", "PATH": "/usr/bin", "ANTHROPIC_API_KEY": "sk", "ANTHROPIC_MODEL": "m",
                                      "CLAUDE_CODE_USE_BEDROCK": "1"])
        #expect(env == ["HOME": "/Users/x", "PATH": "/usr/bin"])
    }

    @Test func `S-087 der Strom: Textstücke, Ende, Fehler, anderes übergangen`() {
        let stueck = #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hallo"}}}"#
        #expect(ClaudeAbo.lesen(zeile: stueck) == .text("Hallo"))
        #expect(ClaudeAbo.lesen(zeile: #"{"type":"result","subtype":"success","is_error":false,"result":"Hallo Welt"}"#) == .ende("Hallo Welt"))
        #expect(ClaudeAbo.lesen(zeile: #"{"type":"result","subtype":"success","is_error":true,"result":"Not logged in"}"#) == .fehler("Not logged in"))
        #expect(ClaudeAbo.lesen(zeile: #"{"type":"system","subtype":"init"}"#) == nil)
        #expect(ClaudeAbo.lesen(zeile: "kaputt") == nil)
    }

    @Test func `S-087 der Verlauf reist im Text mit`() {
        #expect(ClaudeAbo.gespraech([], frage: "Wie spät?") == "Wie spät?")
        let mit = ClaudeAbo.gespraech([(frage: "Hallo", antwort: "Hi")], frage: "Und jetzt?")
        #expect(mit.contains("Ich: Hallo\n\nDu: Hi") && mit.hasSuffix("Und jetzt?"))
    }

    @Test func `S-087 Sperrliste: privater Ordner, Geheimnisse und cloud false gehen nie hinaus`() {
        #expect(Cloudsperre.pruefen("Wie geht es?") == nil)
        #expect(Cloudsperre.pruefen("x", quellen: [(pfad: "files/privat/steuer.md", text: "a")]) == .privaterOrdner("files/privat/steuer.md"))
        #expect(Cloudsperre.pruefen("x", quellen: [(pfad: "Files/Privat", text: "")]) != nil)
        #expect(Cloudsperre.pruefen("x", quellen: [(pfad: "wiki/secrets/wlan.md", text: "")]) == .privaterOrdner("wiki/secrets/wlan.md"))
        let gesperrt = "---\ntitle: Router\ncloud: false\n---\n\nText"
        #expect(Cloudsperre.pruefen("x", quellen: [(pfad: "wiki/systeme/router.md", text: gesperrt)]) == .nichtFuerDieCloud("wiki/systeme/router.md"))
        #expect(Cloudsperre.pruefen("x", quellen: [(pfad: "wiki/systeme/router.md", text: "---\ncloud: true\n---\n")]) == nil)
        for geheim in ["Der Schlüssel ist sk-ant-api03-abcdefghijklmnop", "-----BEGIN OPENSSH PRIVATE KEY-----",
                       "Passwort: geheim123", "- password = hunter22", "token AKIAABCDEFGHIJKLMNOP", "ghp_" + String(repeating: "a", count: 36)] {
            #expect(Cloudsperre.pruefen(geheim) == .geheimnis, "\(geheim)")
        }
        #expect(Cloudsperre.pruefen("Das Passwort ändere ich morgen.") == nil)
        #expect(Cloudsperre.pruefen("frage", quellen: [(pfad: "wiki/a.md", text: "WLAN-Passwort: Sonne2026!")]) == .geheimnis)
    }
    @Test func `Quellen leseArgumenteOhneSchreiben: nur Read, Grep, Glob; kein Bash, kein Schreiben, kein Web`() {
        let a = ClaudeAbo.leseArgumente
        #expect(a.contains("Read,Grep,Glob"))
        #expect(!a.contains { $0.contains("Bash") || $0.contains("Write") || $0.contains("WebFetch") })
        if let i = a.firstIndex(of: "--tools") { #expect(a[i + 1] == "Read,Grep,Glob") } else { Issue.record("--tools fehlt") }
        #expect(a.starts(with: ["-p", "--output-format", "json"]) && a.contains("--no-session-persistence") && a.contains("--strict-mcp-config"))
        // Die Dateiwerkzeuge bleiben im Arbeitsordner.
        #expect(a.contains("--restricted"))
    }

    @Test func `Quellen profilSperrtHome: Lesen nur in der Kopie, kein Schreiben in ihr, Netz nur über 443`() {
        let p = Claudesperre.profil(kopie: "/k/x", home: "/Users/x", erlaubtLesen: ["/Users/x/.claude", "/Users/x/.claude.json"])
        #expect(p.hasPrefix("(version 1)"))
        #expect(p.contains(#"(deny file-read* (subpath "/Users")"#) && p.contains(#"(subpath "/Volumes")"#))
        #expect(p.contains(#"(allow file-read* (subpath "/k/x")"#) && p.contains(#"(subpath "/Users/x/.claude.json")"#))
        #expect(p.contains(#"(deny file-write* (subpath "/k/x"))"#))
        #expect(p.contains("(deny network-outbound)") && p.contains(#"(allow network-outbound (remote tcp "*:443"))"#))
        // Was später steht, gilt: die Freigaben kommen nach den Sperren.
        let lesen = p.range(of: "(allow file-read*")!.lowerBound, sperre = p.range(of: "(deny file-read*")!.lowerBound
        let netz = p.range(of: "(allow network-outbound")!.lowerBound, netzSperre = p.range(of: "(deny network-outbound)")!.lowerBound
        #expect(sperre < lesen && netzSperre < netz)
    }

    @Test func `Quellen profilSchluesselbund: nur die Anmeldedatei im Schlüsselbund ist lesbar, sonst nichts unter ~/Library`() {
        let p = Claudesperre.profil(kopie: "/k/x", home: "/Users/x", erlaubtLesen: ["/Users/x/.claude", "/Users/x/.claude.json"])
        let regel = #"(allow file-read* (literal "/Users/x/Library/Keychains/login.keychain-db"))"#
        #expect(p.contains(regel))
        // Nach der Sperre von /Users und vor der Schreibsperre.
        #expect(p.range(of: regel)!.lowerBound > p.range(of: #"(deny file-read* (subpath "/Users")"#)!.lowerBound)
        #expect(p.range(of: regel)!.lowerBound < p.range(of: "(deny file-write*)")!.lowerBound)
        // Kein anderer Pfad unter ~/Library ist freigegeben.
        #expect(p.components(separatedBy: "/Users/x/Library").count - 1 == 1)
        #expect(!p.contains(#"(subpath "/Users/x/Library"#))
        // Auch mit Anführungszeichen im Home-Ordner entschärft.
        let q = Claudesperre.profil(kopie: "/k/x", home: #"/Users/a"b"#, erlaubtLesen: [])
        #expect(q.contains(#"(literal "/Users/a\"b/Library/Keychains/login.keychain-db")"#))
    }

    @Test func `Quellen profilOhneSchreibrechte: Schreiben nur in ~/.claude, Verläufe darin gesperrt`() {
        let p = Claudesperre.profil(kopie: "/k/x", home: "/Users/x", erlaubtLesen: ["/Users/x/.claude", "/Users/x/.claude.json"])
        let zeilen = p.split(separator: "\n").map(String.init)
        func zeile(_ anfang: String, _ teil: String) -> Int? { zeilen.firstIndex { $0.hasPrefix(anfang) && $0.contains(teil) } }
        // Schreiben: erst überall gesperrt, dann ~/.claude, ~/.claude.json*, der Temp-Ordner des Laufs und Geräte frei,
        // dann Einstellungen und Kopie wieder gesperrt.
        let schreibSperre = zeilen.firstIndex { $0 == "(deny file-write*)" }
        let schreibFrei = zeile("(allow file-write*", #"(subpath "/Users/x/.claude")"#)
        let einstellungen = zeile("(deny file-write*", #"(subpath "/Users/x/.claude/settings.json")"#)
        let kopie = zeile("(deny file-write*", #"(subpath "/k/x")"#)
        #expect(schreibSperre != nil && schreibFrei != nil && einstellungen != nil && kopie != nil)
        if let schreibSperre, let schreibFrei, let einstellungen, let kopie {
            #expect(schreibSperre < schreibFrei && schreibFrei < einstellungen && schreibFrei < kopie)
        }
        // ~/.claude.json nur mit den Namen, die Claude Code schreibt (Datei, .lock, .backup, .tmp.<…>), nicht jeder Nachbar.
        #expect(p.contains(#"(regex "^/Users/x/\\.claude\\.json(\\.lock(/.*)?|\\.backup|\\.tmp\\.[^/]+)?$")"#) && !p.contains("(prefix"))
        // Was spätere Sitzungen laden, bleibt gesperrt: Gedächtnis und Verläufe, Konfiguration in ~/.claude, Regeln, dev-mods.
        let schreibSperren = zeilen.filter { $0.hasPrefix("(deny file-write*") }.joined()
        // Der Ordner ~/.claude selbst lässt sich nicht umbenennen oder ersetzen, und die Sperre steht nach der Freigabe.
        let ordner = zeile("(deny file-write*", #"(literal "/Users/x/.claude")"#)
        #expect(ordner != nil && (schreibFrei ?? Int.max) < (ordner ?? -1))
        for name in ["projects", ".claude.json", "dev-mods", "rules", "shell-snapshots", "state"] {
            #expect(schreibSperren.contains("(subpath \"/Users/x/.claude/\(name)\")"), "\(name)")
        }
        // Lesen: Verläufe anderer Sitzungen nach der Freigabe von ~/.claude gesperrt.
        let lesen = zeile("(allow file-read*", #"(subpath "/Users/x/.claude")"#)
        let verlaeufe = zeile("(deny file-read*", #"(subpath "/Users/x/.claude/projects")"#)
        #expect(lesen != nil && verlaeufe != nil && (lesen ?? 0) < (verlaeufe ?? 0))
        #expect(p.contains(#"(subpath "/Users/x/.claude/history.jsonl")"#) && p.contains(#"(subpath "/Users/x/.claude/file-history")"#))
    }

    @Test func `Quellen profilNieZuWeit: Home-Ordner, / und /Users fallen aus den Freigaben`() {
        let p = Claudesperre.profil(kopie: "/k/x", home: "/Users/x", erlaubtLesen: ["/", "/Users", "/Users/x", "/Users/x/", "/Volumes", "/Users/x/.claude"])
        let frei = p.split(separator: "\n").first { $0.hasPrefix("(allow file-read*") }.map(String.init) ?? ""
        #expect(frei == #"(allow file-read* (subpath "/k/x") (subpath "/Users/x/.claude") (subpath (param "MOTHERSHIP_LAUF_TMP")))"#)
        // Auch die Schreibsperre für Programme nimmt keinen ganzen Ordner (sonst wäre ~/.claude mitgesperrt, was hier egal,
        // aber nie gemeint ist).
        #expect(!p.contains(#"(deny file-write* (subpath "/Users")"#) && !p.contains(#"(subpath "/")"#))
    }

    @Test func `Quellen profilSchreibenNurErlaubt: überall gesperrt außer ~/.claude, Temp des Laufs und Geräten; Programme nie`() {
        let frei = ["/Users/x/.claude", "/Users/x/.claude.json", "/opt/homebrew/bin/claude", "/opt/homebrew/lib/node_modules/@anthropic-ai/claude-code",
                    "/Users/x/.claude/local/claude", "/Users/x/.claude/local"]
        let p = Claudesperre.profil(kopie: "/k/x", home: "/Users/x", erlaubtLesen: frei)
        let zeilen = p.split(separator: "\n").map(String.init)
        let alles = zeilen.firstIndex(of: "(deny file-write*)")
        let erlaubt = zeilen.firstIndex { $0.hasPrefix("(allow file-write*") }
        let programme = zeilen.firstIndex { $0.hasPrefix("(deny file-write*") && $0.contains(#"(subpath "/opt/homebrew/bin/claude")"#) }
        #expect(alles != nil && erlaubt != nil && programme != nil)
        if let alles, let erlaubt, let programme { #expect(alles < erlaubt && erlaubt < programme) }
        let frei2 = erlaubt.map { zeilen[$0] } ?? ""
        #expect(frei2.contains(#"(subpath (param "MOTHERSHIP_LAUF_TMP"))"#) && frei2.contains(#"(literal "/dev/null")"#)
                && frei2.contains(#"(regex "^/dev/tty")"#) && frei2.contains(#"(subpath "/Users/x/.claude")"#))
        // Nichts anderes ist frei: kein /private/tmp, kein /opt, kein /usr/local.
        #expect(!frei2.contains("/private/tmp") && !frei2.contains("/opt") && !frei2.contains("/usr/local"))
        let sperren = zeilen.filter { $0.hasPrefix("(deny file-write*") }.joined()
        for pfad in ["/Users/x/.claude/local", "/Users/x/.claude/local/claude", "/Users/x/.claude/ide",
                     "/opt/homebrew/lib/node_modules/@anthropic-ai/claude-code"] {
            #expect(sperren.contains("(subpath \"\(pfad)\")"), "\(pfad)")
        }
        // ~/.claude und ~/.claude.json bleiben beschreibbar (nicht als Programm gesperrt).
        #expect(!sperren.contains(#"(subpath "/Users/x/.claude.json")"#) && !sperren.contains(#"(subpath "/Users/x/.claude"))"#))
        #expect(Claudesperre.tmpParameter == "MOTHERSHIP_LAUF_TMP")
    }

    @Test func `Quellen profilEntschaerft: Anführungszeichen und Rückstriche in Pfaden`() {
        let p = Claudesperre.profil(kopie: #"/a"b"#, home: "/Users/x", erlaubtLesen: [#"/c\d"#])
        #expect(p.contains(#"(subpath "/a\"b")"#))
        #expect(p.contains(#"(subpath "/c\\d")"#))
        #expect(!p.contains(#""/a"b""#))
    }

    @Test func `Quellen antwortText: das Feld result aus --output-format json`() {
        #expect(ClaudeAbo.antwortText(Data(#"{"type":"result","result":"[]"}"#.utf8)) == "[]")
        #expect(ClaudeAbo.antwortText(Data(#"{"type":"result","subtype":"success","is_error":false,"result":"Hallo"}"#.utf8)) == "Hallo")
        #expect(ClaudeAbo.antwortText(Data(#"{"type":"result","subtype":"success","is_error":true,"result":"Not logged in"}"#.utf8)) == nil)
        #expect(ClaudeAbo.antwortText(Data("kaputt".utf8)) == nil)
    }

    @Test func `Quellen erlaubtLesen: Einstellungen von Claude Code, sein Paketordner und node`() throws {
        let fm = FileManager.default
        let wurzel = fm.temporaryDirectory.appendingPathComponent("claudesperre-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: wurzel) }
        let paket = wurzel.appendingPathComponent("lib/node_modules/@anthropic-ai/claude-code")
        try fm.createDirectory(at: paket.appendingPathComponent("dist"), withIntermediateDirectories: true)
        try fm.createDirectory(at: wurzel.appendingPathComponent("bin"), withIntermediateDirectories: true)
        try fm.createDirectory(at: wurzel.appendingPathComponent("node/v1/bin"), withIntermediateDirectories: true)
        try Data("#!/usr/bin/env node\n".utf8).write(to: paket.appendingPathComponent("dist/cli.js"))
        try Data("#!/bin/sh\n".utf8).write(to: wurzel.appendingPathComponent("node/v1/bin/node"))
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: wurzel.appendingPathComponent("node/v1/bin/node").path)
        let ort = wurzel.appendingPathComponent("bin/claude")
        try fm.createSymbolicLink(atPath: ort.path, withDestinationPath: "../lib/node_modules/@anthropic-ai/claude-code/dist/cli.js")
        let echt = { (u: URL) in Claudesperre.echterPfad(u.path) }
        let frei = try Claudesperre.erlaubtLesen(ort: ort.path, home: "/Users/x", pfad: wurzel.appendingPathComponent("node/v1/bin").path)
        #expect(frei.contains("/Users/x/.claude") && frei.contains("/Users/x/.claude.json"))
        #expect(frei.contains(echt(paket)))
        // Die Verknüpfung selbst muss lesbar sein, sonst startet `sandbox-exec` das Programm nicht.
        #expect(frei.contains(ort.path))
        // Das Profil behält die Verknüpfung und nimmt den aufgelösten Pfad dazu.
        let profil = Claudesperre.profil(kopie: wurzel.path, home: "/Users/x", erlaubtLesen: frei)
        #expect(profil.contains("(subpath \"\(ort.path)\")") && profil.contains("(subpath \"\(echt(wurzel))\")"))
        #expect(frei.contains(echt(wurzel.appendingPathComponent("node/v1"))))
        // Ein einzelnes Programm (ohne node): nur sein Ordner, kein node.
        let einzeln = wurzel.appendingPathComponent("versions/2.1")
        try fm.createDirectory(at: einzeln.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([0xCF, 0xFA, 0xED, 0xFE]).write(to: einzeln)
        let frei2 = try Claudesperre.erlaubtLesen(ort: einzeln.path, home: "/Users/x", pfad: wurzel.appendingPathComponent("node/v1/bin").path)
        #expect(frei2.contains(echt(einzeln.deletingLastPathComponent())) && !frei2.contains(echt(wurzel.appendingPathComponent("node/v1"))))
    }
    @Test func `Quellen erlaubtLesenZuWeit: Claude Code in ~/claude oder node in ~/bin gibt den Home-Ordner nicht frei`() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent("claudesperre-home-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: home) }
        try fm.createDirectory(at: home.appendingPathComponent("bin"), withIntermediateDirectories: true)
        try fm.createDirectory(at: home.appendingPathComponent("pakete/claude-code"), withIntermediateDirectories: true)
        // Claude Code direkt im Home-Ordner: sein Ordner wäre der Home-Ordner.
        let direkt = home.appendingPathComponent("claude")
        try Data([0xCF, 0xFA, 0xED, 0xFE]).write(to: direkt)
        #expect(throws: Claudesperre.Fehler.self) { try Claudesperre.erlaubtLesen(ort: direkt.path, home: home.path, pfad: nil) }
        // Claude Code über node, node in ~/bin: der Ordner über bin wäre der Home-Ordner.
        let skript = home.appendingPathComponent("pakete/claude-code/cli.js")
        try Data("#!/usr/bin/env node\n".utf8).write(to: skript)
        let node = home.appendingPathComponent("bin/node")
        try Data("#!/bin/sh\n".utf8).write(to: node)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: node.path)
        do {
            _ = try Claudesperre.erlaubtLesen(ort: skript.path, home: home.path, pfad: home.appendingPathComponent("bin").path)
            Issue.record("kein Fehler")
        } catch let fehler as Claudesperre.Fehler {
            guard case .zuWeit(let pfad) = fehler else { return }
            #expect(Claudesperre.echterPfad(pfad) == Claudesperre.echterPfad(home.path))
            #expect(fehler.satz.contains("claude.com/code"))
        }
    }
    @Test func `Quellen auswahlArgumente: ohne Werkzeuge, Antwort als JSON`() {
        let a = ClaudeAbo.auswahlArgumente
        #expect(a.starts(with: ["-p", "--output-format", "json"]))
        if let i = a.firstIndex(of: "--tools") { #expect(a[i + 1] == "") } else { Issue.record("--tools fehlt") }
        #expect(!a.contains("--allowedTools") && a.contains("--no-session-persistence") && a.contains("--strict-mcp-config"))
    }
    @Test func `Anmelden: das Skript startet die Anmeldung mit dem Abo, der Pfad sicher in Anführungszeichen`() {
        let s = ClaudeAbo.anmeldeSkript(ort: "/Users/x/Claude's Code/claude")
        #expect(s.hasPrefix("#!/bin/sh\n"))
        #expect(s.contains(#"'/Users/x/Claude'\''s Code/claude' auth login --claudeai"#))
        #expect(s.contains("-u ANTHROPIC_API_KEY"))
    }
    @Test func `Quellen auffrischArgumente: ohne Werkzeuge, kleinstes Modell, Antwort als JSON`() {
        let a = ClaudeAbo.auffrischArgumente
        #expect(a.starts(with: ["-p", "--output-format", "json"]))
        if let i = a.firstIndex(of: "--tools") { #expect(a[i + 1] == "") } else { Issue.record("--tools fehlt") }
        if let i = a.firstIndex(of: "--model") { #expect(a[i + 1] == "haiku") } else { Issue.record("--model fehlt") }
        #expect(!a.contains("--allowedTools") && a.contains("--no-session-persistence") && a.contains("--strict-mcp-config"))
        #expect(ClaudeAbo.auffrischFrage.hasPrefix("QUELLEN-ANMELDUNG"))
    }
    @Test func `Quellen startetUeberSkript: Shell-Skript ja, Node-Skript und Programm nein`() throws {
        let fm = FileManager.default
        let wurzel = fm.temporaryDirectory.appendingPathComponent("claudeskript-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: wurzel) }
        try fm.createDirectory(at: wurzel.appendingPathComponent("bin"), withIntermediateDirectories: true)
        let huelle = wurzel.appendingPathComponent("huelle")
        try Data("#!/bin/sh\nexec /woanders/claude \"$@\"\n".utf8).write(to: huelle)
        let nodeSkript = wurzel.appendingPathComponent("cli.js")
        try Data("#!/usr/bin/env node\n".utf8).write(to: nodeSkript)
        let node = wurzel.appendingPathComponent("bin/node")
        try Data("#!/bin/sh\n".utf8).write(to: node)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: node.path)
        let programm = wurzel.appendingPathComponent("claude")
        try Data([0xCF, 0xFA, 0xED, 0xFE]).write(to: programm)
        let link = wurzel.appendingPathComponent("bin/claude")
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "../huelle")
        let pfad = wurzel.appendingPathComponent("bin").path
        #expect(Claudesperre.startetUeberSkript(huelle.path, pfad: pfad))
        #expect(Claudesperre.startetUeberSkript(link.path, pfad: pfad))
        #expect(!Claudesperre.startetUeberSkript(nodeSkript.path, pfad: pfad))
        #expect(!Claudesperre.startetUeberSkript(programm.path, pfad: pfad))
        #expect(!Claudesperre.startetUeberSkript(wurzel.appendingPathComponent("fehlt").path, pfad: pfad))
    }
    @Test func `Quellen echterPfad: auch ein Pfad, den es noch nicht gibt, wird über seinen Ordner aufgelöst`() {
        // /tmp ist eine Verknüpfung auf /private/tmp; die Sperre prüft den echten Pfad, auch für Dateien, die erst entstehen.
        #expect(Claudesperre.echterPfad("/tmp/gibt-es-nicht-\(UUID().uuidString)/a.json").hasPrefix("/private/tmp/gibt-es-nicht-"))
        #expect(Claudesperre.echterPfad("/k/x") == "/k/x")
    }
}
