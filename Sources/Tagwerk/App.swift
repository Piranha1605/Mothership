import AppKit
import KIFinderKit
import CoreSpotlight
import SwiftUI
import TagwerkKit

// Mothership
//   Mothership                      the app
//   APP_STORE=<file> Mothership     use another database (tests, experiments)
//   APP_SNAPSHOT=<dir> Mothership   save a PNG of every sidebar page and Settings tab in light and dark mode, then quit
//                                     (in the background; add APP_SNAPSHOT_ACTIVE=1 for the active-window look)
//   Mothership --selftest           run the self-test on a /tmp store and quit with 0 or 1 (tools/selftest.sh)
//   APP_CLICKPROBE=1 Mothership     select every sidebar row and menu command the way a click does, quit with 0 or 1 (tools/clickprobe.sh)
//   APP_GRID=1 Mothership           draw the 8 pt grid and the layout probes over the window

@main
struct TagwerkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    // S-037: die Sprache vor allem anderen, auch vor den Startwerten des Modells (Testdaten, Speicher).
    @State private var model: AppModel = {
        Textsprache.locale = Textsprache.ausDemSystem(uebersetzung: Bundle.main.preferredLocalizations.first)
        // S-042: was Tagwerk gespeichert hat, zieht vor dem ersten Laden um (einmal).
        Umzugslauf.vorDemStart()
        return AppModel()
    }()
    @ObservedObject private var menu = MenuState.shared
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Mothership", id: "main") {
            ContentView()
                // Feintuning 19: Systemfarben oder Clear.
                .fensterFarben()
                .environment(model)
                // S-083: ein Treffer in Spotlight öffnet seine Wiki-Seite (auch wenn Mothership dafür erst startet).
                .onContinueUserActivity(CSSearchableItemActionType) { aktivitaet in
                    if let id = aktivitaet.userInfo?[CSSearchableItemActivityIdentifier] as? String { model.spotlightOeffnen(id) }
                }
                .onReceive(NotificationCenter.default.publisher(for: .spotlightOeffnen)) { _ in
                    if let id = WikiSpotlight.wartend { WikiSpotlight.wartend = nil; model.spotlightOeffnen(id) }
                }
                .onAppear {
                    if let id = WikiSpotlight.wartend { WikiSpotlight.wartend = nil; model.spotlightOeffnen(id) }
                }
                // S-086: ein Artikel aus dem Browser (`mothership://eingang?…` oder Dienste-Menü).
                .onReceive(NotificationCenter.default.publisher(for: .artikelEingang)) { _ in model.artikelWartendeAnnehmen() }
                .onAppear { model.artikelWartendeAnnehmen() }
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                // So breit, dass Seitenleiste, Arbeitsfenster und rechte Spalte auch in ihrer größten Breite hineinpassen
                // (Spaltenbreiten in ContentView); sonst stürzt Mothership beim Öffnen ab (FIXLOG 2026-12-01).
                .frame(minWidth: Spaltenbreite.fensterMindestens, minHeight: 480)
        }
        .defaultSize(width: 1100, height: 720)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            ToolbarCommands()
            // Feintuning 10: die Einstellungen stehen im Hauptfenster (kein eigenes Fenster mehr); ⌘, öffnet und schließt sie.
            CommandGroup(replacing: .appSettings) {
                Button("Einstellungen …") {
                    if !NSApp.windows.contains(where: { $0.identifier?.rawValue == "main" && $0.isVisible }) {
                        openWindow(id: "main")
                        model.einstellungenZeigen()
                    } else {
                        model.einstellungenUmschalten()
                    }
                }
                .keyboardShortcut(",")
            }
            // S-017: Menü Format mit den Befehlen der Format-Leiste. Nicht Apples TextFormattingCommands:
            // dort liegt „Schriften einblenden“ auf ⌘T, das in Mothership „Zum heutigen Tag“ ist (wie in Apples Kalender).
            CommandMenu("Format") {
                Button("Fett") { model.notizen.steuerung.merkmal(.fett) }
                    .keyboardShortcut("b")
                Button("Kursiv") { model.notizen.steuerung.merkmal(.kursiv) }
                    .keyboardShortcut("i")
                Button("Unterstrichen") { model.notizen.steuerung.unterstreichen() }
                    .keyboardShortcut("u")
                Divider()
                ForEach(Absatzstil.allCases) { stil in
                    Button(stil.name) { model.notizen.steuerung.stil(stil) }
                        .keyboardShortcut(stil.taste, modifiers: [.command, .control])
                }
                Divider()
                ForEach(Listenart.allCases, id: \.self) { art in
                    // S-057: auf der Seite E-Mail gehört ⇧⌘L „Markieren“ (wie in Apple Mail).
                    Button(art.name) { model.notizen.steuerung.liste(art) }
                        .keyboardShortcut(menu.aufMailseite && art == .haekchen ? nil : KeyboardShortcut(art.taste, modifiers: [.command, .shift]))
                }
                // S-057: auf der Seite E-Mail gehört ⇧⌘U „Als ungelesen markieren“ (wie in Apple Mail).
                Button("Häkchen umschalten") { model.notizen.steuerung.haekchenUmschalten() }
                    .keyboardShortcut(menu.aufMailseite ? nil : KeyboardShortcut("u", modifiers: [.command, .shift]))
                Divider()
                // Nicht ⌥⌘T: das ist „Symbolleiste einblenden“ aus ToolbarCommands.
                Button("Tabelle einfügen") { model.notizen.steuerung.tabelleEinfuegen() }
                    .keyboardShortcut("t", modifiers: [.command, .option, .shift])
                Button("Bild einfügen…") { model.notizen.steuerung.bildEinfuegen() }
                    .keyboardShortcut("b", modifiers: [.command, .option, .shift])
                // S-019: ein Diagramm von Hand zeichnen.
                Button("Diagramm einfügen…") { model.notizen.steuerung.diagrammEinfuegen() }
                    .keyboardShortcut("d", modifiers: [.command, .option, .shift])
                // S-027: dasselbe Blatt, die KI zeichnet aus Worten.
                Button("Diagramm mit KI zeichnen…") { model.notizen.steuerung.diagrammMitKI() }
                    .keyboardShortcut("d", modifiers: [.command, .option, .control])
                    .disabled(model.ki.zustand != .bereit)
            }
            // S-067: Zurück und Vor auf der Seite Wiki (dieselben Knöpfe in der Werkzeugleiste).
            CommandMenu("Gehe zu") {
                // S-074: von jeder Seite aus; wechselt zur Seite Wiki.
                Button("Schnell öffnen …") {
                    model.sidebar = .wiki
                    model.wiki.schnellOeffnenOffen = true
                }
                // S-095: auf der Seite Dateien ist ⇧⌘O „Dokumente“ wie im Finder.
                .keyboardShortcut(menu.aufDateiseite ? nil : KeyboardShortcut("o", modifiers: [.command, .shift]))
                .disabled(!menu.wikiBereit || menu.wikiBearbeitet)
                // S-088: die Vorschläge der KI (leer: woher sie kommen).
                Button("Vorschläge") {
                    model.sidebar = .wiki
                    model.wiki.vorschlagZeigen(nil)
                }
                .keyboardShortcut("j", modifiers: [.command, .option])
                .disabled(!menu.wikiBereit || menu.wikiBearbeitet)
                Divider()
                // S-095: auf der Seite Dateien gehen Zurück und Vor durch ihre Ordner.
                Button("Zurück") {
                    if menu.aufDateiseite { Task { await model.dateien.zurueck() }; return }
                    model.sidebar = .wiki
                    model.wiki.zurueck()
                }
                .keyboardShortcut(WikiVerlaufBefehl.zurueckTaste, modifiers: WikiVerlaufBefehl.tasten)
                .disabled(menu.aufDateiseite ? !menu.dateienKannZurueck : !menu.wikiKannZurueck)
                Button("Vor") {
                    if menu.aufDateiseite { Task { await model.dateien.vor() }; return }
                    model.sidebar = .wiki
                    model.wiki.vor()
                }
                .keyboardShortcut(WikiVerlaufBefehl.vorTaste, modifiers: WikiVerlaufBefehl.tasten)
                .disabled(menu.aufDateiseite ? !menu.dateienKannVor : !menu.wikiKannVor)
                // S-095: wie im Finder. ⌘↑ nur auf der Seite Dateien (sonst springt es in Textfeldern an den Anfang).
                Button("Übergeordneter Ordner") { Task { await model.dateien.hoch() } }
                    .keyboardShortcut(menu.aufDateiseite && !menu.dateienBenennt ? KeyboardShortcut(.upArrow, modifiers: .command) : nil)
                    .disabled(!menu.aufDateiseite || !menu.dateienKannHoch)
                Divider()
                // Die Orte der Seite Dateien mit den Kürzeln des Finders; die gelten nur auf der Seite Dateien.
                ForEach(model.dateien.orte(wiki: nil)) { ort in
                    Button(ort.name) {
                        model.sidebar = .dateien
                        Task { await model.dateien.oeffnen(ort.url) }
                    }
                    .keyboardShortcut(menu.aufDateiseite && !menu.schreibfensterVorne && !menu.dateienBenennt ? ort.taste : nil)
                }
            }
            // S-056 bis S-058: die Seite E-Mail. Dieselben Befehle stehen als Knöpfe in der Werkzeugleiste und an der Mail.
            CommandMenu("E-Mail") {
                // S-059: Kürzel wie in Apple Mail gehen nicht (⌘N Neuer Termin, ⌘R Wetter, ⇧⌘R Recherche, ⇧⌘F Ganzer Mac).
                Button("Neue E-Mail") { model.post.neueMail() }
                    .keyboardShortcut("n", modifiers: [.command, .option, .shift])
                Button("Antworten") { Task { await model.post.antworten(alle: false) } }
                    .keyboardShortcut("a", modifiers: [.command, .option])
                    .disabled(!menu.mailGewaehlt)
                Button("Allen antworten") { Task { await model.post.antworten(alle: true) } }
                    .keyboardShortcut("a", modifiers: [.command, .option, .control])
                    .disabled(!menu.mailGewaehlt)
                Button("Weiterleiten") { Task { await model.post.weiterleiten() } }
                    .keyboardShortcut("f", modifiers: [.command, .option, .control])
                    .disabled(!menu.mailGewaehlt)
                Divider()
                // Im Schreibfenster (dieselben Knöpfe stehen dort in der Leiste).
                Button("Senden") { SchreibFenster.vorne?.senden() }
                    .keyboardShortcut(.return, modifiers: [.command])
                    .disabled(!menu.schreibfensterVorne)
                Button("Anhang hinzufügen…") { SchreibFenster.vorne?.anhangWaehlen() }
                    .keyboardShortcut(menu.aufDateiseite && !menu.schreibfensterVorne ? nil : KeyboardShortcut("a", modifiers: [.command, .shift]))
                    .disabled(!menu.schreibfensterVorne)
                // S-106: ⌘S gehört der offenen Tabelle auf der Seite Dateien (SwiftUI gibt ein Kürzel nur einem Eintrag).
                Button("Als Entwurf sichern") { SchreibFenster.vorne?.sichern() }
                    .keyboardShortcut(menu.tabelleSichertMitS ? nil : KeyboardShortcut("s"))
                    .disabled(!menu.schreibfensterVorne)
                Divider()
                // Nicht ⇧⌘N wie in Apple Mail (das ist „Neue Aufgabe“) und nicht ⌘R (das ist „Wetter aktualisieren“).
                Button("Neue E-Mails abrufen") { model.post.abrufenMenue() }
                    .keyboardShortcut("n", modifiers: [.command, .shift, .control])
                Divider()
                // S-061: auf alle gewählten Mails; Löschen ohne Kürzel im Menü (in der Liste wirkt die Löschtaste).
                Button("Archivieren") { model.post.ordnen(.archivieren) }
                    .keyboardShortcut("a", modifiers: [.command, .control])
                    .disabled(!menu.mailMehrere)
                Button("Löschen") { model.post.ordnen(.loeschen) }
                    .disabled(!menu.mailMehrere)
                Menu("In Ordner verschieben") {
                    ForEach(menu.mailZiele, id: \.pfad) { z in
                        Button(z.name) { model.post.ordnen(.verschieben(ziel: z.pfad)) }
                    }
                }
                .disabled(menu.mailZiele.isEmpty)
                // S-062
                Button("Aufgabe daraus machen") { Task { await model.aufgabeAusMail() } }
                    .keyboardShortcut("t", modifiers: [.command, .control])
                    .disabled(!menu.mailGewaehlt)
                Divider()
                Button(menu.mailGelesen ? String(localized: "Als ungelesen markieren") : String(localized: "Als gelesen markieren")) {
                    model.post.gelesenUmschalten()
                }
                .keyboardShortcut(menu.aufMailseite ? KeyboardShortcut("u", modifiers: [.command, .shift]) : nil)
                .disabled(!menu.mailGewaehlt)
                Button(menu.mailMarkiert ? String(localized: "Markierung entfernen") : String(localized: "Markieren")) {
                    model.post.markierenUmschalten()
                }
                .keyboardShortcut(menu.aufMailseite ? KeyboardShortcut("l", modifiers: [.command, .shift]) : nil)
                .disabled(!menu.mailGewaehlt)
                Divider()
                Button("Bilder laden") { Task { await model.post.bilderLaden() } }
                    .keyboardShortcut("i", modifiers: [.command, .option, .shift])
                    .disabled(!menu.mailGewaehlt)
                // ⌘Y wie „Übersicht“ im Finder.
                // S-082: ⌘Y gehört der Übersicht, solange in der Suche eine Datei gewählt ist.
                Button("Anhang ansehen") { model.post.ansehen() }
                    .keyboardShortcut(menu.uebersichtGeht ? nil : KeyboardShortcut("y"))
                    .disabled(!menu.mailGewaehlt || menu.dateiGewaehlt)
                Button("Anhänge sichern…") { model.post.alleSichern() }
                    .keyboardShortcut("s", modifiers: [.command, .shift, .control])
                    .disabled(!menu.mailGewaehlt)
            }
            // S-005: den gewählten Termin per Tastatur verschieben. ⇞/⇟ wie beim Blättern, mit ⌥ für den Termin.
            // S-016: Bearbeiten > Suchen (⌘F) setzt den Fokus ins Suchfeld.
            CommandGroup(after: .textEditing) {
                // S-029: Sprechen statt tippen, in die offene Notiz oder in den Chat (wie „Diktat“ bei Apple im Menü Bearbeiten).
                Button(model.sprechen.hoertZu ? String(localized: "Nicht mehr zuhören") : String(localized: "Sprechen")) { model.sprechenUmschalten() }
                    .keyboardShortcut("s", modifiers: [.command, .option, .control])
                Divider()
                Button("Suchen…") { model.suche.fokus = true }
                    .keyboardShortcut("f")
                Divider()
                // S-069: die gewählte Wiki-Seite bearbeiten; dasselbe Kürzel beendet.
                Button(menu.wikiBearbeitet ? String(localized: "Fertig") : String(localized: "Seite bearbeiten")) {
                    model.sidebar = .wiki
                    model.wiki.bearbeitenUmschalten()
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(!menu.wikiKannBearbeiten)
                // ⌘S nimmt auch der Editor selbst; im Schreibfenster einer Mail gilt dort „Als Entwurf sichern“.
                Button("Seite sichern") { model.wiki.sichern() }
                    .keyboardShortcut(menu.tabelleSichertMitS ? nil : KeyboardShortcut("s"))
                    .disabled(!menu.wikiBearbeitet || menu.schreibfensterVorne)
                // S-106: die offene CSV-Tabelle auf der Seite Dateien.
                Button("Tabelle sichern") { model.dateien.tabelle?.sichern() }
                    .keyboardShortcut(menu.tabelleSichertMitS && menu.dateienTabelle ? KeyboardShortcut("s") : nil)
                    .disabled(!menu.aufDateiseite || !menu.dateienTabelle || menu.schreibfensterVorne)
                // Feintuning 13: die offene Text-, Markdown- oder PDF-Datei.
                Button("Dokument sichern") {
                    if let text = model.dateien.textDokument { text.sichern() } else { model.dateien.pdfDokument?.sichern() }
                }
                .keyboardShortcut(menu.tabelleSichertMitS && !menu.dateienTabelle ? KeyboardShortcut("s") : nil)
                .disabled(!menu.aufDateiseite || !(menu.dateienText || menu.dateienPDF) || menu.schreibfensterVorne)
                Button("Zeile hinzufügen") { model.dateien.tabelle?.zeileHinzufuegen(undo: Hauptfenster.undo) }
                    .keyboardShortcut(menu.aufDateiseite && menu.dateienTabelle && !menu.dateienBenennt
                                      ? KeyboardShortcut(.downArrow, modifiers: [.command, .option]) : nil)
                    .disabled(!menu.aufDateiseite || !menu.dateienTabelle)
                // ⌫ in der Tabelle (kein Menükürzel: ⌫ gehört sonst dem Suchfeld und den Zellen).
                Button("Zeilen löschen") { model.dateien.tabelle?.zeilenLoeschen(undo: Hauptfenster.undo) }
                    .disabled(!menu.aufDateiseite || !menu.dateienTabelle)
                // Feintuning 13: die Werkzeuge der offenen PDF (dieselben wie in ihrer Leiste); Escape beendet ein Werkzeug.
                Menu("PDF-Werkzeuge") {
                    let pdf = menu.aufDateiseite && menu.dateienPDF
                    Button("Markieren") { model.dateien.pdfWerkzeug(.markieren) }
                        .keyboardShortcut(pdf ? KeyboardShortcut("h", modifiers: [.command, .control]) : nil)
                    Button("Unterstreichen") { model.dateien.pdfWerkzeug(.unterstreichen) }
                        .keyboardShortcut(pdf ? KeyboardShortcut("u", modifiers: [.command, .control]) : nil)
                    Button("Durchstreichen") { model.dateien.pdfWerkzeug(.durchstreichen) }
                        .keyboardShortcut(pdf ? KeyboardShortcut("x", modifiers: [.command, .control]) : nil)
                    Button("Notiz …") { model.dateien.pdfWerkzeug(.notiz) }
                        .keyboardShortcut(pdf ? KeyboardShortcut("o", modifiers: [.command, .control]) : nil)
                    Button("Text …") { model.dateien.pdfWerkzeug(.text) }
                        .keyboardShortcut(pdf ? KeyboardShortcut("j", modifiers: [.command, .control]) : nil)
                    Divider()
                    Button("Unterschrift hinzufügen …") { Unterschriften.shared.neuOffen = true }
                        .keyboardShortcut(pdf ? KeyboardShortcut("g", modifiers: [.command, .control]) : nil)
                    Button("Texterkennung") {
                        if let dokument = model.dateien.pdfDokument { Task { await dokument.texterkennung(undo: Hauptfenster.undo) } }
                    }
                    .keyboardShortcut(pdf ? KeyboardShortcut("y", modifiers: [.command, .control]) : nil)
                }
                .disabled(!menu.aufDateiseite || !menu.dateienPDF)
            }
            // S-100: wie „Objekt hierher bewegen“ im Finder (dort mit gedrückter ⌥ unter Einsetzen).
            CommandGroup(after: .pasteboard) {
                Button("Objekte hierher bewegen") { Task { await model.dateien.einsetzen(bewegen: true, undo: Hauptfenster.undo) } }
                    .keyboardShortcut(menu.aufDateiseite ? KeyboardShortcut("v", modifiers: [.command, .option]) : nil)
                    .disabled(!menu.aufDateiseite)
            }
            CommandGroup(after: .undoRedo) {
                Divider()
                Button("Einen Tag früher") { model.ausgewaehltenTerminVerschieben(umTage: -1, undo: Hauptfenster.undo) }
                    .keyboardShortcut(.pageUp, modifiers: [.command, .option])
                Button("Einen Tag später") { model.ausgewaehltenTerminVerschieben(umTage: 1, undo: Hauptfenster.undo) }
                    .keyboardShortcut(.pageDown, modifiers: [.command, .option])
                Button("Viertelstunde früher") { model.ausgewaehltenTerminVerschieben(umMinuten: -15, undo: Hauptfenster.undo) }
                    .keyboardShortcut(.pageUp, modifiers: [.command, .option, .shift])
                Button("Viertelstunde später") { model.ausgewaehltenTerminVerschieben(umMinuten: 15, undo: Hauptfenster.undo) }
                    .keyboardShortcut(.pageDown, modifiers: [.command, .option, .shift])
                Divider()
                Button(menu.gewaehlteAufgabeErledigt ? String(localized: "Als offen markieren") : String(localized: "Als erledigt markieren")) {
                    if model.sidebar == .aufgaben, let id = model.ausgewaehlteAufgabe { model.abhaken(id, undo: Hauptfenster.undo) }
                    else { model.hinweis = String(localized: "Wähle zuerst eine Aufgabe.") }
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                Button("Aufgabe bearbeiten …") {
                    if model.sidebar == .aufgaben, let id = model.ausgewaehlteAufgabe { model.aufgabeBearbeiten(id) }
                    else { model.hinweis = String(localized: "Wähle zuerst eine Aufgabe.") }
                }
                .keyboardShortcut("e", modifiers: [.command, .option])
                Button("Aufgabe löschen") {
                    if model.sidebar == .aufgaben, let id = model.ausgewaehlteAufgabe { model.aufgabeLoeschen(id, undo: Hauptfenster.undo) }
                    else { model.hinweis = String(localized: "Wähle zuerst eine Aufgabe.") }
                }
                Divider()
                // S-040: einen eigenen Namen geben (auch einer Notiz, die nur ein Diagramm enthält).
                Button("Notiz umbenennen …") {
                    if model.sidebar == .notizen, let id = model.notizen.gewaehlt { model.notizen.umbenennenBeginnen(id) }
                    else { model.hinweis = String(localized: "Wähle zuerst eine Notiz.") }
                }
                .keyboardShortcut(menu.aufWikiseite ? nil : KeyboardShortcut("r", modifiers: [.command, .option]))
                // S-073: auf der Seite Wiki gilt ⌥⌘R der Wiki-Seite; Verschieben und Papierkorb ohne Kürzel (Löschtaste in der Liste).
                Button("Seite umbenennen …") {
                    model.sidebar = .wiki
                    if model.wiki.darfPflegen { model.wiki.umbenennenOffen = true }
                }
                .keyboardShortcut(menu.aufWikiseite ? KeyboardShortcut("r", modifiers: [.command, .option]) : nil)
                .disabled(!menu.aufWikiseite)
                Menu("Seite verschieben nach") {
                    ForEach(menu.wikiThemen, id: \.self) { thema in
                        Button(thema.titel) { model.wiki.verschieben(nach: thema, undo: Hauptfenster.undo) }
                    }
                }
                .disabled(!menu.aufWikiseite)
                // S-080: ohne Kürzel wie Verschieben und Papierkorb.
                Button("Mit Seite zusammenführen …") { if model.wiki.darfPflegen { model.wiki.zusammenfuehrenOffen = true } }
                    .disabled(!menu.aufWikiseite || !menu.wikiDarfPflegen)
                Button("Seite in den Papierkorb legen …") { if model.wiki.darfPflegen { model.wiki.loeschenFrage = true } }
                    .disabled(!menu.aufWikiseite)
                // S-077: wie „Zur Leseliste hinzufügen“ in Safari ⇧⌘D.
                Button(menu.wikiAngeheftet ? String(localized: "Lesezeichen entfernen") : String(localized: "Als Lesezeichen anheften")) {
                    model.wiki.lesezeichenUmschalten()
                }
                .keyboardShortcut(menu.aufDateiseite ? nil : KeyboardShortcut("d", modifiers: [.command, .shift]))
                .disabled(!menu.aufWikiseite || !menu.wikiKannAnheften)
                // S-089: wie „Rechtschreibung und Grammatik“ prüfen; ohne KI.
                Button("Wiki prüfen") {
                    model.sidebar = .wiki
                    model.wiki.pruefenZeigen()
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])
                .disabled(!menu.wikiBereit || menu.wikiBearbeitet)
                // S-091: dieselbe Prüfung mit der KI (nur auf Klick); das Ergebnis kommt als Vorschlag.
                Button("Wiki mit KI prüfen") {
                    model.sidebar = .wiki
                    model.wiki.pruefenZeigen()
                    model.wiki.mitKIPruefen()
                }
                .keyboardShortcut("k", modifiers: [.command, .shift, .control])
                .disabled(!menu.wikiBereit || menu.wikiBearbeitet)
                // S-088: der gezeigte Vorschlag (dieselben Knöpfe stehen unter dem Vorschlag).
                // ⌘↩ wie „Senden“ im Schreibfenster: gilt nur, solange kein Schreibfenster vorn ist.
                Button("Wiki-Vorschlag übernehmen") { model.wiki.vorschlagUebernehmen(undo: Hauptfenster.undo) }
                    .keyboardShortcut(menu.schreibfensterVorne ? nil : KeyboardShortcut(.return, modifiers: .command))
                    .disabled(!menu.aufWikiseite || !menu.wikiVorschlagOffen || menu.schreibfensterVorne)
                Button("Wiki-Vorschlag verwerfen") { model.wiki.vorschlagVerwerfen(undo: Hauptfenster.undo) }
                    .disabled(!menu.aufWikiseite || !menu.wikiVorschlagOffen)
                // S-017: ohne Kürzel; in der Liste wirkt die Löschtaste.
                Button("Notiz löschen") {
                    if model.sidebar == .notizen, let id = model.notizen.gewaehlt { model.notizen.loeschen(id, undo: Hauptfenster.undo) }
                    else { model.hinweis = String(localized: "Wähle zuerst eine Notiz.") }
                }
                // S-030: ohne Kürzel wie „Notiz löschen“; in der Liste wirkt die Löschtaste.
                Button("Agent löschen") {
                    if model.sidebar == .agenten, let id = model.agenten.gewaehlt { model.agenten.loeschen(id, undo: Hauptfenster.undo) }
                    else { model.hinweis = String(localized: "Wähle zuerst einen Agenten.") }
                }
                Divider()
                Button("Termin bearbeiten …") {
                    if let id = model.ausgewaehlterTermin { model.bearbeiten(id) }
                    else { model.hinweis = String(localized: "Wähle zuerst einen Termin.") }
                }
                .keyboardShortcut("e")
                // Löschen ohne Kürzel im Menü: die Löschtaste wirkt in der Ansicht (Regel: nie ⌫ als Menükürzel).
                Button("Termin löschen") {
                    if let id = model.ausgewaehlterTermin { model.loeschen(id, undo: Hauptfenster.undo) }
                    else { model.hinweis = String(localized: "Wähle zuerst einen Termin.") }
                }
            }
            // Ein Fenster-App ohne „Neu“ bekäme sonst kein Menü „Ablage“. Neuer Termin und
            // Neue Aufgabe kommen hier mit S-007 und S-010 dazu.
            // S-047: der Hinweis über der Modellliste hat denselben Knopf („Systemeinstellungen öffnen“); selten, darum ohne Kürzel.
            CommandGroup(after: .help) {
                Button("Festplattenvollzugriff in den Systemeinstellungen öffnen") { VollzugriffEinstellungen.oeffnen() }
                // S-048, S-049: die Leiste „… ist nicht installiert“ auf der Seite Laden hat dieselben Knöpfe; selten, darum ohne Kürzel.
                Button("Ollama auf ollama.com laden") { Webseite.oeffnen(OllamaServer.downloadPage) }
                Button("LM Studio auf lmstudio.ai laden") { Webseite.oeffnen(LMStudioLayout.downloadPage) }
            }
            CommandGroup(replacing: .newItem) {
                Button("Neuer Termin") { model.neuerTermin() }
                    .keyboardShortcut(menu.aufWikiseite ? nil : KeyboardShortcut("n"))
                // S-071: auf der Seite Wiki gilt ⌘N einer neuen Wiki-Seite.
                Button("Neue Wiki-Seite …") {
                    model.sidebar = .wiki
                    model.wiki.neueSeiteOeffnen()
                }
                .keyboardShortcut(menu.aufWikiseite ? KeyboardShortcut("n") : nil)
                .disabled(menu.wikiBearbeitet)
                // S-085: aus einer neuen Quelle im Eingang eine Quellseite (ohne Kürzel, wie im Rechtsklick und oben über der Quelle).
                Button("Quellseite anlegen …") {
                    model.sidebar = .wiki
                    model.wiki.quellseiteAnlegen()
                }
                .disabled(!menu.wikiNeueQuelle)
                // S-090: die KI arbeitet die gewählte neue Quelle ein (Ergebnis als Vorschlag).
                Button("Quelle jetzt verarbeiten") {
                    model.sidebar = .wiki
                    model.wiki.quelleVerarbeiten()
                }
                .keyboardShortcut("u", modifiers: [.command, .option])
                .disabled(!menu.wikiNeueQuelle)
                // S-086: eine Webseite holen und als Rohdatei in den Eingang legen (auch über den Knopf im Browser).
                Button("Artikel in den Eingang …") {
                    model.sidebar = .wiki
                    model.artikel.fensterOeffnen()
                }
                .keyboardShortcut("e", modifiers: [.command, .control])
                .disabled(!menu.wikiBereit || menu.wikiBearbeitet)
                Button("Neue Aufgabe") { model.neueAufgabe(tag: model.sidebar == .kalender ? model.ausgewaehlterTag : nil) }
                    // S-099: auf der Seite Dateien ist ⇧⌘N „Neuer Ordner“ wie im Finder.
                    .keyboardShortcut(menu.aufDateiseite ? nil : KeyboardShortcut("n", modifiers: [.command, .shift]))
                // S-099: im offenen Ordner der Seite Dateien; der Name steht gleich zum Tippen bereit.
                Button("Neuer Ordner") {
                    model.sidebar = .dateien
                    Task { await model.dateien.neuerOrdner(undo: Hauptfenster.undo) }
                }
                .keyboardShortcut(menu.aufDateiseite ? KeyboardShortcut("n", modifiers: [.command, .shift]) : nil)
                .disabled(!menu.aufDateiseite)
                // S-038: dasselbe kleine Fenster wie das Kürzel, das überall gilt.
                Button("Schnell anlegen…") { model.schnell.oeffnen() }
                    .keyboardShortcut(model.schnell.menuKuerzel)
                // S-017: eine leere Notiz anlegen und öffnen.
                Button("Neue Notiz") { model.neueNotiz() }
                .keyboardShortcut("n", modifiers: [.command, .option])
                // S-030: ein Agent mit Auftrag in Worten.
                Button("Neuer Agent") { model.neuerAgent() }
                    .keyboardShortcut("n", modifiers: [.command, .control])
                // Feintuning 12: ein Projekt mit Ordner und Wiki-Seite; danach Claude Code im Ordner.
                // Feintuning 21: ⌥⇧⌘N gehört „Neue E-Mail“.
                Button("Neues Projekt …") { model.neuesProjekt() }
                    .keyboardShortcut("p", modifiers: [.command, .option, .control])
                Button("Projekt in Claude Code öffnen") { model.projektInClaudeCode() }
                    .disabled(!menu.wikiProjekt)
                Divider()
                // S-020: die gewählte Notiz als PDF oder HTML.
                // Nur auf der Seite Notizen: sonst wüsste niemand, welche Notiz gemeint ist.
                // Feintuning 13: auf der Seite Dateien das offene Dokument oder die gewählte Datei.
                Button(Exportart.pdf.titel) {
                    if model.sidebar == .notizen { model.notizen.exportieren(.pdf) }
                    else if menu.aufDateiseite && menu.dateienAlsPDF { model.dateien.exportieren(.pdf) }
                    else { model.hinweis = String(localized: "Wähle zuerst eine Notiz oder ein Dokument.") }
                }
                .keyboardShortcut("e", modifiers: [.command, .option, .shift])
                Button(Exportart.html.titel) {
                    if model.sidebar == .notizen { model.notizen.exportieren(.html) }
                    else if menu.aufDateiseite && menu.dateienAlsHTML { model.dateien.exportieren(.html) }
                    else { model.hinweis = String(localized: "Wähle zuerst eine Notiz oder ein Dokument.") }
                }
                .keyboardShortcut("h", modifiers: [.command, .option, .shift])
                // S-026: die KI macht aus der gewählten Notiz Aufgaben.
                Button("Aufgaben aus Notiz machen…") { model.aufgabenAusNotiz() }
                    .keyboardShortcut("a", modifiers: [.command, .option, .shift])
                Divider()
                // S-021: alle Notizen in eine Datei sichern und daraus zurückholen.
                Button("Notizen sichern…") { model.notizen.sichernUnter() }
                    .keyboardShortcut("s", modifiers: [.command, .option, .shift])
                Button("Notizen wiederherstellen…") { model.notizen.wiederherstellenAus() }
                    .keyboardShortcut("o", modifiers: [.command, .option, .shift])
                Divider()
                // S-066: derselbe Knopf wie auf der Seite Wiki und in Einstellungen > Wiki.
                Button(WikiOrdnerBefehl.titel) {
                    model.sidebar = .wiki
                    model.wiki.ordnerWaehlenDialog()
                }
                .keyboardShortcut(WikiOrdnerBefehl.taste, modifiers: WikiOrdnerBefehl.tasten)
            }
            CommandGroup(replacing: .saveItem) {
                // S-097: wie im Finder; Ordner öffnen sich in Mothership, Dateien mit ihrem Programm (auch Doppelklick, ⌘↓).
                Button("Öffnen") { Task { await model.dateien.oeffnenGewaehlte() } }
                    .keyboardShortcut(menu.aufDateiseite ? KeyboardShortcut("o") : nil)
                    .disabled(!menu.aufDateiseite || !menu.dateienGewaehlt)
                Menu("Öffnen mit") {
                    if menu.aufDateiseite, menu.dateienEinerGewaehlt, let eintrag = model.dateien.gewaehlteEintraege.first, !eintrag.istOrdner {
                        ForEach(model.dateien.programme(fuer: eintrag.url)) { programm in
                            Button(programm.standard ? String(localized: "\(programm.name) (Standard)") : programm.name) {
                                model.dateien.mitProgrammOeffnen(eintrag.url, programm: programm.url)
                            }
                        }
                    }
                }
                .disabled(!menu.aufDateiseite || !menu.dateienEinerGewaehlt)
                // S-099: Umbenennen mit Return in der Liste (kein Menükürzel: Return gehört dem Namensfeld), Duplizieren ⌘D.
                Button("Umbenennen") { model.dateien.umbenennenBeginnen() }
                    .disabled(!menu.aufDateiseite || !menu.dateienEinerGewaehlt)
                Button("Duplizieren") { Task { await model.dateien.duplizieren(undo: Hauptfenster.undo) } }
                    .keyboardShortcut(menu.aufDateiseite ? KeyboardShortcut("d") : nil)
                    .disabled(!menu.aufDateiseite || !menu.dateienGewaehlt)
                // S-101: wie „Abbrechen“ in der Leiste über der Liste; ⌥⌘. wie „Alle Downloads abbrechen“ auf der Seite Laden.
                Button("Kopieren abbrechen") { model.dateien.uebertragungAbbrechen() }
                    .keyboardShortcut(menu.aufDateiseite ? KeyboardShortcut(".", modifiers: [.command, .option]) : nil)
                    .disabled(!menu.aufDateiseite || !menu.dateienUebertraegt)
                Divider()
                Button("Schließen") { NSApp.keyWindow?.performClose(nil) }
                    .keyboardShortcut("w")
                Divider()
                // S-045: das gewählte Modell (Seite Modelle); dieselben Knöpfe in Info, im „…“-Menü und im Rechtsklick.
                // Nicht ⇧⌘R wie in KIFinder (das ist „Im Internet recherchieren“) und kein ⌫ als Menükürzel (die Liste nimmt Entf).
                // S-066: auf der Seite Wiki der Wiki-Ordner.
                Button("Im Finder zeigen") {
                    if menu.aufDateiseite { model.dateien.imFinderZeigen() }
                    else if model.sidebar == .wiki, model.modelle.seite == nil, model.post.ort == nil { model.wiki.imFinderZeigen() }
                    else { model.modelle.showInFinder() }
                }
                    .keyboardShortcut("f", modifiers: [.command, .option])
                // S-079: die Versionen der gewählten Wiki-Seite (wie Ablage > Versionen in Pages).
                Button("Versionen …") {
                    model.sidebar = .wiki
                    if model.wiki.darfVersionen { model.wiki.versionenOffen = true }
                }
                .keyboardShortcut(menu.aufDateiseite ? nil : KeyboardShortcut("v", modifiers: [.command, .option]))
                .disabled(!menu.aufWikiseite || !menu.wikiKannVersionen)
                // S-082: die in den Suchtreffern gewählte Datei, wie Ablage > Übersicht im Finder (auch Leertaste).
                // S-097: auf der Seite Dateien das gewählte Objekt (auch Leertaste).
                Button("Übersicht") {
                    if menu.aufDateiseite { model.dateien.uebersichtUmschalten() } else { model.dateiVorschauUmschalten() }
                }
                    .keyboardShortcut(menu.uebersichtGeht ? KeyboardShortcut("y") : nil)
                    .disabled(!menu.uebersichtGeht)
                // S-099: auf der Seite Dateien ohne Frage (⌘Z holt es zurück); dort auch ⌘⌫ in Liste und Symbolen.
                Button(menu.aufDateiseite ? String(localized: "In den Papierkorb legen") : String(localized: "In den Papierkorb legen…")) {
                    if menu.aufDateiseite { Task { await model.dateien.inDenPapierkorb(undo: Hauptfenster.undo) } } else { model.modelle.askToTrash() }
                }
                    .keyboardShortcut("p", modifiers: [.command, .option])
                // S-050: derselbe Knopf steht in Info eines Modells von Ollama oder LM Studio. ⌃ dazu, weil ⌥⌘K „KI fragen“ ist.
                Button("Im Chat ausprobieren") { model.imChatAusprobieren() }
                    .keyboardShortcut("k", modifiers: [.command, .option, .control])
                Divider()
                // S-048: die gewählte Variante der Seite Laden (der Knopf „Laden“ an der Variante tut dasselbe).
                Button(menu.ladenTitel) { model.laden.download() }
                    .keyboardShortcut(menu.aufDateiseite ? nil : KeyboardShortcut("d"))
                    .disabled(!menu.kannLaden)
                // Jede Leiste hat „Abbrechen“. Nicht ⌘. wie in KIFinder: das ist „Antwort stoppen“ im Chat.
                Button("Alle Downloads abbrechen") { model.laden.downloads.cancelAll() }
                    .keyboardShortcut(menu.aufDateiseite ? nil : KeyboardShortcut(".", modifiers: [.command, .option]))
                    .disabled(!menu.laedtHerunter)
                // S-049: derselbe Knopf steht in Info bei einem Modell, das eine Anmeldung braucht.
                Button("Auf Hugging Face öffnen") { model.laden.openOnHub() }
                    .keyboardShortcut("o", modifiers: [.command, .option, .control])
                    .disabled(!menu.kannAufHubOeffnen)
            }
            // S-003: blättern und zum heutigen Tag. Keine Pfeiltasten als Kürzel (sie wirken auch in Textfeldern),
            // und nicht [ ]: auf deutschen Tastaturen macht macOS daraus Ö und Ä.
            CommandGroup(before: .sidebar) {
                // S-011: die Seiten der Seitenleiste.
                ForEach(SidebarItem.hauptseiten) { seite in
                    Button(seite.title) { model.sidebar = seite }
                        .keyboardShortcut(seite.taste, modifiers: seite.tasten)
                }
                // S-044: der Abschnitt Modelle mit „Alle Modelle“.
                Button("Modelle") { model.modelle.seite = .alle }
                    .keyboardShortcut("6", modifiers: [.command, .option])
                // S-048: die Zeile „Laden“ in der Seitenleiste; die Tastatur steht gleich im Suchfeld.
                Button("Modelle laden") {
                    model.modelle.seite = .laden
                    model.suche.fokus = true
                }
                .keyboardShortcut("7", modifiers: [.command, .option])
                // S-055: der Abschnitt E-Mail mit „Alle Eingänge“.
                Button("E-Mail") { if model.post.ort == nil { model.post.ort = .alleEingaenge } }
                    .keyboardShortcut("8", modifiers: [.command, .option])
                // Feintuning 20: der Abschnitt KI.
                ForEach(SidebarItem.kiSeiten) { seite in
                    Button(seite.title) { model.sidebar = seite }
                        .keyboardShortcut(seite.taste, modifiers: seite.tasten)
                }
                // S-049: der Umschalter „Laden für“ in der Werkzeugleiste der Seite Laden. Nicht ⌥⌘1 und ⌥⌘2 wie in KIFinder
                // (das sind Startseite und Kalender).
                ForEach(Array(LoadTarget.allCases.enumerated()), id: \.element) { nummer, ziel in
                    Toggle(String(localized: "Laden für \(ziel.program.name)"),
                           isOn: Binding(get: { menu.ladenFuer == ziel }, set: { if $0 { model.laden.loadFor(ziel) } }))
                        .keyboardShortcut(KeyEquivalent(Character(String(nummer + 1))), modifiers: [.command, .option, .control])
                }
                Divider()
                // S-096: die Seite Dateien als Symbole oder Liste; ⌘1 und ⌘2 wie im Finder, dort statt der Kalenderansichten.
                ForEach(DateienModell.Ansicht.allCases) { ansicht in
                    Toggle(ansicht.titel, isOn: Binding(get: { menu.aufDateiseite && menu.dateienAnsicht == ansicht },
                                                        set: { if $0 { model.sidebar = .dateien; model.dateien.ansicht = ansicht } }))
                        .keyboardShortcut(menu.aufDateiseite ? KeyboardShortcut(ansicht.taste) : nil)
                }
                // Feintuning 13: eine offene Markdown-Datei als Vorschau statt im Editor.
                Toggle("Markdown-Vorschau", isOn: Binding(get: { menu.aufDateiseite && menu.dateienVorschau },
                                                         set: { model.dateien.textDokument?.vorschau = $0 }))
                    .keyboardShortcut("p", modifiers: [.command, .control])
                    .disabled(!menu.aufDateiseite || !menu.dateienMarkdown)
                Divider()
                ForEach(KalenderAnsicht.allCases) { ansicht in
                    Button(ansicht.titel) { model.zeigeAnsicht(ansicht) }
                        .keyboardShortcut(menu.aufDateiseite ? nil : KeyboardShortcut(ansicht.taste))
                }
                Divider()
                Button("Zum heutigen Tag") { model.zuHeute() }
                    .keyboardShortcut("t")
                Button(menu.ansicht.zurueckTitel) { model.blaettern(-1) }
                    .keyboardShortcut(.pageUp)
                Button(menu.ansicht.vorTitel) { model.blaettern(1) }
                    .keyboardShortcut(.pageDown)
                Divider()
            }
            CommandGroup(after: .sidebar) {
                // S-078: der Graph des Wikis statt der Seite; wechselt zur Seite Wiki.
                Toggle("Graph des Wikis", isOn: Binding(get: { menu.wikiGraphOffen }, set: { _ in
                    model.sidebar = .wiki
                    model.wiki.graphUmschalten()
                }))
                .keyboardShortcut("g", modifiers: [.command, .option])
                .disabled(!menu.wikiGraphOffen && (!menu.wikiBereit || menu.wikiBearbeitet))
                // S-078: Ausschnitt und Zoom des Graphen, wie die Knöpfe in der Ansicht.
                Toggle("Nur Umgebung dieser Seite", isOn: Binding(get: { menu.wikiGraphUmgebung },
                                                                  set: { model.wiki.graph.umgebung = $0 }))
                    .keyboardShortcut("g", modifiers: [.command, .option, .shift])
                    .disabled(!menu.wikiGraphOffen)
                Button("Vergrößern") { model.wiki.graph.zoomen(1.4) }
                    .keyboardShortcut("+")
                    .disabled(!menu.wikiGraphOffen)
                Button("Verkleinern") { model.wiki.graph.zoomen(1 / 1.4) }
                    .keyboardShortcut("-")
                    .disabled(!menu.wikiGraphOffen)
                Button("Ganzen Graphen zeigen") { model.wiki.graph.ganzZeigen() }
                    .keyboardShortcut("0")
                    .disabled(!menu.wikiGraphOffen)
                // Feintuning 2: die Schalter der rechten Spalte auch im Menü.
                Menu("Im Graphen zeigen") {
                    WikiGraphSchalter(zustand: model.wiki.graph)
                }
                .disabled(!menu.wikiGraphOffen)
                // Feintuning 14: die Systemleiste unten ein- und ausblenden.
                SystemleisteSchalter(darstellung: model.darstellung)
                // Feintuning 3: Erscheinungsbild und Stil, wie im Tab Darstellung der Einstellungen.
                Menu("Erscheinungsbild und Stil") {
                    DarstellungMenue(darstellung: model.darstellung)
                }
                // S-009: erledigte Aufgaben ein- und ausblenden, wie in Apples Erinnerungen ⇧⌘H.
                Toggle("Erledigte zeigen", isOn: Binding(get: { menu.zeigeErledigte },
                                                         set: { model.zeigeErledigte = $0 }))
                    .keyboardShortcut(menu.aufDateiseite ? nil : KeyboardShortcut("h", modifiers: [.command, .shift]))
                // S-015: das Wetter jetzt neu holen.
                Button("Wetter aktualisieren") {
                    model.sidebar = .startseite
                    Task { await model.startseite.wetter.aktualisieren() }
                }
                .keyboardShortcut("r")
                // S-044, S-047: Modelle suchen. Nicht ⌘R (das ist „Wetter aktualisieren“); ⇧⌘F wie in KIFinder.
                // Auf der Seite Laden (S-048): „Erneut prüfen“ und die Suche noch einmal.
                Button("Modelle neu durchsuchen") {
                    if model.modelle.seite == .laden { model.laden.refresh() } else { model.modelle.rescan() }
                }
                    .keyboardShortcut("r", modifiers: [.command, .option, .shift])
                Button(menu.ganzerMacLaeuft ? String(localized: "Durchsuchen stoppen") : String(localized: "Ganzen Mac durchsuchen")) {
                    model.modelle.searchWholeMac()
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                // S-014: das Internet-Protokoll an der Leuchte.
                Button("Internet-Protokoll") { model.internet.protokollOffen = true }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                // S-024: die rechte Spalte zeigen und ins Eingabefeld des KI-Chats.
                // S-107: auf der Seite Dateien mit den gewählten Dateien.
                Button("KI fragen") {
                    if menu.aufDateiseite, menu.dateienGewaehlt, model.dateien.gewaehlteEintraege.contains(where: { !$0.istOrdner }) {
                        model.dateienKIFragen()
                    } else {
                        model.kiFragen()
                    }
                }
                    .keyboardShortcut("k", modifiers: [.command, .option])
                Button("Neuer Chat") { model.chat.neuerChat(); model.kiFragen() }
                    .keyboardShortcut("k", modifiers: [.command, .option, .shift])
                Button("Antwort stoppen") { model.chat.stoppen() }
                    .keyboardShortcut(".", modifiers: [.command])
                // S-034: die nächste Frage im Chat geht an die Wikipedia.
                Button(model.chat.rechercheModus ? String(localized: "Nicht im Internet recherchieren") : String(localized: "Im Internet recherchieren")) { model.rechercheBeginnen() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                // S-092: die nächste Frage im Chat geht ans Wiki (W wie Wiki).
                Button(model.chat.wikiModus ? String(localized: "Nicht mehr im Wiki fragen") : String(localized: "Wiki fragen")) { model.wikiFragenBeginnen() }
                    .keyboardShortcut("w", modifiers: [.command, .control])
                    .disabled(!menu.wikiBereit && !model.chat.wikiModus)
                // S-033: den Vorschlag eines Dateien-Agenten ausführen (wie „N Dateien verschieben“).
                Button("Dateien verschieben") { model.planAusfuehrenGewaehlt() }
                    .keyboardShortcut(.return, modifiers: [.command, .shift])
                // S-030: den gewählten Agenten jetzt laufen lassen.
                Button("Agent jetzt laufen lassen") { model.agentLaufenLassen() }
                    .keyboardShortcut("r", modifiers: [.command, .control])
                // Feintuning 20: das Testcenter im Abschnitt KI.
                Button("Testlauf starten") {
                    model.sidebar = .testcenter
                    model.testlaufStarten()
                }
                .keyboardShortcut("l", modifiers: [.command, .control])
                .disabled(menu.testlaufLaeuft)
                Button("Testlauf abbrechen") { model.testcenter.abbrechen() }
                    .keyboardShortcut(".", modifiers: [.command, .control])
                    .disabled(!menu.testlaufLaeuft)
                // S-025: der Vorschlag im Chat. Verwerfen ohne Kürzel, wie Löschen (⌘Z holt ihn zurück).
                Button("Vorschlag anlegen") { model.vorschlagBestaetigen() }
                    .keyboardShortcut(.return, modifiers: [.command, .option])
                Button("Vorschlag verwerfen") { model.vorschlagVerwerfen() }
                Button(RightColumnCommand.title(shown: menu.showsRightColumn)) {
                    model.toggleRightColumn()
                }
                .keyboardShortcut(RightColumnCommand.key, modifiers: RightColumnCommand.modifiers)
                // S-041: was die rechte Spalte zeigt; blendet sie dabei ein.
                Button("Info zeigen") { model.rechteSpalteZeigen(.info) }
                    .keyboardShortcut("i", modifiers: [.command, .control])
                Button("Chat zeigen") { model.rechteSpalteZeigen(.chat) }
                    .keyboardShortcut("k", modifiers: [.command, .control])
                // Feintuning 12: selten, darum ohne Kürzel (auch per Rechtsklick auf eine Frage im Chat).
                Button("Schnellauswahl des Chats bearbeiten …") {
                    model.rechteSpalteZeigen(.chat)
                    model.schnellauswahlBearbeiten = true
                }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Milliseconds before a `.help` tooltip shows. The system delay is often
    /// 2 to 3.5 s, which people take for "tooltips do not work".
    /// `defaults write <bundle id> NSInitialToolTipDelay -int <ms>` still overrides it.
    static let toolTipDelay = 500

    /// Self-tests and background snapshots run as an accessory app: no Dock icon,
    /// no menu bar, and the person at the Mac keeps their focus.
    private var runsInBackground: Bool { SelfTest.requested || ClickProbe.requested || Snapshot.inBackground }

    func applicationWillFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": Self.toolTipDelay])
        if Store.isOverridden { Fensterstand.festhalten() }
        guard runsInBackground else { return }
        NSApp.setActivationPolicy(.accessory)
        // SwiftUI still activates the app when it shows the window.
        // Hand focus straight back to the app the person was using.
        let previous = NSWorkspace.shared.frontmostApplication
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                               object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                guard let previous, !previous.isTerminated else { NSApp.deactivate(); return }
                NSApp.yieldActivation(to: previous)
                previous.activate()
            }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !runsInBackground else { return }
        // S-086: Dienste > An Mothership-Eingang senden.
        NSApp.servicesProvider = ArtikelDienst.shared
        NSUpdateDynamicServices()
        // Started from a terminal, the process is not a foreground app yet.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    /// S-083: ein Treffer in Spotlight; falls SwiftUI ihn nicht weiterreicht. Wartet, bis das Fenster da ist.
    func application(_ application: NSApplication, continue userActivity: NSUserActivity,
                     restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void) -> Bool {
        guard userActivity.activityType == CSSearchableItemActionType,
              let id = userActivity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return false }
        WikiSpotlight.wartend = id
        // Läuft Mothership ohne offenes Fenster, erst das Fenster öffnen; es zeigt die Seite, sobald es da ist.
        if !NSApp.windows.contains(where: { $0.identifier?.rawValue.hasPrefix("main") == true && $0.isVisible }) {
            WikiSpotlight.fensterOeffnen?()
        }
        NotificationCenter.default.post(name: .spotlightOeffnen, object: nil)
        return true
    }

    /// S-086: `mothership://eingang?adresse=…` vom Knopf im Browser. Wartet, bis das Fenster da ist.
    func application(_ application: NSApplication, open urls: [URL]) {
        let auftraege = urls.compactMap(Artikel.auftrag(aus:))
        let abgewiesen = urls.contains { $0.scheme?.lowercased() == "mothership" && Artikel.auftrag(aus: $0) == nil }
        guard !auftraege.isEmpty || abgewiesen else { return }
        ArtikelEingang.wartend += auftraege
        if abgewiesen { ArtikelEingang.abgewiesen = true }
        Self.fensterZeigen()
        NotificationCenter.default.post(name: .artikelEingang, object: nil)
    }

    /// Läuft Mothership ohne offenes Fenster, erst das Fenster öffnen; es nimmt Wartendes an, sobald es da ist.
    static func fensterZeigen() {
        if !NSApp.windows.contains(where: { $0.identifier?.rawValue.hasPrefix("main") == true && $0.isVisible }) {
            WikiSpotlight.fensterOeffnen?()
        }
    }

    /// S-038: Mit „Von überall schnell anlegen“ bleibt Mothership im Hintergrund offen, damit das Kürzel weiter gilt.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !SchnellModell.haeltOffen }

    /// S-060: ⌘Q mit ungesendeten Mails fragt je Schreibfenster „Als Entwurf sichern?“ und wartet auf laufendes Senden.
    /// Prüfläufe beenden ohne Frage (sie räumen ihre Fenster selbst auf).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !runsInBackground, !SchreibFenster.offeneArbeit.isEmpty else { return .terminateNow }
        Task { @MainActor in
            let beenden = await SchreibFenster.vorDemBeenden(entscheiden: SchreibFenster.fragen)
            NSApp.reply(toApplicationShouldTerminate: beenden)
        }
        return .terminateLater
    }

    /// The self-test's result becomes the exit code, after a normal quit.
    func applicationWillTerminate(_ notification: Notification) {
        // Vor `exit`: sonst kämen die Beobachter von willTerminate nicht mehr dran.
        if Store.isOverridden { Fensterstand.zuruecklegen() }
        if SelfTest.requested { exit(SelfTest.exitCode) }
        if ClickProbe.requested { exit(ClickProbe.exitCode) }
    }
}

/// Wo Motherships eigene Daten liegen: ~/Library/Application Support/Mothership (in der Sandbox im Container).
/// APP_STORE in /tmp schaltet auf Testdaten um; Selbsttest, Bilder und Klickprobe verlangen das.
enum Store {
    /// True when APP_STORE points somewhere else (tests, snapshots, seed data).
    static var isOverridden: Bool {
        !(ProcessInfo.processInfo.environment["APP_STORE"] ?? "").isEmpty
    }
}

/// Prüfläufe (Selbsttest, Bilder, Klickprobe) teilen sich die Einstellungen des Mac mit dem Mothership der Person.
/// Was der Mac dabei über Fenster und Spalten von selbst speichert (Größe, Breiten), legt Mothership beim Beenden
/// zurück, damit ein Prüflauf die Fenstergröße der Person nie ändert (FIXLOG 2026-12-01).
enum Fensterstand {
    private static let vorsilben = ["NSWindow Frame", "NSSplitView", "NSToolbar", "NSTableView", "NSOutlineView"]
    private static var vorher: [String: Any] = [:]

    private static func eigene() -> [String: Any] {
        let alles = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]
        return alles.filter { eintrag in vorsilben.contains { eintrag.key.hasPrefix($0) } }
    }

    /// Beim Start; zurückgelegt wird in `applicationWillTerminate`.
    static func festhalten() { vorher = eigene() }

    static func zuruecklegen() {
        let d = UserDefaults.standard
        for key in eigene().keys where vorher[key] == nil { d.removeObject(forKey: key) }
        for (key, wert) in vorher { d.set(wert, forKey: key) }
        d.synchronize()
    }
}

