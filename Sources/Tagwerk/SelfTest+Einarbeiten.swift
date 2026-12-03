import AppKit
import TagwerkKit

/// S-090: eine Quelle aus dem Eingang mit der Schein-KI einarbeiten: von selbst, als Vorschlag, übernehmen, prüfen, ⌘Z;
/// eine schlechte Antwort wird gerichtet; Verwerfen lässt die Quelle liegen; eine unbrauchbare Antwort ist ein Fehler.
extension SelfTest {
    static func einarbeiten(model: AppModel) async {
        let wiki = model.wiki
        let ki = model.agentenTestKI
        guard let ordner = wiki.ordner, let ablage = wiki.vorschlagsablage else { return check("S-090 das Test-Wiki ist da", false) }
        let fm = FileManager.default
        func stand() -> [String: String] {
            var alle: [String: String] = [:]
            for pfad in fm.enumerator(atPath: ordner.path)?.compactMap({ $0 as? String }) ?? [] where pfad.hasSuffix(".md") {
                alle[pfad] = try? String(contentsOf: ordner.appendingPathComponent(pfad), encoding: .utf8)
            }
            return alle
        }
        let rueck = UndoManager()
        rueck.groupsByEvent = false
        let alteAntwort = ki.antwort, alteDauer = ki.dauer
        ki.antwort = TestDaten.einarbeitenGut
        ki.dauer = .milliseconds(2)
        wiki.kiFuerWiki = { ki }
        await wiki.laden()
        for alt in wiki.vorschlaege { ablage.entfernen(alt.id) }
        wiki.vorschlaegeLaden()
        let quelle = "raw/artikel-glasfaser.md"
        let andere = wiki.neueQuellen.filter { $0 != quelle }
        guard wiki.neueQuellen.contains(quelle) else { return check("S-090 die Quelle liegt im Eingang", false) }
        let anfang = stand()
        await wiki.pruefen()
        let fundeVorher = Set(wiki.pruefung?.funde ?? [])

        // Von selbst: die anderen Quellen liegen gelassen, dann arbeitet die KI die eine ein.
        for pfad in andere { wiki.eingangLiegenSetzen(pfad, true) }
        wiki.eingangVonSelbst = true
        wiki.eingangWeiter()
        check("S-090 von selbst: die KI arbeitet die neue Quelle ein", wiki.eingangInArbeit == quelle)
        await lange { wiki.hatVorschlag(quelle) && wiki.eingangInArbeit == nil }
        wiki.eingangVonSelbst = false
        let vorschlag = wiki.vorschlaege.first { $0.quelle == quelle }
        check("S-090 das Ergebnis ist ein Vorschlag; am Wiki ändert sich nichts",
              vorschlag != nil && stand() == anfang && WikiEingangZeile.stand(quelle, wiki: wiki) == .vorschlag
                  && ki.rahmen.contains("=== NEU") && ki.rahmen.contains("[[router-im-flur]]"))
        check("S-090 der Vorschlag: Quellseite, neue Seite, Ergänzung beim Router, Inhaltsverzeichnis, Log „ingest“",
              Set(vorschlag?.aenderungen.map(\.pfad) ?? []) == ["wiki/systeme/glasfaser-im-haus-artikel.md", "wiki/systeme/glasfaseranschluss.md",
                                                                 "wiki/systeme/router-im-flur.md", "index.md"]
                  && vorschlag?.log?.contains("ingest | Glasfaser im Haus") == true && vorschlag?.hinweise.isEmpty == true,
              "\(vorschlag?.aenderungen.map(\.pfad) ?? []) \(vorschlag?.hinweise ?? [])")

        // Übernehmen: die Quelle ist eingearbeitet, die Prüfung findet nichts Neues, das Log hat den Eintrag.
        if let vorschlag {
            wiki.vorschlagZeigen(vorschlag.id)
            wiki.vorschlagUebernehmen(undo: rueck)
            await lange { !wiki.hatVorschlag(quelle) && !wiki.neueQuellen.contains(quelle) }
            await wiki.pruefen()
            let neu = Set(wiki.pruefung?.funde ?? []).subtracting(fundeVorher)
            let log = (try? String(contentsOf: ordner.appendingPathComponent("log.md"), encoding: .utf8)) ?? ""
            check("S-090 übernommen: die Quelle ist aus dem Eingang, die Prüfung findet nichts Neues, Log-Eintrag „ingest“",
                  !wiki.neueQuellen.contains(quelle) && neu.isEmpty && log.contains("ingest | Glasfaser im Haus"),
                  neu.map(\.skriptzeile).joined(separator: "; "))
            rueck.undo()
            await lange { wiki.neueQuellen.contains(quelle) }
            check("S-090 ⌘Z nimmt alles zurück; die Quelle steht wieder im Eingang", stand() == anfang && wiki.hatVorschlag(quelle))
            if let wieder = wiki.vorschlaege.first(where: { $0.quelle == quelle }) { ablage.entfernen(wieder.id) }
            wiki.vorschlaegeLaden()
        }

        // Schlechte Antwort: gerichtet (lesbarer Titel, Dateiname klein mit Bindestrich, Thema, Tags, eine Quellseite).
        ki.antwort = TestDaten.einarbeitenSchlecht
        wiki.quelleVerarbeiten(quelle)
        await lange { wiki.hatVorschlag(quelle) || wiki.eingangFehler[quelle] != nil }
        let schlecht = wiki.vorschlaege.first { $0.quelle == quelle }
        let pfade = schlecht?.aenderungen.map(\.pfad) ?? []
        let seite = schlecht?.aenderungen.first { $0.pfad.hasSuffix("glasfaser-artikel.md") }?.nachher ?? ""
        check("S-090 eine schlechte Antwort wird gerichtet: Titel, Dateiname, Thema, Tags, Quellseite",
              pfade.contains { $0.hasPrefix("wiki/neXt/") || $0.hasPrefix("wiki/next/") } && !pfade.contains { $0.contains("irgendwo") || $0.contains("_") }
                  && seite.contains("title: \"Glasfaser artikel\"") && seite.contains("updated: ")
                  && pfade.contains { $0.hasSuffix("glasfaser-im-haus.md") } && pfade.contains("index.md"), pfade.joined(separator: ", "))

        // Verwerfen: die Quelle bleibt liegen (die KI nimmt sie nicht gleich wieder); ⌘Z holt beides zurück.
        if let schlecht {
            wiki.vorschlagZeigen(schlecht.id)
            wiki.vorschlagVerwerfen(undo: rueck)
            check("S-090 Verwerfen lässt die Quelle liegen", wiki.eingangLiegen.contains(quelle) && !wiki.hatVorschlag(quelle)
                  && WikiEingangZeile.stand(quelle, wiki: wiki) == .liegt)
            rueck.undo()
            check("S-090 ⌘Z holt den Vorschlag zurück und die Quelle liegt nicht mehr", !wiki.eingangLiegen.contains(quelle) && wiki.hatVorschlag(quelle))
            ablage.entfernen(schlecht.id)
            wiki.vorschlaegeLaden()
        }

        // Eine Antwort ohne Format: ein Fehler an der Quelle, kein Vorschlag.
        ki.antwort = "Dazu kann ich leider nichts sagen."
        wiki.quelleVerarbeiten(quelle)
        await lange { wiki.eingangFehler[quelle] != nil || wiki.hatVorschlag(quelle) }
        check("S-090 eine unbrauchbare Antwort: kein Vorschlag, ein Hinweis an der Quelle",
              !wiki.hatVorschlag(quelle) && { if case .fehler = WikiEingangZeile.stand(quelle, wiki: wiki) { true } else { false } }())
        check("S-090 Ablage > Quelle jetzt verarbeiten (⌥⌘U)", Self.menuepunkte().contains {
            $0.title == "Quelle jetzt verarbeiten" && $0.keyEquivalent == "u" && $0.keyEquivalentModifierMask == [.command, .option]
        })

        // Aufräumen.
        wiki.eingangFehler = [:]
        for pfad in andere { wiki.eingangLiegenSetzen(pfad, false) }
        ki.antwort = alteAntwort
        ki.dauer = alteDauer
        wiki.kiFuerWiki = { [weak model] in model?.neuerAnbieter(fuer: .wiki) }
        await wiki.laden()
    }
}
