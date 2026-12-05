import Foundation

/// S-087: ein Schein-Claude für Prüflauf und Bilder: ein Shell-Skript in /tmp, das sich wie Claude Code verhält
/// (`auth status --json`, die Antwort im Strom). Es verrät in der Antwort, was es sieht: einen Schlüssel aus der
/// Umgebung (SCHLUESSEL), Dateien im Arbeitsordner (ORDNER=<namen mit Komma>), Werkzeuge (WERKZEUGE ohne `--tools`,
/// WERKZEUGE=<liste> mit einer Liste), den Verlauf (VERLAUF), Anweisungen auf der Befehlszeile (BEFEHLSZEILE) oder keine
/// lesbare Anweisungsdatei (OHNEANWEISUNG). Nie das echte Claude.
/// Eine Frage mit „ABBRUCH“ endet mitten in der Antwort mit Fehler; eine mit „LANGSAM“ wartet 20 Sekunden vor dem Schluss.
/// Eine Frage, die mit „QUELLEN-VORAUSWAHL“ oder „QUELLEN-PRUEFUNG“ beginnt, bekommt eine Zeile wie
/// `--output-format json`: `result` ist `[]` oder der Inhalt von `quellen-vorauswahl.antwort` bzw.
/// `quellen-pruefung.antwort` neben dem Skript (ein JSON-String); was das Skript sieht, steht im Feld `zusatz`. Jede solche
/// Frage, dazu die Auffrischung der Anmeldung („QUELLEN-ANMELDUNG“, Art `anmeldung`), schreibt es mit „=== <art><zusatz>“
/// nach stderr (in der Sperre darf es nirgends schreiben; der Selbsttest leitet stderr über `ClaudeLauf.fehlerProtokoll`
/// nach `quellen-fragen.txt`). FREI oder GESPERRT im Zusatz: ob es neben sich schreiben konnte, also außerhalb der Sperre
/// lief; MODELL=<name> mit `--model`. Liegt `quellen-<art>.fehler` daneben, endet es mit Fehler.
/// `claude mcp …` schreibt seine Argumente (mit Tab getrennt) als Zeile nach `mcp-aufrufe.txt`; `mcp remove` endet
/// mit Fehler wie bei einem Eintrag, den es nicht gibt.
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
        if [ "$1" = "mcp" ]; then
          { printf '%s\\t' "$@"; echo; } >> "$(dirname "$0")/mcp-aufrufe.txt"
          [ "$2" = "remove" ] && exit 1
          exit 0
        fi
        FRAGE=$(cat)
        ZUSATZ=""
        [ -n "$ANTHROPIC_API_KEY" ] && ZUSATZ="$ZUSATZ SCHLUESSEL"
        INHALT=$(ls -A | tr '\n' ',' | sed 's/,$//')
        [ -n "$INHALT" ] && ZUSATZ="$ZUSATZ ORDNER=$INHALT"
        case "$FRAGE" in *"Bisheriges Gespräch"*) ZUSATZ="$ZUSATZ VERLAUF" ;; esac
        DATEI=""
        VORHER=""
        WERKZEUGE="-"
        for a in "$@"; do
          [ "$a" = "--system-prompt" ] && ZUSATZ="$ZUSATZ BEFEHLSZEILE"
          [ "$VORHER" = "--system-prompt-file" ] && DATEI="$a"
          [ "$VORHER" = "--tools" ] && WERKZEUGE="$a"
          [ "$VORHER" = "--model" ] && ZUSATZ="$ZUSATZ MODELL=$a"
          VORHER="$a"
        done
        if [ "$WERKZEUGE" = "-" ]; then ZUSATZ="$ZUSATZ WERKZEUGE"; elif [ -n "$WERKZEUGE" ]; then ZUSATZ="$ZUSATZ WERKZEUGE=$WERKZEUGE"; fi
        [ -n "$DATEI" ] && [ -r "$DATEI" ] || ZUSATZ="$ZUSATZ OHNEANWEISUNG"
        case "$FRAGE" in QUELLEN-VORAUSWAHL*|QUELLEN-PRUEFUNG*|QUELLEN-ANMELDUNG*)
          HIER=$(dirname "$0")
          case "$FRAGE" in QUELLEN-VORAUSWAHL*) ART=vorauswahl ;; QUELLEN-PRUEFUNG*) ART=pruefung ;; *) ART=anmeldung ;; esac
          if ( : > "$HIER/.frei-$$" ) 2>/dev/null; then rm -f "$HIER/.frei-$$"; ZUSATZ="$ZUSATZ FREI"; else ZUSATZ="$ZUSATZ GESPERRT"; fi
          printf '=== %s%s\\n%s\\n' "$ART" "$ZUSATZ" "$FRAGE" >&2
          [ -f "$HIER/quellen-$ART.fehler" ] && exit 1
          ERGEBNIS='"[]"'
          [ -f "$HIER/quellen-$ART.antwort" ] && ERGEBNIS=$(cat "$HIER/quellen-$ART.antwort")
          printf '{"type":"result","subtype":"success","is_error":false,"result":%s,"zusatz":"%s"}\\n' "$ERGEBNIS" "$ZUSATZ"
          exit 0 ;;
        esac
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
