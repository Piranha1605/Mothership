import AppKit
import IOKit.pwr_mgt
import PDFKit
import SwiftUI
import TagwerkKit

/// Screenshot mode for agents.
///   APP_STORE=/tmp/test.store APP_SNAPSHOT=/tmp/shots ~/Library/Developer/Mothership/app/Mothership.app/Contents/MacOS/Mothership
/// writes <page>-light.png and <page>-dark.png for every sidebar page, and
/// settings-<tab>-light.png and settings-<tab>-dark.png for every Settings tab, then quits.
/// Each PNG gets a <page>-<mode>-layout.json with the grid probes (tools/check-layout.swift).
/// APP_SNAPSHOT_PAGES=kalender,aufgaben limits the pages. Add "settings" or "right-column-hidden".
enum Snapshot {
    /// Snapshot runs stay in the background, like the self-test, so the person keeps
    /// their focus. Windows then show their inactive look (gray selection and
    /// prominent buttons): fine for layout checks. APP_SNAPSHOT_ACTIVE=1 brings the
    /// app to the front for the final review of the active look.
    static var requested: Bool {
        let env = ProcessInfo.processInfo.environment
        return !(env["APP_SNAPSHOT"] ?? "").isEmpty && !(env["APP_STORE"] ?? "").isEmpty
    }
    static var active: Bool { ProcessInfo.processInfo.environment["APP_SNAPSHOT_ACTIVE"] == "1" }
    static var inBackground: Bool { requested && !active }

    static func runIfRequested(model: AppModel) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["APP_SNAPSHOT"], !dir.isEmpty else { return }
        // Snapshots never run against the real database.
        guard Store.isOverridden else {
            print("SNAPSHOT refused: set APP_STORE to a file in /tmp")
            NSApp.terminate(nil)
            return
        }
        let only = env["APP_SNAPSHOT_PAGES"].map { Set($0.split(separator: ",").map(String.init)) }
        Task {
            // A sleeping display gives screencapture nothing. Declaring user
            // activity wakes it; the assertion keeps it on until the run quits.
            var activity: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("Snapshots" as CFString, kIOPMUserActiveLocal, &activity)
            var awake: IOPMAssertionID = 0
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn), "Snapshots" as CFString, &awake)
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? await Task.sleep(for: .seconds(1.5))
            for mode in ["light", "dark"] {
                NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                for page in SidebarItem.allCases where only?.contains(page.rawValue) ?? true {
                    model.sidebar = page
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/\(page.rawValue)-\(mode).png")
                }
                // Feintuning 3: Stil „Flach“, die Seitenleiste deckend.
                if only == nil || only?.contains("wiki-flach") == true {
                    model.sidebar = .wiki
                    model.darstellung.stil = .flach
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/wiki-flach-\(mode).png")
                    model.darstellung.stil = .standard
                }
                // Feintuning 20: das Testcenter mitten im Lauf und mit Ergebnissen.
                if only == nil || only?.contains("testcenter-ergebnisse") == true { await testcenterBilder(model: model, dir: dir, mode: mode) }
                // S-004: Woche und Heute.
                for (ansicht, name) in [(KalenderAnsicht.woche, "calendar-week"), (.heute, "calendar-today")]
                where only == nil || only?.contains(name) == true {
                    model.zuHeute()
                    model.zeigeAnsicht(ansicht)
                    try? await Task.sleep(for: .seconds(1))
                    capture(to: "\(dir)/\(name)-\(mode).png")
                }
                // S-006: ein Termin mitten im Ziehen, mit der neuen Uhrzeit am Termin.
                if only == nil || only?.contains("calendar-week-dragging") == true,
                   let zahnarzt = model.termine.first(where: { $0.titel == TestDaten.e("Zahnarzt", "Dentist") }) {
                    model.zuHeute()
                    model.zeigeAnsicht(.woche)
                    model.ziehVorschau = (zahnarzt.id, CGSize(width: 0, height: -StundenAnsicht.stunde * 1.25))
                    try? await Task.sleep(for: .seconds(1))
                    capture(to: "\(dir)/calendar-week-dragging-\(mode).png")
                    model.ziehVorschau = nil
                }
                // S-007: das Fenster „Neuer Termin“ mit dem Hinweis, dass der Titel fehlt.
                if only == nil || only?.contains("new-event-popover") == true {
                    model.zeigeAnsicht(.monat)
                    model.zuHeute()
                    model.neuerTermin()
                    model.entwurfFehler = .titelFehlt
                    try? await Task.sleep(for: .seconds(1.2))
                    if let fenster = NSApp.sichtbaresPopover {
                        capture(to: "\(dir)/new-event-popover-\(mode).png", window: fenster)
                    } else { print("SNAPSHOT no popover for new-event-popover") }
                    model.entwurf = nil
                    try? await Task.sleep(for: .seconds(0.5))
                }
                // S-008: Bearbeiten-Fenster eines eigenen und eines gesperrten Termins.
                for (name, finde) in [("edit-event-popover", { (t: Termin) in t.titel.hasPrefix(TestDaten.e("Kunde Meier", "Client Meier")) }),
                                      ("edit-event-readonly", { (t: Termin) in t.eingeladen }),
                                      ("edit-event-birthday", { (t: Termin) in t.art == .geburtstag })]
                where only == nil || only?.contains(name) == true {
                    model.zeigeAnsicht(.monat)
                    model.zuHeute()
                    try? await Task.sleep(for: .seconds(0.5))
                    if let termin = model.termine.first(where: finde) {
                        model.bearbeiten(termin.id)
                        try? await Task.sleep(for: .seconds(1.2))
                        if let fenster = NSApp.sichtbaresPopover {
                            capture(to: "\(dir)/\(name)-\(mode).png", window: fenster)
                        } else { print("SNAPSHOT no popover for \(name)") }
                        model.bearbeitungVerwerfen()
                        try? await Task.sleep(for: .seconds(0.5))
                    }
                }
                // S-038: das kleine Fenster „Schnell anlegen“ mit einem erkannten Termin.
                if only == nil || only?.contains("quick-entry") == true {
                    model.schnell.oeffnen()
                    model.schnell.text = TestDaten.e("Morgen 10 Uhr Zahnarzt", "Tomorrow 10am Dentist")
                    try? await Task.sleep(for: .seconds(1))
                    if let fenster = NSApp.windows.first(where: { $0 is SchnellPanel && $0.isVisible }) {
                        capture(to: "\(dir)/quick-entry-\(mode).png", window: fenster)
                    } else { print("SNAPSHOT no window for quick-entry") }
                    model.schnell.schliessen()
                }
                // S-012: ein Widget wird über „Dringend“ gezogen; das Ziel hebt sich hervor.
                if only == nil || only?.contains("home-dragging") == true {
                    model.sidebar = .startseite
                    model.startseite.ziel = .dringend
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/home-dragging-\(mode).png")
                    model.startseite.ziel = nil
                }
                // S-011: Startseite ohne Termine heute und ohne dringende Aufgaben.
                if only == nil || only?.contains("home-empty") == true {
                    await model.testdatenNeu(zugriff: .erlaubt, ohneAufgaben: true, ohneTermine: true)
                    model.sidebar = .startseite
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/home-empty-\(mode).png")
                    await model.testdatenNeu(zugriff: .erlaubt)
                    model.sidebar = .kalender
                }
                // S-009: keine offenen Aufgaben.
                if only == nil || only?.contains("tasks-empty") == true {
                    await model.testdatenNeu(zugriff: .erlaubt, ohneAufgaben: true)
                    model.sidebar = .aufgaben
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/tasks-empty-\(mode).png")
                    await model.testdatenNeu(zugriff: .erlaubt)
                    model.sidebar = .kalender
                }
                // S-010: Blatt „Neue Aufgabe“ mit fehlendem Titel und Blatt „Aufgabe“ zum Bearbeiten.
                for name in ["new-task-sheet", "edit-task"] where only == nil || only?.contains(name) == true {
                    model.sidebar = .aufgaben
                    try? await Task.sleep(for: .seconds(0.5))
                    if name == "new-task-sheet" {
                        model.neueAufgabe()
                        model.aufgabenFehler = .titelFehlt
                    } else if let a = model.aufgaben.first(where: { $0.titel.hasPrefix(TestDaten.e("Rechnung", "Check invoice")) }) {
                        model.aufgabeBearbeiten(a.id)
                    }
                    try? await Task.sleep(for: .seconds(2.5))
                    let main = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
                    if let blatt = main?.attachedSheet { zeichnen(blatt, nach: "\(dir)/\(name)-\(mode).png") }
                    else { print("SNAPSHOT no sheet for \(name)") }
                    model.aufgabeAbbrechen()
                    try? await Task.sleep(for: .seconds(0.8))
                }
                model.sidebar = .kalender
                model.zeigeAnsicht(.monat)
                // S-005: Rückfrage bei wiederkehrenden Terminen und Hinweis bei gesperrten.
                if only == nil || only?.contains("recurring-ask") == true,
                   let plan = model.termine.first(where: { $0.wiederkehrend }) {
                    model.zuHeute()
                    model.verschieben(plan.id, aufTag: model.ausgewaehlterTag, undo: nil)
                    // Das Blatt fährt animiert herein; erst danach ist es fertig gezeichnet.
                    try? await Task.sleep(for: .seconds(2.5))
                    let main = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
                    // screencapture liefert für ein Blatt im Hintergrund nur eine leere Fläche; darum gezeichnet.
                    if let blatt = main?.attachedSheet { zeichnen(blatt, nach: "\(dir)/recurring-ask-\(mode).png") }
                    else { print("SNAPSHOT no sheet for recurring-ask") }
                    model.offeneVerschiebung = nil
                    try? await Task.sleep(for: .seconds(0.8))
                }
                if only == nil || only?.contains("readonly-refused") == true,
                   let gesperrt = model.termine.first(where: { !$0.aenderbar }) {
                    model.verschieben(gesperrt.id, aufTag: model.ausgewaehlterTag, undo: nil)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/readonly-refused-\(mode).png")
                    model.hinweis = nil
                }
                // S-003: die Liste aller Termine eines vollen Tages („+n weitere“).
                if only == nil || only?.contains("calendar-day-list") == true {
                    model.zuHeute()
                    try? await Task.sleep(for: .seconds(0.5))
                    model.tagMitListe = model.kalender.date(byAdding: .day, value: 1, to: model.ausgewaehlterTag)
                    try? await Task.sleep(for: .seconds(1))
                    // Ein Popover ist ein eigenes Fenster; es wird für sich fotografiert.
                    let popover = NSApp.sichtbaresPopover
                    if let popover { capture(to: "\(dir)/calendar-day-list-\(mode).png", window: popover) }
                    else { print("SNAPSHOT no popover for calendar-day-list") }
                    model.tagMitListe = nil
                    try? await Task.sleep(for: .seconds(0.5))
                }
                // S-003: ein Monat ohne Termine.
                if only == nil || only?.contains("calendar-month-empty") == true {
                    model.sidebar = .kalender
                    model.blaettern(6)
                    try? await Task.sleep(for: .seconds(1))
                    capture(to: "\(dir)/calendar-month-empty-\(mode).png")
                    model.zuHeute()
                    try? await Task.sleep(for: .seconds(0.5))
                }
                // S-002: Erklärung vor der Frage und „Zugriff fehlt“, für Kalender und Aufgaben.
                for (zugriff, name) in [(Zugriff.nieGefragt, "access-ask"), (.abgelehnt, "access-denied")]
                where only == nil || only?.contains(name) == true {
                    await model.testdatenNeu(zugriff: zugriff)
                    for page in SidebarItem.allCases {
                        model.sidebar = page
                        try? await Task.sleep(for: .seconds(0.8))
                        capture(to: "\(dir)/\(page.rawValue)-\(name)-\(mode).png")
                    }
                }
                await model.testdatenNeu(zugriff: .erlaubt)
                // S-014: Leuchte aus, Leuchte an (Anfrage läuft), Protokoll, Frage um Erlaubnis.
                if only == nil || !(only ?? []).isDisjoint(with: ["internet-off", "internet-on", "internet-log", "internet-ask"]) {
                    let internet = model.internet
                    model.sidebar = .startseite
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/internet-off-\(mode).png")
                    // Die Frage, wie sie beim ersten Mal erscheint (im Prüfmodus wird nichts gemerkt).
                    internet.pforte.setzen(.wetter, .nieGefragt)
                    let frage = Task { await TestDaten.wetterAnfrage(internet.pforte) }
                    try? await Task.sleep(for: .seconds(2.5))
                    // Ab macOS 27 steckt ein Hinweisfenster in einem eigenen Glasfenster; das wird fotografiert.
                    if let glas = NSApp.windows.first(where: { $0.isVisible && String(describing: type(of: $0)).contains("GlassEffect") }) {
                        capture(to: "\(dir)/internet-ask-\(mode).png", window: glas)
                    } else { print("SNAPSHOT no alert for internet-ask") }
                    internet.beantworten(true)
                    _ = await frage.value
                    TestDaten.transport.dauer = .seconds(3)
                    let laeuft = Task { await TestDaten.wetterAnfrage(internet.pforte) }
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/internet-on-\(mode).png")
                    _ = await laeuft.value
                    TestDaten.transport.dauer = .milliseconds(50)
                    internet.protokollOffen = true
                    try? await Task.sleep(for: .seconds(1.2))
                    if let fenster = NSApp.sichtbaresPopover {
                        capture(to: "\(dir)/internet-log-\(mode).png", window: fenster)
                    } else { print("SNAPSHOT no popover for internet-log") }
                    internet.protokollOffen = false
                    try? await Task.sleep(for: .seconds(0.5))
                }
                // S-015: Wetter mit Ort, ohne Ort und ohne Verbindung.
                if only == nil || !(only ?? []).isDisjoint(with: ["home-weather", "weather-no-place", "weather-offline"]) {
                    let wetter = model.startseite.wetter
                    let pforte = model.internet.pforte
                    model.sidebar = .startseite
                    wetter.zuruecksetzen()
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/weather-no-place-\(mode).png")
                    pforte.setzen(.wetter, .erlaubt)
                    if let hamburg = (try? await wetter.suchen("Hamburg").get())?.first {
                        await wetter.waehlen(hamburg)
                    }
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/home-weather-\(mode).png")
                    TestDaten.transport.offline = true
                    await wetter.aktualisieren()
                    TestDaten.transport.offline = false
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/weather-offline-\(mode).png")
                    await wetter.aktualisieren()
                }
                // S-017: eine Notiz im Editor; danach keine Notizen.
                if only == nil || !(only ?? []).isDisjoint(with: ["notes-editor", "notes-empty"]) {
                    let notizen = model.notizen
                    model.sidebar = .notizen
                    if let erste = notizen.liste.first(where: { $0.titel == TestDaten.e("Besprechung Kunde Meier", "Meeting with client Meier") }) { notizen.waehlen(erste.id) }
                    try? await Task.sleep(for: .seconds(1))
                    capture(to: "\(dir)/notes-editor-\(mode).png")
                    // S-040: das Feld „Notiz umbenennen“.
                    if let gewaehlt = notizen.gewaehlt {
                        notizen.umbenennenFuer = gewaehlt
                        try? await Task.sleep(for: .seconds(1))
                        capture(to: "\(dir)/note-rename-\(mode).png")
                        notizen.umbenennenFuer = nil
                        try? await Task.sleep(for: .milliseconds(300))
                    }
                    // S-019: eine Notiz mit Diagramm und das Blatt „Diagramm“.
                    if let ideen = notizen.liste.first(where: { $0.titel == TestDaten.e("Ideen für 2027", "Ideas for 2027") }) {
                        notizen.waehlen(ideen.id)
                        try? await Task.sleep(for: .seconds(1))
                        capture(to: "\(dir)/notes-diagram-\(mode).png")
                        if let feld = notizen.steuerung.textfeld, let speicher = feld.textStorage {
                            var gefunden: NSTextAttachment?
                            speicher.enumerateAttribute(.attachment, in: NSRange(location: 0, length: speicher.length)) { wert, _, _ in
                                if let a = wert as? NSTextAttachment, DiagrammAnhang.diagramm(a) != nil { gefunden = a }
                            }
                            if let gefunden {
                                notizen.steuerung.diagrammBearbeiten(gefunden)
                                try? await Task.sleep(for: .seconds(2.5))
                                let haupt = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
                                if let blatt = haupt?.attachedSheet { zeichnen(blatt, nach: "\(dir)/diagram-editor-\(mode).png") }
                                else { print("SNAPSHOT no sheet for diagram-editor") }
                                notizen.steuerung.diagrammUebernehmen(nil)
                                try? await Task.sleep(for: .seconds(0.8))
                                // S-027: „Mit KI beschreiben“: leer mit Fokus, beim Zeichnen, gezeichnet, unbrauchbar.
                                if let test = model.chat.anbieter as? TestKI {
                                    notizen.steuerung.diagrammMitKI()
                                    try? await Task.sleep(for: .seconds(2))
                                    let ki = notizen.steuerung.diagrammKI
                                    ki.wunsch = "Anfrage, dann Angebot, dann Auftrag oder Absage"
                                    test.diagrammAntwort = "flowchart TD\n A[Anfrage] --> B[Angebot]\n B --> C[Auftrag]\n B --> D[Absage]"
                                    test.lesenDauer = .seconds(4)
                                    ki.zeichnen(bisher: .neu(), ki: test)
                                    try? await Task.sleep(for: .seconds(1.5))
                                    if let blatt = haupt?.attachedSheet { zeichnen(blatt, nach: "\(dir)/diagram-ai-thinking-\(mode).png") }
                                    for _ in 0..<50 where ki.denkt { try? await Task.sleep(for: .milliseconds(100)) }
                                    try? await Task.sleep(for: .seconds(1))
                                    if let blatt = haupt?.attachedSheet { zeichnen(blatt, nach: "\(dir)/diagram-ai-\(mode).png") }
                                    test.lesenDauer = .milliseconds(50)
                                    test.diagrammAntwort = "Gern! Hier ist dein Ablauf."
                                    ki.wunsch = "Mach es schöner"
                                    ki.zeichnen(bisher: ki.neueFassung ?? .neu(), ki: test)
                                    try? await Task.sleep(for: .seconds(1))
                                    if let blatt = haupt?.attachedSheet { zeichnen(blatt, nach: "\(dir)/diagram-ai-invalid-\(mode).png") }
                                    notizen.steuerung.diagrammUebernehmen(nil)
                                    try? await Task.sleep(for: .seconds(0.8))
                                }
                            }
                        }
                    }
                    // S-026: das Blatt „Aufgaben aus …“, erst beim Lesen, dann mit den Vorschlägen.
                    if let test = model.chat.anbieter as? TestKI,
                       let besprechung = notizen.liste.first(where: { $0.titel == TestDaten.e("Besprechung Kunde Meier", "Meeting with client Meier") }) {
                        let morgen = model.kalender.date(byAdding: .day, value: 1, to: model.kalender.startOfDay(for: .now))!
                        test.notizAufgaben = [Erkennung(art: "aufgabe", titel: "Preise klären", datum: TestDaten.isoTag(model.kalender).string(from: morgen),
                                                        dringlichkeit: "hoch"),
                                              Erkennung(art: "aufgabe", titel: "Angebot schicken"),
                                              Erkennung(art: "aufgabe", titel: "Preisliste, Muster und Vertrag zusammenstellen")]
                        test.lesenDauer = .seconds(4)
                        model.aufgabenAusNotiz(besprechung.id)
                        try? await Task.sleep(for: .seconds(1.5))
                        let haupt = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
                        if let blatt = haupt?.attachedSheet { zeichnen(blatt, nach: "\(dir)/note-tasks-thinking-\(mode).png") }
                        else { print("SNAPSHOT no sheet for note-tasks") }
                        for _ in 0..<50 where model.notizaufgaben.zustand != .fertig { try? await Task.sleep(for: .milliseconds(100)) }
                        try? await Task.sleep(for: .seconds(0.6))
                        if let blatt = haupt?.attachedSheet { zeichnen(blatt, nach: "\(dir)/note-tasks-\(mode).png") }
                        model.notizaufgaben.schliessen()
                        test.notizAufgaben = []
                        test.lesenDauer = .milliseconds(50)
                        try? await Task.sleep(for: .seconds(0.8))
                    }
                    // S-020: die erste Seite des PDF-Exports als Bild (nur einmal, das PDF ist immer hell).
                    if mode == "light", let ideen = notizen.liste.first(where: { $0.titel == TestDaten.e("Ideen für 2027", "Ideas for 2027") }) {
                        let pdf = URL(fileURLWithPath: "\(dir)/export-note.pdf")
                        if notizen.exportieren(.pdf, id: ideen.id, nach: pdf), let seite = PDFDocument(url: pdf)?.page(at: 0) {
                            let bild = seite.thumbnail(of: NSSize(width: Exportart.a4.width * 1.5, height: Exportart.a4.height * 1.5), for: .mediaBox)
                            try? bild.png?.write(to: URL(fileURLWithPath: "\(dir)/export-pdf-light.png"))
                            print("SNAPSHOT \(dir)/export-pdf-light.png")
                        } else { print("SNAPSHOT no pdf for export-pdf") }
                    }
                    // S-021: die Frage vor dem Wiederherstellen.
                    let paket = URL(fileURLWithPath: "\(dir)/Sicherung.\(Notizsicherung.endung)")
                    if notizen.sicherungSchreiben(nach: paket), let einkauf = notizen.liste.first(where: { $0.titel == TestDaten.e("Einkauf", "Shopping") }) {
                        notizen.loeschen(einkauf.id, undo: nil)
                        notizen.sicherungPruefen(paket)
                        try? await Task.sleep(for: .seconds(2.5))
                        if let glas = NSApp.windows.first(where: { $0.isVisible && String(describing: type(of: $0)).contains("GlassEffect") }) {
                            capture(to: "\(dir)/restore-ask-\(mode).png", window: glas)
                        } else { print("SNAPSHOT no alert for restore-ask") }
                        notizen.offeneWiederherstellung = nil
                        try? await Task.sleep(for: .seconds(0.8))
                    }
                    try? FileManager.default.removeItem(at: paket)
                    for info in notizen.liste { notizen.loeschen(info.id, undo: nil) }
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/notes-empty-\(mode).png")
                    notizen.beispielAnlegen(TestDaten.notizen())
                }
                // S-030: ein Agent mit Erlaubnissen und seiner Antwort; einer, der gerade arbeitet.
                if only == nil || only?.contains("agents") == true {
                    model.agenten.liste = Agentenliste()
                    model.sidebar = .agenten
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/agents-empty-\(mode).png")
                    model.agenten.liste = Agentenliste([
                        Agent(name: "Tagesplaner", auftrag: "Sag mir jeden Morgen, was heute wichtig ist, und was ich zuerst tun sollte.",
                              start: .taeglich(stunde: 7, minute: 30), rechte: [.termine, .aufgaben]),
                        Agent(name: "Notizen-Helfer", auftrag: "Fasse meine Notizen der Woche zusammen.", rechte: [.notizen]),
                    ])
                    let erster = model.agenten.agenten[0].id
                    model.agentenTestKI.antwort = "Heute wichtig: Teamrunde um 9 Uhr, danach Kunde Meier um 11:30 Uhr. Zuerst: Angebot an Kunde Meier schicken, es ist überfällig."
                    model.agenten.gewaehlt = erster
                    model.sidebar = .agenten
                    model.agentenTestKI.dauer = .milliseconds(400)
                    let lauf = Task { await model.agenten.laufen(erster) }
                    try? await Task.sleep(for: .seconds(1.2))
                    capture(to: "\(dir)/agents-running-\(mode).png")
                    model.agentenTestKI.dauer = .milliseconds(30)
                    await lauf.value
                    try? await Task.sleep(for: .seconds(1))
                    capture(to: "\(dir)/agents-\(mode).png")
                    // S-033: ein Dateien-Agent mit freigegebenem Ordner (in /tmp) und seinem Vorschlag.
                    let probeOrdner = URL(fileURLWithPath: "/private/tmp/Mothership-shots-dateien/Downloads")
                    try? FileManager.default.removeItem(at: probeOrdner.deletingLastPathComponent())
                    try? FileManager.default.createDirectory(at: probeOrdner, withIntermediateDirectories: true)
                    for name in ["Rechnung März.pdf", "Urlaub Ostsee.jpg", "Angebot Meier.docx", "Preisliste 2027.xlsx"] {
                        try? Data("x".utf8).write(to: probeOrdner.appending(path: name))
                    }
                    var aufraeumer = Agent(name: "Downloads aufräumen", auftrag: "Ordne meine Downloads nach Themen.", rechte: [.dateien])
                    aufraeumer.ordner = Ordnerfreigabe.lesezeichen(probeOrdner).map { [$0] } ?? []
                    model.agenten.liste = Agentenliste([aufraeumer])
                    model.agenten.gewaehlt = aufraeumer.id
                    model.agentenTestKI.antwort = #"{"Rechnung März.pdf": "Rechnungen", "Urlaub Ostsee.jpg": "Urlaub", "Angebot Meier.docx": "Kunde Meier", "Preisliste 2027.xlsx": "Kunde Meier"}"#
                    await model.agenten.laufen(aufraeumer.id)
                    model.sidebar = .agenten
                    try? await Task.sleep(for: .seconds(1))
                    capture(to: "\(dir)/agents-files-\(mode).png")
                    try? FileManager.default.removeItem(at: probeOrdner.deletingLastPathComponent())
                    model.agenten.liste = Agentenliste()
                    // S-035: die Systemanzeige mit der KI-Zeile, einmal mit eigenem KI-Programm (ganz vorn für das Bild).
                    await model.ki.verbindungPruefen("localhost:11434")
                    model.ki.zuordnen(.chat, "programm:llama3.2:latest")
                    await model.startseite.system.messen()
                    let systemStelle = model.startseite.reihenfolge.firstIndex(of: .system) ?? 4
                    model.startseite.verschieben(.system, an: 0, undo: nil)
                    model.sidebar = .startseite
                    try? await Task.sleep(for: .seconds(1))
                    capture(to: "\(dir)/system-ai-\(mode).png")
                    model.ki.programmTrennen()
                    model.ki.zuordnen(.chat, Modelleintrag.appleKI.id)
                    model.ki.modellHinweis = nil
                    await model.startseite.system.messen()
                    try? await Task.sleep(for: .seconds(0.5))
                    capture(to: "\(dir)/system-ai-apple-\(mode).png")
                    model.startseite.verschieben(.system, an: systemStelle, undo: nil)
                    // S-031: der Morgenüberblick im Chat und als Kachel (für das Bild ganz vorn).
                    model.agenten.liste = Agentenliste([Morgenueberblick.agent])
                    model.chat.neuerChat()
                    model.agentenTestKI.antwort = "Guten Morgen! Heute: Teamrunde um 9 Uhr, Kunde Meier um 11:30 Uhr, Zahnarzt um 15 Uhr. Zuerst: das überfällige Angebot an Kunde Meier schicken."
                    await model.agenten.laufen(Morgenueberblick.kennung)
                    model.startseite.verschieben(.morgen, an: 0, undo: nil)
                    model.sidebar = .startseite
                    try? await Task.sleep(for: .seconds(1))
                    capture(to: "\(dir)/morning-\(mode).png")
                    model.startseite.verschieben(.morgen, an: model.startseite.reihenfolge.count - 1, undo: nil)
                    model.chat.neuerChat()
                    model.agenten.liste = Agentenliste()
                }
                // S-022: das Widget „Letzte Notizen“ und „Zuletzt geöffnet“ in der Seitenleiste.
                if only == nil || only?.contains("home-notes") == true {
                    if let ideen = model.notizen.liste.first(where: { $0.titel == TestDaten.e("Ideen für 2027", "Ideas for 2027") }) { model.notizen.waehlen(ideen.id) }
                    model.sidebar = .startseite
                    model.startseite.verschieben(.notizen, an: 0, undo: nil)
                    try? await Task.sleep(for: .seconds(1))
                    capture(to: "\(dir)/home-notes-\(mode).png")
                    model.startseite.verschieben(.notizen, an: WidgetArt.allCases.count - 1, undo: nil)
                }
                // S-016: Treffer in zwei Gruppen, keine Treffer.
                for (text, name) in [("meier", "search-results"), ("xyz", "search-none"), ("freitag", "search-notes")]
                where only == nil || only?.contains(name) == true {
                    model.suche.text = text
                    try? await Task.sleep(for: .seconds(1))
                    capture(to: "\(dir)/\(name)-\(mode).png")
                    model.suche.beenden()
                    try? await Task.sleep(for: .seconds(0.4))
                }
                // S-024: der Chat mit Antwort, beim Nachdenken und ohne KI.
                if only == nil || !(only ?? []).isDisjoint(with: ["chat", "chat-thinking", "chat-off"]),
                   let test = model.chat.anbieter as? TestKI {
                    model.sidebar = .startseite
                    model.chat.neuerChat()
                    model.chat.senden("Was steht heute an?", rahmen: model.chatRahmen)
                    for _ in 0..<60 where model.chat.beschaeftigt { try? await Task.sleep(for: .milliseconds(100)) }
                    try? await Task.sleep(for: .seconds(0.5))
                    capture(to: "\(dir)/chat-\(mode).png")
                    test.dauer = .seconds(8)
                    model.chat.senden("Was ist diese Woche dringend?", rahmen: model.chatRahmen)
                    try? await Task.sleep(for: .seconds(1))
                    capture(to: "\(dir)/chat-thinking-\(mode).png")
                    model.chat.stoppen()
                    test.dauer = .milliseconds(30)
                    // S-029: der Chat hört zu, mit dem, was gerade erkannt wird; dann die Erklärung ohne Mikrofon.
                    if let quelle = model.sprechen.quelle as? TestSprechquelle {
                        model.chat.neuerChat()
                        quelle.dauer = .milliseconds(700)
                        model.sprechenUmschalten(.chat)
                        try? await Task.sleep(for: .seconds(1.8))
                        capture(to: "\(dir)/chat-listening-\(mode).png")
                        await model.sprechen.stoppen()
                        quelle.dauer = .milliseconds(40)
                        model.chat.eingabe = ""
                        model.sprechen.vorgabe = .keinMikrofon
                        model.sprechenUmschalten(.chat)
                        try? await Task.sleep(for: .seconds(1.2))
                        if let glas = NSApp.windows.first(where: { $0.isVisible && String(describing: type(of: $0)).contains("GlassEffect") }) {
                            capture(to: "\(dir)/speak-no-mic-\(mode).png", window: glas)
                        } else { print("SNAPSHOT no alert for speak-no-mic") }
                        model.sprechen.frage = nil
                        model.sprechen.vorgabe = nil
                        try? await Task.sleep(for: .seconds(0.6))
                    }
                    // S-034: eine Recherche mit Quellen.
                    model.chat.neuerChat()
                    model.internet.pforte.setzen(.recherche, .erlaubt)
                    model.agentenTestKI.antwort = "Mit dem Bau des Kölner Doms wurde 1248 begonnen; vollendet wurde er 1880 [1]."
                    model.recherchieren("Wann wurde der Kölner Dom gebaut?")
                    for _ in 0..<30 where model.chat.beschaeftigt { try? await Task.sleep(for: .milliseconds(100)) }
                    try? await Task.sleep(for: .seconds(0.6))
                    capture(to: "\(dir)/chat-research-\(mode).png")
                    model.internet.pforte.setzen(.recherche, .nieGefragt)
                    model.chat.rechercheModus = true
                    model.chat.neuerChat()
                    try? await Task.sleep(for: .seconds(0.5))
                    capture(to: "\(dir)/chat-research-mode-\(mode).png")
                    model.chat.rechercheModus = false
                    // S-025: eine Karte zum Bestätigen und danach „Angelegt“; dazu eine Aufgabe.
                    model.chat.neuerChat()
                    let morgen = model.kalender.date(byAdding: .day, value: 1, to: model.kalender.startOfDay(for: .now))!
                    let iso = TestDaten.isoTag(model.kalender)
                    test.erkennung = Erkennung(art: "termin", titel: "Zahnarzt", datum: iso.string(from: morgen), uhrzeit: "10:00")
                    model.chat.senden("Morgen 10 Uhr Zahnarzt", rahmen: model.chatRahmen)
                    for _ in 0..<30 where model.chat.beschaeftigt { try? await Task.sleep(for: .milliseconds(100)) }
                    try? await Task.sleep(for: .seconds(0.5))
                    capture(to: "\(dir)/chat-proposal-\(mode).png")
                    model.vorschlagBestaetigen(undo: nil)
                    try? await Task.sleep(for: .seconds(0.5))
                    capture(to: "\(dir)/chat-proposal-done-\(mode).png")
                    if case .angelegt(let id)? = model.chat.nachrichten.last?.stand { model.loeschen(id, undo: nil) }
                    model.chat.neuerChat()
                    test.erkennung = Erkennung(art: "aufgabe", titel: "Angebot schicken", datum: iso.string(from: morgen), dringlichkeit: "hoch")
                    model.chat.senden("Angebot bis morgen, dringend", rahmen: model.chatRahmen)
                    for _ in 0..<30 where model.chat.beschaeftigt { try? await Task.sleep(for: .milliseconds(100)) }
                    try? await Task.sleep(for: .seconds(0.5))
                    capture(to: "\(dir)/chat-proposal-task-\(mode).png")
                    model.vorschlagVerwerfen(undo: nil)
                    try? await Task.sleep(for: .seconds(0.5))
                    capture(to: "\(dir)/chat-proposal-discarded-\(mode).png")
                    model.chat.neuerChat()
                    model.ki.einstellungen.an = false
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/chat-off-\(mode).png")
                    model.ki.einstellungen.an = true
                }
                // S-041: Info in der rechten Spalte, leer und mit einer Notiz.
                if only == nil || only?.contains("right-column-info") == true {
                    model.sidebar = .startseite
                    model.rechteSpalte = .info
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/right-column-info-empty-\(mode).png")
                    model.sidebar = .notizen
                    if let erste = model.notizen.liste.first { model.notizen.waehlen(erste.id) }
                    try? await Task.sleep(for: .seconds(1))
                    capture(to: "\(dir)/right-column-info-\(mode).png")
                    model.rechteSpalte = .chat
                    try? await Task.sleep(for: .seconds(0.5))
                }
                // Agent „Quellen beobachten“: Einstellung und Ergebnis (Snapshot+Quellen.swift).
                await quellenBilder(model: model, dir: dir, mode: mode, only: only)
                // S-044 bis S-047: die Seite Modelle (Snapshot+Modelle.swift).
                await modelleBilder(model: model, dir: dir, mode: mode, only: only)
                // S-048 bis S-050: Laden und „Im Chat ausprobieren“ (Snapshot+Laden.swift).
                await ladenBilder(model: model, dir: dir, mode: mode, only: only)
                // S-054 bis S-058: die Seite E-Mail mit den Schein-Postfächern (Snapshot+Mail.swift).
                await mailBilder(model: model, dir: dir, mode: mode, only: only)
                // S-066: die Seite Wiki mit dem Test-Wiki (Snapshot+Wiki.swift).
                await wikiBilder(model: model, dir: dir, mode: mode, only: only)
                // S-095 bis S-100: die Seite Dateien mit dem Test-Benutzerordner (Snapshot+Dateien.swift).
                await dateienBilder(model: model, dir: dir, mode: mode, only: only)
                // S-001: das Fenster ohne rechte Spalte.
                if only == nil || only?.contains("right-column-hidden") == true {
                    model.sidebar = .kalender
                    model.showsRightColumn = false
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/right-column-hidden-\(mode).png")
                    model.showsRightColumn = true
                    try? await Task.sleep(for: .seconds(0.5))
                }
            }
            if only == nil || only?.contains("settings") == true {
                // Feintuning 10: die Einstellungen stehen im Hauptfenster.
                let main = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
                model.einstellungenZeigen()
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    for tab in SettingsTab.allCases {
                        model.settingsTab = tab
                        try? await Task.sleep(for: .seconds(0.8))
                        let settings = main
                        capture(to: "\(dir)/settings-\(tab.rawValue)-\(mode).png", window: settings)
                    }
                    // Feintuning 23: Claude Code meldet sich mit einem alten Schlüssel.
                    model.settingsTab = .claudeCode
                    model.connector.an = true
                    model.connector.alterSchluesselZeigen()
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/settings-claudeCode-alter-schluessel-\(mode).png", window: main)
                    model.connector.an = false
                    // S-023: die KI ausgeschaltet.
                    model.settingsTab = .ki
                    model.ki.einstellungen.an = false
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/settings-ki-off-\(mode).png",
                            window: main)
                    model.ki.einstellungen.an = true
                    // S-023: Apple Intelligence aus, mit dem Knopf in die Systemeinstellungen.
                    model.ki.standVorgeben(.appleIntelligenceAus)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/settings-ki-aus-\(mode).png",
                            window: main)
                    model.ki.standVorgeben(.verfuegbar)
                    // S-028: ein eigenes KI-Programm mit zwei Modellen, eins hat den Chat, eins ist zu groß.
                    await model.ki.verbindungPruefen("localhost:11434")
                    model.ki.zuordnen(.chat, "programm:llama3.2:latest")
                    model.ki.zuordnen(.recherche, "programm:qwen2.5:32b")
                    try? await Task.sleep(for: .seconds(0.8))
                    let fenster = main
                    capture(to: "\(dir)/settings-ki-models-\(mode).png", window: fenster)
                    // Weiter unten: die Modelle und das Programm.
                    if let rollen = fenster?.contentView.flatMap(Self.rechteRollansicht) {
                        rollen.documentView?.scroll(NSPoint(x: 0, y: rollen.documentView?.bounds.height ?? 0))
                        try? await Task.sleep(for: .seconds(0.5))
                        capture(to: "\(dir)/settings-ki-program-\(mode).png", window: fenster)
                    }
                    model.ki.programmTrennen()
                    model.ki.zuordnen(.chat, Modelleintrag.appleKI.id)
                    model.ki.modellHinweis = nil
                    // S-087: Claude über das Abo: nicht installiert, das Fenster vor dem Einschalten, bereit, eingeschaltet.
                    let kiFenster = main
                    let nachUnten = {
                        if let rollen = kiFenster?.contentView.flatMap(Self.rechteRollansicht) {
                            rollen.documentView?.scroll(NSPoint(x: 0, y: rollen.documentView?.bounds.height ?? 0))
                        }
                    }
                    ClaudeModell.testOrt = nil
                    await model.claude.pruefen()
                    try? await Task.sleep(for: .seconds(0.5))
                    nachUnten()
                    try? await Task.sleep(for: .seconds(0.5))
                    capture(to: "\(dir)/settings-ki-claude-fehlt-\(mode).png", window: kiFenster)
                    ClaudeModell.testOrt = TestDaten.scheinClaude(angemeldet: false)
                    await model.claude.pruefen()
                    try? await Task.sleep(for: .seconds(0.5))
                    nachUnten()
                    try? await Task.sleep(for: .seconds(0.5))
                    capture(to: "\(dir)/settings-ki-claude-abgemeldet-\(mode).png", window: kiFenster)
                    ClaudeModell.testOrt = TestDaten.scheinClaude()
                    await model.claude.pruefen()
                    try? await Task.sleep(for: .seconds(0.5))
                    nachUnten()
                    try? await Task.sleep(for: .seconds(0.5))
                    capture(to: "\(dir)/settings-ki-claude-\(mode).png", window: kiFenster)
                    model.claude.zustimmungOffen = true
                    try? await Task.sleep(for: .seconds(1))
                    if let blatt = kiFenster?.attachedSheet {
                        Self.zeichnen(blatt, nach: "\(dir)/claude-zustimmung-\(mode).png")
                    }
                    model.claude.zustimmungOffen = false
                    try? await Task.sleep(for: .seconds(0.6))
                    model.claudeEinschalten()
                    model.ki.zuordnen(.chat, Modelleintrag.claude.id)
                    try? await Task.sleep(for: .seconds(0.6))
                    nachUnten()
                    try? await Task.sleep(for: .seconds(0.5))
                    capture(to: "\(dir)/settings-ki-claude-an-\(mode).png", window: kiFenster)
                    model.claudeAusschalten()
                    model.ki.zuordnen(.chat, Modelleintrag.appleKI.id)
                    // S-107: Ausgewählte Dateien der KI zeigen, ein eigener privater Ordner.
                    let kiVorher = model.ki.einstellungen
                    model.ki.einstellungen.dateienZeigen = .immer
                    model.ki.einstellungen.privateOrdner = [FileManager.default.homeDirectoryForCurrentUser
                        .appending(path: TestDaten.e("Steuer", "Taxes")).path(percentEncoded: false)]
                    try? await Task.sleep(for: .seconds(0.5))
                    nachUnten()
                    try? await Task.sleep(for: .seconds(0.5))
                    capture(to: "\(dir)/settings-ki-dateien-\(mode).png", window: kiFenster)
                    model.ki.einstellungen = kiVorher
                    model.internet.pforte.setzen(.claude, .nieGefragt)
                    ClaudeModell.testOrt = nil
                }
            }
            print("SNAPSHOT done \(dir)")
            // An open sheet refuses terminate, and the run would wait forever.
            for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
            NSApp.terminate(nil)
        }
    }

    /// Feintuning 10: die Form der Einstellungen im Hauptfenster, die Rollansicht am weitesten rechts (links die Seitenleiste).
    static func rechteRollansicht(_ view: NSView) -> NSScrollView? {
        func alle(_ v: NSView) -> [NSScrollView] { (v as? NSScrollView).map { [$0] } ?? v.subviews.flatMap(alle) }
        return alle(view).filter { !$0.isHiddenOrHasHiddenAncestor && $0.frame.width > 200 }
            .max { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
    }

    /// Zeichnet ein Fenster aus seinen Ansichten (für Blätter, die screencapture im Hintergrund nicht zeigt).
    static func zeichnen(_ window: NSWindow, nach path: String) {
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
            print("SNAPSHOT \(path) (gezeichnet)")
        }
    }

    /// Captures the real window with screencapture, so glass, sidebars, and
    /// materials look exactly as on screen. That needs Screen Recording
    /// permission for the app that started this one (your terminal, or Claude).
    /// Without it, falls back to drawing the view hierarchy, which leaves
    /// sidebars and glass blank.
    static func capture(to path: String, window: NSWindow? = nil) {
        // Another app can hide this one while snapshots run (computer use hides
        // apps it does not control). Hidden windows cannot be captured.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        guard let window = window ?? NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) else {
            print("SNAPSHOT no window")
            return
        }
        // screencapture -l reads the window's own image, even when the window is
        // not key and other windows cover it. Only the active-look run raises it.
        if active {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
        let size = window.contentView?.bounds.size ?? .zero
        GridProbes.shared.write(to: path.replacingOccurrences(of: ".png", with: "-layout.json"), window: size)
        try? FileManager.default.removeItem(atPath: path)
        // The first capture of a run sometimes misses the window. Try three times.
        for _ in 1...3 {
            let shot = Process()
            shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            shot.arguments = ["-x", "-o", "-l", String(window.windowNumber), path]
            try? shot.run()
            shot.waitUntilExit()
            if FileManager.default.fileExists(atPath: path) {
                print("SNAPSHOT \(path)")
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
            print("SNAPSHOT \(path) (fallback: no Screen Recording permission, sidebars and glass are blank)")
        }
    }
}

extension NSApplication {
    /// Das offene Popover-Fenster (ein Popover ist ein eigenes Fenster).
    var sichtbaresPopover: NSWindow? {
        windows.first { $0.isVisible && String(describing: type(of: $0)).contains("Popover") }
    }
}
