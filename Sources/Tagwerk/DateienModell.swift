import AppKit
import Observation
import SwiftUI
import TagwerkKit

/// S-095: die Seite Dateien, ein Dateimanager wie der Finder. Ein Ort links, ein Ordner in der Mitte, Zurück und Vor.
/// Im Prüflauf liegt der Benutzerordner in /tmp (`TestDaten.dateienHeim`); nie die Ordner der Person.
@MainActor @Observable
final class DateienModell {
    /// Ein Eintrag unter „Orte“: Benutzerordner, Schreibtisch, Dokumente, Downloads, Programme, der Wiki-Ordner, Laufwerke.
    struct Ort: Identifiable, Hashable {
        var id: URL { url }
        let name: String
        let symbol: String
        let url: URL
        /// Das Kürzel im Menü Gehe zu (wie im Finder), wenn es eins hat.
        var taste: KeyboardShortcut? = nil
        var tastenText: String? = nil
    }

    enum Zustand: Equatable {
        case laedt
        case bereit
        /// macOS (Schreibtisch, Dokumente, Downloads einzeln) oder die Rechte des Ordners verweigern das Lesen.
        case ohneZugriff
        case fehlt
    }

    /// S-096: wie im Finder; ⌘1 Symbole, ⌘2 Liste (nur auf der Seite Dateien).
    enum Ansicht: String, CaseIterable, Identifiable {
        case symbole, liste, spalten, galerie
        var id: String { rawValue }
        var titel: String {
            switch self {
            case .symbole: String(localized: "Als Symbole")
            case .liste: String(localized: "Als Liste")
            case .spalten: String(localized: "Als Spalten")
            case .galerie: String(localized: "Als Galerie")
            }
        }
        var symbol: String {
            switch self {
            case .symbole: "square.grid.2x2"
            case .liste: "list.bullet"
            case .spalten: "rectangle.split.3x1"
            case .galerie: "rectangle.bottomthird.inset.filled"
            }
        }
        var taste: KeyEquivalent {
            switch self {
            case .symbole: "1"
            case .liste: "2"
            case .spalten: "3"
            case .galerie: "4"
            }
        }
    }

    /// Der Benutzerordner: der echte, im Prüflauf ein Ordner in /tmp.
    let heim: URL
    /// Der Ordner „Programme“: /Applications, im Prüflauf einer im Test-Benutzerordner.
    let programme: URL
    /// Ein Prüflauf: nichts öffnet sich wirklich (Programme, Finder, Systemeinstellungen), es wird nur gezählt.
    let testlauf: Bool
    /// S-097: was ein Prüflauf geöffnet hätte (Datei, Programm oder nil für das Standardprogramm).
    static var geoeffnetImPruefLauf: [(datei: URL, programm: URL?)] = []
    /// S-097: die Datei in der Übersicht (Quick Look); nil, wenn sie zu ist.
    var quickLook: URL?
    /// S-099: das Objekt, dessen Name gerade bearbeitet wird (Return, Neuer Ordner).
    var umbenennen: URL? {
        didSet {
            let benennt = umbenennen != nil
            if MenuState.shared.dateienBenennt != benennt { MenuState.shared.dateienBenennt = benennt }
        }
    }
    /// S-099: die Frage, ob die Endung wirklich wechseln soll.
    var endungFrage: EndungFrage?
    /// S-100: was gerade kopiert oder bewegt wird; nil, wenn nichts läuft.
    var fortschritt: Fortschritt? {
        didSet {
            let laeuft = fortschritt != nil
            if MenuState.shared.dateienUebertraegt != laeuft { MenuState.shared.dateienUebertraegt = laeuft }
        }
    }
    /// S-100: die Frage „… gibt es an diesem Ort schon“ (Ersetzen, Beide behalten, Stoppen).
    var kollisionFrage: KollisionFrage?
    @ObservationIgnored var kollisionAntwort: CheckedContinuation<Dateimanager.Kollisionsantwort, Never>?
    @ObservationIgnored var laufendeUebertragung: Uebertragungsstand?
    /// Nur im Selbsttest: jede Datei wartet so lange, damit „Abbrechen“ mitten in einer Übertragung landet.
    @ObservationIgnored var pauseJeDateiImTest: Duration?
    /// Kurze Hinweise unten im Fenster („„Fotos“ liegt im Papierkorb.“, warum etwas nicht ging).
    @ObservationIgnored var melden: (String) -> Void = { _ in }
    /// Zeigt die Seite Dateien (⌘Z einer Dateiaktion auf einer anderen Seite).
    @ObservationIgnored var zeigen: () -> Void = {}
    /// S-099: der Papierkorb des Macs; im Prüflauf ein Ordner in /tmp neben dem Test-Benutzerordner.
    @ObservationIgnored lazy var papierkorb: DateienPapierkorb = testlauf
        ? OrdnerPapierkorb(ordner: heim.deletingLastPathComponent().appending(path: heim.lastPathComponent + "-papierkorb"))
        : MacPapierkorb()

    /// S-104: was im Suchfeld steht; nicht leer heißt: die Liste zeigt Treffer statt des Ordners.
    var suchtext = "" {
        didSet {
            guard suchtext != oldValue else { return }
            if dokumentOffen { dokumentSchliessen() }
            sucheAnstossen()
        }
    }
    var suchOrt: SuchOrt = .mac
    /// S-105: ein Tag aus den Orten ist gewählt: die Liste zeigt alle Dateien mit diesem Tag.
    var tagFilter: String?
    /// S-105: zählt Tag-Änderungen, damit Info und Menüs neu lesen.
    var tagStand = 0
    /// S-106: eine CSV-Datei ist als Tabelle offen.
    var tabelle: CSVDokument? {
        didSet {
            if MenuState.shared.dateienTabelle != (tabelle != nil) { MenuState.shared.dateienTabelle = tabelle != nil }
            menueAuffrischen()
        }
    }
    /// Feintuning 13: eine Text- oder Markdown-Datei ist im Editor offen.
    var textDokument: TextDokument? {
        didSet {
            if MenuState.shared.dateienText != (textDokument != nil) { MenuState.shared.dateienText = textDokument != nil }
            MenuState.shared.dateienMarkdown = textDokument?.istMarkdown == true
            MenuState.shared.dateienVorschau = textDokument?.vorschau == true
            menueAuffrischen()
        }
    }
    /// Feintuning 13: eine PDF ist mit den PDF-Werkzeugen offen.
    var pdfDokument: PDFDokument? {
        didSet {
            if MenuState.shared.dateienPDF != (pdfDokument != nil) { MenuState.shared.dateienPDF = pdfDokument != nil }
            menueAuffrischen()
        }
    }
    /// S-105: „Neues Tag …“ ist offen für diese Objekte.
    var neuesTagFuer: [URL]?
    @ObservationIgnored var suchAufgabe: Task<Void, Never>?
    @ObservationIgnored lazy var sucher: any DateienSucher = testlauf ? OrdnerSucher(heim: heim) : SpotlightSucher()
    /// S-102: die erste Spalte der Spalten-Ansicht; die Spalten gehen von hier bis zum offenen Ordner.
    private(set) var spaltenWurzel: URL
    /// Ein anderer Ordner beendet ein offenes Umbenennen ohne Übernehmen (wie Escape).
    private(set) var ordner: URL {
        didSet {
            if oldValue != ordner, umbenennen != nil { umbenennen = nil }
            // S-104: ein anderer Ordner beendet die Suche (wie ein Klick auf einen Ort im Finder).
            if oldValue != ordner, !suchtext.isEmpty { suchtext = "" }
            if oldValue != ordner, tagFilter != nil { tagFilter = nil }
            if oldValue != ordner, dokumentOffen { dokumentSchliessen() }
            // S-102: verlässt der Ordner die Spalten, beginnen sie bei ihm neu.
            if !Dateimanager.inSichSelbst(spaltenWurzel, ziel: ordner) { spaltenWurzel = ordner }
        }
    }
    private(set) var eintraege: [Dateimanager.Eintrag] = []
    private(set) var zustand: Zustand = .laedt
    var auswahl: Set<URL> = [] { didSet { menueAuffrischen() } }
    var sortierung: [KeyPathComparator<Dateimanager.Eintrag>] = [KeyPathComparator(\.name, comparator: .localizedStandard)] {
        didSet { eintraege = sortiert(eintraege) }
    }
    var ordnerZuerst = false { didSet { eintraege = sortiert(eintraege) } }
    var ansicht: Ansicht = .liste {
        didSet {
            if MenuState.shared.dateienAnsicht != ansicht { MenuState.shared.dateienAnsicht = ansicht }
            if ansicht == .spalten, oldValue != .spalten { spaltenWurzel = ordner }
        }
    }
    /// S-096: die Kantenlänge der Symbole in Punkt (Regler unten rechts in der Symbole-Ansicht).
    var symbolGroesse: CGFloat = 64
    static let symbolGroessen: ClosedRange<CGFloat> = 32...192
    private(set) var zurueckListe: [URL] = []
    private(set) var vorListe: [URL] = []
    private(set) var laufwerke: [Ort] = []
    /// Ist die Seite schon einmal gelesen worden (der erste Besuch liest den Benutzerordner).
    private var gestartet = false
    private var ladeNummer = 0
    /// Das zuletzt angewandte Lesen (ein älteres, das ein neueres überholt hat, wartet darauf).
    private var fertigNummer = 0
    /// Was nach dem Lesen gewählt sein soll (neuer Ordner, Umbenanntes); bleibt, wenn ein neueres Lesen dazwischenkommt.
    private var ausstehend: URL?
    @ObservationIgnored private var beobachter: [NSObjectProtocol] = []

    init() {
        let umgebung = ProcessInfo.processInfo.environment
        if let test = umgebung["APP_STORE"], !test.isEmpty {
            heim = TestDaten.dateienHeim(test + "-dateien-home")
            programme = heim.appending(path: "Applications", directoryHint: .isDirectory)
            testlauf = true
        } else {
            heim = FileManager.default.homeDirectoryForCurrentUser
            programme = URL(fileURLWithPath: "/Applications", isDirectory: true)
            testlauf = false
        }
        spaltenWurzel = heim
        ordner = heim
        // S-106: ⌘Q sichert eine offene Tabelle wie das Verlassen (auch was im Feld steht).
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.dokumentSchliessen() }
        }
    }

    var kannZurueck: Bool { !zurueckListe.isEmpty || dokumentOffen }
    var kannVor: Bool { !vorListe.isEmpty }
    var kannHoch: Bool { ordner.standardizedFileURL.path != "/" }

    /// Die festen Orte wie in der Seitenleiste des Finders, dazu der Wiki-Ordner, wenn es einen gibt.
    func orte(wiki: URL?) -> [Ort] {
        var liste = [
            Ort(name: anzeigename(heim),
                symbol: "house", url: heim, taste: KeyboardShortcut("h", modifiers: [.command, .shift]), tastenText: "⇧⌘H"),
            Ort(name: String(localized: "Schreibtisch"), symbol: "menubar.dock.rectangle", url: heim.appending(path: "Desktop", directoryHint: .isDirectory),
                taste: KeyboardShortcut("d", modifiers: [.command, .shift]), tastenText: "⇧⌘D"),
            Ort(name: String(localized: "Dokumente"), symbol: "doc", url: heim.appending(path: "Documents", directoryHint: .isDirectory),
                taste: KeyboardShortcut("o", modifiers: [.command, .shift]), tastenText: "⇧⌘O"),
            Ort(name: String(localized: "Downloads"), symbol: "arrow.down.circle", url: heim.appending(path: "Downloads", directoryHint: .isDirectory),
                taste: KeyboardShortcut("l", modifiers: [.command, .option]), tastenText: "⌥⌘L"),
            Ort(name: String(localized: "Programme"), symbol: "square.grid.2x2", url: programme,
                taste: KeyboardShortcut("a", modifiers: [.command, .shift]), tastenText: "⇧⌘A"),
        ]
        if let wiki { liste.append(Ort(name: String(localized: "Wiki"), symbol: "books.vertical", url: wiki)) }
        return liste
    }

    /// Der Name eines Ordners, wie der Finder ihn zeigt („Schreibtisch“ für Desktop, „Macintosh HD“ für /).
    func anzeigename(_ url: URL) -> String {
        let pfad = url.standardizedFileURL.path
        if pfad == heim.appending(path: "Desktop").standardizedFileURL.path { return String(localized: "Schreibtisch") }
        if pfad == heim.appending(path: "Documents").standardizedFileURL.path { return String(localized: "Dokumente") }
        if pfad == programme.standardizedFileURL.path { return String(localized: "Programme") }
        // Im Prüflauf heißt der Test-Benutzerordner nicht nach seinem Ordner in /tmp.
        if testlauf, pfad == heim.standardizedFileURL.path { return String(localized: "Benutzerordner") }
        return FileManager.default.displayName(atPath: pfad)
    }

    /// Beim Öffnen der Seite: beim ersten Mal den Benutzerordner, sonst den Ordner neu lesen.
    func starten() async {
        laufwerkeLesen()
        beobachten()
        if gestartet { return await laden() }
        gestartet = true
        await laden()
    }

    /// In einen Ordner gehen (Doppelklick, Ort, Pfadleiste). Der bisherige kommt in den Verlauf für Zurück.
    func oeffnen(_ ziel: URL, auswaehlen: URL? = nil) async {
        let ziel = ziel.standardizedFileURL
        // S-105: ein Ort beendet die Anzeige eines Tags, auch wenn sein Ordner schon offen ist.
        tagFilter = nil
        guard ziel.path != ordner.standardizedFileURL.path else { return await laden(auswaehlen: auswaehlen) }
        zurueckListe.append(ordner)
        vorListe.removeAll()
        ordner = ziel
        auswahl = []
        ausstehend = nil
        await laden(auswaehlen: auswaehlen)
    }

    func zurueck() async {
        // S-106: Zurück aus der Tabelle führt in ihren Ordner.
        if dokumentOffen { return dokumentSchliessen() }
        guard let ziel = zurueckListe.popLast() else { return }
        vorListe.append(ordner)
        let vorher = ordner
        ordner = ziel
        auswahl = []
        ausstehend = nil
        await laden(auswaehlen: vorher)
    }

    func vor() async {
        guard let ziel = vorListe.popLast() else { return }
        zurueckListe.append(ordner)
        ordner = ziel
        auswahl = []
        ausstehend = nil
        await laden()
    }

    /// Übergeordneter Ordner (⌘↑): der Ordner, aus dem man kommt, bleibt gewählt.
    func hoch() async {
        if dokumentOffen { return dokumentSchliessen() }
        guard kannHoch else { return }
        await oeffnen(ordner.deletingLastPathComponent(), auswaehlen: ordner)
    }

    /// Doppelklick auf ein Objekt: in einen Ordner hinein, eine Datei mit ihrem Standardprogramm (S-097).
    func oeffnen(eintrag: Dateimanager.Eintrag) async {
        auswahl = [eintrag.url]
        await oeffnenGewaehlte()
    }

    /// Liest den Ordner im Hintergrund. Was gewählt war und noch da ist, bleibt gewählt (oder `auswaehlen`).
    func laden(auswaehlen: URL? = nil) async {
        if let auswaehlen { ausstehend = auswaehlen }
        ladeNummer += 1
        let nummer = ladeNummer
        let ziel = ordner
        if eintraege.isEmpty || zustand != .bereit { zustand = .laedt }
        let ergebnis: Result<[Dateimanager.Eintrag], Error>
        if let tag = tagFilter {
            ergebnis = .success(await tagergebnis(tag))
        } else if suchAktiv {
            ergebnis = .success(await suchergebnis())
        } else {
            ergebnis = await Task.detached { Result { try Dateimanager.lesen(ziel) } }.value
        }
        guard nummer == ladeNummer else {
            // Ein neueres Lesen läuft (etwa beim Öffnen der Seite): darauf warten, damit der Aufrufer den neuesten Stand sieht.
            for _ in 0..<500 where fertigNummer < ladeNummer { try? await Task.sleep(for: .milliseconds(10)) }
            return
        }
        fertigNummer = nummer
        guard ziel == ordner else { return }
        switch ergebnis {
        case .success(let liste):
            eintraege = sortiert(liste)
            zustand = .bereit
            let da = Set(liste.map(\.url))
            if let gewollt = ausstehend {
                let url = eintragURL(gewollt)
                auswahl = da.contains(url) ? [url] : []
            } else {
                auswahl = auswahl.intersection(da)
            }
        case .failure(let fehler):
            eintraege = []
            auswahl = []
            zustand = Dateimanager.ohneZugriff(fehler) ? .ohneZugriff : .fehlt
        }
        ausstehend = nil
        menueAuffrischen()
    }

    /// Die URL so, wie `lesen` sie für ein Objekt liefert (für die Auswahl).
    private func eintragURL(_ url: URL) -> URL {
        eintraege.first { $0.url.standardizedFileURL == url.standardizedFileURL }?.url ?? url
    }

    func sortiert(_ liste: [Dateimanager.Eintrag]) -> [Dateimanager.Eintrag] {
        let erste = sortierung.first
        let spalte: Dateimanager.Spalte = switch erste?.keyPath {
        case \Dateimanager.Eintrag.geaendert: .geaendert
        case \Dateimanager.Eintrag.sortGroesse: .groesse
        case \Dateimanager.Eintrag.art: .art
        default: .name
        }
        return Dateimanager.sortiert(liste, nach: spalte, aufsteigend: erste?.order != .reverse, ordnerZuerst: ordnerZuerst)
    }

    /// Die eingehängten Laufwerke (auch Netzlaufwerke) wie unter „Orte“ im Finder. Im Prüflauf keine.
    func laufwerkeLesen() {
        guard !testlauf else { return laufwerke = [] }
        let schluessel: [URLResourceKey] = [.volumeLocalizedNameKey, .volumeIsLocalKey, .volumeIsBrowsableKey, .volumeIsRootFileSystemKey,
                                            .volumeIsRemovableKey, .volumeIsEjectableKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: schluessel, options: [.skipHiddenVolumes]) ?? []
        laufwerke = urls.compactMap { url in
            let werte = try? url.resourceValues(forKeys: Set(schluessel))
            guard werte?.volumeIsBrowsable != false else { return nil }
            let symbol = werte?.volumeIsRootFileSystem == true ? "internaldrive"
                : werte?.volumeIsLocal == false ? "network"
                : (werte?.volumeIsEjectable == true || werte?.volumeIsRemovable == true) ? "externaldrive" : "internaldrive"
            return Ort(name: werte?.volumeLocalizedName ?? url.lastPathComponent, symbol: symbol, url: url)
        }
    }

    /// Ein Laufwerk kommt dazu oder geht: die Liste der Orte auffrischen; war der Ordner darauf, Hinweis „fehlt“.
    private func beobachten() {
        guard beobachter.isEmpty, !testlauf else { return }
        let mitte = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            beobachter.append(mitte.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.laufwerkeLesen()
                    Task { await self?.laden() }
                }
            })
        }
    }

    /// „Systemeinstellungen öffnen“: Datenschutz & Sicherheit > Dateien und Ordner. Prüfläufe öffnen nichts.
    static let einstellungenURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!
    private(set) static var einstellungenImPruefLauf = 0
    func einstellungenOeffnen() {
        if testlauf { Self.einstellungenImPruefLauf += 1 } else { NSWorkspace.shared.open(Self.einstellungenURL) }
    }

    /// Das Menü (Gehe zu) kennt, was gerade geht.
    func menueAuffrischen() {
        let menu = MenuState.shared
        if menu.dateienKannZurueck != kannZurueck { menu.dateienKannZurueck = kannZurueck }
        if menu.dateienKannVor != kannVor { menu.dateienKannVor = kannVor }
        if menu.dateienKannHoch != kannHoch { menu.dateienKannHoch = kannHoch }
        let einer = auswahl.count == 1
        if menu.dateienEinerGewaehlt != einer { menu.dateienEinerGewaehlt = einer }
        let etwas = !auswahl.isEmpty
        if menu.dateienGewaehlt != etwas { menu.dateienGewaehlt = etwas }
        // Feintuning 13: Ablage > Exportieren als PDF / HTML gilt dem offenen Dokument oder der einen gewählten Datei.
        let art = exportQuelle.map { Dokumentart(endung: $0.pathExtension) }
        if menu.dateienAlsPDF != (art?.alsPDF == true) { menu.dateienAlsPDF = art?.alsPDF == true }
        if menu.dateienAlsHTML != (art?.alsHTML == true) { menu.dateienAlsHTML = art?.alsHTML == true }
    }
}
