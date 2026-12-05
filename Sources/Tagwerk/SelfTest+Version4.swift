import AppKit
import TagwerkKit

/// Selbsttest für Version 4 (S-036 bis S-039).
extension SelfTest {
    static func version4(model: AppModel) async {
        await wiederkehrend(model: model)
        await schnellAnlegen(model: model)
        await claudeCode(model: model)
        englisch()
        await emails(model: model)
    }

    /// S-037: Mothership bringt Englisch mit; im Prüflauf (Deutsch) bleibt alles deutsch.
    static func englisch() {
        check("S-037 der Prüflauf spricht Deutsch", !Textsprache.englisch && String(localized: "Neuer Termin") == "Neuer Termin")
        guard let pfad = Bundle.main.path(forResource: "en", ofType: "lproj"), let en = Bundle(path: pfad) else {
            return check("S-037 Mothership bringt eine englische Übersetzung mit", false)
        }
        func englisch(_ deutsch: String) -> String { en.localizedString(forKey: deutsch, value: nil, table: nil) }
        check("S-037 Menüs und Knöpfe gibt es auf Englisch",
              englisch("Neuer Termin") == "New Event" && englisch("Neue Aufgabe") == "New Task" && englisch("Startseite") == "Home",
              "\(englisch("Neuer Termin")) / \(englisch("Neue Aufgabe")) / \(englisch("Startseite"))")
        let englischeSprache = Textsprache.ausDemSystem(uebersetzung: "en", region: Locale.Region("GB"))
        check("S-037 auf einem englischen Mac schreibt Mothership Englisch mit der Region des Mac",
              englischeSprache.identifier == "en_GB" && Textsprache.ausDemSystem(uebersetzung: "de").language.languageCode == .german)
    }

    /// S-039: Claude Code spricht über den Anschluss auf diesem Mac mit Mothership, echt über HTTP.
    static func claudeCode(model: AppModel) async {
        let c = model.connector
        check("S-039 ist Claude Code aus, ist der Anschluss zu", !c.an && c.port == nil)
        c.an = true
        await warten(bis: { c.port != nil })
        guard let port = c.port else { return check("S-039 eingeschaltet öffnet sich der Anschluss", false, c.fehler ?? "") }
        check("S-039 eingeschaltet öffnet sich der Anschluss nur auf diesem Mac", port > 0)
        let sitzung = URLSession(configuration: .ephemeral)
        func senden(_ json: String, schluessel: String? = nil, an zielPort: Int = port) async -> (Int, [String: Any])? {
            guard let url = URL(string: "http://127.0.0.1:\(zielPort)/mcp") else { return nil }
            var anfrage = URLRequest(url: url, timeoutInterval: 5)
            anfrage.httpMethod = "POST"
            anfrage.setValue("application/json", forHTTPHeaderField: "Content-Type")
            anfrage.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
            anfrage.setValue("Bearer \(schluessel ?? c.schluessel)", forHTTPHeaderField: "Authorization")
            anfrage.httpBody = Data(json.utf8)
            guard let (daten, antwort) = try? await sitzung.data(for: anfrage), let http = antwort as? HTTPURLResponse else { return nil }
            return (http.statusCode, (try? JSONSerialization.jsonObject(with: daten)) as? [String: Any] ?? [:])
        }
        func ergebnis(_ a: (Int, [String: Any])?) -> [String: Any]? { a?.1["result"] as? [String: Any] }

        let start = await senden(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"selbsttest","version":"1"}}}"#)
        check("S-039 Claude Code verbindet sich mit dem Schlüssel", start?.0 == 200
              && (ergebnis(start)?["serverInfo"] as? [String: Any])?["name"] as? String == "mothership")
        let falsch = await senden(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#, schluessel: "falsch")
        check("S-039 ohne den richtigen Schlüssel antwortet Mothership nicht", falsch?.0 == 401)
        let werkzeuge = (ergebnis(await senden(#"{"jsonrpc":"2.0","id":3,"method":"tools/list"}"#))?["tools"] as? [[String: Any]])?
            .compactMap { $0["name"] as? String } ?? []
        check("S-039 Claude sieht die Werkzeuge für Termine, Aufgaben und Notizen", werkzeuge.contains("create_event")
              && werkzeuge.contains("list_tasks") && werkzeuge.contains("read_note"))

        let kal = model.kalender
        guard let tag = kal.date(byAdding: .day, value: 2, to: kal.startOfDay(for: .now)),
              let beginn = kal.date(bySettingHour: 10, minute: 0, second: 0, of: tag) else { return }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = kal.timeZone; f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        let anlegen = #"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"create_event","arguments":{"title":"Abstimmung mit Claude","start":"\#(f.string(from: beginn))"}}}"#
        let undoVorher = Hauptfenster.undo.map { ($0.undoActionName, $0.canUndo, $0.canRedo) }
        let auswahlVorher = model.ausgewaehlterTermin
        let angelegt = await senden(anlegen)
        let undoNachher = Hauptfenster.undo.map { ($0.undoActionName, $0.canUndo, $0.canRedo) }
        model.zeige(tag)
        await model.laden()
        check("S-039 Claude legt einen Termin an, über denselben Weg wie das Formular",
              ergebnis(angelegt)?["isError"] as? Bool == false
              && model.termine.contains { $0.titel == "Abstimmung mit Claude" && $0.beginn == beginn })
        check("S-039 die Anfrage steht im Internet-Protokoll",
              model.internet.pforte.protokoll.contains { $0.zweck == .claudeCode && $0.was == "Termin angelegt: Abstimmung mit Claude" })
        check("S-039 Claudes Termin landet nicht auf dem ⌘Z der Person und ändert nicht die Auswahl",
              undoVorher?.0 == undoNachher?.0 && undoVorher?.1 == undoNachher?.1 && undoVorher?.2 == undoNachher?.2
              && model.ausgewaehlterTermin == auswahlVorher)
        let abgewiesen = await senden(#"{"jsonrpc":"2.0","id":9,"method":"ping"}"#, schluessel: "falsch")
        check("S-039 auch abgewiesene Anfragen stehen im Protokoll", abgewiesen?.0 == 401
              && model.internet.pforte.protokoll.first?.was == "Abgewiesen: falscher oder fehlender Schlüssel")

        // Feintuning 23: Ein falscher Schlüssel heißt meist, dass Claude Code noch einen alten hat. Die Seite sagt das;
        // „In Claude Code eintragen“ trägt den aktuellen selbst ein (über `claude mcp`, ohne Terminal).
        check("Feintuning 23 ein abgewiesener Schlüssel zeigt „alter Schlüssel“ an", c.alterSchluessel)
        let ortVorher = ClaudeModell.testOrt
        ClaudeModell.testOrt = nil
        model.claude.zuruecksetzen()
        await c.inClaudeCodeEintragen()
        check("Feintuning 23 ohne Claude Code sagt Mothership, dass es fehlt", c.eingetragen == false
              && c.eintragHinweis?.contains("nicht installiert") == true, c.eintragHinweis ?? "-")
        ClaudeModell.testOrt = TestDaten.scheinClaude()
        model.claude.zuruecksetzen()
        let aufrufe = TestDaten.scheinClaudeOrdner.appendingPathComponent("mcp-aufrufe.txt")
        try? FileManager.default.removeItem(at: aufrufe)
        await c.inClaudeCodeEintragen()
        let zeilen = ((try? String(contentsOf: aufrufe, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        let erwartet = Connector.eintragen(port: port, schluessel: c.schluessel).map { $0.joined(separator: "\t") + "\t" }
        check("Feintuning 23 „In Claude Code eintragen“ ersetzt den Eintrag mit dem aktuellen Schlüssel und Anschluss",
              zeilen == erwartet && zeilen.last?.contains("Authorization: Bearer \(c.schluessel)") == true
                  && zeilen.last?.contains("http://127.0.0.1:\(port)/mcp") == true && c.eingetragen == true,
              zeilen.map { $0.replacingOccurrences(of: c.schluessel, with: "<schlüssel>") }.joined(separator: " | "))
        _ = await senden(#"{"jsonrpc":"2.0","id":10,"method":"ping"}"#)
        check("Feintuning 23 mit dem richtigen Schlüssel verschwindet „alter Schlüssel“", !c.alterSchluessel)
        ClaudeModell.testOrt = ortVorher
        model.claude.zuruecksetzen()

        let suche = await senden(#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"search_notes","arguments":{"query":"Meier"}}}"#)
        let fund = ((ergebnis(suche)?["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
        check("S-039 Claude findet eine Notiz", fund.contains("Besprechung Kunde Meier"))
        let notiz = await senden(#"{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"create_note","arguments":{"title":"Von Claude","text":"Erste Zeile\nZweite Zeile"}}}"#)
        check("S-039 Claude legt eine Notiz an", ergebnis(notiz)?["isError"] as? Bool == false
              && model.notizen.liste.contains { $0.titel == "Von Claude" })

        c.rechte.anlegen = false
        let verboten = await senden(#"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"create_task","arguments":{"title":"Nicht erlaubt"}}}"#)
        check("S-039 ohne „Auch anlegen“ legt Claude nichts an", ergebnis(verboten)?["isError"] as? Bool == true
              && !model.aufgaben.contains { $0.titel == "Nicht erlaubt" })
        c.rechte.anlegen = true

        c.an = false
        await warten(bis: { c.port == nil })
        let danach = await senden(#"{"jsonrpc":"2.0","id":8,"method":"ping"}"#, an: port)
        check("S-039 ausgeschaltet ist der Anschluss zu und nichts antwortet", c.port == nil && danach == nil)
        model.zeige(.now)
        await model.laden()
    }

    /// S-038: das kleine Fenster legt über den Test-Adapter an; ⌘Z im Hauptfenster nimmt es zurück.
    static func schnellAnlegen(model: AppModel) async {
        let schnell = model.schnell
        let kal = model.kalender
        schnell.oeffnen()
        try? await Task.sleep(for: .milliseconds(400))
        check("S-038 das kleine Fenster ist zu sehen",
              schnell.offen && NSApp.windows.contains { $0 is SchnellPanel && $0.isVisible })
        check("S-038 leer legt es nichts an und sagt, was fehlt", !(await schnell.anlegen()) && schnell.fehler != nil)
        schnell.text = "Morgen 10 Uhr Zahnarzt"
        guard let morgen = kal.date(byAdding: .day, value: 1, to: kal.startOfDay(for: .now)),
              let zehn = kal.date(bySettingHour: 10, minute: 0, second: 0, of: morgen) else { return check("S-038 Datum", false) }
        check("S-038 mit Uhrzeit wird es von selbst ein Termin", schnell.art == .termin)
        let angelegt = await schnell.anlegen()
        model.zeige(morgen)
        await model.laden()
        check("S-038 Return legt den Termin morgen um 10 Uhr an",
              angelegt && model.termine.contains { $0.titel == "Zahnarzt" && $0.beginn == zehn })
        check("S-038 danach zeigt das Fenster, was angelegt ist", schnell.angelegt == "Termin angelegt: Zahnarzt")
        let nochmal = await schnell.anlegen()
        await model.laden()
        check("S-038 ein zweites Return legt nicht doppelt an",
              !nochmal && model.termine.filter { $0.titel == "Zahnarzt" && $0.beginn == zehn }.count == 1)
        try? await Task.sleep(for: .milliseconds(1200))
        check("S-038 und verschwindet von selbst", !schnell.offen)
        if let undo = Hauptfenster.undo {
            check("S-038 ⌘Z im Hauptfenster kennt „Termin anlegen“", undo.canUndo && undo.undoActionName == "Termin anlegen")
            undo.undo()
            await model.laden()
            check("S-038 ⌘Z nimmt ihn zurück", !model.termine.contains { $0.titel == "Zahnarzt" && $0.beginn == zehn })
        } else {
            check("S-038 das Hauptfenster hat Rückgängig", false)
        }

        // Ohne Uhrzeit eine Aufgabe, mit Tag als Fälligkeit.
        schnell.oeffnen()
        schnell.text = "übermorgen Steuer abgeben"
        let uebermorgen = kal.date(byAdding: .day, value: 2, to: kal.startOfDay(for: .now))
        check("S-038 ohne Uhrzeit wird es von selbst eine Aufgabe", schnell.art == .aufgabe)
        await schnell.anlegen()
        await model.laden()
        check("S-038 die Aufgabe ist mit Fälligkeit angelegt",
              model.aufgaben.contains { $0.titel == "Steuer abgeben" && $0.faellig == uebermorgen })

        // Die gewählte Art gilt: „Termin“ ohne Tag und Uhrzeit liegt heute zur nächsten vollen Stunde.
        schnell.oeffnen()
        schnell.text = "Anruf Meier"
        schnell.gewaehlteArt = .termin
        let stunde = kal.dateInterval(of: .hour, for: .now)?.end
        await schnell.anlegen()
        model.zeige(stunde ?? .now)
        await model.laden()
        check("S-038 „Termin“ gewählt: heute zur nächsten vollen Stunde",
              model.termine.contains { $0.titel == "Anruf Meier" && $0.beginn == stunde })
        try? await Task.sleep(for: .milliseconds(1200))

        check("S-038 das Kürzel hält Mothership im Hintergrund offen", SchnellModell.haeltOffen == schnell.an && schnell.an)
        check("S-038 der Standard ist ⌃⌥⌘N und gilt", schnell.kuerzel.anzeige == "⌃⌥⌘N" && schnell.kuerzelFehler == nil)
        model.zeige(.now)
        await model.laden()
    }

    /// S-036: wiederkehrende Termine, Geburtstage und Betriebsjubiläen.
    static func wiederkehrend(model: AppModel) async {
        let kal = model.kalender
        guard let schalttag = kal.date(from: DateComponents(year: 2028, month: 2, day: 29)),
              let feb28 = kal.date(from: DateComponents(year: 2029, month: 2, day: 28)) else {
            return check("S-036 Daten", false)
        }
        let rueck = UndoManager()
        rueck.groupsByEvent = false
        model.neuerTermin(tag: schalttag)
        guard var entwurf = model.entwurf else { return check("S-036 „Neuer Termin“ öffnet das Fenster", false) }
        entwurf.titel = "Anna"
        entwurf = Wiederkehr.mitArt(entwurf, .geburtstag, kalender: kal)
        model.entwurf = entwurf
        check("S-036 „Geburtstag“ macht den Termin jährlich und ganztägig",
              entwurf.rhythmus == .jaehrlich && entwurf.ganztaegig && entwurf.art == .geburtstag)
        rueck.beginUndoGrouping()
        model.anlegen(undo: rueck)
        rueck.endUndoGrouping()
        model.zeige(feb28)
        await model.laden()
        let imFebruar = model.termine.filter { $0.titel == "Anna" }
        check("S-036 der Geburtstag am 29. Februar steht im Jahr ohne Schalttag am 28. Februar",
              imFebruar.count == 1 && imFebruar.first.map { kal.isDate($0.beginn, inSameDayAs: feb28) } == true
              && imFebruar.first?.art == .geburtstag)
        check("S-036 im Kalender trägt er das Geburtstags-Icon", imFebruar.first?.art.symbol == "birthday.cake")

        // Rückgängig nimmt die ganze neue Serie weg, Wiederholen legt sie wieder an.
        rueck.undo()
        await model.laden()
        check("S-036 ⌘Z nimmt den neuen Geburtstag in allen Jahren wieder weg", !model.termine.contains { $0.titel == "Anna" })
        rueck.redo()
        await model.laden()
        check("S-036 ⌘⇧Z legt ihn wieder an", model.termine.filter { $0.titel == "Anna" }.count == 1)

        // Ein gewöhnlicher Termin wird wöchentlich: danach steht er jede Woche im Kalender.
        model.zeige(.now)
        await model.laden()
        guard let einzeln = model.termine.first(where: { !$0.wiederkehrend && !$0.ganztaegig && $0.aenderbar }) else {
            return check("S-036 ein einzelner Termin zum Ändern", false)
        }
        model.bearbeiten(einzeln.id)
        model.entwurf?.rhythmus = .woechentlich
        // Mit eigener Gruppe: ohne sie wirft der UndoManager eine Ausnahme (groupsByEvent ist aus).
        rueck.beginUndoGrouping()
        model.bearbeitungBeenden(undo: rueck)
        rueck.endUndoGrouping()
        model.zeige(kal.date(byAdding: .day, value: 7, to: einzeln.beginn) ?? einzeln.beginn)
        await model.laden()
        let naechsteWoche = kal.date(byAdding: .day, value: 7, to: einzeln.beginn) ?? einzeln.beginn
        check("S-036 „Wiederholen: Wöchentlich“ zeigt den Termin auch in der nächsten Woche",
              model.termine.contains { $0.titel == einzeln.titel && $0.beginn == naechsteWoche })
        rueck.undo()
        await model.laden()
        check("S-036 ⌘Z macht ihn wieder zu einem einzelnen Termin",
              !model.termine.contains { $0.titel == einzeln.titel && $0.beginn == naechsteWoche })
        model.zeige(.now)
        await model.laden()
    }
}
