import AppKit
import KIFinderKit

/// Klickprobe der Seite Modelle (S-044 bis S-047): jede Zeile des Abschnitts Modelle in der Seitenleiste und jede
/// Tabellenzeile über die Listen gewählt, dann die Menübefehle über die echte Menüleiste. Die Schein-Modelle liegen in
/// „<APP_STORE>-modelle-home“ (`ModellFixture`, alle Programme).
extension ClickProbe {
    static func modelle(model: AppModel, sidebar: NSTableView, window: NSWindow) async {
        let modelle = model.modelle
        await modelle.scanFinished()
        guard modelle.seiten.count > 2 else {
            return check("S-044 die Schein-Modelle sind gefunden", false, "\(modelle.seiten.count) Seiten")
        }

        // Die Zeilen nach den Seiten oben: „Alle Modelle“, „Laden“ (S-048, eigener Abschnitt in ClickProbe+Laden), dann jedes Programm.
        let waehlbar = (0..<sidebar.numberOfRows).filter { selectable(row: $0, in: sidebar) }
        // S-055: davor steht der Abschnitt E-Mail (ClickProbe+Mail.swift), danach „Zuletzt geöffnet“: von hinten zählen.
        let vorModellen = waehlbar.count - (modelle.seiten.count + 1) - model.notizen.seitenleiste.count
        var zeilen = Array(waehlbar.dropFirst(vorModellen).prefix(modelle.seiten.count + 1))
        if zeilen.count > 1 { zeilen.remove(at: 1) }
        var erreicht = 0
        for (zeile, seite) in zip(zeilen, modelle.seiten).reversed() {
            await click(row: zeile, in: sidebar)
            if modelle.seite == seite && model.sidebar == nil { erreicht += 1 } else {
                check("S-044 Klick auf „\(seite.titel)“ in der Seitenleiste zeigt seine Modelle", false,
                      "gezeigt: \(modelle.seite?.titel ?? "keine Modelle-Seite")")
            }
        }
        check("S-044 jede Zeile im Abschnitt Modelle (\(modelle.seiten.count)) zeigt ihre Modelle", erreicht == modelle.seiten.count,
              "\(erreicht) von \(modelle.seiten.count)")
        check("S-044 „Alle Modelle“ ist zuletzt gewählt, die Seiten oben nicht", modelle.seite == .alle && model.sidebar == nil)

        // Jede Zeile der Tabelle (die Tabelle mit fünf Spalten), Info zeigt das Modell.
        guard let tabelle = allTables(in: window.contentView ?? NSView()).first(where: { $0.tableColumns.count == 5 }) else {
            return check("S-044 die Tabelle der Modelle ist zu sehen", false)
        }
        let liste = modelle.visibleModels
        check("S-044 die Tabelle zeigt alle Modelle", tabelle.numberOfRows == liste.count, "\(tabelle.numberOfRows) Zeilen, \(liste.count) Modelle")
        var gefolgt = 0
        for zeile in 0..<min(tabelle.numberOfRows, liste.count) {
            tabelle.scrollRowToVisible(zeile)
            tabelle.selectRowIndexes(IndexSet(integer: zeile), byExtendingSelection: false)
            try? await Task.sleep(for: .milliseconds(150))
            if modelle.selection == liste[zeile].id && modelle.selectedModel != nil { gefolgt += 1 } else {
                check("S-044 Klick auf die Zeile „\(liste[zeile].name)“ wählt das Modell", false)
            }
        }
        check("S-044 jede Tabellenzeile wählt ihr Modell für Info", gefolgt == liste.count, "\(gefolgt) von \(liste.count)")

        // S-045: Ablage > Im Finder zeigen (⌥⌘F) und In den Papierkorb legen… (⌥⌘P), Return bestätigt.
        if let qwen = liste.firstIndex(where: { $0.name == "qwen3:32b" }) {
            await click(row: qwen, in: tabelle)
            if await performMenu(key: "f", modifiers: [.command, .option]) {
                check("S-045 ⌥⌘F zeigt die Modelldatei im Finder (im Prüflauf gemerkt)", FinderZeigen.imPruefLauf.last == liste[qwen].location)
            } else {
                check("S-045 Im Finder zeigen (⌥⌘F) steht im Menü Ablage", false)
            }
            if await performMenu(key: "p", modifiers: [.command, .option]) {
                for _ in 0..<20 where window.attachedSheet == nil { try? await Task.sleep(for: .milliseconds(100)) }
                try? await Task.sleep(for: .milliseconds(500))
                // Return gilt dem Standardknopf; ein Blatt einer App im Hintergrund ist nie „key“ und nimmt keine Tasten.
                // Darum prüft die Probe, welcher Knopf der Standardknopf ist, und klickt ihn (wie KIFinders Klickprobe).
                let standard = window.attachedSheet?.defaultButtonCell
                check("S-045 ⌥⌘P fragt am Fenster; Return heißt „In den Papierkorb legen“", standard?.title == "In den Papierkorb legen",
                      standard?.title ?? "kein Standardknopf, Frage \(modelle.trashQuestion != nil)")
                if let knopf = standard?.controlView as? NSButton {
                    knopf.performClick(nil)
                    try? await Task.sleep(for: .milliseconds(300))
                    await modelle.trashFinished()
                    check("S-045 der Standardknopf legt das Modell in den Papierkorb, die Zeile geht",
                          !modelle.result.models.contains { $0.name == "qwen3:32b" } && window.attachedSheet == nil
                            && tabelle.numberOfRows == modelle.visibleModels.count, "\(tabelle.numberOfRows) Zeilen")
                } else {
                    modelle.trashQuestion = nil
                }
            } else {
                check("S-045 In den Papierkorb legen… (⌥⌘P) steht im Menü Ablage", false)
            }
        } else {
            check("S-045 qwen3:32b steht in der Liste", false)
        }

        // S-044: Darstellung > Modelle neu durchsuchen (⌥⇧⌘R).
        if await performMenu(key: "r", modifiers: [.command, .option, .shift]) {
            await modelle.scanFinished()
            check("S-044 ⌥⇧⌘R sucht neu, die Liste bleibt", modelle.hasSearched && !modelle.result.models.isEmpty && modelle.seite == .alle)
        } else {
            check("S-044 Modelle neu durchsuchen (⌥⇧⌘R) steht im Menü Darstellung", false)
        }

        // S-047: Darstellung > Ganzen Mac durchsuchen (⇧⌘F); noch einmal ⇧⌘F stoppt; dann ein ganzer Lauf.
        if await performMenu(key: "f", modifiers: [.command, .shift]) {
            var titel = ""
            for _ in 0..<20 {
                titel = MenuBarProbe.item(in: "Darstellung") { $0.keyEquivalent.lowercased() == "f" && $0.keyEquivalentModifierMask == [.command, .shift] }?.title ?? ""
                if titel == "Durchsuchen stoppen" { break }
                try? await Task.sleep(for: .milliseconds(50))
            }
            check("S-047 ⇧⌘F startet „Ganzen Mac durchsuchen“, der Menüpunkt heißt dann „Durchsuchen stoppen“",
                  modelle.wholeMac.isRunning && titel == "Durchsuchen stoppen", "läuft \(modelle.wholeMac.isRunning), \(titel)")
            _ = await performMenu(key: "f", modifiers: [.command, .shift])
            await modelle.wholeMac.finished()
            check("S-047 noch einmal ⇧⌘F stoppt den Lauf", modelle.wholeMac.state.summary?.stopped == true)
            let vorher = modelle.result.models.count
            _ = await performMenu(key: "f", modifiers: [.command, .shift])
            await modelle.wholeMac.finished()
            await modelle.scanFinished()
            check("S-047 ein ganzer Lauf findet die versteckten Modelle", modelle.result.models.count > vorher
                  && modelle.wholeMac.state.summary.map { $0.newModels > 0 && !$0.stopped } == true,
                  "\(vorher) → \(modelle.result.models.count)")
            modelle.wholeMac.closeMessage()
        } else {
            check("S-047 Ganzen Mac durchsuchen (⇧⌘F) steht im Menü Darstellung", false)
        }

        // S-048: die Seite Laden (ClickProbe+Laden.swift), über die Zeile „Laden“ in der Seitenleiste.
        if waehlbar.count > vorModellen + 1 {
            await laden(model: model, zeile: waehlbar[vorModellen + 1], sidebar: sidebar, window: window)
        }

        // Zurück zu einer Seite oben: die Modelle schließen.
        await click(row: waehlbar[0], in: sidebar)
        check("S-044 eine Seite oben in der Seitenleiste schließt die Modelle", modelle.seite == nil && model.sidebar != nil)
    }
}
