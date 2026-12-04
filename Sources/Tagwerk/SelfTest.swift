import AppKit
import TagwerkKit

/// Self-test for agents: runs the app's real functions on a test store,
/// prints PASS or FAIL per check, and quits with exit code 0 or 1.
///   APP_STORE=/tmp/Mothership-self.store ~/Library/Developer/Tagwerk/app/Mothership.app/Contents/MacOS/Mothership --selftest
/// (tools/selftest.sh does this.) Add a check for every story with logic.
@MainActor
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    /// Read by AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0

    static func runIfRequested(model: AppModel) {
        guard requested else { return }
        // Print each line at once, so a crash keeps the lines before it.
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("SELFTEST refused: set APP_STORE to a file in /tmp")
            finish(code: 1)
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            check("S-001 S-011 S-017 S-030 S-066 die Seitenleiste hat Startseite, Kalender, Aufgaben, Notizen, Wiki und Agenten",
                  SidebarItem.hauptseiten.map(\.title) == ["Startseite", "Kalender", "Aufgaben", "Notizen", "Wiki", "Dateien", "Agenten"])
            check("Feintuning 20 der Abschnitt KI hat KI-Übersicht und Testcenter", SidebarItem.kiSeiten.map(\.title) == ["KI-Übersicht", "Testcenter"])
            check("S-011 Mothership öffnet mit der Startseite", model.sidebar == .startseite)
            check("S-001 die rechte Spalte ist zu Beginn zu sehen", model.showsRightColumn)
            model.toggleRightColumn()
            check("S-001 die rechte Spalte lässt sich ausblenden",
                  !model.showsRightColumn && !MenuState.shared.showsRightColumn)
            model.toggleRightColumn()
            check("S-001 die rechte Spalte lässt sich wieder einblenden",
                  model.showsRightColumn && MenuState.shared.showsRightColumn)
            let menus = NSApp.mainMenu?.items.map(\.title) ?? []
            check("S-001 die Menüleiste ist vollständig und deutsch",
                  ["Ablage", "Bearbeiten", "Darstellung", "Fenster", "Hilfe"].allSatisfy(menus.contains),
                  menus.joined(separator: ", "))
            check("S-001 Darstellung hat „Rechte Spalte ausblenden“ mit \(RightColumnCommand.shortcutText)",
                  NSApp.mainMenu?.item(withTitle: "Darstellung")?.submenu?.items.contains {
                      $0.title == RightColumnCommand.title(shown: true) && $0.keyEquivalent == RightColumnCommand.keyEquivalent
                  } == true)
            // S-042: seit Version 5 ohne Sandbox (die Seite Modelle schaut in die Ordner anderer Programme).
            check("S-042 Mothership läuft ohne Sandbox",
                  ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] == nil)
            // S-002: Zugriff und Test-Speicher
            check("S-002 mit APP_STORE nutzt Mothership den Test-Speicher, nie echte Kalender",
                  model.speicher is TestSpeicher)
            await model.laden()
            let bereich = Monatsraster.zeitraum(monat: model.angezeigt, kalender: model.kalender)
            let erwartet = TestDaten.termine().filter { $0.beginn < bereich.end && $0.ende > bereich.start }
            check("S-002 Kalender zeigt die Test-Termine", model.termine.count == erwartet.count,
                  "\(model.termine.count) statt \(erwartet.count)")
            check("S-002 Aufgaben zeigt die Test-Aufgaben", model.aufgaben.count == TestDaten.aufgaben().count,
                  "\(model.aufgaben.count)")
            await model.testdatenNeu(zugriff: .nieGefragt)
            check("S-002 vor der Frage zeigt Mothership die Erklärung", model.zugriff[.kalender] == .nieGefragt
                  && model.termine.isEmpty)
            await model.zugriffErbitten(.kalender)
            check("S-002 nach „Erlauben“ erscheinen die Termine", model.zugriff[.kalender] == .erlaubt
                  && !model.termine.isEmpty)
            await model.testdatenNeu(zugriff: .nieGefragt, antwort: .abgelehnt)
            await model.zugriffErbitten(.erinnerungen)
            check("S-002 nach „Nicht erlauben“ bleibt es bei „Zugriff fehlt“",
                  model.zugriff[.erinnerungen] == .abgelehnt && model.aufgaben.isEmpty)
            await model.testdatenNeu(zugriff: .erlaubt)

            // S-003: Monatsansicht
            model.zuHeute()
            await model.laden()
            let heute = model.monatsTage.first { model.kalender.isDateInToday($0.datum) }
            check("S-003 der heutige Tag zeigt Teamrunde, Kunde Meier und Zahnarzt in dieser Reihenfolge",
                  heute?.termine.map(\.titel) == ["Teamrunde", "Kunde Meier, Angebot besprechen", "Zahnarzt"],
                  heute?.termine.map(\.titel).joined(separator: ", ") ?? "kein heutiger Tag")
            let messeTage = model.monatsTage.filter { $0.termine.contains { $0.titel == "Messe" } }.map(\.datum)
            let messeErwartet = [3, 4].compactMap {
                model.kalender.date(byAdding: .day, value: $0, to: model.kalender.startOfDay(for: .now))
            }
            check("S-003 die mehrtägige Messe steht an beiden Tagen und ganztägig zuerst",
                  messeTage == messeErwartet.filter { d in model.monatsTage.contains { $0.datum == d } }
                  && model.monatsTage.filter { messeTage.contains($0.datum) }.allSatisfy { $0.termine.first?.titel == "Messe" })
            let morgen = model.kalender.date(byAdding: .day, value: 1, to: model.kalender.startOfDay(for: .now))!
            if let voll = model.monatsTage.first(where: { $0.datum == morgen }) {
                check("S-003 der volle Tag morgen hat alle sieben Termine, nach Uhrzeit sortiert",
                      voll.termine.count == 7 && voll.termine.map(\.beginn) == voll.termine.map(\.beginn).sorted())
            }
            let monat = model.monatsTitel
            model.blaettern(1)
            check("S-003 Nächster Monat blättert weiter", model.monatsTitel != monat)
            model.zuHeute()
            check("S-003 Zum heutigen Tag kommt zurück", model.monatsTitel == monat)
            model.auswahlVerschieben(umTage: 7)
            check("S-003 Pfeil nach unten wählt denselben Wochentag eine Woche später",
                  model.ausgewaehlterTag == model.kalender.date(byAdding: .day, value: 7,
                                                                to: model.kalender.startOfDay(for: .now)))
            model.zuHeute()

            // S-004: Woche und Heute
            model.zeigeAnsicht(.woche)
            let woche = model.wochenTage
            check("S-004 die Woche hat sieben Tage und beginnt am Montag",
                  woche.count == 7 && model.kalender.component(.weekday, from: woche[0]) == 2)
            check("S-004 der Titel der Woche nennt den Zeitraum", model.kalenderTitel.contains("–"),
                  model.kalenderTitel)
            let nebeneinander = model.stundenRaster(morgen).platziert.filter { ["Jahresgespräch mit der Geschäftsführung und dem Betriebsrat", "Kurzer Check-in"].contains($0.termin.titel) }
            check("S-004 überschneidende Termine stehen nebeneinander",
                  nebeneinander.count == 2 && nebeneinander.allSatisfy { $0.spalten == 2 }
                  && Set(nebeneinander.map(\.spalte)) == [0, 1])
            let vorher = model.ausgewaehlterTag
            model.blaettern(1)
            check("S-004 Nächste Woche springt sieben Tage weiter",
                  model.ausgewaehlterTag == model.kalender.date(byAdding: .day, value: 7, to: vorher))
            model.zeigeAnsicht(.heute)
            model.zuHeute()
            model.blaettern(-1)
            check("S-004 Voriger Tag in der Tagesansicht springt einen Tag zurück",
                  model.ausgewaehlterTag == model.kalender.date(byAdding: .day, value: -1, to: model.kalender.startOfDay(for: .now)))
            model.zuHeute()
            model.zeigeAnsicht(.monat)

            // S-005: Termine verschieben
            model.zuHeute()
            await model.laden()
            let rueck = UndoManager()
            rueck.groupsByEvent = false
            let heute0 = model.kalender.startOfDay(for: .now)
            let morgen0 = model.kalender.date(byAdding: .day, value: 1, to: heute0)!
            if let team = model.termine.first(where: { $0.titel == "Teamrunde" }) {
                rueck.beginUndoGrouping()
                model.verschieben(team.id, aufTag: morgen0, undo: rueck)
                rueck.endUndoGrouping()
                await model.laden()
                let neu = model.termine.first { $0.titel == "Teamrunde" }
                check("S-005 die Teamrunde steht morgen, Uhrzeit gleich",
                      neu.map { model.kalender.isDate($0.beginn, inSameDayAs: morgen0)
                          && model.kalender.component(.hour, from: $0.beginn) == 9 } == true)
                check("S-005 Rückgängig heißt „Termin verschieben“", rueck.undoActionName == "Termin verschieben")
                rueck.undo()
                await model.laden()
                check("S-005 Rückgängig holt die Teamrunde auf heute zurück",
                      model.termine.first { $0.titel == "Teamrunde" }.map { model.kalender.isDateInToday($0.beginn) } == true)
                rueck.redo()
                await model.laden()
                check("S-005 Wiederholen legt sie wieder auf morgen",
                      model.termine.first { $0.titel == "Teamrunde" }.map { model.kalender.isDate($0.beginn, inSameDayAs: morgen0) } == true)
                rueck.undo()
                await model.laden()
                check("S-005 Loslassen am selben Tag ändert nichts",
                      model.verschieben(team.id, aufTag: heute0, undo: nil) == false)
                check("S-005 fremder Text beim Loslassen wird abgelehnt", TerminZug("Hallo Welt") == nil)
                let messe = model.termine.first { $0.titel == "Messe" }
                if let messe, let zweiterTag = model.kalender.date(byAdding: .day, value: 1, to: model.kalender.startOfDay(for: messe.beginn)) {
                    let ziel = model.kalender.date(byAdding: .day, value: 2, to: zweiterTag)!
                    model.verschieben(messe.id, vonTag: zweiterTag, aufTag: ziel, undo: nil)
                    await model.laden()
                    let neu = model.termine.first { $0.titel == "Messe" }
                    check("S-005 die mehrtägige Messe, am zweiten Tag angefasst, rückt um zwei Tage",
                          neu.map { model.kalender.dateComponents([.day], from: messe.beginn, to: $0.beginn).day } == 2)
                }
            } else {
                check("S-005 Testtermin Teamrunde gefunden", false)
            }
            if let plan = model.termine.first(where: { $0.titel == "Wochenplanung" }) {
                model.verschieben(plan.id, aufTag: heute0, undo: nil)
                check("S-005 bei wiederkehrenden fragt Mothership „Nur diesen oder alle folgenden?“",
                      model.offeneVerschiebung?.termin.id == plan.id)
                if let offen = model.offeneVerschiebung {
                    model.ausfuehren(offen.termin, nach: offen.ziel, wiederholung: .nurDieser, undo: nil)
                    check("S-005 „Nur diesen Termin“ verschiebt und schließt die Frage",
                          model.offeneVerschiebung == nil
                          && model.termine.first { $0.titel == "Wochenplanung" }.map { model.kalender.isDateInToday($0.beginn) } == true)
                }
            }
            if let gesperrt = model.termine.first(where: { $0.eingeladen }) {
                model.hinweis = nil
                model.verschieben(gesperrt.id, aufTag: heute0, undo: nil)
                check("S-005 ein Termin, zu dem man eingeladen ist, bleibt stehen und Mothership sagt warum",
                      model.hinweis == Sperrgrund.eingeladen.text)
                model.hinweis = nil
            }
            await model.testdatenNeu(zugriff: .erlaubt)

            // S-006: auf eine andere Uhrzeit ziehen
            if let zahnarzt = model.termine.first(where: { $0.titel == "Zahnarzt" }) {
                let zehn07 = model.kalender.date(bySettingHour: 10, minute: 7, second: 0, of: zahnarzt.beginn)!
                let rueck6 = UndoManager()
                rueck6.groupsByEvent = false
                rueck6.beginUndoGrouping()
                model.verschieben(zahnarzt.id, neuerBeginn: zehn07, undo: rueck6)
                rueck6.endUndoGrouping()
                await model.laden()
                let neu = model.termine.first { $0.titel == "Zahnarzt" }
                check("S-006 Zahnarzt auf 10:07 gezogen beginnt um 10:00 und dauert weiter eine Stunde",
                      neu.map { model.kalender.component(.hour, from: $0.beginn) == 10
                          && model.kalender.component(.minute, from: $0.beginn) == 0
                          && $0.ende.timeIntervalSince($0.beginn) == 3600 } == true)
                rueck6.undo()
                await model.laden()
                check("S-006 Rückgängig holt ihn auf 15:00 zurück",
                      model.termine.first { $0.titel == "Zahnarzt" }.map { model.kalender.component(.hour, from: $0.beginn) == 15 } == true)
                model.hinweis = nil
                let spaet = model.kalender.date(bySettingHour: 23, minute: 30, second: 0, of: zahnarzt.beginn)!
                check("S-006 über Mitternacht hinaus wird abgelehnt, mit Hinweis",
                      model.verschieben(zahnarzt.id, neuerBeginn: spaet, undo: nil) == false && model.hinweis != nil)
                model.hinweis = nil
            }

            // S-007: neuer Termin
            model.zeigeAnsicht(.woche)
            let uebermorgen = model.kalender.date(byAdding: .day, value: 2, to: model.kalender.startOfDay(for: .now))!
            model.neuerTermin(tag: uebermorgen, minuten: 14 * 60 + 40)
            check("S-007 Rechtsklick um 14:40 schlägt 14:30 bis 15:30 an diesem Tag vor",
                  model.entwurf.map { model.kalender.component(.hour, from: $0.beginn) == 14
                      && model.kalender.component(.minute, from: $0.beginn) == 30
                      && $0.ende.timeIntervalSince($0.beginn) == 3600
                      && model.kalender.isDate($0.beginn, inSameDayAs: uebermorgen) } == true)
            let rueck7 = UndoManager()
            rueck7.groupsByEvent = false
            model.anlegen(undo: rueck7)
            check("S-007 ohne Titel bleibt das Fenster offen und sagt, was fehlt",
                  model.entwurf != nil && model.entwurfFehler == .titelFehlt)
            model.entwurf?.titel = "Friseur"
            rueck7.beginUndoGrouping()
            model.anlegen(undo: rueck7)
            rueck7.endUndoGrouping()
            await model.laden()
            check("S-007 mit Titel ist der Termin angelegt und das Fenster zu",
                  model.entwurf == nil && model.termine.contains { $0.titel == "Friseur" })
            check("S-007 Rückgängig heißt „Termin anlegen“", rueck7.undoActionName == "Termin anlegen")
            rueck7.undo()
            await model.laden()
            check("S-007 Rückgängig entfernt ihn wieder", !model.termine.contains { $0.titel == "Friseur" })
            model.zeigeAnsicht(.monat)

            // S-008: bearbeiten und löschen
            await model.laden()
            if let kunde = model.termine.first(where: { $0.titel.hasPrefix("Kunde Meier") }) {
                let rueck8 = UndoManager()
                rueck8.groupsByEvent = false
                model.bearbeiten(kunde.id)
                check("S-008 Doppelklick öffnet das Fenster mit den Angaben des Termins",
                      model.bearbeitet == kunde.id && model.entwurf?.ort == "Büro Hamburg")
                model.entwurf?.ort = "Kunde, Altona"
                model.entwurf?.notiz = "Muster mitnehmen"
                rueck8.beginUndoGrouping()
                model.bearbeitungBeenden(undo: rueck8)
                rueck8.endUndoGrouping()
                await model.laden()
                let geaendert = model.termine.first { $0.titel.hasPrefix("Kunde Meier") }
                check("S-008 beim Schließen gelten Ort und Notiz",
                      geaendert?.ort == "Kunde, Altona" && geaendert?.notiz == "Muster mitnehmen")
                check("S-008 Rückgängig heißt „Termin bearbeiten“", rueck8.undoActionName == "Termin bearbeiten")
                rueck8.undo()
                await model.laden()
                check("S-008 Rückgängig stellt den alten Ort wieder her",
                      model.termine.first { $0.titel.hasPrefix("Kunde Meier") }?.ort == "Büro Hamburg")
                if let jetzt = model.termine.first(where: { $0.titel.hasPrefix("Kunde Meier") }) {
                    rueck8.beginUndoGrouping()
                    model.loeschen(jetzt.id, undo: rueck8)
                    rueck8.endUndoGrouping()
                    await model.laden()
                    check("S-008 Löschen entfernt den Termin", !model.termine.contains { $0.titel.hasPrefix("Kunde Meier") })
                    rueck8.undo()
                    await model.laden()
                    let zurueck = model.termine.first { $0.titel.hasPrefix("Kunde Meier") }
                    check("S-008 Rückgängig holt ihn mit allen Angaben zurück",
                          zurueck?.ort == "Büro Hamburg" && zurueck.map { model.kalender.component(.hour, from: $0.beginn) == 11 } == true)
                }
            }
            if let eingeladen = model.termine.first(where: { $0.eingeladen }) {
                model.bearbeiten(eingeladen.id)
                model.entwurf?.titel = "Geändert"
                model.bearbeitungBeenden(undo: nil)
                await model.laden()
                check("S-008 einen Termin, zu dem man eingeladen ist, ändert Mothership nicht",
                      model.termine.contains { $0.id == eingeladen.id && $0.titel == eingeladen.titel })
            }
            if let plan = model.termine.first(where: { $0.titel == "Wochenplanung" }) {
                model.bearbeiten(plan.id)
                model.entwurf?.ort = "Küche"
                model.bearbeitungBeenden(undo: nil)
                check("S-008 Bearbeiten eines wiederkehrenden Termins fragt zuerst", model.offeneVerschiebung?.aktion == .bearbeiten)
                model.frageAbbrechen()
                check("S-008 Abbrechen in der Frage öffnet das Fenster wieder mit der Änderung",
                      model.bearbeitet == plan.id && model.entwurf?.ort == "Küche")
                model.entwurf?.titel = ""
                model.bearbeitungBeenden(undo: nil)
                check("S-008 ein leerer Titel bleibt im Fenster stehen, mit Hinweis",
                      model.bearbeitet == plan.id && model.entwurfFehler == .titelFehlt)
                model.bearbeitungVerwerfen()
            }
            if let laufen = model.termine.first(where: { $0.titel == "Laufen" }) {
                model.loeschen(laufen.id, undo: nil)
                check("S-008 bei wiederkehrenden fragt Mothership vor dem Löschen", model.offeneLoeschung?.id == laufen.id)
                model.offeneLoeschung = nil
            }
            await model.testdatenNeu(zugriff: .erlaubt)

            // S-009: Aufgaben sehen und abhaken
            await model.laden()
            let gruppen = model.aufgabenGruppen.map(\.0)
            check("S-009 die Aufgaben stehen in Überfällig, Heute, Demnächst, Ohne Datum",
                  gruppen == [.ueberfaellig, .heute, .demnaechst, .ohneDatum], gruppen.map(\.rawValue).joined(separator: ", "))
            if let angebot = model.aufgaben.first(where: { $0.titel.hasPrefix("Angebot") }) {
                let rueck9 = UndoManager()
                rueck9.groupsByEvent = false
                rueck9.beginUndoGrouping()
                model.abhaken(angebot.id, undo: rueck9)
                rueck9.endUndoGrouping()
                check("S-009 abgehakt ist die Aufgabe erledigt, bleibt aber einen Moment stehen",
                      model.istErledigt(angebot.id) && model.aufgabenGruppen.contains { $0.1.contains { $0.id == angebot.id } })
                try? await Task.sleep(for: .seconds(1.3))
                check("S-009 nach einer Sekunde verschwindet sie aus den offenen Aufgaben",
                      !model.aufgabenGruppen.contains { $0.1.contains { $0.id == angebot.id } })
                check("S-009 Rückgängig heißt „Aufgabe erledigen“", rueck9.undoActionName == "Aufgabe erledigen")
                rueck9.undo()
                check("S-009 Rückgängig holt sie zurück", !model.istErledigt(angebot.id))
                model.abhaken(angebot.id, undo: nil)
                try? await Task.sleep(for: .seconds(1.3))
                model.zeigeErledigte = true
                check("S-009 „Erledigte zeigen“ zeigt sie in einer eigenen Gruppe",
                      model.aufgabenGruppen.last?.0 == .erledigt)
                model.zeigeErledigte = false
            }
            await model.testdatenNeu(zugriff: .erlaubt)

            // S-010: Aufgaben anlegen, bearbeiten, löschen
            await model.laden()
            let morgen10 = model.kalender.date(byAdding: .day, value: 1, to: model.kalender.startOfDay(for: .now))!
            model.neueAufgabe(tag: morgen10)
            check("S-010 Neue Aufgabe im Kalender übernimmt den Tag als Datum",
                  model.aufgabenEntwurf?.faellig == morgen10 && model.aufgabenEntwurf?.listeID.isEmpty == false)
            let rueck10 = UndoManager()
            rueck10.groupsByEvent = false
            model.aufgabeSichern(undo: rueck10)
            check("S-010 ohne Titel bleibt das Blatt offen und sagt, was fehlt",
                  model.aufgabenEntwurf != nil && model.aufgabenFehler == .titelFehlt)
            model.aufgabenEntwurf?.titel = "Präsentation üben"
            model.aufgabenEntwurf?.dringlichkeit = .hoch
            rueck10.beginUndoGrouping(); model.aufgabeSichern(undo: rueck10); rueck10.endUndoGrouping()
            let neueA = model.aufgaben.first { $0.titel == "Präsentation üben" }
            check("S-010 mit Titel ist die Aufgabe angelegt", neueA?.dringlichkeit == .hoch && model.aufgabenEntwurf == nil)
            if let neueA {
                model.aufgabeBearbeiten(neueA.id)
                model.aufgabenEntwurf?.titel = "Präsentation zweimal üben"
                rueck10.beginUndoGrouping(); model.aufgabeSichern(undo: rueck10); rueck10.endUndoGrouping()
                check("S-010 Bearbeiten sichert den neuen Titel", model.aufgaben.contains { $0.titel == "Präsentation zweimal üben" })
                rueck10.undo()
                check("S-010 Rückgängig stellt den alten Titel her", model.aufgaben.contains { $0.titel == "Präsentation üben" })
                rueck10.beginUndoGrouping(); model.aufgabeLoeschen(neueA.id, undo: rueck10); rueck10.endUndoGrouping()
                check("S-010 Löschen entfernt die Aufgabe", !model.aufgaben.contains { $0.titel.hasPrefix("Präsentation") })
                rueck10.undo()
                check("S-010 Rückgängig holt sie zurück", model.aufgaben.contains { $0.titel == "Präsentation üben" })
                rueck10.redo()
                rueck10.undo()
                check("S-010 mehrmals Rückgängig und Wiederholen legt sie nie doppelt an",
                      model.aufgaben.filter { $0.titel.hasPrefix("Präsentation") }.count == 1)
            }
            await model.testdatenNeu(zugriff: .erlaubt)

            // Beim Bauen einer Story nur ihr Teil: APP_SELFTEST_NUR=version8 (mehrere mit Komma). Vor dem Ausliefern alles.
            let nur = Set((ProcessInfo.processInfo.environment["APP_SELFTEST_NUR"] ?? "").split(separator: ",").map(String.init))
            func dran(_ teil: String) -> Bool { nur.isEmpty || nur.contains(teil) }
            if dran("version1b") { await version1b(model: model) }
            if dran("version2") { await version2(model: model) }
            if dran("version3") { await version3(model: model) }
            if dran("version4") { await version4(model: model) }
            if dran("version5") { await version5(model: model) }
            if dran("version6") { await version6(model: model) }
            if dran("version7") { await version7(model: model) }
            if dran("version7b") { await version7b(model: model) }
            if dran("version8") { await version8(model: model) }
            if dran("quellen") { await quellen(model: model); await quellenAnsicht(model: model) }
            if dran("dateien") { await dateimanager(model: model); await dokumente(model: model) }
            if dran("testcenter") { await testcenter(model: model) }
            if dran("claude") { await claudeAbo(model: model) }
            if dran("fenster") { await schmalesFenster(model: model) }
            if dran("darstellung") { await darstellung(model: model) }
            if dran("schluesselbund") { await schluesselbund(model: model) }
            if !nur.isEmpty { print("SELFTEST NUR \(nur.sorted().joined(separator: ", "))") }

            // The registered default, not the effective value: a person's own
            // `defaults write` override must not fail the self-test.
            let registered = UserDefaults.standard.volatileDomain(forName: UserDefaults.registrationDomain)
            check("tooltips show after half a second by default",
                  registered["NSInitialToolTipDelay"] as? Int == AppDelegate.toolTipDelay)

            print(failures == 0 ? "SELFTEST PASS \(count) checks" : "SELFTEST FAIL \(failures) of \(count) checks")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    /// Wartet höchstens zwei Sekunden, bis `bedingung` gilt.
    static func warten(bis bedingung: () -> Bool) async {
        for _ in 0..<40 where !bedingung() { try? await Task.sleep(for: .milliseconds(50)) }
    }

    static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    /// Quits through NSApp.terminate, never exit(), and closes sheets first:
    /// an open sheet refuses terminate, and the run would wait forever.
    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}

extension SelfTest {
    /// Fehler 1.5: In einem schmalen Fenster mit rechter Spalte stürzte Mothership beim Ausmessen ab (Startseite,
    /// Notizen, Agenten). Das Fenster auf seine kleinste Breite, jede Seite einmal, dann zurück.
    /// Stürzt Mothership dabei ab, meldet es die Absturzwache.
    static func schmalesFenster(model: AppModel) async {
        guard let fenster = Hauptfenster.fenster else { return check("1.5.1 das Hauptfenster ist da", false) }
        let vorher = fenster.frame
        model.showsRightColumn = true
        var rahmen = vorher
        // Die kleinste Breite, die man mit der Maus erreicht (setFrame selbst achtet nicht darauf).
        rahmen.size.width = fenster.frameRect(forContentRect: NSRect(origin: .zero, size: fenster.contentMinSize)).width
        fenster.setFrame(rahmen, display: true)
        let breite = fenster.frame.width
        for seite in SidebarItem.allCases {
            model.sidebar = seite
            if seite == .notizen, model.notizen.gewaehlt == nil { model.notizen.waehlen(model.notizen.liste.first?.id) }
            try? await Task.sleep(for: .milliseconds(400))
        }
        // S-044: auch die Modelle, mit Info zu einem gewählten Modell, und eine Programm-Seite.
        let modelle = model.modelle
        modelle.seite = .alle
        model.rechteSpalte = .info
        modelle.selection = modelle.visibleModels.first?.id
        try? await Task.sleep(for: .milliseconds(400))
        if let programm = modelle.seiten.last { modelle.seite = programm }
        try? await Task.sleep(for: .milliseconds(400))
        // S-048: auch Laden, mit einem gewählten Modell und seinen Varianten in Info, einem laufenden Download und für LM Studio.
        let laden = model.laden
        modelle.seite = .laden
        laden.query = "qwen"
        laden.search()
        await laden.settled()
        laden.selection = "ollama:qwen3"
        await laden.settled()
        ScheinNetz.set { $0.pull = .hold }
        if let acht = laden.variants.first(where: { $0.name == "8b" }) { laden.download(acht) }
        try? await Task.sleep(for: .milliseconds(600))
        laden.loadFor(.lmStudio)
        try? await Task.sleep(for: .milliseconds(600))
        await laden.settled()
        check("S-048 in der kleinsten Fensterbreite öffnet auch Laden, mit Info und Download-Leiste", modelle.seite == .laden
              && laden.downloads.isRunning && fenster.frame.width == breite,
              "\(fenster.frame.width) \(laden.downloads.items.map { "\($0.id) \($0.state)" }) \(model.internet.pforte.erlaubnis(.modelleLaden))")
        laden.downloads.cancelAll()
        ScheinNetz.set { $0.pull = .complete }
        laden.loadFor(.ollama)
        await laden.settled()
        laden.query = ""
        laden.selection = nil
        check("S-044 in der kleinsten Fensterbreite öffnen auch die Modelle mit Info", modelle.seite != nil && fenster.frame.width == breite,
              "\(fenster.frame.width)")
        // S-057: auch die Seite E-Mail, mit einer geöffneten HTML-Mail und Info zur Mail.
        if !model.mail.konten.isEmpty {
            let post = model.post
            post.ort = .alleEingaenge
            await lange { !post.laedt && !post.zeilen.isEmpty }
            post.auswahl = post.zeilen.first { $0.kopf.betreff == "Fotos vom Wochenende" }?.id ?? post.zeilen.first?.id
            await lange { post.inhalt != nil }
            try? await Task.sleep(for: .milliseconds(600))
            check("S-057 in der kleinsten Fensterbreite öffnet auch die Seite E-Mail mit einer Mail und Info",
                  post.inhalt != nil && fenster.frame.width == breite, "\(fenster.frame.width)")
            // S-061: zwei gewählt (rechts „2 E-Mails gewählt“ mit drei Knöpfen), dann ein Entwurfsordner.
            post.gewaehlt = Set(post.zeilen.prefix(2).map(\.id))
            try? await Task.sleep(for: .milliseconds(500))
            check("S-061 in der kleinsten Fensterbreite: mehrere gewählt", post.gewaehlt.count == 2 && fenster.frame.width == breite)
            post.gewaehlt = []
        }
        // S-084: auch der Graph des Wikis mit Info zur gewählten Seite.
        if model.wiki.wiki != nil {
            model.sidebar = .wiki
            model.rechteSpalte = .info
            if model.wiki.gewaehlt == nil { model.wiki.gewaehlt = model.wiki.wiki?.seiten.first { $0.hasPrefix("wiki/") } }
            if !model.wiki.graph.offen { model.wiki.graphUmschalten() }
            try? await Task.sleep(for: .milliseconds(800))
            check("S-084 in der kleinsten Fensterbreite öffnet auch der Graph des Wikis, mit Info",
                  model.wiki.graph.offen && fenster.frame.width == breite, "\(fenster.frame.width)")
            model.wiki.graph.schliessen()
            MenuState.shared.wikiGraphOffen = false
        }
        // S-101: auch die Seite Dateien als Symbole mit Info zu einem Bild (Test-Benutzerordner in /tmp).
        let dateien = model.dateien
        model.sidebar = .dateien
        model.rechteSpalte = .info
        dateien.ansicht = .symbole
        await dateien.oeffnen(dateien.heim.appending(path: "Documents/Fotos"))
        dateien.auswahl = Set(dateien.eintraege.prefix(1).map(\.url))
        try? await Task.sleep(for: .milliseconds(800))
        check("S-101 in der kleinsten Fensterbreite öffnet auch die Seite Dateien als Symbole mit Info",
              dateien.zustand == .bereit && dateien.auswahl.count == 1 && fenster.frame.width == breite, "\(fenster.frame.width)")
        dateien.ansicht = .liste
        dateien.auswahl = []
        await dateien.oeffnen(dateien.heim)
        check("1.5.1 in der kleinsten Fensterbreite öffnet jede Seite, mit rechter Spalte",
              abs(breite - Spaltenbreite.fensterMindestens) < 2, "\(breite)")
        fenster.setFrame(vorher, display: true)
        model.sidebar = .startseite
    }
}
