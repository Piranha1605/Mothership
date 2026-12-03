import Foundation

/// S-087: ein Schein-Claude für Prüflauf und Bilder: ein Shell-Skript in /tmp, das sich wie Claude Code verhält
/// (`auth status --json`, die Antwort im Strom). Es verrät in der Antwort, was es sieht: einen Schlüssel aus der
/// Umgebung (SCHLUESSEL), Dateien im Arbeitsordner (ORDNER), Werkzeuge (WERKZEUGE), den Verlauf (VERLAUF), Anweisungen
/// auf der Befehlszeile (BEFEHLSZEILE) oder keine lesbare Anweisungsdatei (OHNEANWEISUNG). Nie das echte Claude.
/// Eine Frage mit „ABBRUCH“ endet mitten in der Antwort mit Fehler; eine mit „LANGSAM“ wartet 20 Sekunden vor dem Schluss.
extension TestDaten {
    static let scheinClaudeAntwort = "Hallo aus dem Abo."

    /// Der Ordner der Schein-Claudes dieses Prüflaufs.
    static var scheinClaudeOrdner: URL {
        URL(fileURLWithPath: "/tmp/Tagwerk-claude-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
    }

    /// Legt das Skript an und gibt seinen Pfad zurück. `angemeldet`: was `auth status` meldet.
    static func scheinClaude(angemeldet: Bool = true) -> String? {
        guard Store.isOverridden else { return nil }
        let ordner = scheinClaudeOrdner
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        let pfad = ordner.appendingPathComponent(angemeldet ? "claude" : "claude-abgemeldet").path
        let status = angemeldet ? #"{"loggedIn": true, "authMethod": "claude.ai", "email": "x@example.com"}"# : #"{"loggedIn": false}"#
        let skript = """
        #!/bin/sh
        if [ "$1" = "auth" ]; then echo '\(status)'; exit 0; fi
        FRAGE=$(cat)
        ZUSATZ=""
        [ -n "$ANTHROPIC_API_KEY" ] && ZUSATZ="$ZUSATZ SCHLUESSEL"
        [ -n "$(ls -A)" ] && ZUSATZ="$ZUSATZ ORDNER"
        case " $* " in *" --tools  "*) ;; *) ZUSATZ="$ZUSATZ WERKZEUGE" ;; esac
        case "$FRAGE" in *"Bisheriges Gespräch"*) ZUSATZ="$ZUSATZ VERLAUF" ;; esac
        DATEI=""
        VORHER=""
        for a in "$@"; do
          [ "$a" = "--system-prompt" ] && ZUSATZ="$ZUSATZ BEFEHLSZEILE"
          [ "$VORHER" = "--system-prompt-file" ] && DATEI="$a"
          VORHER="$a"
        done
        [ -n "$DATEI" ] && [ -r "$DATEI" ] || ZUSATZ="$ZUSATZ OHNEANWEISUNG"
        echo '{"type":"system","subtype":"init"}'
        for w in Hallo aus dem Abo.$ZUSATZ; do
          printf '{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"%s"}}}\\n' "$w "
        done
        case "$FRAGE" in *ABBRUCH*) exit 1 ;; esac
        case "$FRAGE" in *LANGSAM*) sleep 20 ;; esac
        echo '{"type":"result","subtype":"success","is_error":false,"result":"fertig"}'
        """
        guard (try? skript.write(toFile: pfad, atomically: true, encoding: .utf8)) != nil else { return nil }
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: pfad)
        return pfad
    }
}
