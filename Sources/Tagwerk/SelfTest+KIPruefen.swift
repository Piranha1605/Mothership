import AppKit
import TagwerkKit

/// S-091: „Mit KI prüfen“ mit der Schein-KI: ein Widerspruch wird ein Vorschlag, der ihn auf beiden Seiten vermerkt;
/// am Wiki ändert sich nichts, bis die Person übernimmt; „nichts gefunden“ und eine unbrauchbare Antwort; Abbrechen.
extension SelfTest {
    static func kiPruefen(model: AppModel) async {
        let wiki = model.wiki
        let ki = model.agentenTestKI
        guard let ordner = wiki.ordner, let ablage = wiki.vorschlagsablage else { return check("S-091 das Test-Wiki ist da", false) }
        func lesen(_ pfad: String) -> String { (try? String(contentsOf: ordner.appendingPathComponent(pfad), encoding: .utf8)) ?? "" }
        let router = "wiki/systeme/router-im-flur.md", nas = "wiki/systeme/nas-im-keller.md"
        let vorher = [lesen(router), lesen(nas), lesen("log.md")]
        let alteAntwort = ki.antwort, alteDauer = ki.dauer
        ki.antwort = TestDaten.kiPruefenWiderspruch
        ki.dauer = .milliseconds(2)
        wiki.kiFuerWiki = { ki }
        await wiki.laden()
        for alt in wiki.vorschlaege { ablage.entfernen(alt.id) }
        wiki.vorschlaegeLaden()

        wiki.pruefenZeigen()
        wiki.mitKIPruefen()
        check("S-091 Mit KI prüfen läuft (nur auf Klick)", wiki.kiPruefungLaeuft && !wiki.darfMitKIPruefen)
        await lange { !wiki.kiPruefungLaeuft }
        let vorschlag = wiki.vorschlaege.first { $0.quelle == nil }
        check("S-091 das Ergebnis ist ein Vorschlag und wird gezeigt; am Wiki ändert sich nichts",
              vorschlag != nil && wiki.nebenansicht == .vorschlag(vorschlag?.id) && [lesen(router), lesen(nas), lesen("log.md")] == vorher
                  && ki.rahmen.contains("=== BEFUND") && ki.rahmen.contains("Widerspruch"), wiki.kiPruefungFehler ?? "")
        check("S-091 der Widerspruch steht auf beiden Seiten, der Befund als Hinweis, Log „lint“",
              Set(vorschlag?.aenderungen.map(\.pfad) ?? []) == [router, nas]
                  && vorschlag?.aenderungen.allSatisfy { $0.nachher.contains("> Widerspruch:") } == true
                  && vorschlag?.befunde.first?.hasPrefix("Widerspruch:") == true && vorschlag?.warum.contains("einen Befund") == true
                  && vorschlag?.log?.contains("lint | Mit KI geprüft") == true,
              "\(vorschlag?.aenderungen.map(\.pfad) ?? []) \(vorschlag?.log ?? "")")
        if vorschlag != nil {
            let rueck = UndoManager()
            rueck.groupsByEvent = false
            wiki.vorschlagUebernehmen(undo: rueck)
            await lange { lesen(router).contains("> Widerspruch:") }
            check("S-091 übernommen: beide Seiten haben den Vermerk, das Log den Eintrag „lint“",
                  lesen(router).contains("[[nas-im-keller]]") && lesen(nas).contains("[[router-im-flur]]") && lesen("log.md").contains("lint | Mit KI geprüft"))
            rueck.undo()
            await lange { lesen(router) == vorher[0] }
            check("S-091 ⌘Z nimmt es zurück", [lesen(router), lesen(nas), lesen("log.md")] == vorher)
            if let wieder = wiki.vorschlaege.first(where: { $0.quelle == nil }) { ablage.entfernen(wieder.id) }
            wiki.vorschlaegeLaden()
        }

        // Nichts gefunden; unbrauchbare Antwort; Abbrechen.
        ki.antwort = "=== ENDE"
        wiki.mitKIPruefen()
        await lange { !wiki.kiPruefungLaeuft }
        check("S-091 nichts gefunden: kein Vorschlag, ein Satz dazu", wiki.kiPruefungNichts && wiki.vorschlaege.isEmpty)
        ki.antwort = "Sieht gut aus."
        wiki.mitKIPruefen()
        await lange { !wiki.kiPruefungLaeuft }
        check("S-091 eine unbrauchbare Antwort: ein Hinweis, kein Vorschlag", wiki.kiPruefungFehler != nil && wiki.vorschlaege.isEmpty)
        ki.antwort = TestDaten.kiPruefenWiderspruch
        ki.dauer = .seconds(3)
        wiki.mitKIPruefen()
        try? await Task.sleep(for: .milliseconds(200))
        wiki.kiPruefenAbbrechen()
        try? await Task.sleep(for: .milliseconds(300))
        check("S-091 Abbrechen: nichts läuft mehr, nichts wird abgelegt", !wiki.kiPruefungLaeuft && wiki.vorschlaege.isEmpty && wiki.darfMitKIPruefen)
        check("S-091 Bearbeiten > Wiki mit KI prüfen (⌃⇧⌘K)", Self.menuepunkte().contains {
            $0.title == "Wiki mit KI prüfen" && $0.keyEquivalent == "k" && $0.keyEquivalentModifierMask == [.command, .shift, .control]
        })

        // Mit Claude: eine Seite mit „cloud: false“ geht nicht mit, die anderen schon; ohne Claude alle.
        let geheim = Wikiseite.neu(titel: "Geheim", art: .entity, ordner: "systeme", datum: "2026-12-01", text: "# Geheim\n\nx\n")
        let lage = Wikiingest.Lage(dateien: [router, "wiki/systeme/geheim.md"],
                                   texte: [router: vorher[0], "wiki/systeme/geheim.md": Kopfzeile.setzen("cloud", "false", in: geheim)],
                                   themen: [], stamm: [], agents: nil)
        let mitClaude = (try? WikiModell.kiTexte(lage, claude: true)) ?? [:]
        let ohneClaude = (try? WikiModell.kiTexte(lage, claude: false)) ?? [:]
        check("S-091 mit Claude bleibt eine Seite mit „cloud: false“ draußen", mitClaude.keys.sorted() == [router] && ohneClaude.count == 2)

        // Aufräumen.
        wiki.kiPruefungFehler = nil
        wiki.kiPruefungNichts = false
        ki.antwort = alteAntwort
        ki.dauer = alteDauer
        wiki.kiFuerWiki = { [weak model] in model?.neuerAnbieter(fuer: .wiki) }
        wiki.nebenansicht = nil
        await wiki.laden()
    }
}
