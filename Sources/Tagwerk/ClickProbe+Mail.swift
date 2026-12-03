import AppKit
import TagwerkKit

/// Klickprobe der Seite E-Mail (S-055 bis S-058): jede Zeile des Abschnitts E-Mail in der Seitenleiste, jede Zeile der Liste
/// und der Anhang über die Listen gewählt, dann die Menübefehle über die echte Menüleiste. Die Postfächer kommen vom
/// Schein-Server (tools/fake-imap.py, APP_MAIL_PROBE).
extension ClickProbe {
    /// Wählbare Zeilen im Abschnitt E-Mail: „Alle Eingänge“ und die Ordner der aufgeklappten Postfächer.
    static func mailZeilen(_ model: AppModel) -> [MailOrt] {
        [.alleEingaenge] + model.mail.konten.filter { !model.post.zugeklappt.contains($0.id) }.flatMap { k in
            (model.post.ordner[k.id] ?? []).map { MailOrt.ordner(konto: k.id, pfad: $0.pfad) }
        }
    }

    /// Ein Punkt im Menü E-Mail über sein Kürzel. Erst alle Menüs auffrischen wie beim Öffnen: das Kürzel ⇧⌘U wechselt je nach
    /// Seite zwischen Format und E-Mail, und ein Punkt, der beim letzten Auffrischen nicht ging, hat bis dahin keine Aktion.
    static func mailMenue(_ taste: String, _ mit: NSEvent.ModifierFlags) async -> Bool {
        for titel in MenuBarProbe.menuTitles { _ = MenuBarProbe.item(in: titel) { _ in false } }
        guard MenuBarProbe.item(in: "E-Mail", where: { $0.keyEquivalent == taste && $0.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask) == mit }) != nil
        else { return false }
        return await menuePunkt(taste, mit)
    }

    static func mail(model: AppModel, sidebar: NSTableView, window: NSWindow) async {
        let post = model.post
        // Ohne Postfach: „Alle Eingänge“ erklärt den ersten Schritt.
        let waehlbarVorher = (0..<sidebar.numberOfRows).filter { selectable(row: $0, in: sidebar) }
        await click(row: waehlbarVorher[SidebarItem.hauptseiten.count + model.notizen.seitenleiste.count], in: sidebar)
        check("S-055 „Alle Eingänge“ öffnet die Seite E-Mail, auch ohne Postfach", post.ort == .alleEingaenge && model.sidebar == nil)
        guard ScheinPost.einrichten(model) else {
            return print("SKIP S-055 bis S-058 Klickprobe: keine Schein-Postfächer")
        }
        for k in model.mail.konten { await post.ordnerLaden(k) }
        try? await Task.sleep(for: .milliseconds(400))

        // Jede Zeile im Abschnitt E-Mail, von unten nach oben; die Zeilen der Postfächer selbst klappen nur auf und zu.
        let orte = mailZeilen(model)
        let waehlbar = (0..<sidebar.numberOfRows).filter { selectable(row: $0, in: sidebar) }
        let gliederung = sidebar as? NSOutlineView
        let zeilen = Array(waehlbar.dropFirst(SidebarItem.hauptseiten.count + model.notizen.seitenleiste.count)
            .filter { r in !(gliederung.map { $0.isExpandable($0.item(atRow: r)) } ?? false) }.prefix(orte.count))
        var erreicht = 0
        for (zeile, ort) in zip(zeilen, orte).reversed() {
            await click(row: zeile, in: sidebar)
            if post.ort == ort { erreicht += 1 } else { check("S-055 Klick auf Zeile \(zeile + 1) zeigt \(ort)", false, "gezeigt: \(String(describing: post.ort))") }
        }
        check("S-055 jede Zeile im Abschnitt E-Mail (\(orte.count)) zeigt ihren Ordner", erreicht == orte.count && zeilen.count == orte.count,
              "\(erreicht) von \(orte.count), \(zeilen.count) Zeilen")
        check("S-055 „Alle Eingänge“ ist zuletzt gewählt", post.ort == .alleEingaenge)
        await SelfTest.lange { !post.laedt && !post.zeilen.isEmpty }

        // Jede Zeile der Liste (die Tabelle rechts der Seitenleiste mit so vielen Zeilen wie Unterhaltungen).
        guard let liste = allTables(in: window.contentView ?? NSView()).first(where: { $0 !== sidebar && $0.numberOfRows == post.zeilen.count }) else {
            return check("S-056 die Liste der Mails ist zu sehen", false, "\(post.zeilen.count) Zeilen erwartet")
        }
        var gefolgt = 0
        for zeile in 0..<liste.numberOfRows {
            liste.scrollRowToVisible(zeile)
            liste.selectRowIndexes(IndexSet(integer: zeile), byExtendingSelection: false)
            await SelfTest.lange { post.auswahl == post.zeilen[zeile].id && post.inhalt?.id == post.zeilen[zeile].id }
            if post.auswahl == post.zeilen[zeile].id, post.inhalt != nil { gefolgt += 1 }
        }
        check("S-056 jede Zeile der Liste öffnet ihre Mail", gefolgt == post.zeilen.count, "\(gefolgt) von \(post.zeilen.count)")
        check("S-057 jede geöffnete Mail ist gelesen", post.zeilen.allSatisfy { $0.kopf.gelesen })

        // Menü E-Mail: ⇧⌘U und ⇧⌘L wirken auf die gewählte Mail, nur auf der Seite E-Mail.
        if let erste = post.zeilen.first {
            liste.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            await SelfTest.lange { post.inhalt?.id == erste.id }
            if await mailMenue("u", [.command, .shift]) {
                await SelfTest.lange { post.gewaehlterKopf?.gelesen == false }
                check("S-057 ⇧⌘U markiert die Mail als ungelesen", post.gewaehlterKopf?.gelesen == false)
                _ = await mailMenue("u", [.command, .shift])
                await SelfTest.lange { post.gewaehlterKopf?.gelesen == true }
                check("S-057 noch einmal ⇧⌘U: wieder gelesen", post.gewaehlterKopf?.gelesen == true)
            } else {
                check("S-057 Als ungelesen markieren (⇧⌘U) steht im Menü E-Mail", false)
            }
            if await mailMenue("l", [.command, .shift]) {
                await SelfTest.lange { post.gewaehlterKopf?.markiert == true }
                check("S-057 ⇧⌘L markiert die Mail", post.gewaehlterKopf?.markiert == true)
                _ = await mailMenue("l", [.command, .shift])
                await SelfTest.lange { post.gewaehlterKopf?.markiert == false }
            } else {
                check("S-057 Markieren (⇧⌘L) steht im Menü E-Mail", false)
            }
            check("S-057 auf der Seite E-Mail hat „Häkchen umschalten“ kein Kürzel (keine doppelten)",
                  MenuBarProbe.item(in: "Format") { $0.title == "Häkchen umschalten" }?.keyEquivalent.isEmpty == true)
            if await mailMenue("n", [.command, .shift, .control]) {
                await SelfTest.lange { !post.laedt }
                check("S-056 ⌃⇧⌘N ruft neu ab", !post.zeilen.isEmpty && post.fehler.isEmpty)
            } else {
                check("S-056 Neue E-Mails abrufen (⌃⇧⌘N) steht im Menü E-Mail", false)
            }
        }

        // S-058: der Anhang unter einer Mail wird über seine Liste gewählt.
        if let zeile = post.zeilen.firstIndex(where: { $0.kopf.betreff == "Fotos vom Wochenende" }) {
            liste.selectRowIndexes(IndexSet(integer: zeile), byExtendingSelection: false)
            await SelfTest.lange { post.inhalt?.id == post.zeilen[zeile].id }
            try? await Task.sleep(for: .milliseconds(400))
            if let anhaenge = allTables(in: window.contentView ?? NSView()).first(where: { $0 !== sidebar && $0 !== liste && $0.numberOfRows == 1 }) {
                anhaenge.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
                try? await Task.sleep(for: .milliseconds(300))
                check("S-058 Klick auf den Anhang wählt ihn", post.anhangAuswahl == post.inhalt?.anhaenge.first?.nummer)
                if await mailMenue("y", [.command]) {
                    await SelfTest.lange { post.quickLook != nil }
                    check("S-058 ⌘Y zeigt den Anhang in Quick Look", post.quickLook != nil)
                    post.quickLook = nil
                } else {
                    check("S-058 Anhang ansehen (⌘Y) steht im Menü E-Mail", false)
                }
            } else {
                check("S-058 die Anhänge stehen unter der Mail", false)
            }
        }

        // S-059: Neue E-Mail (⌥⇧⌘N), ausfüllen, Senden (⌘↩) über das Menü E-Mail; das Fenster geht zu.
        if await mailMenue("n", [.command, .option, .shift]) {
            await SelfTest.lange { SchreibFenster.offen.count == 1 }
            if let f = SchreibFenster.offen.first {
                check("S-059 ⌥⇧⌘N öffnet ein Schreibfenster (eigenes Fenster)", f.window?.isVisible == true && f.window?.isSheet == false)
                f.modell.entwurf.an = "anna@gmail.com"
                f.modell.entwurf.betreff = "Klickprobe"
                // Im Hintergrund hat der Mac kein Schlüsselfenster: ohne ist Senden aus; dann sagt die Probe, welches es wäre.
                SchreibFenster.schluesselfenster = { nil }
                SchreibFenster.menuNachfuehren()
                let aus = MenuBarProbe.isEnabled(MenuBarProbe.item(in: "E-Mail") { $0.keyEquivalent == "\r" })
                check("S-059 ohne Schreibfenster vorne ist Senden (⌘↩) aus", aus == false)
                SchreibFenster.schluesselfenster = { f.window }
                SchreibFenster.menuNachfuehren()
                defer { SchreibFenster.schluesselfenster = { NSApp.keyWindow } }
                if await mailMenue("\r", [.command]) {
                    await SelfTest.lange { SchreibFenster.offen.isEmpty }
                    check("S-059 ⌘↩ sendet und schließt das Fenster", SchreibFenster.offen.isEmpty && f.modell.gesendet, f.modell.fehler ?? "")
                } else {
                    check("S-059 Senden (⌘↩) steht im Menü E-Mail", false)
                }
                f.ohneFrageSchliessen()
            }
        } else {
            check("S-059 Neue E-Mail (⌥⇧⌘N) steht im Menü E-Mail", false)
        }
        // Antworten (⌥⌘A) auf die erste Mail; ein unverändertes Fenster schließt ohne Frage.
        await SelfTest.lange { !post.laedt }
        if let tabelle = allTables(in: window.contentView ?? NSView()).first(where: { $0 !== sidebar && $0.numberOfRows == post.zeilen.count }),
           post.zeilen.count > 2 {
            tabelle.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            await SelfTest.lange { post.inhalt?.id == post.zeilen.first?.id }
            if await mailMenue("a", [.command, .option]) {
                await SelfTest.lange { SchreibFenster.offen.count == 1 }
                let f = SchreibFenster.offen.first
                check("S-059 ⌥⌘A öffnet die Antwort mit „AW:“", f?.modell.entwurf.betreff.hasPrefix("AW: ") == true)
                f?.window?.performClose(nil)
                await SelfTest.lange { SchreibFenster.offen.isEmpty }
                check("S-060 eine unveränderte Antwort schließt ohne Frage", SchreibFenster.offen.isEmpty)
            } else {
                check("S-059 Antworten (⌥⌘A) steht im Menü E-Mail", false)
            }
            // S-061: zwei Zeilen wählen (wie ⇧-Klick): beide gewählt, rechts „2 E-Mails gewählt“; ⌃⌘A archiviert beide.
            tabelle.selectRowIndexes(IndexSet([0, 1]), byExtendingSelection: false)
            try? await Task.sleep(for: .milliseconds(400))
            check("S-061 zwei Zeilen gewählt: beide, keine einzelne offen", post.gewaehlt.count == 2 && post.auswahl == nil)
            let vorher = post.koepfe.count
            if await mailMenue("a", [.command, .control]) {
                await post.reiheLeer()
                check("S-061 ⌃⌘A archiviert beide", post.koepfe.count == vorher - 2 && post.gewaehlt.count <= 1, "\(vorher) → \(post.koepfe.count) \(model.hinweis ?? "")")
            } else {
                check("S-061 Archivieren (⌃⌘A) steht im Menü E-Mail", false)
            }
            // S-062: Aufgabe daraus machen (⌃⌘T).
            await SelfTest.lange { !post.laedt }
            if let t = allTables(in: window.contentView ?? NSView()).first(where: { $0 !== sidebar && $0.numberOfRows == post.zeilen.count }) {
                t.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
                await SelfTest.lange { post.auswahl != nil }
            }
            let aufgaben = model.aufgaben.count
            model.ki.einstellungen.an = false
            if await mailMenue("t", [.command, .control]) {
                await SelfTest.lange { model.aufgaben.count > aufgaben }
                check("S-062 ⌃⌘T macht eine Aufgabe aus der Mail", model.aufgaben.count == aufgaben + 1, model.hinweis ?? "")
            } else {
                check("S-062 Aufgabe daraus machen (⌃⌘T) steht im Menü E-Mail", false)
            }
            model.ki.einstellungen.an = true
        }

        // ⌥⌘8 von einer anderen Seite aus.
        model.sidebar = .startseite
        check("S-057 eine andere Seite schließt E-Mail ohne versteckte Auswahl", post.ort == nil && post.auswahl == nil && !MenuState.shared.aufMailseite)
        if await performMenu(key: "8", modifiers: [.command, .option]) {
            check("S-055 ⌥⌘8 zeigt die Seite E-Mail", post.ort == .alleEingaenge)
        } else {
            check("S-055 E-Mail (⌥⌘8) steht im Menü Darstellung", false)
        }
        await click(row: waehlbar[0], in: sidebar)
        check("S-055 eine Seite oben in der Seitenleiste schließt E-Mail", post.ort == nil && model.sidebar != nil)
    }
}
