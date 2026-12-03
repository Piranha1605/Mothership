import AppKit
import TagwerkKit

/// S-088: ein von Hand gebauter Vorschlag im Test-Wiki: ablegen (nicht im Wiki), teilweise und ganz übernehmen, ⌘Z,
/// ein Konflikt mit einer inzwischen geänderten Seite, verwerfen. Aufgerufen von `version8` nach dem Eingang.
extension SelfTest {
    static func vorschlaege(model: AppModel) async {
        let wiki = model.wiki
        guard let ordner = wiki.ordner, let ablage = wiki.vorschlagsablage else { return check("S-088 das Test-Wiki ist da", false) }
        let fm = FileManager.default
        func stand() -> [String: String] {
            var alle: [String: String] = [:]
            for pfad in fm.enumerator(atPath: ordner.path)?.compactMap({ $0 as? String }) ?? [] where pfad.hasSuffix(".md") {
                alle[pfad] = try? String(contentsOf: ordner.appendingPathComponent(pfad), encoding: .utf8)
            }
            return alle
        }
        func lesen(_ pfad: String) -> String? { try? String(contentsOf: ordner.appendingPathComponent(pfad), encoding: .utf8) }
        let rueck = UndoManager()
        rueck.groupsByEvent = false
        await wiki.laden()
        for alt in wiki.vorschlaege { ablage.entfernen(alt.id) }
        wiki.vorschlaegeLaden()

        // Leer: die Ansicht sagt, woher Vorschläge kommen.
        wiki.vorschlagZeigen(nil)
        check("S-088 ohne Vorschlag zeigt die Ansicht „Keine Vorschläge“", wiki.nebenansicht == .vorschlag(nil) && wiki.gezeigterVorschlag == nil)

        guard let vorschlag = TestDaten.wikiVorschlag(wiki) else { return check("S-088 der Testvorschlag lässt sich bauen", false) }
        let neu = vorschlag.aenderungen[0].pfad, seite = vorschlag.aenderungen[1].pfad
        let anfang = stand()
        wiki.vorschlagAblegen(vorschlag)
        check("S-088 ein Vorschlag liegt in Motherships Datenordner, nicht im Wiki, und steht in der Liste",
              wiki.vorschlaege.map(\.id) == [vorschlag.id] && stand() == anfang
                  && ablage.ordner.path.hasPrefix(WikiModell.datenordner.path) && Vorschlagsablage(ordner: ablage.ordner).liste() == [vorschlag])

        // Zeigen: jede Änderung, die Menübefehle gehen.
        wiki.vorschlagZeigen(vorschlag.id)
        await lange { MenuState.shared.wikiVorschlagOffen }
        check("S-088 ein Vorschlag zeigt seine Änderungen; Übernehmen und Verwerfen im Menü",
              wiki.gezeigterVorschlag == vorschlag && wiki.vorschlagUebernehmbar && MenuState.shared.wikiVorschlagOffen
                  && !wiki.darfBearbeiten && !wiki.darfPflegen)
        let befehle = Self.menuepunkte()
        check("S-088 Gehe zu > Vorschläge (⌥⌘J), Wiki-Vorschlag übernehmen (⌘↩) und verwerfen",
              befehle.contains { $0.title == "Vorschläge" && $0.keyEquivalent == "j" && $0.keyEquivalentModifierMask == [.command, .option] }
                  && befehle.contains { $0.title == "Wiki-Vorschlag übernehmen" && $0.keyEquivalent == "\r" && $0.keyEquivalentModifierMask == [.command] }
                  && befehle.contains { $0.title == "Wiki-Vorschlag verwerfen" })

        // Teilweise: nur die neue Seite und das Inhaltsverzeichnis; das Log bleibt (es kommt nur mit allem mit).
        wiki.vorschlagAenderungUmschalten(seite)
        wiki.vorschlagUebernehmen(undo: rueck)
        await lange { wiki.vorschlaege.isEmpty }
        check("S-088 teilweise übernehmen schreibt nur die gewählten Änderungen",
              lesen(neu) == vorschlag.aenderungen[0].nachher && lesen("index.md") == vorschlag.aenderungen[2].nachher
                  && lesen(seite) == anfang[seite] && lesen("log.md") == anfang["log.md"] && wiki.vorschlaege.isEmpty)
        rueck.undo()
        await lange { !wiki.vorschlaege.isEmpty }
        check("S-088 ⌘Z nimmt das Übernehmen zurück und bringt den Vorschlag wieder",
              stand() == anfang && wiki.vorschlaege.map(\.id) == [vorschlag.id] && wiki.gezeigterVorschlag?.id == vorschlag.id,
              Set(stand().keys).symmetricDifference(anfang.keys).joined(separator: ", "))

        // Alles: drei Dateien und die Log-Zeile; vorher eine Version der geänderten Seite.
        wiki.vorschlagAbgewaehlt = []
        wiki.vorschlagUebernehmen(undo: rueck)
        await lange { wiki.vorschlaege.isEmpty }
        check("S-088 alles übernehmen schreibt Seiten, Inhaltsverzeichnis und eine Zeile ans Log",
              vorschlag.aenderungen.allSatisfy { lesen($0.pfad) == $0.nachher }
                  && lesen("log.md") == Wikivorschlag.logAngehaengt(vorschlag.log ?? "", an: anfang["log.md"] ?? ""))
        check("S-088 vor dem Übernehmen hebt Mothership eine Version der geänderten Seite auf",
              wiki.versionsablage?.liste(seite).contains { $0.anlass == .vorschlag } == true)
        rueck.undo()
        await lange { !wiki.vorschlaege.isEmpty }
        check("S-088 ⌘Z nimmt alles zurück, auch die Log-Zeile", stand() == anfang && wiki.vorschlaege.count == 1)
        check("S-088 nach ⌘Z liest die Ansicht die Platte frisch (nichts steht „schon so im Wiki“)",
              wiki.gezeigterVorschlag?.id == vorschlag.id && vorschlag.schonDa(jetzt: wiki.vorschlagJetzt).isEmpty && wiki.vorschlagUebernehmbar)
        // Wiederholen, dann wieder Rückgängig: der Vorschlag kommt jedes Mal zurück.
        rueck.redo()
        await lange { wiki.vorschlaege.isEmpty }
        check("S-088 Wiederholen schreibt den Vorschlag wieder", vorschlag.aenderungen.allSatisfy { lesen($0.pfad) == $0.nachher } && wiki.vorschlaege.isEmpty)
        rueck.undo()
        await lange { !wiki.vorschlaege.isEmpty }
        check("S-088 Rückgängig nach Wiederholen bringt Wiki und Vorschlag zurück",
              stand() == anfang && wiki.vorschlaege.map(\.id) == [vorschlag.id] && Vorschlagsablage(ordner: ablage.ordner).liste().count == 1)

        // Konflikt: die Seite wurde inzwischen von Hand geändert; sie bleibt, der Rest kommt.
        let vonHand = (anfang[seite] ?? "") + "\nVon Hand ergänzt.\n"
        try? Data(vonHand.utf8).write(to: ordner.appendingPathComponent(seite))
        wiki.vorschlagZeigen(vorschlag.id)
        check("S-088 eine inzwischen geänderte Seite wird als Konflikt gezeigt",
              vorschlag.konflikte(jetzt: wiki.vorschlagJetzt) == [seite])
        wiki.vorschlagUebernehmen(undo: rueck)
        await lange { wiki.vorschlaege.isEmpty }
        check("S-088 eine inzwischen geänderte Seite wird nie still überschrieben",
              lesen(seite) == vonHand && lesen(neu) == vorschlag.aenderungen[0].nachher)
        check("S-088 mit einem Konflikt kommt keine Log-Zeile (nur wenn alles übernommen wird)", lesen("log.md") == anfang["log.md"])
        rueck.undo()
        await lange { !wiki.vorschlaege.isEmpty }
        try? Data((anfang[seite] ?? "").utf8).write(to: ordner.appendingPathComponent(seite))

        // Nach dem Zeigen von Hand geändert: Übernehmen tut nichts, die Ansicht zeigt jetzt den Konflikt.
        wiki.vorschlagZeigen(vorschlag.id)
        try? Data(vonHand.utf8).write(to: ordner.appendingPathComponent(seite))
        wiki.vorschlagUebernehmen(undo: rueck)
        check("S-088 ein Konflikt, der beim Zeigen noch nicht zu sehen war, hält das Übernehmen an",
              lesen(neu) == nil && wiki.vorschlaege.count == 1 && vorschlag.konflikte(jetzt: wiki.vorschlagJetzt) == [seite])
        try? Data((anfang[seite] ?? "").utf8).write(to: ordner.appendingPathComponent(seite))

        // Verwerfen: am Wiki ändert sich nichts; ⌘Z holt den Vorschlag zurück.
        wiki.vorschlagZeigen(vorschlag.id)
        wiki.vorschlagVerwerfen(undo: rueck)
        check("S-088 Verwerfen nimmt den Vorschlag weg, das Wiki bleibt", wiki.vorschlaege.isEmpty && stand() == anfang
              && wiki.nebenansicht == .vorschlag(nil))
        rueck.undo()
        check("S-088 ⌘Z holt einen verworfenen Vorschlag zurück", wiki.vorschlaege.map(\.id) == [vorschlag.id])
        // Eine Seite wählen zeigt wieder die Seite.
        wiki.gewaehlt = seite
        check("S-088 eine Seite wählen schließt die Vorschläge", wiki.nebenansicht == nil)
        ablage.entfernen(vorschlag.id)
        wiki.vorschlaegeLaden()
        await wiki.laden()
    }

    /// Alle Menüpunkte der Menüleiste (auch in Untermenüs).
    static func menuepunkte(_ menue: NSMenu? = NSApp.mainMenu) -> [NSMenuItem] {
        (menue?.items ?? []).flatMap { [$0] + menuepunkte($0.submenu) }
    }
}
