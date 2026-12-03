import AppKit
import TagwerkKit

/// S-089: „Wiki prüfen“ im Test-Wiki: eine Seite mit Fehlern anlegen, prüfen, einzeln und alles beheben, ⌘Z.
extension SelfTest {
    static func pruefen(model: AppModel) async {
        let wiki = model.wiki
        guard let ordner = wiki.ordner else { return check("S-089 das Test-Wiki ist da", false) }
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
        await wiki.laden()

        // Erst das Test-Wiki, wie es ist.
        wiki.pruefenZeigen()
        await lange { wiki.pruefung != nil && !wiki.pruefungLaeuft }
        let vorher = wiki.pruefung?.funde ?? []
        check("S-089 „Wiki prüfen“ zeigt rechts die Prüfung und prüft", wiki.nebenansicht == .pruefen && wiki.pruefung != nil
              && (wiki.pruefung?.seiten ?? 0) == wiki.wiki?.seiten.count)
        check("S-089 Bearbeiten > Wiki prüfen (⇧⌘K)", Self.menuepunkte().contains {
            $0.title == "Wiki prüfen" && $0.keyEquivalent == "k" && $0.keyEquivalentModifierMask == [.command, .shift]
        })

        // Eine Seite mit Fehlern: nicht im Inhaltsverzeichnis, Tags passen nicht zum Ordner, ein Feld fehlt.
        let pfad = "wiki/systeme/pruef-probe.md"
        let text = "---\ntitle: \"Prüfprobe\"\ntype: concept\ncreated: 2026-12-01\ntags: [netz]\nsources: []\n---\n\n# Prüfprobe\n\nHängt am [[router-im-flur]].\n"
        try? Data(text.utf8).write(to: ordner.appendingPathComponent(pfad))
        let anfang = stand()
        await wiki.laden()
        await wiki.pruefen()
        let funde = Set(wiki.pruefung?.funde.filter { $0.pfad == pfad }.map(\.art) ?? [])
        check("S-089 eine Seite mit Fehlern: genau diese Funde",
              funde == [.nichtImIndex, .tagsFalsch, .feldFehlt, .keinEingehenderLink], funde.map(\.rawValue).sorted().joined(separator: ", "))

        // Einzeln beheben: nur das Inhaltsverzeichnis ändert sich; ⌘Z nimmt es zurück.
        if let fund = wiki.pruefung?.funde.first(where: { $0.pfad == pfad && $0.art == .nichtImIndex }) {
            wiki.beheben(fund, undo: rueck)
            await lange { wiki.pruefung?.funde.contains(fund) == false }
            let danach = stand()
            check("S-089 Beheben trägt die Seite ins Inhaltsverzeichnis ein und ändert sonst nichts",
                  danach["index.md"]?.contains("[[pruef-probe]]") == true && danach.filter { anfang[$0.key] != $0.value }.map(\.key) == ["index.md"]
                      && wiki.pruefung?.funde.contains(fund) == false)
            rueck.undo()
            await lange { wiki.pruefung?.funde.contains(fund) == true }
            check("S-089 ⌘Z nimmt das Beheben zurück, die Prüfung zeigt den Fund wieder", stand() == anfang && wiki.pruefung?.funde.contains(fund) == true)
        } else {
            check("S-089 der Fund „Fehlt im Inhaltsverzeichnis“ ist da", false)
        }

        // Alles beheben: alle behebbaren Funde weg, in einem Schritt; vorher eine Version der Seite; ⌘Z nimmt alles zurück.
        let behebbar = wiki.behebbareFunde
        wiki.allesBeheben(undo: rueck)
        await lange { wiki.behebbareFunde == 0 }
        let seite = (try? String(contentsOf: ordner.appendingPathComponent(pfad), encoding: .utf8)) ?? ""
        check("S-089 Alles beheben behebt, was sicher geht, und lässt den Rest stehen",
              behebbar >= 3 && wiki.behebbareFunde == 0 && seite.contains("tags: [systeme, netz]") && seite.contains("updated: ")
                  && wiki.pruefung?.funde.contains { $0.pfad == pfad && $0.art == .keinEingehenderLink } == true, "\(behebbar)")
        check("S-089 vor dem Beheben hebt Mothership eine Version der Seite auf",
              wiki.versionsablage?.liste(pfad).contains { $0.anlass == .beheben } == true)
        rueck.undo()
        await lange { wiki.behebbareFunde == behebbar }
        check("S-089 ⌘Z nimmt Alles beheben in einem Schritt zurück", stand() == anfang && wiki.behebbareFunde == behebbar)

        // Aufräumen: die Probe weg, die Prüfung wie am Anfang.
        try? fm.removeItem(at: ordner.appendingPathComponent(pfad))
        await wiki.laden()
        await wiki.pruefen()
        check("S-089 ohne die Probe wieder die Funde von vorher", Set(wiki.pruefung?.funde ?? []) == Set(vorher))
        wiki.nebenansicht = nil
    }
}
