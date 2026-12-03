import AppKit
import TagwerkKit

/// Selbsttest für Version 1b: Startseite, Widgets, Systemanzeige, Internet, Wetter, Suche (S-011 bis S-016).
extension SelfTest {
    static func version1b(model: AppModel) async {
        // S-011: Startseite mit Heute, Dringend und Monatsübersicht.
        model.sidebar = .startseite
        check("S-011 „Heute“ zeigt die Termine von heute",
              model.startseite.heute.map(\.titel) == ["Teamrunde", "Kunde Meier, Angebot besprechen", "Zahnarzt"],
              model.startseite.heute.map(\.titel).joined(separator: ", "))
        check("S-011 „Dringend“ zeigt Überfälliges und heute Fälliges, das überfällige zuerst",
              model.dringendeAufgaben.map(\.titel) == ["Angebot an Kunde Meier schicken", "Rechnung prüfen"],
              model.dringendeAufgaben.map(\.titel).joined(separator: ", "))
        let heuteTag = model.kalender.startOfDay(for: .now)
        check("S-011 die Monatsübersicht markiert heute als Tag mit Terminen",
              model.startseite.monat.first { $0.datum == heuteTag }?.termine.isEmpty == false)
        // Ein anderer Monat im Kalender ändert die Startseite nicht.
        model.zeige(model.kalender.date(byAdding: .month, value: 3, to: .now)!)
        await model.laden()
        model.sidebar = .startseite
        check("S-011 die Startseite bleibt bei heute, auch wenn der Kalender einen anderen Monat zeigt",
              model.startseite.heute.count == 3)
        if let teamrunde = model.startseite.heute.first {
            model.oeffne(termin: teamrunde)
            check("S-011 ein Klick auf einen Termin öffnet ihn im Kalender",
                  model.sidebar == .kalender && model.ausgewaehlterTermin == teamrunde.id
                  && model.kalender.isDate(model.ausgewaehlterTag, inSameDayAs: .now))
        }
        if let angebot = model.dringendeAufgaben.first {
            model.oeffne(aufgabe: angebot)
            check("S-011 ein Klick auf eine Aufgabe öffnet sie in den Aufgaben",
                  model.sidebar == .aufgaben && model.ausgewaehlteAufgabe == angebot.id)
        }
        let naechsterTag = model.kalender.date(byAdding: .day, value: 1, to: heuteTag)!
        model.oeffne(tag: naechsterTag)
        check("S-011 ein Klick auf einen Tag der Monatsübersicht zeigt ihn in der Ansicht Tag",
              model.sidebar == .kalender && model.ansicht == .heute && model.ausgewaehlterTag == naechsterTag)
        model.zeigeAnsicht(.monat)
        model.zuHeute()
        await model.laden()

        // S-012: Widgets verschieben, mit Rückgängig.
        let rueck12 = UndoManager()
        rueck12.groupsByEvent = false
        let start = model.startseite.reihenfolge
        check("S-012 S-031 die Startseite beginnt mit Heute, Dringend, Wetter, Monatsübersicht, Systemanzeige, Letzte Notizen, Morgenüberblick",
              start == [.heute, .dringend, .wetter, .monat, .system, .notizen, .morgen])
        rueck12.beginUndoGrouping(); model.startseite.verschieben(.monat, an: 0, undo: rueck12); rueck12.endUndoGrouping()
        check("S-012 ein gezogenes Widget nimmt den Platz des Ziels, die anderen rücken nach",
              model.startseite.reihenfolge == [.monat, .heute, .dringend, .wetter, .system, .notizen, .morgen])
        check("S-012 Rückgängig heißt „Widget verschieben“", rueck12.undoActionName == "Widget verschieben")
        rueck12.undo()
        check("S-012 Rückgängig stellt die alte Reihenfolge her", model.startseite.reihenfolge == start)
        rueck12.beginUndoGrouping(); model.startseite.verschieben(.heute, .nachVorne, undo: rueck12); rueck12.endUndoGrouping()
        check("S-012 „Nach vorne“ beim ersten Widget ändert nichts", model.startseite.reihenfolge == start)
        rueck12.beginUndoGrouping(); model.startseite.verschieben(.heute, .nachHinten, undo: rueck12); rueck12.endUndoGrouping()
        check("S-012 „Nach hinten“ tauscht mit dem nächsten", model.startseite.reihenfolge == [.dringend, .heute, .wetter, .monat, .system, .notizen, .morgen])
        rueck12.undo()

        // S-013: Systemanzeige. Im Prüfmodus feste Werte. Die echten Leser laufen einmal gegen diesen Mac:
        // Festplatten- und Speichergröße sind keine persönlichen Daten, und nur so zeigt sich, ob die Sandbox sie erlaubt.
        await model.startseite.system.messen()
        check("S-013 die Systemanzeige zeigt Festplatte, Arbeitsspeicher und Prozessor",
              Systemanzeige.ringe(model.startseite.system.werte).map(\.wert) == ["46 %", "69 %", "23 %"],
              Systemanzeige.ringe(model.startseite.system.werte).map(\.wert).joined(separator: ", "))
        let echt = await SystemMessung.lesen()
        check("S-013 Festplatte und Arbeitsspeicher lassen sich in der Sandbox lesen",
              (echt.0.platte?.gesamt ?? 0) > 0 && (echt.0.speicher?.belegt ?? 0) > 0)
        try? await Task.sleep(for: .milliseconds(300))
        let echt2 = await SystemMessung.lesen()
        let last = echt.1.flatMap { a in echt2.1.flatMap { Systemanzeige.last(vorher: a, nachher: $0) } }
        check("S-013 die Prozessorlast lässt sich in der Sandbox messen", last.map { !($0 < 0) && !($0 > 1) } == true)

        // S-014: Internet-Leuchte, Protokoll, Erlaubnis. Nichts verlässt den Mac (TestTransport).
        let pforte = model.internet.pforte
        let netzVorher = TestDaten.transport.anfragen
        // Eine langsame Antwort, damit die laufende Anfrage sicher zu sehen ist.
        TestDaten.transport.dauer = .milliseconds(600)
        let erste = Task { await TestDaten.wetterAnfrage(pforte) }
        try? await Task.sleep(for: .milliseconds(200))
        check("S-014 beim ersten Mal fragt Mothership um Erlaubnis, bevor etwas rausgeht",
              model.internet.frage == .wetter && pforte.protokoll.isEmpty && TestDaten.transport.anfragen == netzVorher)
        model.internet.beantworten(true)
        // Das Hinweisfenster blendet erst aus; danach läuft die Anfrage.
        await warten(bis: { pforte.laufend == 1 })
        check("S-014 eine laufende Anfrage steht schon im Protokoll und zählt für die Leuchte",
              pforte.laufend == 1 && pforte.protokoll.first?.ausgang == .laeuft,
              "laufend \(pforte.laufend), \(String(describing: pforte.protokoll.first?.ausgang)), Erlaubnis \(pforte.erlaubnis(.wetter))")
        _ = await erste.value
        TestDaten.transport.dauer = .milliseconds(50)
        check("S-014 nach „Erlauben“ geht die Anfrage über den Prüf-Ersatz raus und steht im Protokoll",
              pforte.erlaubnis(.wetter) == .erlaubt && pforte.protokoll.first?.ziel == "api.open-meteo.com"
              && pforte.protokoll.first?.ausgang == .fertig && TestDaten.transport.anfragen == netzVorher + 1)
        pforte.setzen(.wetter, .verboten)
        let eintraegeVorher = pforte.protokoll.count
        let verboten = await TestDaten.wetterAnfrage(pforte) == nil
        check("S-014 ausgeschaltet geht nichts raus und es wird nicht wieder gefragt",
              verboten && pforte.protokoll.count == eintraegeVorher && model.internet.frage == nil)
        pforte.setzen(.wetter, .erlaubt)
        TestDaten.transport.offline = true
        await TestDaten.wetterAnfrage(pforte)
        TestDaten.transport.offline = false
        check("S-014 ohne Verbindung steht „keine Verbindung“ im Protokoll", pforte.protokoll.first?.ausgang.text == "keine Verbindung")

        // S-015: Wetter. Erlaubnis aus S-014 steht auf „erlaubt“; Antworten kommen vom Prüf-Ersatz.
        let wetter = model.startseite.wetter
        check("S-015 ohne gewählten Ort zeigt das Widget „Kein Ort gewählt“", wetter.ort == nil && wetter.wetter == nil)
        let orte = (try? await wetter.suchen("Hamburg").get()) ?? []
        check("S-015 die Suche nach „Hamburg“ findet Hamburg in Deutschland zuerst",
              orte.first?.beschreibung == "Hamburg, Deutschland" && orte.count == 2,
              orte.map(\.beschreibung).joined(separator: "; "))
        check("S-015 die Suche steht im Internet-Protokoll", pforte.protokoll.first?.was == "Suche nach „Hamburg“"
              && pforte.protokoll.first?.ziel == "geocoding-api.open-meteo.com")
        if let hamburg = orte.first { await wetter.waehlen(hamburg) }
        check("S-015 nach der Wahl zeigt das Widget Temperatur, Höchst, Tiefst und Lage",
              wetter.wetter.map { [Wetterdienst.grad($0.temperatur), Wetterdienst.grad($0.hoechst),
                                   Wetterdienst.grad($0.tiefst), $0.lage.wort] } == ["4°", "6°", "−1°", "Bedeckt"]
              && wetter.stand == .ruhe)
        check("S-015 gesendet wird nur der Ort", pforte.protokoll.first?.was == "Ort Hamburg (Lage 53.55, 9.99)"
              && pforte.protokoll.first?.adresse.contains("latitude=53.55") == true,
              pforte.protokoll.first?.was ?? "")
        TestDaten.transport.offline = true
        let sucheOffline = await wetter.suchen("Hamburg")
        check("S-015 eine Suche ohne Internet ändert das Widget nicht",
              wetter.stand == .ruhe && (try? sucheOffline.get()) == nil)
        await wetter.aktualisieren()
        TestDaten.transport.offline = false
        check("S-015 ohne Internet bleibt das letzte Wetter mit „keine Verbindung“ stehen",
              wetter.wetter != nil && wetter.stand == .keineVerbindung)
        pforte.setzen(.wetter, .verboten)
        await wetter.aktualisieren()
        check("S-015 ausgeschaltet sagt das Widget, dass Wetter ausgeschaltet ist", wetter.stand == .nichtErlaubt)
        pforte.setzen(.wetter, .erlaubt)

        // S-016: Suche. Eine Suche lädt Termine ein Jahr zurück bis ein Jahr voraus.
        func cmdF(_ menu: NSMenu) -> [NSMenuItem] {
            menu.items.flatMap { item in
                (item.keyEquivalent == "f" && item.keyEquivalentModifierMask == .command ? [item] : [])
                    + (item.submenu.map(cmdF) ?? [])
            }
        }
        let suchen = NSApp.mainMenu.map(cmdF) ?? []
        check("S-016 genau ein Menüeintrag hat ⌘F, und er heißt „Suchen…“",
              suchen.map(\.title) == ["Suchen…"], suchen.map(\.title).joined(separator: ", "))
        let suche = model.suche
        suche.text = "büro"
        suche.termineHolen(aus: model.speicher, kalenderErlaubt: true)
        let treffer = suche.treffer(aufgaben: model.aufgaben)
        check("S-016 „büro“ findet den Termin mit Ort „Büro Hamburg“ und den „Rückruf Steuerbüro“",
              treffer.termine.map(\.titel) == ["Kunde Meier, Angebot besprechen", "Rückruf Steuerbüro"],
              treffer.termine.map(\.titel).joined(separator: ", "))
        suche.text = "MEIER"
        let meier = suche.treffer(aufgaben: model.aufgaben)
        check("S-016 Groß und klein egal: „MEIER“ findet Termin und Aufgabe",
              meier.termine.count == 1 && meier.aufgaben.map(\.titel) == ["Angebot an Kunde Meier schicken"])
        if let aufgabe = meier.aufgaben.first {
            model.oeffne(.aufgabe(aufgabe.id))
            check("S-016 einen Treffer öffnen zeigt ihn und leert das Suchfeld",
                  model.sidebar == .aufgaben && model.ausgewaehlteAufgabe == aufgabe.id && !suche.aktiv)
        }
        suche.text = "zahnarzt"
        suche.termineHolen(aus: model.speicher, kalenderErlaubt: true)
        model.erstenSuchtrefferOeffnen()
        check("S-016 Return im Suchfeld öffnet den ersten Treffer im Kalender",
              model.sidebar == .kalender && model.termine.first { $0.id == model.ausgewaehlterTermin }?.titel == "Zahnarzt"
              && !suche.aktiv)
        suche.text = "xyz-nichts"
        check("S-016 ohne Treffer bleiben beide Gruppen leer", suche.treffer(aufgaben: model.aufgaben).termine.isEmpty
              && suche.treffer(aufgaben: model.aufgaben).aufgaben.isEmpty)
        suche.beenden()

    }
}
