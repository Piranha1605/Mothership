import AppKit
import Combine
import Foundation
import Observation
import SwiftUI
import TagwerkKit

/// Zustand, den Menüs, Werkzeugleiste und Ansichten teilen.
@Observable
final class AppModel {
    /// Die gewählte Seite; nil, solange eine Modelle-Seite offen ist (`modelle.seite`, S-044).
    var sidebar: SidebarItem? {
        didSet {
            if sidebar != nil, modelle.seite != nil { modelle.seite = nil }
            if sidebar != nil, post.ort != nil { post.ort = nil }
            // Feintuning 10: eine Seite öffnen (auch dieselbe, etwa mit ⌥⌘9) verlässt die Einstellungen.
            if einstellungenOffen { einstellungenOffen = false }
        }
    }
    /// S-044 bis S-047: die Seite Modelle aus KIFinder (ohne Laden).
    let modelle = ModellSammlung()
    /// S-044: beim allerersten Öffnen der Modelle zeigt die rechte Spalte Info (danach bleibt, was die Person wählt).
    @ObservationIgnored private var modelleInfoGezeigt = Preferences.bool(.modelleInfoGezeigt) ?? false
    /// Die rechte Spalte (später der KI-Chat). Spiegelt sich in `MenuState`, weil Menüs
    /// `@Observable`-Modelle nicht beobachten.
    var showsRightColumn: Bool {
        didSet {
            MenuState.shared.showsRightColumn = showsRightColumn
            Preferences.save(showsRightColumn, for: .rightColumnShown)
        }
    }
    /// Info oder Chat in der rechten Spalte (S-041); bleibt über einen Neustart.
    var rechteSpalte: RechteSpalte = RechteSpalte(rawValue: Preferences.string(.rechteSpalte) ?? "") ?? .chat {
        didSet { Preferences.save(rechteSpalte.rawValue, for: .rechteSpalte) }
    }

    /// Zeigt die rechte Spalte mit Info oder Chat (Menü Darstellung, ⌃⌘I und ⌃⌘K).
    func rechteSpalteZeigen(_ inhalt: RechteSpalte) {
        showsRightColumn = true
        rechteSpalte = inhalt
    }

    /// Die Einstellungen öffnen auf dem zuletzt gewählten Tab. Test- und Bilderläufe lassen ihn in Ruhe.
    var settingsTab: SettingsTab = SettingsTab(rawValue: Preferences.string(.settingsTab) ?? "") ?? .general {
        didSet { Preferences.save(settingsTab.rawValue, for: .settingsTab) }
    }

    /// Feintuning 10: die Einstellungen stehen im Hauptfenster; die Seitenleiste zeigt dann ihre Bereiche.
    var einstellungenOffen = false {
        didSet { if !einstellungenOffen { einstellungsSuche = "" } }
    }
    /// Was im Suchfeld steht, solange die Einstellungen offen sind: filtert ihre Bereiche.
    var einstellungsSuche = ""

    /// Öffnet die Einstellungen im Hauptfenster, auf Wunsch gleich bei einem Bereich (⌘, und die Knöpfe „…-Einstellungen“).
    func einstellungenZeigen(_ tab: SettingsTab? = nil) {
        if let tab { settingsTab = tab }
        einstellungenOffen = true
    }

    /// ⌘, öffnet und schließt sie wieder, wie ein Schalter.
    func einstellungenUmschalten() {
        if einstellungenOffen { einstellungenOffen = false } else { einstellungenZeigen() }
    }

    init() {
        // S-037: zuerst die Sprache, denn alles danach schreibt Texte und Daten in ihr.
        Textsprache.locale = Textsprache.ausDemSystem(uebersetzung: Bundle.main.preferredLocalizations.first)
        let internet = InternetModell(transport: Store.isOverridden ? TestDaten.transport : NetzTransport())
        self.internet = internet
        startseite = StartseitenModell(pforte: internet.pforte)
        // S-048: die Seite Laden geht durch dieselbe Pforte; im Prüflauf ist „Modelle laden“ erlaubt (der Selbsttest prüft die Frage).
        if Store.isOverridden { internet.pforte.setzen(.modelleLaden, .erlaubt) }
        laden = LadenModell(pforte: internet.pforte, modelle: modelle)
        sidebar = Preferences.string(.startPage).flatMap(SidebarItem.init(rawValue:)) ?? .startseite
        showsRightColumn = Preferences.bool(.rightColumnShown) ?? true
        MenuState.shared.showsRightColumn = showsRightColumn
        notizen.melden = { [weak self] text in self?.hinweis = text }
        modelle.melden = { [weak self] text in self?.hinweis = text }
        dateien.melden = { [weak self] text in self?.hinweis = text }
        dateien.zeigen = { [weak self] in if self?.sidebar != .dateien { self?.sidebar = .dateien } }
        modelle.geoeffnet = { [weak self] in self?.modelleGeoeffnet() }
        modelle.seiteGewechselt = { [weak self] seite in self?.modelleSeiteGewechselt(seite) }
        // S-028: der Chat antwortet mit dem Modell, das die Aufgabe „Chat“ hat.
        standardKI = chat.anbieter
        ki.geaendert = { [weak self] in self?.anbieterWaehlen() }
        anbieterWaehlen()
        sprechen.hatModell = { [weak self] in self?.ki.verwaltung.modell(fuer: .sprache) != nil }
        sprechen.liefern = { [weak self] ziel, text in self?.gesprochen(text, nach: ziel) }
        agenten.fertig = { [weak self] agent, ergebnis in self?.agentFertig(agent, ergebnis) }
        startseite.system.kiQuelle = { [weak self] in await self?.kiAnteil() ?? .aus }
        systemleiste.kiQuelle = { [weak self] in await self?.kiAnteil() ?? .aus }
        systemleiste.taetigkeitQuelle = { [weak self] in
            guard let self else { return Systemleiste.kiTaetigkeit(chatDenkt: false, agenten: 0, artikel: false) }
            return Systemleiste.kiTaetigkeit(chatDenkt: chat.denkt, agenten: agenten.laeuft.count, artikel: artikel.laeuft)
        }
        morgenueberblickAnlegen()
        agenten.ausfuehren = { [weak self] agent in
            guard let self else { throw AgentenFehler.kiAus }
            return try await agentAusfuehren(agent)
        }
        // Agenten laufen nur, solange Mothership offen ist; die Uhr startet nach dem ersten Laden (siehe `laden`).
        notizen.steuerung.ohneEditor = { [weak self] in self?.hinweis = String(localized: "Öffne eine Notiz, um sie zu formatieren.") }
        if Store.isOverridden {
            startseite.system.quelle = { (TestDaten.systemwerte, nil) }
            systemleiste.quelle = { (TestDaten.systemwerte, nil) }
            systemleiste.netzQuelle = TestDaten.netzzaehler
            notizen.beispielAnlegen(TestDaten.notizen())
        }
        // S-038: das kleine Fenster legt über dieselben Wege an wie Chat und Formulare.
        schnell.app = self
        // S-039: der Schalter „Claude Code“ (Einstellungen oder Internet-Protokoll) öffnet und schließt den Anschluss.
        connector.app = self
        // S-090: das Wiki arbeitet Quellen mit dem Modell der Aufgabe „Wiki“ ein (ohne eigenes: das des Chats).
        wiki.kiFuerWiki = { [weak self] in self?.neuerAnbieter(fuer: .wiki) }
        internet.geaendert = { [weak self] in
            guard let self else { return }
            connector.aktualisieren()
            // Aus der Prüfung: „Modelle laden“ verboten heißt auch, dass laufende Downloads aufhören.
            if internet.pforte.erlaubnis(.modelleLaden) == .verboten, laden.downloads.isRunning { laden.downloads.cancelAll() }
            // S-087: „Claude“ darf nicht mehr hinaus (Schalter unter Internet): Claude geht aus den Aufgaben.
            if internet.pforte.erlaubnis(.claude) != .erlaubt {
                if ki.verwaltung.claudeAn { ki.verwaltung.claude(false) }
                ClaudeLauf.alleBeenden()
            }
        }
        connector.aktualisieren()
        // S-087: eingeschaltet nach dem Start gleich nachsehen, ob Claude Code bereit ist (die erste Frage wartet sonst darauf).
        if ki.verwaltung.claudeAn, !Store.isOverridden { Task { await claude.pruefen() } }
        mail.app = self
        internet.pforte.mailServer = Mailkonten.server(mail.konten)
        // S-055 bis S-058: die Seite E-Mail.
        post.app = self
        mail.geaendert = { [weak self] in self?.post.kontenGeaendert() }
        // Sofort lesen, damit beim Start mit Zugriff nicht kurz die Erklärung aufblitzt.
        zugriffLesen()
        rasterNeu()
    }

    func toggleRightColumn() { showsRightColumn.toggle() }

    /// Eine Modelle-Seite ist offen: die andere Auswahl der Seitenleiste geht. Beim allerersten Mal zeigt die rechte Spalte
    /// Info, damit die Person sieht, wo die Details stehen; danach springt sie nie mehr von selbst (auch nicht beim Wählen
    /// eines Modells, solange Chat zu sehen ist).
    private func modelleGeoeffnet() {
        sidebar = nil
        post.ort = nil
        // Erst verbraucht, wenn die rechte Spalte zu sehen ist: sonst sähe die Person den Hinweis nie.
        guard !modelleInfoGezeigt, showsRightColumn else { return }
        modelleInfoGezeigt = true
        Preferences.save(true, for: .modelleInfoGezeigt)
        if showsRightColumn { rechteSpalte = .info }
    }

    // MARK: Termine und Aufgaben

    /// Der Speicher-Adapter. Mit APP_STORE (Tests, Bilder) immer der Test-Speicher: echte Kalender bleiben unberührt.
    private(set) var speicher: KalenderSpeicher = Store.isOverridden ? TestDaten.speicher() : EventKitSpeicher()
    private(set) var zugriff: [Datenquelle: Zugriff] = [:]
    private(set) var termine: [Termin] = []
    /// Internet-Leuchte, Protokoll und Erlaubnis; der einzige Weg ins Internet (S-014).
    let internet: InternetModell
    /// S-048, S-049: die Seite Laden unter Modelle (Ollama-Bibliothek, Hugging Face) und jeder Download.
    let laden: LadenModell
    /// S-050: „Im Chat ausprobieren“ verbindet gerade; der Knopf ruht so lange.
    var probiertAus = false
    /// Die Startseite mit ihren eigenen Daten (S-011).
    let startseite: StartseitenModell
    /// Suchfeld und Treffer (S-016).
    let suche = SuchModell()
    /// Die KI: Einstellungen, Zustand (S-023).
    let ki = KIModell()
    /// Der KI-Chat in der rechten Spalte (S-024); im Prüfmodus mit einer Test-KI.
    let chat = ChatModell(anbieter: Store.isOverridden ? TestKI() : AppleKI())
    /// Die Apple-KI (im Prüfmodus die Test-KI): antwortet, wenn kein Modell aus dem eigenen Programm den Chat hat.
    @ObservationIgnored private(set) var standardKI: KIAnbieter?
    /// Notizen in Motherships eigenem Ordner (S-017).
    let notizen = NotizenModell(ordner: NotizenModell.ordner)
    /// Aus einer Notiz werden Aufgaben (S-026).
    let notizaufgaben = NotizAufgabenModell()
    /// Sprechen statt tippen (S-029).
    let sprechen = SprechModell()
    /// Die Agenten (S-030).
    let agenten = AgentenModell()
    /// S-038: von überall schnell anlegen.
    let schnell = SchnellModell()
    /// S-039: Claude Code über den Connector.
    let connector = ConnectorModell()
    /// S-032, S-054: die Postfächer (für die Seite E-Mail und die E-Mail-Agenten).
    let mail = MailModell()
    /// S-055 bis S-058: die Seite E-Mail (Ordner, Liste, Lesen, Anhänge).
    let post = PostModell()
    /// S-066: die Seite Wiki und ihr Ordner.
    let wiki = WikiModell()
    /// Feintuning 3: Stil und Erscheinungsbild, wie in neXt.
    let darstellung = DarstellungsModell()
    /// S-095: die Seite Dateien (ein Dateimanager wie der Finder).
    let dateien = DateienModell()
    /// S-086: Artikel aus dem Browser in den Eingang des Wikis.
    let artikel = ArtikelEingang()
    /// Feintuning 14: die Systemleiste unten im Hauptfenster.
    let systemleiste = SystemleisteModell()
    /// Feintuning 12: das Fenster „Neues Projekt“.
    var projektEntwurf: ProjektEntwurf?
    /// Feintuning 12: die Vorschläge im leeren Chat, von der Person zu ändern; gemerkt.
    var schnellauswahl: [String] = Preferences.json(.schnellauswahl) ?? ChatAnsicht.beispiele {
        didSet { Preferences.saveJSON(schnellauswahl, for: .schnellauswahl) }
    }
    /// Das Fenster „Schnellauswahl bearbeiten“.
    var schnellauswahlBearbeiten = false
    /// S-087: Claude über das Abo (Claude Code auf diesem Mac).
    let claude = ClaudeModell()
    /// Im Prüfmodus die KI der Agenten (getrennt vom Chat, wie in echt).
    @ObservationIgnored let agentenTestKI = TestKI()
    /// Feintuning 20: das Testcenter im Abschnitt KI.
    let testcenter = TestcenterModell()
    var aufgaben: [Aufgabe] = []

    /// Liest den Zugriff neu, etwa wenn die Person aus den Systemeinstellungen zurückkommt.
    func zugriffLesen() {
        for quelle in Datenquelle.allCases { zugriff[quelle] = speicher.zugriff(auf: quelle) }
    }

    func zugriffErbitten(_ quelle: Datenquelle) async {
        zugriff[quelle] = await speicher.zugriffErbitten(auf: quelle)
        await laden()
    }

    // MARK: Kalender

    let kalender = Monatsraster.kalender()
    /// Heute, Woche oder Monat.
    var ansicht: KalenderAnsicht = .monat {
        didSet { MenuState.shared.ansicht = ansicht }
    }
    /// Der Tag, um den die Kalenderansicht kreist; im Monat zählt nur sein Monat. Ändern über `zeige(_:)`.
    private(set) var angezeigt: Date = .now
    /// Der Tag, den die Person im Raster gewählt hat (Pfeiltasten, Klick).
    private(set) var ausgewaehlterTag: Date = Monatsraster.kalender().startOfDay(for: .now)
    /// Der Tag, dessen Terminliste gerade offen ist („+n weitere“, Return).
    var tagMitListe: Date?
    /// Das Raster des angezeigten Monats; neu berechnet, wenn Termine oder Monat wechseln, nicht bei jeder Taste.
    private(set) var monatsTage: [RasterTag] = []

    /// „November 2026“
    var monatsTitel: String { angezeigt.formatted(.dateTime.month(.wide).year().locale(.tagwerk)) }

    /// Zeigt den Monat des Tages, wählt den Tag und lädt die Termine, wenn der Monat wechselt.
    func zeige(_ tag: Date) {
        sidebar = .kalender
        let neuerMonat = !kalender.isDate(tag, equalTo: angezeigt, toGranularity: .month)
        angezeigt = tag
        ausgewaehlterTag = kalender.startOfDay(for: tag)
        rasterNeu()
        if neuerMonat { Task { await laden() } }
    }

    /// Einen Schritt der Ansicht vor oder zurück: einen Tag, eine Woche oder einen Monat.
    func blaettern(_ schritte: Int) {
        let (einheit, menge) = ansicht.schritt
        zeige(kalender.date(byAdding: einheit, value: menge * schritte, to: ausgewaehlterTag) ?? ausgewaehlterTag)
    }

    func zeigeAnsicht(_ neu: KalenderAnsicht) {
        sidebar = .kalender
        ansicht = neu
    }

    /// Die sieben Tage der Woche des gewählten Tages, Montag zuerst.
    var wochenTage: [Date] {
        guard let woche = kalender.dateInterval(of: .weekOfYear, for: ausgewaehlterTag) else { return [] }
        return (0..<7).compactMap { kalender.date(byAdding: .day, value: $0, to: woche.start) }
    }

    /// Ganztägige Termine und die Platzierungen im Stundenraster für einen Tag.
    func stundenRaster(_ tag: Date) -> (ganztaegig: [Termin], platziert: [Platzierung]) {
        let ende = kalender.date(byAdding: .day, value: 1, to: tag) ?? tag
        let bereich = DateInterval(start: tag, end: ende)
        return (Monatsraster.termineAm(bereich, aus: termine).filter(\.ganztaegig),
                Tagesraster.platzieren(termine, tag: bereich, kalender: kalender))
    }

    /// Titel über dem Kalender: „November 2026“, „23.–29. Nov. 2026“ oder „Do., 26. Nov. 2026“.
    var kalenderTitel: String {
        switch ansicht {
        case .monat: return monatsTitel
        case .heute: return ausgewaehlterTag.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year().locale(.tagwerk))
        case .woche:
            guard let erster = wochenTage.first, let letzter = wochenTage.last else { return monatsTitel }
            return (erster..<letzter.addingTimeInterval(1)).formatted(.interval.day().month(.abbreviated).year().locale(.tagwerk))
        }
    }

    func zuHeute() { zeige(.now) }

    /// Bewegt die Auswahl im Raster; verlässt sie den Monat, blättert die Ansicht mit.
    func auswahlVerschieben(umTage tage: Int) {
        zeige(kalender.date(byAdding: .day, value: tage, to: ausgewaehlterTag) ?? ausgewaehlterTag)
    }

    // MARK: Termine: Auswahl, Ziehen, Bearbeiten (die Funktionen stehen in Models+Termine.swift)

    /// Der Termin, den die Person angeklickt hat; ⌥⌘⇞ und ⌥⌘⇟ verschieben ihn.
    var ausgewaehlterTermin: String?
    /// Ein kurzer Hinweis unten im Kalender, verschwindet nach ein paar Sekunden; VoiceOver liest ihn vor.
    var hinweis: String? {
        didSet {
            guard let hinweis else { return }
            hinweisNummer += 1
            AccessibilityNotification.Announcement(hinweis).post()
        }
    }
    /// Zählt jeden Hinweis, damit derselbe Text die Anzeigedauer neu startet.
    private(set) var hinweisNummer = 0
    /// Ein wiederkehrender Termin wartet auf „Nur diesen“ oder „Alle folgenden“.
    var offeneVerschiebung: OffeneVerschiebung?

    /// Der Termin, der gerade gezogen wird (Woche und Tag): seine Spalte liegt dann über den anderen.
    var ziehenderTermin: String?
    /// Beim Bearbeiten: der Termin, wie er vorher war. Nil beim Anlegen.
    var bearbeitungsOriginal: Termin?
    /// Ein wiederkehrender Termin wartet auf „Nur diesen“ oder „Alle folgenden“ zum Löschen.
    var offeneLoeschung: Termin?

    /// Nur für Bilder: zeigt einen Termin, als würde er gerade um diesen Weg gezogen.
    var ziehVorschau: (id: String, weg: CGSize)?

    /// Der Termin, der gerade angelegt wird; das kleine Fenster dafür hängt an seinem Tag.
    var entwurf: Termin?
    var entwurfFehler: EntwurfFehler?
    /// Die Kalender, in die Mothership eintragen darf.
    private(set) var kalenderListe: [KalenderInfo] = []

    // Die geladenen Termine ändern nur diese drei, damit das Monatsraster immer mitzieht.
    func terminEinfuegen(_ termin: Termin) {
        termine.append(termin)
        rasterNeu()
    }

    func terminEntfernen(_ id: String) {
        termine.removeAll { $0.id == id }
        rasterNeu()
    }

    /// Ersetzt einen geladenen Termin; ist er nicht geladen, bleibt alles, wie es ist.
    func terminErsetzen(_ id: String, durch neu: Termin) {
        guard let i = termine.firstIndex(where: { $0.id == id }) else { return }
        termine[i] = neu
        rasterNeu()
    }

    // MARK: Aufgaben (S-009)

    /// Die gewählte Aufgabe in der Liste.
    var ausgewaehlteAufgabe: String? {
        didSet { menuAufgabeSpiegeln() }
    }
    /// Erledigte unten in einer eigenen Gruppe zeigen (Darstellung > Erledigte zeigen).
    var zeigeErledigte = false {
        didSet { MenuState.shared.zeigeErledigte = zeigeErledigte }
    }
    /// Gerade abgehakte Aufgaben bleiben einen Moment stehen, damit man sieht, was passiert ist.
    var geradeAbgehakt: Set<String> = []

    /// Zählt je Aufgabe, damit nur das letzte Abhaken die kurze Pause beendet.
    @ObservationIgnored var abhakNummer: [String: Int] = [:]

    /// Hakt eine Aufgabe ab oder öffnet sie wieder; Rückgängig stellt den alten Wert her.
    func abhaken(_ id: String, undo: UndoManager?) {
        guard let aufgabe = aufgaben.first(where: { $0.id == id }) else { return }
        setzeErledigt(id, !aufgabe.erledigt, undo: undo,
                      name: aufgabe.erledigt ? String(localized: "Aufgabe wieder öffnen") : String(localized: "Aufgabe erledigen"))
    }

    // MARK: Aufgaben anlegen, bearbeiten, löschen (S-010)

    /// Die Aufgabe im Blatt „Neue Aufgabe“ oder „Aufgabe“.
    var aufgabenEntwurf: Aufgabe?
    /// Beim Bearbeiten: wie sie vorher war. Nil beim Anlegen.
    var aufgabenOriginal: Aufgabe?
    var aufgabenFehler: EntwurfFehler?
    /// Die Listen in Apples Erinnerungen.
    private(set) var erinnerungsListen: [KalenderInfo] = []
    /// Liest nur die Listen neu (nach „Neue Liste …“), ohne Termine und Aufgaben zu laden.
    func erinnerungsListenNeu() { erinnerungsListen = speicher.erinnerungsListen() }
    private func rasterNeu() {
        monatsTage = Monatsraster.tage(monat: angezeigt, termine: termine, kalender: kalender)
    }

    /// Lädt die Termine des angezeigten Monats und die Aufgaben; ohne Zugriff bleiben die Listen leer.
    /// Überholt ein neuerer Ladevorgang diesen (Start und „App wird aktiv“ zugleich), gilt nur der neuere.
    func laden() async {
        ladeNummer += 1
        let nummer = ladeNummer
        let quelle = speicher
        zugriffLesen()
        let bereich = Monatsraster.zeitraum(monat: angezeigt, kalender: kalender)
        let neueTermine = (try? quelle.termine(von: bereich.start, bis: bereich.end)) ?? []
        let diesenMonat = startseite.monatsTermine(aus: quelle, geladen: neueTermine, bereich: bereich)
        let neueAufgaben = (try? await quelle.aufgaben()) ?? []
        guard nummer == ladeNummer, quelle === speicher else { return }
        termine = neueTermine
        startseite.termine = diesenMonat
        aufgaben = neueAufgaben
        kalenderListe = quelle.kalenderListe()
        erinnerungsListen = quelle.erinnerungsListen()
        rasterNeu()
        // Eine offene Suche zeigt danach den neuen Stand.
        if suche.aktiv { suche.veraltet() }
        // Erst jetzt kennen Agenten Termine und Aufgaben; im Prüfmodus laufen sie nur von Hand.
        if !Store.isOverridden { agenten.uhrStarten(kalender: kalender) }
    }
    @ObservationIgnored private var ladeNummer = 0

    /// Nur für Selbsttest und Bilder: startet mit frischen Testdaten und dem gegebenen Zugriff.
    func testdatenNeu(zugriff: Zugriff, antwort: Zugriff = .erlaubt, ohneAufgaben: Bool = false,
                      ohneTermine: Bool = false) async {
        guard Store.isOverridden else { return }
        speicher = TestDaten.speicher(zugriff: zugriff, antwort: antwort, ohneAufgaben: ohneAufgaben, ohneTermine: ohneTermine)
        await laden()
    }
}
