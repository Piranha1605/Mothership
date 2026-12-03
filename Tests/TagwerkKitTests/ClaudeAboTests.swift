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
}
