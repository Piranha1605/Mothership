import AppKit
import Observation
import SwiftUI
import TagwerkKit

/// S-066: „Wiki-Ordner wählen …“: ein Name, ein Kürzel, für Menü, Knöpfe und Prüfungen.
enum WikiOrdnerBefehl {
    static var titel: String { String(localized: "Wiki-Ordner wählen …") }
    static let taste: KeyEquivalent = "w"
    static let tasten: EventModifiers = [.command, .option, .shift]
    static let kuerzelText = "⌥⇧⌘W"
}

/// S-067: die gewählte Seite: Titel, Text ohne Kopfzeile (nil: nicht lesbar), Blöcke.
struct WikiSeitenInhalt {
    let titel: String
    let text: String?
    let bloecke: [MarkdownBlock]
    /// S-068: Angaben aus der Kopfzeile (nil: die Seite hat keine), ihr Thema und die Seiten, die hierher zeigen.
    var kopf: WikiKopf?
    var thema: WikiThema?
    var backlinks: [WikiEintrag] = []
}

/// S-067: Gehe zu > Zurück und Vor. Nicht ⌘[ und ⌘]: auf deutschen Tastaturen macht macOS daraus Ö und Ä.
enum WikiVerlaufBefehl {
    static let zurueckTaste: KeyEquivalent = "z"
    static let vorTaste: KeyEquivalent = "v"
    static let tasten: EventModifiers = [.command, .control]
    static let zurueckText = "⌃⌘Z"
    static let vorText = "⌃⌘V"
}

/// S-066: der Wiki-Ordner der Person, sein Zustand und die Liste der Seite Wiki.
/// Mothership arbeitet direkt mit den Dateien dort und macht keine Kopie.
@Observable
final class WikiModell {
    enum Zustand: Equatable {
        /// Noch kein Ordner gewählt; `vorschlag` nennt ein gefundenes Wiki im Benutzerordner.
        case keinOrdner
        case laedt
        case bereit
        /// Der gewählte Ordner ist weg (umbenannt, gelöscht, Platte ab).
        case fehlt
        /// Der gewählte Ordner ist da, lässt sich aber nicht lesen.
        case nichtLesbar
        /// Ohne bisheriges Wiki: der eben gewählte Ordner hat keinen Wiki-Aufbau; nichts wurde angelegt.
        case keinWiki
    }

    private(set) var ordner: URL? {
        didSet {
            if ordner != oldValue {
                lesezeichenLaden()
                // S-089: die Funde gehören zum alten Wiki.
                pruefung = nil
                pruefNummer += 1
                // S-090: was gerade eingearbeitet wird, gehört auch zum alten.
                eingangAufgabe?.cancel()
                eingangAufgabe = nil
                eingangInArbeit = nil
                eingangFehler = [:]
                eingangLiegenLaden()
                // Vorschläge gehören zum alten Wiki: nichts davon darf in den neuen Ordner geschrieben werden.
                if nebenansicht != nil { nebenansicht = nil }
                vorschlaege = []
                vorschlagJetzt = [:]
                vorschlagAbgewaehlt = []
                // S-091: auch die Prüfung mit KI.
                kiPruefungAufgabe?.cancel()
                kiPruefungEnde()
                kiPruefungFehler = nil
                kiPruefungNichts = false
            }
        }
    }
    /// S-077: angeheftete Seiten (Pfade) in ihrer Reihenfolge.
    var lesezeichen: [String] = []
    @ObservationIgnored var lesezeichenBereinigt = false
    /// S-078: der Graph des Wikis (eigener Zustand, damit das Zeichnen der Seite nicht mitläuft).
    @ObservationIgnored let graph = WikiGraphZustand()
    /// S-082: die Dateien im Wiki-Ordner (außerhalb von `wiki/`) in der Suche.
    @ObservationIgnored let dateien = DateiSuche()
    /// S-083: die Wiki-Seiten in Spotlight.
    @ObservationIgnored let spotlight = WikiSpotlight()
    @ObservationIgnored var suchCache: [WikiSuchseite]?
    /// S-093: die ähnlichen Seiten der gewählten Seite; der Index dazu und welcher Stand des Wikis ihn rechnete.
    var aehnliche: [String] = []
    /// Zu welcher Seite `aehnliche` gehört (bis die neue Liste da ist, zeigt Info keine fremde).
    var aehnlichFuer: String?
    var aehnlichStand = 0
    @ObservationIgnored var aehnlichIndex: Wikiaehnlich.Index?
    @ObservationIgnored var aehnlichIndexStand = -1
    /// S-080: das Fenster „Mit Seite zusammenführen“ ist offen.
    var zusammenfuehrenOffen = false
    /// S-079: das Fenster „Versionen“ ist offen.
    var versionenOffen = false
    @ObservationIgnored var versionenAufgeraeumt: (ordner: URL, um: Date)?
    /// S-088: die offenen Vorschläge (aus Motherships Datenordner), der neueste zuerst.
    var vorschlaege: [Wikivorschlag] = [] { didSet { menueSpiegeln() } }
    /// S-088 und S-089: rechts statt einer Seite die Vorschläge oder die Prüfung.
    var nebenansicht: WikiNebenansicht? { didSet { menueSpiegeln() } }
    /// S-088: im gezeigten Vorschlag abgewählte Änderungen (Pfade).
    var vorschlagAbgewaehlt: Set<String> = []
    /// S-088: wie die betroffenen Dateien des gezeigten Vorschlags jetzt auf der Platte stehen (fehlt: gibt es nicht).
    var vorschlagJetzt: [String: String] = [:]
    /// S-089: das Ergebnis der letzten Prüfung (nil: noch nicht geprüft) und ob gerade geprüft wird.
    var pruefung: Wikipruefung.Ergebnis?
    var pruefungLaeuft = false
    /// S-089: zählt die Prüfläufe; nur das Ergebnis des neuesten zählt. Kam während eines Laufs eine Änderung, läuft danach
    /// noch einer.
    @ObservationIgnored var pruefNummer = 0
    @ObservationIgnored var pruefenNochmal = false
    /// S-089: das Wiki ließ sich zum Prüfen nicht lesen.
    var pruefungFehlgeschlagen = false
    /// S-090: die Quelle, die die KI gerade einarbeitet, was beim Einarbeiten schiefging (je Quelle), und was die Person
    /// liegen lässt („Nicht verarbeiten“).
    var eingangInArbeit: String?
    var eingangFehler: [String: String] = [:]
    var eingangLiegen: Set<String> = []
    @ObservationIgnored var eingangAufgabe: Task<Void, Never>?
    /// S-090: ein frischer Anbieter für die Aufgabe „Wiki“ (nil: keine KI bereit). Setzt das AppModel.
    @ObservationIgnored var kiFuerWiki: (@MainActor () -> KIAnbieter?)?
    /// S-091: die Prüfung mit KI (läuft, welches Häppchen, was schiefging, ob sie nichts fand).
    var kiPruefungLaeuft = false
    var kiPruefungTeil: (Int, Int)?
    var kiPruefungFehler: String?
    var kiPruefungNichts = false
    @ObservationIgnored var kiPruefungAufgabe: Task<Void, Never>?
    /// S-090: neue Quellen von selbst einarbeiten (im Prüflauf aus, außer ein Test schaltet es an).
    @ObservationIgnored var eingangVonSelbst = !Store.isOverridden
    private(set) var zustand: Zustand = .keinOrdner {
        // S-074: „Schnell öffnen“ im Menü geht nur mit einem gelesenen Wiki.
        didSet { MenuState.shared.wikiBereit = zustand == .bereit }
    }
    private(set) var vorschlag: URL?
    var wiki: Wiki? {
        didSet {
            // Titel aller Seiten, unabhängig vom Filter (für Links, Backlinks, Info); ohne Wiki keine.
            alleGruppen = wiki.map { Wikiliste.gruppen($0) } ?? []
            MenuState.shared.wikiThemen = wiki?.themen ?? []
            alleEintraege = Dictionary(alleGruppen.flatMap(\.eintraege).map { ($0.pfad, $0) }, uniquingKeysWith: { a, _ in a })
            // S-081: die Seiten für die Suche beim nächsten Suchen neu.
            suchCache = nil
            // S-093: die ähnlichen Seiten rechnen nach jeder Änderung neu.
            aehnlichStand += 1
            // S-083: Spotlight folgt (kurz danach, mit denselben vereinfachten Seiten).
            spotlightNachfuehren()
            // S-085: die neuen Quellen im Eingang (Rohdateien, die noch keine Seite nennt).
            eingangNeu()
            // S-076: die Tags für den Abschnitt „Tags“ der Liste.
            let neu = wiki.map { Wikitags.alle($0) } ?? []
            if neu != tags { tags = neu }
            // Nach Sichern, Umbenennen, Löschen: die (gefilterte) Liste folgt sofort.
            gruppenNeu()
        }
    }
    /// S-083: Spotlight bekommt die Seiten des gelesenen Wikis (ohne Wiki keine: die Einträge fallen weg).
    func spotlightNachfuehren() {
        spotlight.nachfuehren(ordner: wiki == nil ? nil : ordner) { [weak self] in
            (self?.wiki, self?.alleEintraege.mapValues(\.titel) ?? [:])
        }
    }

    /// S-076: alle Tags des Wikis (ohne Thema-Tags) und das Tag, nach dem die Liste gerade filtert.
    private(set) var tags: [WikiTag] = []
    var tagFilter: String? {
        didSet { if tagFilter != oldValue { gruppenNeu() } }
    }
    /// S-068: je Seite die Seiten, die auf sie verlinken; einmal beim Laden im Hintergrund berechnet.
    @ObservationIgnored var backlinkVerzeichnis: [String: [String]] = [:]
    @ObservationIgnored private var alleGruppen: [WikiGruppe] = []
    @ObservationIgnored var alleEintraege: [String: WikiEintrag] = [:]
    /// S-070: beobachtet den Wiki-Ordner; was Claude Code, Syncthing oder neXt ändern, steht gleich in Liste, Seite, Info.
    @ObservationIgnored var wache: WikiWache?
    @ObservationIgnored var wacheOrdner: URL?
    /// Was Mothership selbst geschrieben hat (Pfad → Text und Zeit): löst drei Sekunden lang kein Neuladen aus (macOS meldet
    /// ein Sichern als mehrere Ereignisse); danach ist jede Änderung fremd, auch zurück zum selben Text.
    @ObservationIgnored var eigeneSchreibungen: [String: (text: String, um: Date)] = [:]
    /// Wie oft Änderungen von außen ein Neuladen ausgelöst haben (für den Selbsttest).
    @ObservationIgnored var vonAussenGeladen = 0
    /// Die Pfade, die zuletzt als fremd galten (für die Meldung des Selbsttests).
    @ObservationIgnored var zuletztFremd: [String] = []
    @ObservationIgnored var neuladenAufgabe: Task<Void, Never>?
    /// Im Prüflauf: welche Dateien Mothership geöffnet hätte (es öffnet dann nichts).
    private(set) static var geoeffnetImPruefLauf: [String] = []
    /// Im Prüflauf: welche fremden Fassungen in den Papierkorb gekommen wären.
    static var papierkorbImPruefLauf: [String] = []
    private(set) var gruppen: [WikiGruppe] = []
    /// S-085: Rohdateien im Eingang, die noch keine Wiki-Seite nennt.
    private(set) var neueQuellen: [String] = [] {
        didSet { menueSpiegeln() }
    }
    /// S-085: die Titel der neuen Quellen, einmal je gelesenem Wiki (nicht bei jedem Zeichnen der Liste).
    @ObservationIgnored private(set) var neueQuellenTitel: [String: String] = [:]
    /// S-085: im Prüflauf die Quellen, die im passenden Programm geöffnet worden wären.
    static var quellenGeoeffnetImPruefLauf: [String] = []
    /// Zuletzt gewählter Ordner ohne Wiki; das bisherige Wiki bleibt dann stehen. Ein guter Ordner nimmt ihn weg.
    private(set) var fehlgriff: URL?
    /// Das Feld „Seiten filtern“ über der Liste.
    var filter = "" {
        didSet { gruppenNeu() }
    }
    /// Feintuning 15: zugeklappte Abschnitte der Liste: der Ordner eines Themas oder „#vorschlaege“, „#eingang“,
    /// „#lesezeichen“, „#tags“. Bleibt nach einem Neustart; beim Filtern ist alles offen.
    var zugeklappt: Set<String> = Set((Preferences.json(.wikiZugeklappt) as [String]?) ?? []) {
        didSet { Preferences.saveJSON(zugeklappt.sorted(), for: .wikiZugeklappt) }
    }
    /// Ob ein Abschnitt der Liste offen ist: beim Filtern immer, sonst wenn er nicht zugeklappt ist.
    func istOffen(_ abschnitt: String) -> Bool {
        !filter.isEmpty || tagFilter != nil || !zugeklappt.contains(abschnitt)
    }
    /// Die gewählte Seite (Pfad relativ zum Wiki-Ordner). Jeder Wechsel kommt in den Verlauf für Zurück und Vor (S-067).
    var gewaehlt: String? {
        willSet {
            // Eine andere Seite: was im Editor steht, erst sichern.
            if bearbeitet, newValue != gewaehlt { bearbeitenBeenden() }
        }
        didSet {
            // Ließ sich der Editor nicht schließen (Rückfrage, Fehler), bleibt seine Seite gewählt.
            if bearbeitet, let pfad = bearbeitungsPfad, gewaehlt != pfad {
                imVerlauf = true
                gewaehlt = pfad
                imVerlauf = false
                return
            }
            verlaufMerken(vorher: oldValue)
            // S-088: eine Seite wählen zeigt die Seite (nicht mehr die Vorschläge oder die Prüfung).
            if !imVerlauf { nebenansicht = nil }
            if let gewaehlt, gewaehlt != oldValue {
                zuletztGeoeffnet = Array(([gewaehlt] + zuletztGeoeffnet.filter { $0 != gewaehlt }).prefix(10))
            }
            if gewaehlt != oldValue { seiteNeu() }
            // Feintuning 15: eine Seite in einem zugeklappten Thema (Schnell öffnen, Link, Suche) klappt es auf.
            if let gewaehlt, let gruppe = gruppen.first(where: { $0.eintraege.contains { $0.pfad == gewaehlt } }),
               zugeklappt.contains(gruppe.id) {
                zugeklappt.remove(gruppe.id)
            }
            menueSpiegeln()
        }
    }
    /// Die gewählte Seite, einmal gelesen und in Blöcke zerlegt (nicht bei jedem Zeichnen neu).
    private(set) var gewaehlteSeite: WikiSeitenInhalt? {
        didSet { zaehlenNeu() }
    }
    /// S-075: Gliederung und Wörter der gewählten Seite; beim Tippen 0,3 Sekunden nach der letzten Taste neu.
    private(set) var gliederung: [Gliederungspunkt] = []
    private(set) var textmenge = Textmenge(woerter: 0, zeichen: 0)
    @ObservationIgnored private var zaehlAufgabe: Task<Void, Never>?
    /// Links der gewählten Seite: einmal je Seite aufgelöst.
    @ObservationIgnored private var zielSpeicher: [String: String?] = [:]
    /// Bilder des Wikis, einmal geladen.
    @ObservationIgnored private(set) var bildSpeicher: [String: NSImage] = [:]
    /// S-067: Seiten für Zurück und Vor, wie im Finder.
    private(set) var zurueckListe: [String] = []
    private(set) var vorListe: [String] = []
    @ObservationIgnored var imVerlauf = false
    /// S-067: ein Klick auf einen toten Link: die Seite gibt es noch nicht (Name aus dem Link).
    var toterLink: String?
    /// S-067: ein Link mit Abschnitt (`[[seite#Abschnitt]]`): zu dieser Überschrift springen, sobald die Seite steht.
    var sprungziel: String?
    /// S-075: Klick in der Gliederung: beim Lesen zu diesem Block, beim Bearbeiten zu dieser Zeile.
    var sprungBlock: Int?
    var sprungZeile: Int?
    /// Wo Mothership nach einem Wiki sucht, das es vorschlägt (im Prüflauf ein Ordner in /tmp).
    let benutzerordner: URL
    /// Zählt Lesen und Suchen; nur das jüngste darf den Zustand setzen.
    @ObservationIgnored private var ladeNummer = 0

    init(benutzerordner: URL = WikiModell.benutzerordner, gespeichert: URL? = WikiModell.gespeichert) {
        self.benutzerordner = benutzerordner
        self.ordner = gespeichert
        // S-077: in `init` laufen keine Beobachter (didSet): die Lesezeichen des gespeicherten Ordners hier laden.
        lesezeichenLaden()
        spotlight.naechstes = { [weak self] in self?.spotlightNachfuehren() }
        // S-069: ⌘Q mit ungesichertem Text: sichern oder eine Rettungskopie anlegen.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.vorDemBeenden() }
        }
    }

    /// Im Prüflauf ein eigener Benutzerordner in /tmp mit dem Test-Wiki „neXt“ (einmal je Lauf angelegt); sonst der echte.
    static let benutzerordner: URL = {
        if let test = ProcessInfo.processInfo.environment["APP_STORE"], !test.isEmpty {
            return TestDaten.wikiBenutzerordner(test + "-home")
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }()

    static var gespeichert: URL? {
        Preferences.string(.wikiOrdner).map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    /// Beim Start und beim Öffnen der Seite: das Wiki lesen oder, ohne Ordner, eins vorschlagen.
    func starten() async {
        guard ordner == nil else { return await laden() }
        ladeNummer += 1
        let nummer = ladeNummer
        let heim = benutzerordner
        let gefunden = await Task.detached { Wikiordner.vorschlag(in: heim) }.value
        // Hat die Person inzwischen einen Ordner gewählt, gilt ihre Wahl.
        guard nummer == ladeNummer, ordner == nil else { return }
        vorschlag = gefunden
        if zustand != .keinWiki { zustand = .keinOrdner }
    }

    /// Nimmt einen Ordner als Wiki-Ordner, wenn er einer ist. Sonst bleibt ein bisheriges Wiki stehen, und `fehlgriff`
    /// nennt den Ordner; ohne bisheriges Wiki zeigt die Seite „In diesem Ordner ist kein Wiki“.
    func waehlen(_ neu: URL) async {
        guard Wikiordner.istWiki(neu) else {
            fehlgriff = neu
            if ordner == nil { zustand = .keinWiki }
            return
        }
        // Erst den Editor schließen; geht das nicht, bleibt der bisherige Ordner.
        bearbeitenBeenden()
        guard !bearbeitet else { return }
        fehlgriff = nil
        ordner = neu
        verlaufLeeren()
        filter = ""
        tagFilter = nil
        Preferences.save(neu.path(percentEncoded: false), for: .wikiOrdner)
        await laden()
    }

    /// Liest den Wiki-Ordner neu (im Hintergrund: ein großes Wiki hält das Fenster nicht an).
    func laden() async {
        guard let ordner else {
            dateien.starten(ordner: nil)
            return await starten()
        }
        ladeNummer += 1
        let nummer = ladeNummer
        if wiki == nil { zustand = .laedt }
        let (gelesen, neuerZustand, verzeichnis): (Wiki?, Zustand, [String: [String]]) = await Task.detached {
            guard FileManager.default.fileExists(atPath: ordner.path) else { return (nil, .fehlt, [:]) }
            guard Wikiordner.istWiki(ordner), let wiki = try? Wiki.lesen(ordner: ordner) else { return (nil, .nichtLesbar, [:]) }
            return (wiki, .bereit, wiki.backlinkVerzeichnis())
        }.value
        guard nummer == ladeNummer, ordner == self.ordner else { return }
        wacheStarten(neuerZustand == .bereit ? ordner : nil)
        dateien.starten(ordner: neuerZustand == .bereit ? ordner : nil)
        backlinkVerzeichnis = verzeichnis
        wiki = gelesen
        zustand = neuerZustand
        // Ist die gewählte Seite weg, ist sie nicht mehr gewählt (ohne Eintrag im Verlauf); ist sie nur nicht lesbar,
        // bleibt sie gewählt und sagt es.
        // Ist eine Seite weg, verschwindet sie aus dem Verlauf; ist es die gewählte, bleibt sie gewählt und die Mitte sagt
        // „Diese Seite wurde gelöscht.“ (S-070).
        if let gelesen {
            zurueckListe.removeAll { !gelesen.dateien.contains($0) }
            vorListe.removeAll { !gelesen.dateien.contains($0) }
            menueSpiegeln()
        }
        gruppenNeu()
        // S-077: nach dem ersten Lesen des Ordners fallen Lesezeichen weg, deren Seite es nicht mehr gibt.
        if gelesen != nil { lesezeichenBereinigen(); versionenAufraeumen(); vorschlaegeLaden() }
        // S-089: einmal geprüft, bleibt die Prüfung aktuell (auch bei Änderungen von außen).
        if gelesen != nil, pruefung != nil { Task { await pruefen() } }
        // S-090: Neues im Eingang von selbst einarbeiten.
        if gelesen != nil { eingangWeiter() }
        bildSpeicher.removeAll()
        seiteNeu()
    }

    /// S-074: „Schnell öffnen“ ist offen; die zuletzt geöffneten Seiten (neueste zuerst, höchstens zehn).
    var schnellOeffnenOffen = false
    private(set) var zuletztGeoeffnet: [String] = []

    /// S-073: das Fenster „Seite umbenennen“ und die Rückfrage vor dem Löschen.
    var umbenennenOffen = false
    var loeschenFrage = false

    // Bearbeiten (S-069) und Neue Seite (S-071): die gespeicherten Werte; die Funktionen stehen in
    // WikiModell+Bearbeiten.swift und WikiModell+NeueSeite.swift.

    /// Die Seite steht im Editor.
    var bearbeitet = false {
        didSet { menueSpiegeln(); zaehlenNeu() }
    }
    /// Die Datei, die der Editor bearbeitet: beim Beginnen festgelegt, unabhängig von Auswahl und Wiki-Ordner danach.
    @ObservationIgnored var bearbeitungsDatei: URL?
    @ObservationIgnored var bearbeitungsPfad: String?
    /// Der Text im Editor (ohne Kopfzeile).
    var entwurf = "" {
        didSet {
            zaehlAufgabe?.cancel()
            zaehlAufgabe = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                self?.zaehlenNeu()
            }
        }
    }
    /// Der Dateitext, den Mothership zuletzt gelesen oder geschrieben hat: steht etwas anderes auf der Platte, hat ihn
    /// jemand anderes geändert.
    @ObservationIgnored var bekannt = ""
    @ObservationIgnored var ungesichert = false
    @ObservationIgnored var sichernAufgabe: Task<Void, Never>?
    /// Wann zuletzt gesichert wurde („Gesichert“ unten, ein paar Sekunden lang).
    var gesichertUm: Date?
    /// Sichern ging nicht (gesperrt, Platte voll): der Text bleibt im Editor, unten steht warum.
    var schreibfehler: String?
    /// Eine fremde Fassung oder eine gelöschte Datei, während geschrieben wird: Rückfrage.
    var konflikt: Konflikt?
    /// Zählt hoch, wenn der Editor seinen Text von außen neu bekommen muss (andere Fassung übernommen).
    var editorNeu = 0


    /// Das Fenster „Neue Wiki-Seite“ ist offen.
    var neueSeite: NeueSeite?
    /// Warum ⌘Z das Anlegen nicht zurücknahm (für den Hinweis unten).
    var zuruecknehmenHinweis: String?

    // MARK: Lesen (S-067)

    private func verlaufMerken(vorher: String?) {
        toterLink = nil
        defer { menueSpiegeln() }
        // Eine gelöschte Seite kommt nicht in den Verlauf.
        guard !imVerlauf, let vorher, vorher != gewaehlt, wiki?.dateien.contains(vorher) != false else { return }
        zurueckListe.append(vorher)
        vorListe.removeAll()
    }

    /// Menüs beobachten das Modell nicht: Zurück und Vor im Menü Gehe zu lesen diesen Spiegel.
    private func menueSpiegeln() {
        lesezeichenSpiegeln()
        MenuState.shared.wikiKannZurueck = !zurueckListe.isEmpty && !bearbeitet
        MenuState.shared.wikiKannVor = !vorListe.isEmpty && !bearbeitet
        MenuState.shared.wikiBearbeitet = bearbeitet
        MenuState.shared.wikiKannBearbeiten = bearbeitet || darfBearbeiten
        MenuState.shared.wikiKannVersionen = darfVersionen
        MenuState.shared.wikiDarfPflegen = darfPflegen
        MenuState.shared.wikiNeueQuelle = gewaehlteIstNeueQuelle && !bearbeitet
        MenuState.shared.wikiProjekt = projektOrdner != nil
        MenuState.shared.wikiVorschlagOffen = gezeigterVorschlag != nil && !bearbeitet
    }

    /// Liest die gewählte Seite neu in Blöcke und vergisst die aufgelösten Links.
    private func seiteNeu() {
        zielSpeicher.removeAll()
        guard let gewaehlt, wiki?.dateien.contains(gewaehlt) == true else { gewaehlteSeite = nil; return }
        guard let wiki else { gewaehlteSeite = nil; return }
        // Thema und Backlinks gelten auch für eine Seite, die sich nicht lesen lässt.
        let teile = gewaehlt.split(separator: "/")
        let thema = teile.count >= 3 && teile[0] == "wiki" ? wiki.themen.first { $0.ordner == teile[1] } : nil
        let backlinks = (backlinkVerzeichnis[gewaehlt] ?? []).map {
            WikiEintrag(pfad: $0, titel: titel(von: $0) ?? ($0 as NSString).lastPathComponent)
        }
        guard let text = wiki.texte[gewaehlt] else {
            gewaehlteSeite = WikiSeitenInhalt(titel: (gewaehlt as NSString).lastPathComponent, text: nil, bloecke: [],
                                             thema: thema, backlinks: backlinks)
            return
        }
        let kopf = Kopfzeile.lesen(text)
        let seitenTitel = titel(von: gewaehlt) ?? kopf?.titel ?? (gewaehlt as NSString).lastPathComponent
        let ohne = Kopfzeile.ohneKopf(text)
        gewaehlteSeite = WikiSeitenInhalt(titel: seitenTitel, text: ohne, bloecke: Markdown.bloecke(ohne), kopf: kopf, thema: thema,
                                         backlinks: backlinks)
    }

    private func verlaufLeeren() {
        imVerlauf = true
        gewaehlt = nil
        imVerlauf = false
        zurueckListe.removeAll()
        vorListe.removeAll()
        menueSpiegeln()
    }

    var kannZurueck: Bool { !zurueckListe.isEmpty }
    var kannVor: Bool { !vorListe.isEmpty }

    func zurueck() {
        guard let ziel = zurueckListe.popLast() else { return }
        // Eine gelöschte Seite kommt nicht in den Verlauf.
        if let gewaehlt, !gewaehlteGeloescht { vorListe.append(gewaehlt) }
        imVerlauf = true
        gewaehlt = ziel
        imVerlauf = false
        menueSpiegeln()
    }

    func vor() {
        guard let ziel = vorListe.popLast() else { return }
        if let gewaehlt, !gewaehlteGeloescht { zurueckListe.append(gewaehlt) }
        imVerlauf = true
        gewaehlt = ziel
        imVerlauf = false
        menueSpiegeln()
    }

    /// Wohin ein Wikilink der gewählten Seite zeigt; nil bei einem toten Link.
    func ziel(von link: String) -> String? {
        if let schon = zielSpeicher[link] { return schon }
        guard let wiki else { return nil }
        let ziel = link.isEmpty ? gewaehlt : Verlinkung.aufloesen(link, von: gewaehlt ?? "", dateien: wiki.dateien)
        zielSpeicher[link] = ziel
        return ziel
    }

    /// S-074: Treffer für „Schnell öffnen“.
    func schnellTreffer(_ eingabe: String) -> [WikiEintrag] {
        // Die offene Seite steht nicht vorn: Return soll woandershin führen.
        Schnelloeffnen.treffer(eingabe, seiten: Array(alleEintraege.values), zuletzt: zuletztGeoeffnet.filter { $0 != gewaehlt },
                               hoechstens: 12)
    }

    /// S-075: Gliederung, Wörter und Zeichen neu, aus dem Text ohne Kopfzeile (beim Bearbeiten aus dem Entwurf).
    /// Gesetzt wird nur, was sich geändert hat, damit Info und Leiste nicht bei jedem Tastendruck neu zeichnen.
    func zaehlenNeu() {
        let text = bearbeitet ? entwurf : gewaehlteSeite?.text ?? ""
        let punkte = Gliederung.punkte(text, mitKopf: false)
        let menge = Textmenge.zaehlen(text, mitKopf: false)
        if punkte != gliederung { gliederung = punkte }
        if menge != textmenge { textmenge = menge }
    }

    /// S-075: zu einer Überschrift der Gliederung springen.
    func springen(zu punkt: Gliederungspunkt) {
        if bearbeitet { sprungZeile = punkt.zeile } else { sprungBlock = punkt.block }
    }

    /// S-074: eine Seite aus „Schnell öffnen“ zeigen; schließt das Fenster.
    func schnellOeffnen(_ eintrag: WikiEintrag) {
        schnellOeffnenOffen = false
        gewaehlt = eintrag.pfad
    }

    /// Titel einer Seite aus der Liste (für Links ohne eigenen Text).
    func titel(von pfad: String) -> String? {
        alleEintraege[pfad]?.titel
    }

    /// Ein Bild des Wikis, einmal von der Platte geladen; nil, wenn es fehlt.
    func bild(_ pfad: String) -> NSImage? {
        if let schon = bildSpeicher[pfad] { return schon }
        guard let url = adresse(pfad), let bild = NSImage(contentsOf: url) else { return nil }
        bildSpeicher[pfad] = bild
        return bild
    }

    /// Ein Klick auf einen Wikilink: die Zielseite öffnen (und zum Abschnitt springen) oder sagen, dass es sie nicht gibt.
    func linkOeffnen(_ link: String, abschnitt: String? = nil) {
        guard let ziel = ziel(von: link) else {
            toterLink = link
            return
        }
        // Ein Link auf eine Datei (Bild, PDF) öffnet sie im passenden Programm.
        guard ziel.hasSuffix(".md") else { return dateiOeffnen(ziel) }
        sprungziel = abschnitt
        if ziel != gewaehlt { gewaehlt = ziel }
    }

    /// S-068: eine Quelle aus der Kopfzeile öffnen: Wikilink als Seite, Adresse im Browser, Markdown-Datei im Wiki,
    /// andere Dateien im passenden Programm.
    func quelleOeffnen(_ quelle: WikiQuelle) {
        switch quelle {
        case .wikilink(let ziel): linkOeffnen(ziel)
        case .adresse(let url): Webseite.oeffnen(url)
        case .pfad(let pfad):
            if pfad.hasSuffix(".md"), wiki?.texte[pfad] != nil { gewaehlt = pfad } else { dateiOeffnen(pfad) }
        case .text: break
        }
    }

    /// Öffnet eine Datei des Wikis im passenden Programm, aber nur Dokumente aus dem Wiki (`Wikidatei.darfOeffnen`):
    /// ein Programm oder Skript zeigt der Finder nur, ausgeführt wird nie etwas. Prüfläufe öffnen nichts und merken es sich.
    func dateiOeffnen(_ pfad: String) {
        guard let url = adresse(pfad), wiki?.dateien.contains(pfad) == true else { return }
        guard Wikidatei.darfOeffnen(pfad, dateien: wiki?.dateien ?? []) else {
            if !Store.isOverridden { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            return
        }
        if Store.isOverridden { Self.geoeffnetImPruefLauf.append(pfad) } else { NSWorkspace.shared.open(url) }
    }

    /// Ob eine Datei im Wiki liegt (für Quellen, die auf eine fehlende Datei zeigen).
    func gibtEs(_ pfad: String) -> Bool { wiki?.dateien.contains(pfad) == true }

    /// Eine Datei des Wikis (etwa ein Bild aus `raw/assets`) als Adresse auf der Platte.
    func adresse(_ pfad: String) -> URL? { ordner?.appendingPathComponent(pfad) }

    /// Eine Datei des Wikis im Finder (etwa eine Konfliktfassung von Syncthing).
    func dateiImFinderZeigen(_ pfad: String) {
        guard let url = adresse(pfad), !Store.isOverridden else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Die gewählte Seite im Finder (Seite „lässt sich nicht öffnen“).
    func seiteImFinderZeigen() {
        guard let gewaehlt, let url = adresse(gewaehlt), !Store.isOverridden else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func gruppenNeu() {
        let suche = filter.trimmingCharacters(in: .whitespaces)
        gruppen = suche.isEmpty && tagFilter == nil ? alleGruppen
            : (wiki.map { Wikiliste.gruppen($0, filter: suche, tag: tagFilter) } ?? [])
    }

    /// Der Systemdialog zum Wählen des Ordners. Im Prüflauf nie (er bliebe offen stehen).
    func ordnerWaehlenDialog() {
        guard !Store.isOverridden else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Wählen")
        panel.message = String(localized: "Wähle den Ordner, in dem dein Wiki liegt.")
        panel.directoryURL = ordner ?? vorschlag ?? benutzerordner
        panel.begin { [weak self] antwort in
            guard antwort == .OK, let url = panel.url else { return }
            Task { @MainActor in await self?.waehlen(url) }
        }
    }

    /// Nur im Prüflauf: zurück zum Zustand ohne Ordner, damit Bilder jeden Zustand hell und dunkel zeigen.
    func ordnerVergessenImTest() {
        guard Store.isOverridden else { return }
        ladeNummer += 1
        ordner = nil
        wiki = nil
        backlinkVerzeichnis = [:]
        wacheStarten(nil)
        verlaufLeeren()
        fehlgriff = nil
        zustand = .keinOrdner
        gruppenNeu()
    }

    /// Zeigt den Wiki-Ordner im Finder; Prüfläufe öffnen den Finder nie (sie nähmen der Person den Fokus).
    func imFinderZeigen() {
        guard let ordner, !Store.isOverridden else { return }
        // Ist eine Seite gewählt, zeigt der Finder sie; sonst den Ordner.
        NSWorkspace.shared.activateFileViewerSelecting([gewaehlt.flatMap(adresse) ?? ordner])
    }

    /// Feintuning 2: die neuen Quellen im Eingang neu bestimmen (nach dem Lesen und nach einer Anbindung im Graphen).
    func eingangNeu() {
        let quellen = wiki.map { Wikieingang.neueQuellen($0, angebunden: angebunden) } ?? []
        neueQuellenTitel = Dictionary(uniqueKeysWithValues: quellen.map { ($0, Wikieingang.titel(pfad: $0, text: wiki?.texte[$0])) })
        if quellen != neueQuellen { neueQuellen = quellen }
    }
}
