import AppKit
import TagwerkKit

/// Click probe for agents: selects every sidebar row and every item row through the list
/// controls, the path a person's click takes after the pointer, and checks that the app
/// follows. Setting the model directly would skip the controls and the views a click runs
/// through, so a view that crashes on a click would go unnoticed.
///   APP_STORE=/tmp/Mothership-click.store APP_SEED=1 APP_CLICKPROBE=1 ~/Library/Developer/Mothership/app/Mothership.app/Contents/MacOS/Mothership
/// (tools/clickprobe.sh does this, inside tools/crashcheck.sh.) Runs in the background,
/// without taking focus. Add a section for every
/// new page, panel or document type a story adds.
@MainActor
enum ClickProbe {
    static var requested: Bool { ProcessInfo.processInfo.environment["APP_CLICKPROBE"] == "1" }
    /// Read by AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0

    static func runIfRequested(model: AppModel) {
        guard requested else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("CLICKPROBE refused: set APP_STORE to a file in /tmp")
            finish(code: 1)
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(1))
            guard let window = NSApp.windows.first(where: { $0.isVisible && !($0 is NSPanel) && $0.contentView != nil }),
                  let content = window.contentView else {
                check("the main window is open", false)
                return done()
            }
            // Die Listen von links nach rechts: die Seitenleiste ist die erste.
            let tables = allTables(in: content).sorted {
                $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX
            }
            guard let sidebar = tables.first else {
                check("die Seitenleiste ist zu sehen", false, "keine Liste gefunden")
                return done()
            }

            // Jede Zeile von unten nach oben, damit die erste Seite zuletzt gewählt ist.
            var reached = Set<SidebarItem>()
            var first = true
            // Nur die Seiten; die Notizen unter „Zuletzt geöffnet“ prüft der Abschnitt S-022.
            let seitenZeilen = (0..<sidebar.numberOfRows).filter { selectable(row: $0, in: sidebar) }
                .dropFirst(model.notizen.seitenleiste.count).prefix(SidebarItem.hauptseiten.count)
            for row in seitenZeilen.reversed() {
                let before = model.sidebar
                await click(row: row, in: sidebar)
                guard let page = model.sidebar else {
                    check("Klick auf Zeile \(row + 1) der Seitenleiste zeigt eine Seite", false)
                    continue
                }
                check("Klick auf Zeile \(row + 1) der Seitenleiste zeigt \(page.title)", page != before || first)
                reached.insert(page); first = false
            }
            // Feintuning 20: die Zeilen im Abschnitt KI (unter E-Mail, über den Modellen).
            let weitere = (0..<sidebar.numberOfRows).filter { selectable(row: $0, in: sidebar) }
                .dropFirst(model.notizen.seitenleiste.count + SidebarItem.hauptseiten.count)
            for row in weitere {
                await click(row: row, in: sidebar)
                if let page = model.sidebar, SidebarItem.kiSeiten.contains(page) { reached.insert(page) }
            }
            model.modelle.seite = nil
            model.post.ort = nil
            for page in SidebarItem.allCases {
                check("\(page.title) ist über die Seitenleiste erreichbar", reached.contains(page))
            }

            // S-002: der Knopf „Weiter“ fragt nach dem Zugriff; Return löst ihn aus wie bei einer Person.
            await model.testdatenNeu(zugriff: .nieGefragt)
            // Feintuning 18: über den Seiten stehen die zuletzt geöffneten Notizen.
            let zeilen = (0..<sidebar.numberOfRows).filter { selectable(row: $0, in: sidebar) }
                .dropFirst(model.notizen.seitenleiste.count)
            await click(row: Array(zeilen)[SidebarItem.hauptseiten.firstIndex(of: .kalender)!], in: sidebar)
            try? await Task.sleep(for: .milliseconds(400))
            if pressReturn(in: window) {
                try? await Task.sleep(for: .milliseconds(600))
                check("S-002 Return drückt „Weiter“, erlaubt den Zugriff und zeigt die Termine",
                      model.zugriff[.kalender] == .erlaubt && !model.termine.isEmpty)
            } else {
                check("S-002 Return löst den Knopf „Weiter“ aus", false,
                      "Seite \(model.sidebar?.title ?? "-"), Zugriff \(String(describing: model.zugriff[.kalender])), Einstellungen \(model.einstellungenOffen)")
            }
            await model.testdatenNeu(zugriff: .erlaubt)

            // S-003: blättern und zurück über die Menüleiste.
            let monat = model.monatsTitel
            if await performMenu(key: String(UnicodeScalar(NSPageDownFunctionKey)!), modifiers: [.command]) {
                try? await Task.sleep(for: .milliseconds(300))
                check("S-003 ⌘⇟ zeigt den nächsten Monat", model.monatsTitel != monat)
                _ = await performMenu(key: "t", modifiers: [.command])
                try? await Task.sleep(for: .milliseconds(300))
                check("S-003 ⌘T springt zum heutigen Tag", model.monatsTitel == monat)
            } else {
                check("S-003 Nächster Monat (⌘⇟) ist in der Menüleiste", false)
            }

            // S-004: Heute, Woche, Monat über die Menüleiste (⌘1, ⌘2, ⌘3).
            for ansicht in KalenderAnsicht.allCases {
                if await performMenu(key: String(ansicht.taste.character), modifiers: [.command]) {
                    check("S-004 ⌘\(ansicht.taste.character) zeigt \(ansicht.titel)", model.ansicht == ansicht)
                } else {
                    check("S-004 \(ansicht.titel) (⌘\(ansicht.taste.character)) ist in der Menüleiste", false)
                }
            }

            // S-005: gewählten Termin über Bearbeiten > Einen Tag später verschieben, dann ⌘Z.
            model.zeigeAnsicht(.monat)
            if let team = model.termine.first(where: { $0.titel == "Teamrunde" }) {
                model.ausgewaehlterTermin = team.id
                // Die Menüeinträge sind ohne gewählten Termin aus; SwiftUI schaltet sie einen Moment später ein.
                try? await Task.sleep(for: .milliseconds(400))
                let pageDown = String(UnicodeScalar(NSPageDownFunctionKey)!)
                if await performMenu(key: pageDown, modifiers: [.command, .option]) {
                    try? await Task.sleep(for: .milliseconds(500))
                    let verschoben = model.termine.first { $0.titel == "Teamrunde" }
                    check("S-005 ⌥⌘⇟ verschiebt den gewählten Termin einen Tag später",
                          verschoben.map { !model.kalender.isDateInToday($0.beginn) } == true)
                    // Der Menübefehl Rückgängig erreicht ein Fenster im Hintergrund nicht (es ist nie „key“,
                    // solange Mothership nicht vorne ist). Darum hier der Rückgängig-Verlauf des Fensters selbst,
                    // derselbe, den das Menü benutzt.
                    check("S-005 das Fenster kennt „Rückgängig: Termin verschieben“",
                          window.undoManager?.undoActionName == "Termin verschieben")
                    window.undoManager?.undo()
                    try? await Task.sleep(for: .milliseconds(500))
                    check("S-005 Rückgängig holt ihn zurück",
                          model.termine.first { $0.titel == "Teamrunde" }.map { model.kalender.isDateInToday($0.beginn) } == true)
                    let pageUp = String(UnicodeScalar(NSPageUpFunctionKey)!)
                    _ = await performMenu(key: pageUp, modifiers: [.command, .option])
                    try? await Task.sleep(for: .milliseconds(500))
                    let gestern = model.kalender.date(byAdding: .day, value: -1, to: model.kalender.startOfDay(for: .now))!
                    check("S-005 ⌥⌘⇞ verschiebt ihn einen Tag früher",
                          model.termine.first { $0.titel == "Teamrunde" }.map { model.kalender.isDate($0.beginn, inSameDayAs: gestern) } == true)
                    window.undoManager?.undo()
                    try? await Task.sleep(for: .milliseconds(500))
                } else {
                    check("S-005 Einen Tag später (⌥⌘⇟) ist in der Menüleiste", false)
                }
            }

            // S-006: gewählten Termin über das Menü eine Viertelstunde später, in der Woche.
            model.zeigeAnsicht(.woche)
            if let zahnarzt = model.termine.first(where: { $0.titel == "Zahnarzt" }) {
                model.ausgewaehlterTermin = zahnarzt.id
                try? await Task.sleep(for: .milliseconds(300))
                let pageDown = String(UnicodeScalar(NSPageDownFunctionKey)!)
                if await performMenu(key: pageDown, modifiers: [.command, .option, .shift]) {
                    try? await Task.sleep(for: .milliseconds(500))
                    check("S-006 ⌥⇧⌘⇟ verschiebt den Termin um eine Viertelstunde",
                          model.termine.first { $0.titel == "Zahnarzt" }.map { model.kalender.component(.minute, from: $0.beginn) == 15 } == true)
                    window.undoManager?.undo()
                    try? await Task.sleep(for: .milliseconds(500))
                    check("S-006 Rückgängig holt ihn auf 15:00 zurück",
                          model.termine.first { $0.titel == "Zahnarzt" }.map { model.kalender.component(.minute, from: $0.beginn) == 0 } == true)
                    let pageUp = String(UnicodeScalar(NSPageUpFunctionKey)!)
                    _ = await performMenu(key: pageUp, modifiers: [.command, .option, .shift])
                    try? await Task.sleep(for: .milliseconds(500))
                    check("S-006 ⌥⇧⌘⇞ verschiebt ihn eine Viertelstunde früher",
                          model.termine.first { $0.titel == "Zahnarzt" }.map { model.kalender.component(.minute, from: $0.beginn) == 45 } == true)
                    window.undoManager?.undo()
                    try? await Task.sleep(for: .milliseconds(500))
                } else {
                    check("S-006 Viertelstunde später (⌥⇧⌘⇟) ist in der Menüleiste", false)
                }
            }
            model.zeigeAnsicht(.monat)

            // S-007: ⌘N öffnet „Neuer Termin“, Return legt an, Escape bricht ab.
            model.zuHeute()
            if await performMenu(key: "n", modifiers: [.command]) {
                try? await Task.sleep(for: .milliseconds(800))
                check("S-007 ⌘N öffnet „Neuer Termin“ am gewählten Tag", model.entwurf != nil)
                // Knöpfe in einem Popover lassen sich im Hintergrund nicht drücken (das Fenster wird nie „key“,
                // FIXLOG). Anlegen, Fehler und Rückgängig prüft der Selbsttest; hier: das Fenster ist da.
                check("S-007 das Fenster „Neuer Termin“ ist zu sehen",
                      NSApp.sichtbaresPopover != nil)
                model.entwurf = nil
            } else {
                check("S-007 Neuer Termin (⌘N) ist in der Menüleiste", false)
            }

            // S-008: Bearbeiten > Termin löschen über das Menü, dann Rückgängig.
            model.zeigeAnsicht(.monat)
            model.zuHeute()
            if let zahnarzt = model.termine.first(where: { $0.titel == "Zahnarzt" }) {
                model.ausgewaehlterTermin = zahnarzt.id
                try? await Task.sleep(for: .milliseconds(300))
                if await performMenu(titel: "Termin löschen") {
                    try? await Task.sleep(for: .milliseconds(500))
                    check("S-008 Bearbeiten > Termin löschen entfernt den gewählten Termin",
                          !model.termine.contains { $0.titel == "Zahnarzt" })
                    window.undoManager?.undo()
                    try? await Task.sleep(for: .milliseconds(500))
                    check("S-008 Rückgängig holt ihn zurück", model.termine.contains { $0.titel == "Zahnarzt" })
                } else {
                    check("S-008 Termin löschen ist im Menü Bearbeiten", false)
                }
            }

            // S-008: ⌘E öffnet das Bearbeiten-Fenster des gewählten Termins.
            if let team = model.termine.first(where: { $0.titel == "Teamrunde" }) {
                model.ausgewaehlterTermin = team.id
                try? await Task.sleep(for: .milliseconds(300))
                if await performMenu(key: "e", modifiers: [.command]) {
                    try? await Task.sleep(for: .milliseconds(800))
                    check("S-008 ⌘E öffnet das Fenster am Termin",
                          model.bearbeitet == team.id
                          && NSApp.sichtbaresPopover != nil)
                    model.bearbeitungVerwerfen()
                    try? await Task.sleep(for: .milliseconds(400))
                } else {
                    check("S-008 Termin bearbeiten (⌘E) ist im Menü Bearbeiten", false)
                }
            }

            // S-009: eine Aufgabe in der Liste wählen (wie ein Klick) und mit ⇧⌘C abhaken.
            model.sidebar = .aufgaben
            try? await Task.sleep(for: .milliseconds(600))
            let listen = allTables(in: content).sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
            // Die Aufgaben-Liste ist die Liste, die nicht die Seitenleiste ist.
            if let liste = listen.first(where: { $0 !== sidebar }),
               let zeile = (0..<liste.numberOfRows).first(where: { selectable(row: $0, in: liste) }) {
                await click(row: zeile, in: liste)
                let gewaehlt = model.ausgewaehlteAufgabe
                check("S-009 ein Klick in die Liste wählt eine Aufgabe", gewaehlt != nil)
                if let gewaehlt, await performMenu(key: "c", modifiers: [.command, .shift]) {
                    check("S-009 ⇧⌘C hakt sie ab", model.istErledigt(gewaehlt))
                    window.undoManager?.undo()
                    try? await Task.sleep(for: .milliseconds(300))
                    check("S-009 Rückgängig öffnet sie wieder", !model.istErledigt(gewaehlt))
                }
            } else {
                check("S-009 die Aufgaben-Liste hat Zeilen", false)
            }
            if await performMenu(key: "h", modifiers: [.command, .shift]) {
                check("S-009 ⇧⌘H zeigt die Erledigten", model.zeigeErledigte)
                _ = await performMenu(key: "h", modifiers: [.command, .shift])
            }
            model.sidebar = .kalender
            try? await Task.sleep(for: .milliseconds(400))

            // S-010: ⇧⌘N öffnet das Blatt „Neue Aufgabe“.
            if await performMenu(key: "n", modifiers: [.command, .shift]) {
                try? await Task.sleep(for: .milliseconds(800))
                check("S-010 ⇧⌘N öffnet „Neue Aufgabe“",
                      model.aufgabenEntwurf != nil && window.attachedSheet != nil)
                model.aufgabeAbbrechen()
                try? await Task.sleep(for: .milliseconds(600))
            } else {
                check("S-010 Neue Aufgabe (⇧⌘N) ist im Menü Ablage", false)
            }

            // S-038: Ablage > „Schnell anlegen…“ (⌃⌥⌘N) öffnet das kleine Fenster; Escape schließt es.
            if await performMenu(key: "n", modifiers: [.command, .option, .control]) {
                try? await Task.sleep(for: .milliseconds(600))
                let panel = NSApp.windows.first { $0 is SchnellPanel && $0.isVisible }
                check("S-038 ⌃⌥⌘N öffnet „Schnell anlegen“", model.schnell.offen && panel != nil)
                panel?.cancelOperation(nil)
                try? await Task.sleep(for: .milliseconds(300))
                check("S-038 Escape schließt das kleine Fenster", !model.schnell.offen && panel?.isVisible == false)
            } else {
                check("S-038 Schnell anlegen (⌃⌥⌘N) ist im Menü Ablage", false)
            }

            // S-011: Startseite, Kalender und Aufgaben über das Menü Darstellung (⌥⌘1, ⌥⌘2, ⌥⌘3).
            // Feintuning 20: die Seiten der KI mit ⌃⌘8 und ⌃⌘9.
            for seite in SidebarItem.allCases.reversed() {
                let zeichen = seite.tasten.contains(.control) ? "⌃⌘" : "⌥⌘"
                if await performMenu(key: String(seite.taste.character), modifiers: seite.tasten.contains(.control) ? [.command, .control] : [.command, .option]) {
                    try? await Task.sleep(for: .milliseconds(300))
                    check("S-011 \(zeichen)\(seite.taste.character) zeigt \(seite.title)", model.sidebar == seite)
                } else {
                    check("S-011 \(seite.title) (\(zeichen)\(seite.taste.character)) ist im Menü Darstellung", false)
                }
            }
            // Feintuning 20: Testlauf starten (⌃⌘L) und abbrechen (⌃⌘.) über das Menü.
            model.testcenter.auswahl = [Modelleintrag.appleKI.id]
            model.agentenTestKI.dauer = .milliseconds(300)
            model.agentenTestKI.antwortGeber = { _ in "eins zwei drei vier" }
            let gestartet = await menuePunkt("l", [.command, .control])
            check("Feintuning 20 ⌃⌘L startet den Testlauf", gestartet && model.testcenter.laeuftGerade)
            try? await Task.sleep(for: .milliseconds(200))
            let gestoppt = await menuePunkt(".", [.command, .control])
            check("Feintuning 20 ⌃⌘. bricht ihn ab", gestoppt && !model.testcenter.laeuftGerade && model.testcenter.ergebnisse.isEmpty,
                  "\(gestoppt) \(model.testcenter.laeuftGerade) \(model.testcenter.ergebnisse.count)")
            model.agentenTestKI.dauer = .milliseconds(30)
            model.agentenTestKI.antwortGeber = nil

            // S-016: ⌘F setzt den Fokus ins Suchfeld.
            if await performMenu(key: "f", modifiers: [.command]) {
                try? await Task.sleep(for: .milliseconds(400))
                // Echter Fokus: die Eingabe des Fensters gehört zum Suchfeld.
                let imFeld = (window.firstResponder as? NSTextView)?.delegate is NSSearchField
                check("S-016 ⌘F setzt den Fokus ins Suchfeld", imFeld)
                model.suche.beenden()
            } else {
                check("S-016 Suchen (⌘F) ist im Menü Bearbeiten", false)
            }

            // S-017: ⌥⌘N legt eine Notiz an und zeigt sie im Editor.
            let vorher = model.notizen.liste.count
            if await performMenu(key: "n", modifiers: [.command, .option]) {
                // Der Fokus kommt, sobald der Editor steht; bei voller Maschine dauert das länger als 0,8 Sekunden.
                for _ in 0..<20 where window.firstResponder !== model.notizen.steuerung.textfeld || model.notizen.steuerung.textfeld == nil {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                check("S-017 ⌥⌘N legt eine Notiz an und öffnet sie im Editor",
                      model.sidebar == .notizen && model.notizen.liste.count == vorher + 1
                      && model.notizen.steuerung.textfeld != nil && window.firstResponder === model.notizen.steuerung.textfeld,
                      "Seite \(String(describing: model.sidebar)), neu \(model.notizen.liste.count - vorher), Feld \(model.notizen.steuerung.textfeld != nil) im Fenster \(model.notizen.steuerung.textfeld?.window === window), Fokus \(window.firstResponder.map { String(describing: type(of: $0)) } ?? "-")")
            } else {
                check("S-017 Neue Notiz (⌥⌘N) ist im Menü Ablage", false)
            }
            // S-020: die Export-Einträge sind im Menü Ablage (das Sichern-Fenster prüft die Person von Hand).
            let ablage = NSApp.mainMenu?.item(withTitle: "Ablage")?.submenu?.items.map(\.title) ?? []
            check("S-020 Ablage hat „Als PDF exportieren…“ und „Als HTML exportieren…“",
                  ablage.contains(Exportart.pdf.titel) && ablage.contains(Exportart.html.titel))
            if await performMenu(key: "b", modifiers: [.command]) {
                check("S-017 Fett (⌘B) ist im Menü Format", true)
            } else {
                check("S-017 Fett (⌘B) ist im Menü Format", false)
            }

            // S-022: jede Notiz unter „Zuletzt geöffnet“ öffnet sie, die Reihenfolge bleibt dabei stehen, die Zeile gewählt.
            model.sidebar = .kalender
            try? await Task.sleep(for: .milliseconds(300))
            let zuletzt = model.notizen.seitenleiste
            let notizZeilen = Array((0..<sidebar.numberOfRows).filter { selectable(row: $0, in: sidebar) }.prefix(zuletzt.count))
            if notizZeilen.count == zuletzt.count, !zuletzt.isEmpty {
                var alle = true
                for (zeile, notiz) in zip(notizZeilen, zuletzt).reversed() {
                    await click(row: zeile, in: sidebar)
                    try? await Task.sleep(for: .milliseconds(400))
                    alle = alle && model.sidebar == .notizen && model.notizen.gewaehlt == notiz.id
                        && model.notizen.seitenleiste.map(\.id) == zuletzt.map(\.id) && sidebar.selectedRow == zeile
                }
                check("S-022 jede Notiz unter „Zuletzt geöffnet“ öffnet sie; Reihenfolge und Auswahl bleiben", alle)
            } else {
                check("S-022 die Seitenleiste zeigt „Zuletzt geöffnet“", false, "\(notizZeilen.count) Zeilen")
            }

            // S-015: ⌘R holt das Wetter neu und zeigt die Startseite.
            model.sidebar = .kalender
            if await performMenu(key: "r", modifiers: [.command]) {
                try? await Task.sleep(for: .milliseconds(300))
                check("S-015 ⌘R (Wetter aktualisieren) zeigt die Startseite", model.sidebar == .startseite)
            } else {
                check("S-015 Wetter aktualisieren (⌘R) ist im Menü Darstellung", false)
            }

            // S-014: ⇧⌘I öffnet das Internet-Protokoll an der Leuchte.
            if await performMenu(key: "i", modifiers: [.command, .shift]) {
                try? await Task.sleep(for: .milliseconds(600))
                let fenster = NSApp.sichtbaresPopover != nil
                check("S-014 ⇧⌘I öffnet das Internet-Protokoll", model.internet.protokollOffen && fenster)
                model.internet.protokollOffen = false
                try? await Task.sleep(for: .milliseconds(400))
            } else {
                check("S-014 Internet-Protokoll (⇧⌘I) ist im Menü Darstellung", false)
            }

            // S-024: ⌥⌘K blendet die rechte Spalte ein und setzt den Fokus ins Eingabefeld des Chats.
            model.showsRightColumn = false
            try? await Task.sleep(for: .milliseconds(400))
            if await performMenu(key: "k", modifiers: [.command, .option]) {
                try? await Task.sleep(for: .milliseconds(700))
                check("S-024 ⌥⌘K zeigt den KI-Chat mit Fokus im Eingabefeld", model.showsRightColumn && model.chat.imFeld)
            } else {
                check("S-024 KI fragen (⌥⌘K) ist im Menü Darstellung", false)
            }

            // S-025: der Vorschlag im Chat über das Menü und über Return im leeren Eingabefeld.
            if let test = model.chat.anbieter as? TestKI {
                let morgen = model.kalender.date(byAdding: .day, value: 1, to: model.kalender.startOfDay(for: .now))!
                let iso = TestDaten.isoTag(model.kalender)
                @MainActor func vorschlag(_ titel: String) async {
                    model.chat.neuerChat()
                    test.erkennung = Erkennung(art: "termin", titel: titel, datum: iso.string(from: morgen), uhrzeit: "10:00")
                    model.chat.senden("Morgen 10 Uhr \(titel)", rahmen: model.chatRahmen)
                    for _ in 0..<30 where model.chat.beschaeftigt { try? await Task.sleep(for: .milliseconds(100)) }
                }
                await vorschlag("Probe Menü")
                if await performMenu(key: "\r", modifiers: [.command, .option]) {
                    check("S-025 ⌥⌘Return (Vorschlag anlegen) legt den Termin an",
                          model.termine.contains { $0.titel == "Probe Menü" } && model.chat.offenerVorschlag == nil)
                } else {
                    check("S-025 Vorschlag anlegen (⌥⌘Return) ist im Menü Darstellung", false)
                }
                await vorschlag("Probe Verwerfen")
                if await performMenu(titel: "Vorschlag verwerfen") {
                    check("S-025 Vorschlag verwerfen legt nichts an", model.chat.nachrichten.last?.stand == .verworfen
                          && !model.termine.contains { $0.titel == "Probe Verwerfen" })
                } else {
                    check("S-025 Vorschlag verwerfen ist im Menü Darstellung", false)
                }
                await vorschlag("Probe Return")
                model.kiFragen()
                try? await Task.sleep(for: .milliseconds(600))
                if let fenster = Hauptfenster.fenster, model.chat.imFeld,
                   let taste = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                windowNumber: fenster.windowNumber, context: nil, characters: "\r",
                                                charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) {
                    fenster.sendEvent(taste)
                    try? await Task.sleep(for: .milliseconds(400))
                    check("S-025 Return im leeren Eingabefeld legt den Vorschlag an", model.termine.contains { $0.titel == "Probe Return" })
                } else {
                    check("S-025 Return im leeren Eingabefeld legt den Vorschlag an", false, "kein Fokus im Feld")
                }
                model.chat.neuerChat()
            }

            // S-026: Ablage > Aufgaben aus Notiz machen (⌥⇧⌘A), dann Return im Blatt.
            if let test = model.chat.anbieter as? TestKI,
               let besprechung = model.notizen.liste.first(where: { $0.titel == "Besprechung Kunde Meier" }) {
                test.notizAufgaben = [Erkennung(art: "aufgabe", titel: "Probe aus Notiz")]
                model.sidebar = .notizen
                model.notizen.waehlen(besprechung.id)
                try? await Task.sleep(for: .milliseconds(500))
                if await performMenu(key: "a", modifiers: [.command, .option, .shift]) {
                    for _ in 0..<30 where model.notizaufgaben.zustand != .fertig { try? await Task.sleep(for: .milliseconds(100)) }
                    try? await Task.sleep(for: .milliseconds(500))
                    let blatt = Hauptfenster.fenster?.attachedSheet
                    check("S-026 ⌥⇧⌘A öffnet das Blatt mit den Vorschlägen", blatt != nil && model.notizaufgaben.zeilen.count == 1)
                    if let blatt, pressReturn(in: blatt) {
                        try? await Task.sleep(for: .milliseconds(600))
                        check("S-026 Return im Blatt legt die gewählten Aufgaben an",
                              model.aufgaben.contains { $0.titel == "Probe aus Notiz" } && !model.notizaufgaben.offen)
                    } else {
                        check("S-026 Return im Blatt legt die gewählten Aufgaben an", false)
                    }
                } else {
                    check("S-026 Aufgaben aus Notiz machen (⌥⇧⌘A) ist im Menü Ablage", false)
                }
                test.notizAufgaben = []
            }

            // S-041: ⌃⌘I zeigt Info, ⌃⌘K wieder den Chat, beides über das Menü wie mit der Tastatur.
            if await performMenu(key: "i", modifiers: [.command, .control]) {
                let infoDa = model.rechteSpalte == .info && model.showsRightColumn
                _ = await performMenu(key: "k", modifiers: [.command, .control])
                check("S-041 ⌃⌘I zeigt Info, ⌃⌘K den Chat", infoDa && model.rechteSpalte == .chat)
            } else {
                check("S-041 Info zeigen (⌃⌘I) ist im Menü", false)
            }

            // S-040: ⌥⌘R öffnet das Namensfeld in der Liste, tippen und Return benennt die Notiz um, ⌘Z nimmt es zurück.
            if let ideen = model.notizen.liste.first(where: { $0.titel == "Ideen für 2027" }) {
                model.sidebar = .notizen
                model.notizen.waehlen(ideen.id)
                try? await Task.sleep(for: .milliseconds(600))
                if await performMenu(key: "r", modifiers: [.command, .option]) {
                    try? await Task.sleep(for: .milliseconds(600))
                    let feld = window.firstResponder as? NSTextView
                    check("S-040 ⌥⌘R öffnet das Namensfeld der gewählten Notiz mit dem Cursor darin",
                          model.notizen.umbenennenFuer == ideen.id && feld != nil, String(describing: window.firstResponder))
                    if let feld {
                        feld.selectAll(nil)
                        feld.insertText("Pläne 2027", replacementRange: feld.selectedRange())
                        if let taste = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                        windowNumber: window.windowNumber, context: nil, characters: "\r",
                                                        charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) {
                            window.sendEvent(taste)
                        }
                        try? await Task.sleep(for: .milliseconds(600))
                        check("S-040 Return übernimmt den neuen Namen",
                              model.notizen.liste.first { $0.id == ideen.id }?.titel == "Pläne 2027" && model.notizen.umbenennenFuer == nil,
                              model.notizen.liste.first { $0.id == ideen.id }?.titel ?? "-")
                        Hauptfenster.undo?.undo()
                        try? await Task.sleep(for: .milliseconds(300))
                        check("S-040 ⌘Z gibt der Notiz ihren alten Namen", model.notizen.liste.first { $0.id == ideen.id }?.titel == "Ideen für 2027")
                        // Escape bricht ab: der Name bleibt.
                        if await performMenu(key: "r", modifiers: [.command, .option]) {
                            try? await Task.sleep(for: .milliseconds(600))
                            if let feld = window.firstResponder as? NSTextView {
                                feld.selectAll(nil)
                                feld.insertText("Verworfen", replacementRange: feld.selectedRange())
                                feld.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
                            }
                            try? await Task.sleep(for: .milliseconds(600))
                            check("S-040 Escape bricht ab, der Name bleibt",
                                  model.notizen.liste.first { $0.id == ideen.id }?.titel == "Ideen für 2027" && model.notizen.umbenennenFuer == nil,
                                  model.notizen.liste.first { $0.id == ideen.id }?.titel ?? "-")
                        }
                    }
                } else {
                    check("S-040 Notiz umbenennen (⌥⌘R) ist im Menü", false)
                }
            }

            // S-027: Format > Diagramm mit KI zeichnen (⌃⌥⌘D), Return im Feld zeichnet, Return danach ist „Fertig“.
            if let test = model.chat.anbieter as? TestKI,
               let einkauf = model.notizen.liste.first(where: { $0.titel == "Einkauf" }) {
                model.sidebar = .notizen
                model.notizen.waehlen(einkauf.id)
                try? await Task.sleep(for: .milliseconds(600))
                test.diagrammAntwort = "flowchart TD\n  A[Liste schreiben] --> B[Einkaufen]"
                if await performMenu(key: "d", modifiers: [.command, .option, .control]) {
                    try? await Task.sleep(for: .milliseconds(1200))
                    let ki = model.notizen.steuerung.diagrammKI
                    ki.wunsch = "Liste schreiben, dann einkaufen"
                    if let blatt = Hauptfenster.fenster?.attachedSheet,
                       let taste = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                    windowNumber: blatt.windowNumber, context: nil, characters: "\r",
                                                    charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) {
                        blatt.sendEvent(taste)
                        for _ in 0..<30 where ki.neueFassung == nil { try? await Task.sleep(for: .milliseconds(100)) }
                        try? await Task.sleep(for: .milliseconds(400))
                        check("S-027 Return im Feld „Mit KI beschreiben“ zeichnet, das Blatt bleibt offen",
                              ki.neueFassung?.kaesten.count == 2 && Hauptfenster.fenster?.attachedSheet != nil,
                              "Fassung \(ki.neueFassung?.kaesten.count ?? -1), Blatt \(Hauptfenster.fenster?.attachedSheet != nil), "
                              + "Fokus \(String(describing: blatt.firstResponder)), Wunsch „\(ki.wunsch)“, denkt \(ki.denkt), Fehler \(ki.fehler ?? "-")")
                        _ = pressReturn(in: blatt)
                        try? await Task.sleep(for: .milliseconds(800))
                        var drin: Diagramm?
                        if let speicher = model.notizen.steuerung.textfeld?.textStorage {
                            speicher.enumerateAttribute(.attachment, in: NSRange(location: 0, length: speicher.length)) { wert, _, _ in
                                if let a = wert as? NSTextAttachment, let d = DiagrammAnhang.diagramm(a) { drin = d }
                            }
                        }
                        check("S-027 danach setzt Return („Fertig“) das gezeichnete Diagramm in die Notiz",
                              Hauptfenster.fenster?.attachedSheet == nil && drin?.kaesten.map(\.text) == ["Liste schreiben", "Einkaufen"])
                        Hauptfenster.undo?.undo()
                    } else {
                        check("S-027 das Diagramm-Blatt öffnet mit „Mit KI beschreiben“", false)
                    }
                } else {
                    check("S-027 Diagramm mit KI zeichnen (⌃⌥⌘D) ist im Menü Format", false)
                }
            }

            // S-029: Bearbeiten > Sprechen (⌃⌥⌘S) hört zu, noch einmal hört es auf.
            model.sidebar = .startseite
            try? await Task.sleep(for: .milliseconds(400))
            if await performMenu(key: "s", modifiers: [.command, .option, .control]) {
                try? await Task.sleep(for: .milliseconds(300))
                let hoerte = model.sprechen.ziel == .chat
                try? await Task.sleep(for: .milliseconds(500))
                _ = await performMenu(key: "s", modifiers: [.command, .option, .control])
                try? await Task.sleep(for: .milliseconds(300))
                check("S-029 ⌃⌥⌘S hört für den Chat zu und noch einmal nicht mehr",
                      hoerte && !model.sprechen.hoertZu && model.chat.eingabe.contains("Zahnarzt"), model.chat.eingabe)
                model.chat.eingabe = ""
            } else {
                check("S-029 Sprechen (⌃⌥⌘S) ist im Menü Bearbeiten", false)
            }

            // S-030: Ablage > Neuer Agent (⌃⌘N), Darstellung > Agent jetzt laufen lassen (⌃⌘R), Bearbeiten > Agent löschen.
            if await performMenu(key: "n", modifiers: [.command, .control]) {
                try? await Task.sleep(for: .milliseconds(500))
                let id = model.agenten.gewaehlt
                check("S-030 ⌃⌘N zeigt die Seite Agenten mit einem neuen Agenten", model.sidebar == .agenten && id != nil)
                if let id, var agent = model.agenten.agent(id) {
                    agent.auftrag = "Sag Hallo."
                    model.agenten.aendern(agent)
                    _ = await performMenu(key: "r", modifiers: [.command, .control])
                    for _ in 0..<20 where model.agenten.ergebnisse[id] == nil { try? await Task.sleep(for: .milliseconds(100)) }
                    check("S-030 ⌃⌘R lässt den gewählten Agenten laufen", model.agenten.ergebnisse[id]?.text.isEmpty == false)
                    _ = await performMenu(titel: "Agent löschen")
                    check("S-030 Bearbeiten > Agent löschen nimmt ihn weg", model.agenten.agent(id) == nil)
                }
            } else {
                check("S-030 Neuer Agent (⌃⌘N) ist im Menü Ablage", false)
            }

            // S-034: Darstellung > Im Internet recherchieren (⇧⌘R): der Chat sucht mit der nächsten Frage in der Wikipedia.
            model.showsRightColumn = false
            try? await Task.sleep(for: .milliseconds(400))
            if await performMenu(key: "r", modifiers: [.command, .shift]) {
                try? await Task.sleep(for: .milliseconds(700))
                check("S-034 ⇧⌘R zeigt den Chat im Recherche-Modus, mit Fokus im Feld",
                      model.showsRightColumn && model.chat.rechercheModus && model.chat.imFeld,
                      "Spalte \(model.showsRightColumn), Modus \(model.chat.rechercheModus), Feld \(model.chat.imFeld)")
                model.chat.rechercheModus = false
            } else {
                check("S-034 Im Internet recherchieren (⇧⌘R) ist im Menü Darstellung", false)
            }

            // S-033: Darstellung > Dateien verschieben (⇧⌘↩) führt den Vorschlag des gewählten Dateien-Agenten aus.
            let probe = URL(fileURLWithPath: "/private/tmp/Mothership-probe-dateien-\(UUID().uuidString)")
            if (try? FileManager.default.createDirectory(at: probe, withIntermediateDirectories: true)) != nil,
               (try? Data("x".utf8).write(to: probe.appending(path: "Probe.pdf"))) != nil {
                var aufraeumer = Agent(name: "Probe Dateien", auftrag: "Ordne.", rechte: [.dateien])
                aufraeumer.ordner = Ordnerfreigabe.lesezeichen(probe).map { [$0] } ?? []
                model.agenten.liste.agenten.append(aufraeumer)
                model.agenten.gewaehlt = aufraeumer.id
                model.sidebar = .agenten
                model.ki.einstellungen.an = false
                await model.agenten.laufen(aufraeumer.id)
                model.ki.einstellungen.an = true
                if await performMenu(key: "\r", modifiers: [.command, .shift]) {
                    check("S-033 ⇧⌘↩ verschiebt nach dem Vorschlag", FileManager.default.fileExists(atPath: probe.appending(path: "PDFs/Probe.pdf").path))
                } else {
                    check("S-033 Dateien verschieben (⇧⌘↩) ist im Menü Darstellung", false)
                }
                model.agenten.loeschen(aufraeumer.id, undo: nil)
                try? FileManager.default.removeItem(at: probe)
            }

            // Agent „Quellen beobachten“: Vorlage, Freigeben, ⌘Z, Ablehnen (ClickProbe+Quellen.swift).
            await quellen(model: model, window: window)

            // S-055 bis S-058: die Seite E-Mail (ClickProbe+Mail.swift).
            await mail(model: model, sidebar: sidebar, window: window)

            // S-066: die Seite Wiki (ClickProbe+Wiki.swift).
            await wiki(model: model, sidebar: sidebar, window: window)

            // S-101: die Seite Dateien (ClickProbe+Dateien.swift).
            await dateien(model: model, sidebar: sidebar, window: window)

            // S-044 bis S-047: die Seite Modelle (ClickProbe+Modelle.swift).
            await modelle(model: model, sidebar: sidebar, window: window)

            // S-001: Darstellung > Rechte Spalte ausblenden, über das echte Menü.
            let shown = model.showsRightColumn
            let shortcut = (key: RightColumnCommand.keyEquivalent, modifiers: NSEvent.ModifierFlags([.command, .option]))
            if await performMenu(key: shortcut.key, modifiers: shortcut.modifiers) {
                check("S-001 der Menübefehl blendet die rechte Spalte aus", model.showsRightColumn == !shown)
                _ = await performMenu(key: shortcut.key, modifiers: shortcut.modifiers)
                check("S-001 der Menübefehl blendet die rechte Spalte wieder ein", model.showsRightColumn == shown)
            } else {
                check("S-001 der Menübefehl \(RightColumnCommand.shortcutText) ist in der Menüleiste", false)
            }
            done()
        }
    }

    /// Löst einen Menübefehl über die Menüleiste aus, wie ein Klick auf den Eintrag.
    static func performMenu(key: String, modifiers: NSEvent.ModifierFlags) async -> Bool {
        guard let main = NSApp.mainMenu, let (menu, index) = find(key: key, modifiers: modifiers, in: main) else { return false }
        menu.update()
        menu.performActionForItem(at: index)
        try? await Task.sleep(for: .milliseconds(400))
        return true
    }

    /// Löst einen Menübefehl ohne Kürzel über seinen Titel aus.
    static func performMenu(titel: String) async -> Bool {
        func suche(_ menu: NSMenu) -> (NSMenu, Int)? {
            for (i, item) in menu.items.enumerated() {
                if item.title == titel { return (menu, i) }
                if let sub = item.submenu, let hit = suche(sub) { return hit }
            }
            return nil
        }
        guard let main = NSApp.mainMenu, let (menu, index) = suche(main) else { return false }
        menu.update()
        menu.performActionForItem(at: index)
        try? await Task.sleep(for: .milliseconds(400))
        return true
    }

    private static func find(key: String, modifiers: NSEvent.ModifierFlags, in menu: NSMenu) -> (NSMenu, Int)? {
        for (index, item) in menu.items.enumerated() {
            if item.keyEquivalent == key,
               item.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask) == modifiers {
                return (menu, index)
            }
            if let sub = item.submenu, let hit = find(key: key, modifiers: modifiers, in: sub) { return hit }
        }
        return nil
    }

    /// Selects the row through the list control itself, the way AppKit applies a click:
    /// the table changes its selection, SwiftUI picks it up through the binding and draws
    /// the page. Mouse events do not reach a window in the background, and the probe
    /// must not bring the app to the front, so hit-testing of the pointer is left out.
    static func click(row: Int, in table: NSTableView) async {
        table.scrollRowToVisible(row)
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        // Let SwiftUI apply the new selection and draw the page.
        try? await Task.sleep(for: .milliseconds(400))
    }

    /// A row a person can select: not a section header, and the list's delegate allows it.
    static func selectable(row: Int, in table: NSTableView) -> Bool {
        if table.delegate?.tableView?(table, isGroupRow: row) == true { return false }
        // SwiftUI draws a section header as a group row without telling the delegate.
        if table.rowView(atRow: row, makeIfNecessary: true)?.isGroupRowStyle == true { return false }
        return table.delegate?.tableView?(table, shouldSelectRow: row) ?? true
    }

    /// Drückt die Return-Taste im Fenster, wie eine Person es tut; sie löst den Standardknopf aus.
    /// SwiftUI-Knöpfe sind keine NSButtons und ohne Bedienungshilfe-Programm nicht im Baum der
    /// Bedienungshilfen, darum der Weg über die Taste. Er braucht keinen Fokus.
    static func pressReturn(in window: NSWindow) -> Bool {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                           windowNumber: window.windowNumber, context: nil, characters: "\r",
                                           charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)
        else { return false }
        return window.performKeyEquivalent(with: event)
    }

    static func allTables(in view: NSView) -> [NSTableView] {
        var found: [NSTableView] = []
        if let table = view as? NSTableView { found.append(table) }
        for sub in view.subviews { found += allTables(in: sub) }
        return found
    }

    static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    private static func done() {
        print(failures == 0 ? "CLICKPROBE PASS \(count) checks" : "CLICKPROBE FAIL \(failures) of \(count) checks")
        finish(code: failures == 0 ? 0 : 1)
    }

    /// Quits through NSApp.terminate, like the self-test, so the exit code comes from applicationWillTerminate.
    private static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}
