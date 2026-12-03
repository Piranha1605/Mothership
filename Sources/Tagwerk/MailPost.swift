import AppKit
import CoreServices
import SwiftUI
import TagwerkKit
import UniformTypeIdentifiers

// S-055 bis S-058: die Seite E-Mail. Jede Aktion ist eine kurze Sitzung mit dem Postfach durch die Internet-Pforte
// (Erlaubnis „E-Mail“, Eintrag im Protokoll). Geschrieben wird auf dem Server nur \Seen (Öffnen, ⇧⌘U) und \Flagged (⇧⌘L).

/// Was die Seite E-Mail zeigt: alle Eingänge oder einen Ordner eines Postfachs.
enum MailOrt: Hashable {
    case alleEingaenge
    case ordner(konto: UUID, pfad: String)
}

/// Ein Bild in einer Mail (cid:) oder aus dem Internet nach „Bilder laden“.
struct Mailbild: Equatable {
    var typ: String
    var daten: Data
}

/// Die geöffnete Mail.
struct Mailinhalt: Equatable {
    enum Art: Equatable { case text(String), html(String), leer }
    var id: String
    var art: Art
    var eingebettet: [String: Mailbild] = [:]
    var anhaenge: [MIMETeil] = []
    /// Was die Mail aus dem Internet laden wollte (gesperrt).
    var fernadressen: [String] = []
    var freigegeben: [String: Mailbild] = [:]
    var bilderGeladen = false

    /// Das HTML, so wie die Ansicht es bekommt.
    var sicheresHTML: String? {
        guard case .html(let roh) = art else { return nil }
        return Mailanzeige.sicheresHTML(roh, eingebettet: eingebettet.mapValues { ($0.typ, $0.daten) },
                                        freigegeben: freigegeben.mapValues { ($0.typ, $0.daten) })
    }
}

@MainActor
@Observable
final class PostModell {
    @ObservationIgnored weak var app: AppModel?

    /// Die offene Stelle; nil, solange eine andere Seite gewählt ist.
    var ort: MailOrt? {
        didSet { if ort != oldValue { ortGewechselt(von: oldValue) } }
    }
    /// Die Ordner je Postfach, sortiert für die Seitenleiste (beim Start die zuletzt gelesenen).
    var ordner: [UUID: [Mailordner]] = Preferences.json(.mailOrdner) ?? [:]
    private(set) var ordnerFehler: [UUID: String] = [:]
    var zugeklappt: Set<UUID> = Set((Preferences.json(.mailZugeklappt) as [UUID]?) ?? []) {
        didSet { Preferences.saveJSON(Array(zugeklappt), for: .mailZugeklappt) }
    }
    private(set) var koepfe: [Mailkopf] = [] { didSet { zeilen = Mailliste.unterhaltungen(koepfe) } }
    private(set) var zeilen: [Mailzeile] = []
    private(set) var laedt = false
    private(set) var laedtMehr = false
    private(set) var fehler: [String] = []
    /// Das Suchfeld auf der Seite E-Mail; gesucht wird mit Return (auf dem Server). Leer: wieder alles.
    var suchtext = "" {
        didSet { if suchtext.trimmingCharacters(in: .whitespaces).isEmpty, suche != nil { suche = nil; neuLadenStarten() } }
    }
    private(set) var suche: String?
    /// Die eine Mail, die gelesen wird; nil bei keiner oder mehreren.
    var auswahl: String? {
        didSet {
            guard auswahl != oldValue else { return }
            if let a = auswahl { if gewaehlt != [a] { gewaehlt = [a] } } else if gewaehlt.count == 1 { gewaehlt = [] }
            auswahlGewechselt()
        }
    }
    /// S-061: alle gewählten Zeilen der Liste (⇧- und ⌘-Klick); genau eine heißt: sie wird gelesen.
    var gewaehlt: Set<String> = [] {
        didSet {
            guard gewaehlt != oldValue else { return }
            let einzel = gewaehlt.count == 1 ? gewaehlt.first : nil
            if auswahl != einzel { auswahl = einzel }
            menuSpiegeln()
        }
    }
    /// S-062: Mitteilungen des Mac (im Prüflauf ein Ersatz, der nur mitschreibt).
    let mitteilungen: Mitteilungsweg = Store.isOverridden ? TestMitteilungen() : SystemMitteilungen()
    /// S-062: je Postfach die nächste UID des Eingangs beim letzten Nachsehen.
    @ObservationIgnored var bekannteUID: [UUID: Int] = [:]
    @ObservationIgnored var wache: Task<Void, Never>?
    /// Die Zahl im Dock (im Prüflauf nur hier, das Dock bleibt unberührt).
    private(set) var dockZahl = 0
    private(set) var inhalt: Mailinhalt?
    private(set) var liest = false
    private(set) var lesefehler: String?
    private(set) var laedtBilder = false
    /// Quick Look zeigt diese Datei (ein geladener Anhang).
    var quickLook: URL?
    /// Der gewählte Anhang (Leertaste, ⌘Y).
    var anhangAuswahl: String?
    private(set) var anhangLaedt: Set<String> = []
    /// Nachladen beim Rollen ging nicht: der Satz steht am Ende der Liste, mit „Weitere E-Mails laden“.
    private(set) var nachladeFehler: String?
    /// Ändert sich, wenn die Liste wächst oder ein Laden endet: das Ende der Liste fragt dann noch einmal nach mehr.
    var nachladeAnlass: String { "\(koepfe.count)|\(laedt)" }

    private struct Quelle { var konto: UUID; var pfad: String; var uids: [Int]; var geladen: Int; var gueltigkeit: Int? }
    private var quellen: [Quelle] = []
    private var ladeNummer = 0
    @ObservationIgnored private var ladeAufgabe: Task<Void, Never>?
    @ObservationIgnored private var leseAufgabe: Task<Void, Never>?
    @ObservationIgnored private var geladeneAnhaenge: [String: URL] = [:]
    /// Je Postfach eine Reihe: was auf dem Server schreibt (gelesen, markiert, Öffnen mit \Seen), läuft nacheinander,
    /// damit zweimal ⇧⌘U schnell hintereinander in dieser Reihenfolge ankommt.
    @ObservationIgnored private var reihe: [UUID: Task<Void, Never>] = [:]

    /// Hier legt Mothership geladene Anhänge für Quick Look ab (eigener Zwischenordner, beim Start geleert).
    static let anhangOrdner: URL = {
        let ordner = FileManager.default.temporaryDirectory.appending(path: "Mothership-Anhaenge", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: ordner)
        return ordner
    }()

    var konten: [Mailkonto] { app?.mail.konten ?? [] }
    func konto(_ id: UUID) -> Mailkonto? { konten.first { $0.id == id } }

    var gewaehlterKopf: Mailkopf? { auswahl.flatMap { id in koepfe.first { $0.id == id } } }

    var mehrDa: Bool { quellen.contains { $0.geladen < $0.uids.count } }

    /// Ungelesene in den Eingängen aller Postfächer (Zeile „Alle Eingänge“).
    var eingaengeUngelesen: Int {
        konten.reduce(0) { $0 + ((ordner[$1.id] ?? []).first { $0.rolle == .eingang }?.ungelesen ?? 0) }
    }

    func ordnerName(_ konto: UUID, _ pfad: String) -> String {
        (ordner[konto] ?? []).first { $0.pfad == pfad }?.name ?? (pfad.uppercased() == "INBOX" ? Ordnerrolle.eingang.name : UTF7Mod.dekodieren(pfad))
    }

    var titel: String {
        switch ort {
        case .ordner(let k, let p): ordnerName(k, p)
        default: String(localized: "Alle Eingänge")
        }
    }

    var untertitel: String {
        if case .ordner(let k, _) = ort, let konto = konto(k) { return konto.bezeichnung }
        return ""
    }

    // MARK: Stelle und Laden

    private func ortGewechselt(von alt: MailOrt?) {
        if ort != nil, alt == nil {
            app?.sidebar = nil
            app?.modelle.seite = nil
        }
        MenuState.shared.aufMailseite = ort != nil
        ladeAufgabe?.cancel()
        // Keine unsichtbare Auswahl, auf die das Menü wirken könnte (FIXLOG 2026-12-01).
        auswahl = nil
        koepfe = []
        quellen = []
        fehler = []
        suche = nil
        suchtext = ""
        guard ort != nil else { return }
        for k in konten where ordner[k.id] == nil { Task { await ordnerLaden(k) } }
        neuLadenStarten()
    }

    /// Beim Start: Ordner und Zahlen leise auffrischen, wenn „E-Mail“ schon erlaubt ist (fragt nie).
    func starten() {
        guard let app, app.internet.pforte.erlaubnis(.mail) == .erlaubt else { return }
        for k in konten { Task { await ordnerLaden(k, fragen: false) } }
        wacheStarten()
    }

    /// Postfächer kamen dazu oder gingen (Einstellungen).
    func kontenGeaendert() {
        let ids = Set(konten.map(\.id))
        ordner = ordner.filter { ids.contains($0.key) }
        ordnerSichern()
        if case .ordner(let k, _) = ort, !ids.contains(k) { ort = .alleEingaenge }
        guard ort != nil else { return }
        for k in konten where ordner[k.id] == nil { Task { await ordnerLaden(k) } }
        neuLadenStarten()
    }

    private func ordnerSichern() { Preferences.saveJSON(ordner, for: .mailOrdner) }

    /// Die Ordner eines Postfachs (S-055): erst die Liste (sie bleibt, auch wenn das Zählen danach nicht ganz klappt), dann
    /// die Zahlen. Mit LIST-STATUS (IONOS) kommt beides in einem Befehl; sonst (Gmail) zählt `zahlenLaden` je Ordner.
    func ordnerLaden(_ konto: Mailkonto, fragen: Bool = true) async {
        guard let app else { return }
        do {
            let (liste, mitStatus) = try await app.mail.sitzung(konto, was: String(localized: "Ordner abrufen"), fragen: fragen) { v in
                let (befehl, mitStatus) = Ordnerliste.befehl(faehigkeiten: v.faehigkeiten)
                let (status, zeilen) = try await v.befehl(befehl)
                guard case .ok = status else { throw MailFehler.server("LIST") }
                return (Ordnerliste.sortiert(Ordnerliste.lesen(zeilen)), mitStatus)
            }
            guard self.konto(konto.id) != nil else { return }
            var neu = liste
            if !mitStatus, let alt = ordner[konto.id] {
                // Bis die neuen Zahlen da sind, gelten die alten.
                for i in neu.indices {
                    if let a = alt.first(where: { $0.pfad == neu[i].pfad }) { neu[i].ungelesen = a.ungelesen; neu[i].gesamt = a.gesamt }
                }
            }
            ordner[konto.id] = neu
            ordnerFehler[konto.id] = nil
            ordnerSichern()
            dockAuffrischen()
            if !mitStatus { await zahlenLaden(konto, fragen: fragen) }
        } catch is CancellationError {
        } catch {
            ordnerFehler[konto.id] = MailModell.satz(error)
        }
    }

    /// STATUS je Ordner, jede Zahl gleich in die Seitenleiste. Ein Ordner, der nicht zählt, oder das Ende der Zeit kostet
    /// nur die fehlenden Zahlen, nie die Liste.
    func zahlenLaden(_ konto: Mailkonto, fragen: Bool = true) async {
        guard let app else { return }
        let pfade = (ordner[konto.id] ?? []).map(\.pfad)
        _ = try? await app.mail.sitzung(konto, was: String(localized: "Ungelesene Mails zählen"), fragen: fragen, dauer: .seconds(60)) { v in
            for pfad in pfade {
                guard let name = IMAP.zitat(pfad) else { continue }
                let (s, z) = try await v.befehl("STATUS \(name) (MESSAGES UNSEEN)")
                guard case .ok = s, var liste = self.ordner[konto.id] else { continue }
                liste = Ordnerliste.zahlenDazu(liste, z)
                self.ordner[konto.id] = liste
                self.dockAuffrischen()
            }
        }
        ordnerSichern()
    }

    private func quellen(fuer ort: MailOrt) -> [(Mailkonto, String)] {
        switch ort {
        case .alleEingaenge: konten.map { ($0, "INBOX") }
        case .ordner(let k, let p): konto(k).map { [($0, p)] } ?? []
        }
    }

    /// Wartet, bis das laufende Neuladen fertig ist (Selbsttest, Bilder).
    func ladenAbwarten() async {
        while let a = ladeAufgabe {
            await a.value
            if a == ladeAufgabe { break }
        }
    }

    func neuLadenStarten() {
        ladeAufgabe?.cancel()
        ladeAufgabe = Task { await neuLaden() }
    }

    /// Lädt die Liste neu: je Quelle die UIDs (alle oder gesucht), davon die neuesten 50 mit Kopfzeilen (S-056).
    func neuLaden() async {
        guard let ort, let app else { return }
        ladeNummer += 1
        let nummer = ladeNummer
        laedt = true
        defer { if nummer == ladeNummer { laedt = false } }
        var neueQuellen: [Quelle] = []
        var neue: [Mailkopf] = []
        var saetze: [String] = []
        let gesucht = suche
        for (konto, pfad) in quellen(fuer: ort) {
            let ordnername = ordnerName(konto.id, pfad)
            do {
                let (uids, k, gueltigkeit) = try await app.mail.sitzung(konto, was: String(localized: "E-Mails in „\(ordnername)“ abrufen (nur Kopfzeilen)"),
                                                                        fragen: true) { v in
                    try await v.ordnerOeffnen(pfad, schreibend: false)
                    let uids = try await Self.suchen(v, gesucht)
                    let erste = Mailliste.naechste(uids, geladen: 0)
                    return (uids, try await Self.koepfeHolen(v, konto: konto.id, pfad: pfad, uids: erste), v.uidGueltigkeit)
                }
                neueQuellen.append(Quelle(konto: konto.id, pfad: pfad, uids: uids, geladen: min(Mailliste.seite, uids.count), gueltigkeit: gueltigkeit))
                neue += k
            } catch is CancellationError {
                return
            } catch {
                saetze.append(konten.count > 1 ? "\(konto.bezeichnung): \(MailModell.satz(error))" : MailModell.satz(error))
            }
        }
        guard nummer == ladeNummer, !Task.isCancelled else { return }
        quellen = neueQuellen
        nachladeFehler = nil
        // Jede Mail merkt sich die UIDVALIDITY ihres Ordners: nur solange sie gilt, wirkt Mothership auf diese UID.
        koepfe = neue.map { k in
            var k = k
            k.uidGueltigkeit = neueQuellen.first { $0.konto == k.konto && $0.pfad == k.ordner }?.gueltigkeit
            return k
        }
        fehler = saetze
        if let a = auswahl, !koepfe.contains(where: { $0.id == a }) { auswahl = nil }
        menuSpiegeln()
    }

    /// Die nächsten 50 je Quelle, wenn die Liste ans Ende gerollt ist.
    func mehrLaden() async {
        guard !laedtMehr, !laedt, mehrDa, let app else { return }
        laedtMehr = true
        nachladeFehler = nil
        defer { laedtMehr = false }
        let nummer = ladeNummer
        for i in quellen.indices where quellen[i].geladen < quellen[i].uids.count {
            let q = quellen[i]
            guard let konto = konto(q.konto) else { continue }
            let naechste = Mailliste.naechste(q.uids, geladen: q.geladen)
            do {
                let neu = try await app.mail.sitzung(konto, was: String(localized: "Weitere E-Mails abrufen (nur Kopfzeilen)"), fragen: true) { v in
                    try await v.ordnerOeffnen(q.pfad, schreibend: false, erwartet: q.gueltigkeit)
                    return try await Self.koepfeHolen(v, konto: konto.id, pfad: q.pfad, uids: naechste)
                }
                guard nummer == ladeNummer, quellen.indices.contains(i) else { return }
                quellen[i].geladen += naechste.count
                koepfe += neu.map { var k = $0; k.uidGueltigkeit = q.gueltigkeit; return k }
            } catch MailFehler.veraltet {
                veraltet()
                return
            } catch {
                guard nummer == ladeNummer else { return }
                nachladeFehler = MailModell.satz(error)
                return
            }
        }
    }

    /// Die UIDVALIDITY eines Ordners hat sich geändert: nichts tun, sagen warum, Liste neu laden.
    private func veraltet() {
        app?.hinweis = MailFehler.veraltet.satz
        auswahl = nil
        neuLadenStarten()
    }

    /// Nacheinander je Postfach (siehe `reihe`).
    private func nacheinander(_ konto: UUID, _ arbeit: @escaping @MainActor () async -> Bool) async -> Bool {
        await einreihen(konto, arbeit).value
    }

    /// Reiht sofort ein (ohne zu warten): wer zweimal schnell klickt, steht zweimal in der richtigen Reihenfolge an.
    func einreihen(_ konto: UUID, _ arbeit: @escaping @MainActor () async -> Bool) -> Task<Bool, Never> {
        let vorher = reihe[konto]
        let aufgabe = Task { @MainActor () -> Bool in
            await vorher?.value
            return await arbeit()
        }
        reihe[konto] = Task { @MainActor in _ = await aufgabe.value }
        return aufgabe
    }

    /// Wartet, bis alles Geschriebene auf dem Server ist (Selbsttest).
    func reiheLeer() async {
        for t in Array(reihe.values) { await t.value }
    }

    /// „Neu abrufen“: Ordner mit Zahlen und die Liste.
    func abrufen() async {
        for k in konten { await ordnerLaden(k) }
        await neuLaden()
    }

    /// Menü „Neue E-Mails abrufen“: öffnet die Seite, wenn sie zu ist.
    func abrufenMenue() {
        guard !konten.isEmpty else {
            if ort == nil { ort = .alleEingaenge }
            return
        }
        if ort == nil { ort = .alleEingaenge; return }
        Task { await abrufen() }
    }

    /// Return im Suchfeld: auf dem Server in Absender und Betreff suchen.
    func suchen() {
        let t = suchtext.trimmingCharacters(in: .whitespacesAndNewlines)
        suche = t.isEmpty ? nil : t
        auswahl = nil
        neuLadenStarten()
    }

    private static func suchen(_ v: MailVerbindung, _ text: String?) async throws -> [Int] {
        let teile = text.flatMap(Mailliste.suche) ?? [.text("UID SEARCH ALL")]
        let (status, zeilen) = try await v.befehl(teile: teile)
        guard case .ok = status else { throw MailFehler.server("SEARCH") }
        return zeilen.flatMap { IMAP.uids($0.zeile) }.sorted(by: >)
    }

    /// Kopfzeilen, Zustand und Aufbau der Mails, dazu der Anfang ihres Textteils (je Teilnummer ein Befehl).
    private static func koepfeHolen(_ v: MailVerbindung, konto: UUID, pfad: String, uids: [Int]) async throws -> [Mailkopf] {
        guard !uids.isEmpty else { return [] }
        let gmail = v.faehigkeiten.contains("X-GM-EXT-1")
        let (status, zeilen) = try await v.befehl(Mailliste.fetchBefehl(uids, gmail: gmail))
        guard case .ok = status else { throw MailFehler.server("FETCH") }
        var koepfe = zeilen.compactMap { Mailliste.kopf($0, konto: konto, ordner: pfad) }
        var gruppen: [String: [Int]] = [:]
        var teil: [Int: MIMETeil] = [:]
        for k in koepfe {
            guard let a = k.aufbau, let t = Mailliste.textteil(a) else { continue }
            gruppen[t.nummer, default: []].append(k.uid)
            teil[k.uid] = t
        }
        for (nummer, liste) in gruppen.sorted(by: { $0.key < $1.key }) {
            let (s, z) = try await v.befehl("UID FETCH \(Mailliste.menge(liste)) (BODY.PEEK[\(nummer)]<0.600>)")
            guard case .ok = s else { continue }
            for a in z {
                guard let f = Fetchdaten(a), let uid = f.uid, let d = f.abschnitt(nummer), let t = teil[uid],
                      let i = koepfe.firstIndex(where: { $0.uid == uid }) else { continue }
                koepfe[i].vorschau = Mailliste.vorschau(d, teil: t)
            }
        }
        return koepfe
    }

    // MARK: Lesen (S-057)

    private func auswahlGewechselt() {
        leseAufgabe?.cancel()
        inhalt = nil
        lesefehler = nil
        anhangAuswahl = nil
        menuSpiegeln()
        guard let kopf = gewaehlterKopf else { return }
        leseAufgabe = Task { await oeffnen(kopf) }
    }

    /// Öffnet eine Mail: Text- und eingebettete Teile laden, auf dem Server als gelesen markieren (wie im iPhone).
    func oeffnen(_ kopf: Mailkopf) async {
        guard let app, let konto = konto(kopf.konto) else { return }
        liest = true
        defer { if auswahl == kopf.id || auswahl == nil { liest = false } }
        let teile = kopf.aufbau.map(Mailanzeige.teile) ?? Mailteile()
        let nummern = ([teile.haupt].compactMap { $0 } + teile.eingebettet).map { $0.nummer }
        let ohneAufbau = kopf.aufbau == nil
        // In der Reihe des Postfachs: das \Seen beim Öffnen und ein schnelles ⇧⌘U danach kommen in dieser Reihenfolge an.
        _ = await nacheinander(konto.id) { [weak self] in
            await self?.oeffnenJetzt(kopf, konto: konto, app: app, teile: teile, nummern: nummern, ohneAufbau: ohneAufbau)
            return true
        }
    }

    private func oeffnenJetzt(_ kopf: Mailkopf, konto: Mailkonto, app: AppModel, teile: Mailteile, nummern: [String], ohneAufbau: Bool) async {
        guard auswahl == kopf.id || auswahl == nil else { return }
        let kopf = koepfe.first { $0.id == kopf.id } ?? kopf
        do {
            let was = kopf.gelesen ? String(localized: "E-Mail öffnen (nur lesen)") : String(localized: "E-Mail öffnen und als gelesen markieren")
            let (daten, gesetzt) = try await app.mail.sitzung(konto, was: was, fragen: true) { v in
                try await v.ordnerOeffnen(kopf.ordner, schreibend: !kopf.gelesen, erwartet: kopf.uidGueltigkeit)
                let abschnitte = ohneAufbau ? ["BODY.PEEK[TEXT]"] : nummern.map { "BODY.PEEK[\($0)]" }
                var gefunden: [String: Data] = [:]
                if !abschnitte.isEmpty {
                    let (s, z) = try await v.befehl("UID FETCH \(kopf.uid) (\(abschnitte.joined(separator: " ")))")
                    guard case .ok = s else { throw MailFehler.server("FETCH") }
                    for a in z {
                        guard let f = Fetchdaten(a), f.uid == kopf.uid else { continue }
                        for n in nummern + ["TEXT"] { if let d = f.abschnitt(n) { gefunden[n] = d } }
                    }
                }
                var gesetzt = false
                if !kopf.gelesen, case .ok = try await v.befehl("UID STORE \(kopf.uid) +FLAGS.SILENT (\\Seen)").0 { gesetzt = true }
                return (gefunden, gesetzt)
            }
            if gesetzt { flagLokal(kopf.id, gelesen: true) }
            guard auswahl == kopf.id else { return }
            inhalt = Self.inhalt(kopf, teile, daten)
            liest = false
        } catch is CancellationError {
        } catch MailFehler.veraltet {
            veraltet()
        } catch {
            if auswahl == kopf.id { lesefehler = MailModell.satz(error) }
        }
    }

    static func inhalt(_ kopf: Mailkopf, _ teile: Mailteile, _ daten: [String: Data]) -> Mailinhalt {
        var bilder: [String: Mailbild] = [:]
        for t in teile.eingebettet {
            guard let cid = t.inhaltsID, let d = daten[t.nummer] else { continue }
            bilder[cid.lowercased()] = Mailbild(typ: t.mimeTyp, daten: MIME.entpacken(d, kodierung: t.kodierung))
        }
        var i = Mailinhalt(id: kopf.id, art: .leer, eingebettet: bilder, anhaenge: teile.anhaenge)
        if let h = teile.haupt, let d = daten[h.nummer] {
            let text = Mailanzeige.text(d, teil: h)
            if h.untertyp == "html" {
                i.art = .html(text)
                i.fernadressen = Mailanzeige.fernadressen(text)
            } else {
                i.art = .text(text.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        } else if let d = daten["TEXT"] {
            i.art = .text(String(decoding: d, as: UTF8.self))
        }
        return i
    }

    /// „Bilder laden“: Mothership holt die Bilder dieser Mail selbst über die Pforte (Erlaubnis „E-Mail“, Protokoll) und
    /// setzt sie als data: ein; die Ansicht selbst geht nie ins Internet.
    func bilderLaden() async {
        guard let app, let i = inhalt, case .html(let roh) = i.art, !i.bilderGeladen, !laedtBilder else { return }
        let urls = Mailanzeige.ladbareBilder(roh)
        let pforte = app.internet.pforte
        let rechner = Set(urls.compactMap { $0.host()?.lowercased() })
        pforte.mailBildZiele.formUnion(rechner)
        laedtBilder = true
        defer {
            pforte.mailBildZiele.subtract(rechner)
            laedtBilder = false
        }
        var geholt: [String: Mailbild] = [:]
        for url in urls {
            do {
                let d = try await pforte.anfrage(url, zweck: .mail, was: String(localized: "Bild aus einer E-Mail laden"))
                if let typ = Mailanzeige.bildart(d) { geholt[url.absoluteString] = Mailbild(typ: typ, daten: d) }
            } catch InternetFehler.nichtErlaubt {
                app.hinweis = MailFehler.nichtErlaubt.satz
                return
            } catch {
                continue
            }
        }
        guard inhalt?.id == i.id else { return }
        inhalt?.freigegeben = geholt
        inhalt?.bilderGeladen = true
    }

    /// Sofort aus der Liste (S-061); der Server folgt.
    func entfernenLokal(_ ids: Set<String>) {
        koepfe.removeAll { ids.contains($0.id) }
        gewaehlt.subtract(ids)
    }

    /// Zurück in die Liste, wenn der Server nicht wollte (oder ⌘Z vor dem Neuladen).
    func einfuegenLokal(_ k: [Mailkopf]) {
        let da = Set(koepfe.map(\.id))
        koepfe += k.filter { !da.contains($0.id) }
    }

    func dockAuffrischen() {
        dockZahl = eingaengeUngelesen
        guard !Store.isOverridden else { return }
        NSApp.dockTile.badgeLabel = dockZahl > 0 ? dockZahl.formatted() : nil
    }

    // MARK: Gelesen und markiert (S-057)

    /// Ändert den Zustand nur bei Mothership (nach dem Setzen auf dem Server oder rückgängig, wenn es nicht ging).
    private func flagLokal(_ id: String, gelesen: Bool? = nil, markiert: Bool? = nil) {
        guard let i = koepfe.firstIndex(where: { $0.id == id }) else { return }
        let vorher = koepfe[i]
        if let gelesen { koepfe[i].gelesen = gelesen }
        // S-062: gelesen heißt, die Mitteilung zu dieser Mail hat ihren Dienst getan.
        if gelesen == true, !vorher.gelesen { mitteilungen.entfernen(ids: [vorher.messageID ?? vorher.id]) }
        if let markiert { koepfe[i].markiert = markiert }
        if let gelesen, gelesen != vorher.gelesen, var liste = ordner[vorher.konto],
           let o = liste.firstIndex(where: { $0.pfad == vorher.ordner }), let n = liste[o].ungelesen {
            liste[o].ungelesen = max(0, n + (gelesen ? -1 : 1))
            ordner[vorher.konto] = liste
            dockAuffrischen()
        }
        menuSpiegeln()
    }

    /// ⇧⌘U: gelesen ↔ ungelesen, auf dem Server (\Seen).
    func gelesenUmschalten() {
        guard ort != nil, let kopf = gewaehlterKopf else { app?.hinweis = String(localized: "Wähle zuerst eine E-Mail."); return }
        setzenEinreihen(kopf, gelesen: !kopf.gelesen)
    }

    /// ⇧⌘L: markieren ↔ Markierung entfernen, auf dem Server (\Flagged).
    func markierenUmschalten() {
        guard ort != nil, let kopf = gewaehlterKopf else { app?.hinweis = String(localized: "Wähle zuerst eine E-Mail."); return }
        setzenEinreihen(kopf, markiert: !kopf.markiert)
    }

    @discardableResult
    func setzen(_ kopf: Mailkopf, gelesen: Bool? = nil, markiert: Bool? = nil) async -> Bool {
        await setzenEinreihen(kopf, gelesen: gelesen, markiert: markiert).value
    }

    /// Setzt den Zustand sofort bei Mothership und reiht das Schreiben auf dem Server ein.
    @discardableResult
    func setzenEinreihen(_ kopf: Mailkopf, gelesen: Bool? = nil, markiert: Bool? = nil) -> Task<Bool, Never> {
        guard let app, let konto = konto(kopf.konto) else { return Task { false } }
        let (flag, an, was): (String, Bool, String) = if let gelesen {
            ("\\Seen", gelesen, gelesen ? String(localized: "Als gelesen markieren") : String(localized: "Als ungelesen markieren"))
        } else {
            ("\\Flagged", markiert ?? true, markiert == true ? String(localized: "Markieren") : String(localized: "Markierung entfernen"))
        }
        // Sofort bei Mothership, dann in der Reihe des Postfachs auf den Server: es zählt der gewünschte Endzustand
        // (+FLAGS oder -FLAGS), nie ein Umschalten auf dem Server; so kommt die letzte Wahl auch zuletzt an.
        flagLokal(kopf.id, gelesen: gelesen, markiert: markiert)
        return einreihen(konto.id) { [weak self] in
            do {
                try await app.mail.sitzung(konto, was: was, fragen: true) { v in
                    try await v.ordnerOeffnen(kopf.ordner, schreibend: true, erwartet: kopf.uidGueltigkeit)
                    let (s, _) = try await v.befehl("UID STORE \(kopf.uid) \(an ? "+" : "-")FLAGS.SILENT (\(flag))")
                    guard case .ok = s else { throw MailFehler.server("STORE") }
                }
                return true
            } catch MailFehler.veraltet {
                self?.veraltet()
                return false
            } catch {
                self?.flagLokal(kopf.id, gelesen: gelesen.map { !$0 }, markiert: markiert.map { !$0 })
                if !(error is CancellationError) { app.hinweis = MailModell.satz(error) }
                return false
            }
        }
    }

    func menuSpiegeln() {
        let k = ort == nil ? nil : gewaehlterKopf
        MenuState.shared.mailGewaehlt = k != nil
        MenuState.shared.mailGelesen = k?.gelesen ?? true
        MenuState.shared.mailMarkiert = k?.markiert ?? false
        MenuState.shared.mailMehrere = ort != nil && !gewaehlteKoepfe.isEmpty
        let ziele = ort == nil ? [] : verschiebeZiele.map { (pfad: $0.pfad, name: $0.name) }
        if ziele.map(\.pfad) != MenuState.shared.mailZiele.map(\.pfad) { MenuState.shared.mailZiele = ziele }
    }

    // MARK: Anhänge (S-058)

    static func name(_ teil: MIMETeil) -> String {
        if let n = teil.dateiname { return Mailanzeige.sichererName(n, ersatz: String(localized: "Anhang")) }
        if teil.mimeTyp == "message/rfc822" { return String(localized: "E-Mail") + ".eml" }
        let endung = UTType(mimeType: teil.mimeTyp)?.preferredFilenameExtension.map { "." + $0 } ?? ""
        return String(localized: "Anhang") + endung
    }

    /// Lädt einen Anhang (erst jetzt, nicht schon beim Öffnen der Mail) in Motherships Zwischenordner.
    func anhangLaden(_ teil: MIMETeil, von kopf: Mailkopf) async throws -> URL {
        let schluessel = kopf.id + "#" + teil.nummer
        if let url = geladeneAnhaenge[schluessel], FileManager.default.fileExists(atPath: url.path) { return url }
        guard let app, let konto = konto(kopf.konto) else { throw MailFehler.keinPostfach }
        anhangLaedt.insert(schluessel)
        defer { anhangLaedt.remove(schluessel) }
        let name = Self.name(teil)
        let roh: Data
        do {
        roh = try await app.mail.sitzung(konto, was: String(localized: "Anhang „\(name)“ laden"), fragen: true, dauer: .seconds(180)) { v in
            try await v.ordnerOeffnen(kopf.ordner, schreibend: false, erwartet: kopf.uidGueltigkeit)
            let (s, z) = try await v.befehl("UID FETCH \(kopf.uid) (BODY.PEEK[\(teil.nummer)])")
            guard case .ok = s, let d = z.lazy.compactMap({ Fetchdaten($0) }).first(where: { $0.uid == kopf.uid })?.abschnitt(teil.nummer) else {
                throw MailFehler.server("FETCH")
            }
            return d
        }
        } catch MailFehler.veraltet {
            veraltet()
            throw MailFehler.veraltet
        }
        let ordner = Self.anhangOrdner.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        let ziel = ordner.appending(path: name)
        try MIME.entpacken(roh, kodierung: teil.kodierung).write(to: ziel)
        // Wie ein Browser oder Apple Mail: die Datei kam von außen, Gatekeeper fragt vor dem Öffnen (auch in Quick Look).
        try Self.quarantaene(ziel)
        geladeneAnhaenge[schluessel] = ziel
        return ziel
    }

    /// Setzt das Quarantäne-Merkmal (com.apple.quarantine) mit „Mothership“ als Herkunft.
    static func quarantaene(_ url: URL) throws {
        var werte = URLResourceValues()
        werte.quarantineProperties = [
            kLSQuarantineAgentNameKey as String: "Mothership",
            kLSQuarantineAgentBundleIdentifierKey as String: Bundle.main.bundleIdentifier ?? "com.mothership.mac",
            kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload as String,
            kLSQuarantineTimeStampKey as String: Date(),
        ]
        var u = url
        try u.setResourceValues(werte)
    }

    /// Wer die Datei laut Quarantäne-Merkmal geholt hat (Selbsttest).
    static func quarantaeneHerkunft(_ url: URL) -> String? {
        (try? url.resourceValues(forKeys: [.quarantinePropertiesKey]))?.quarantineProperties?[kLSQuarantineAgentNameKey as String] as? String
    }

    func laedt(_ teil: MIMETeil) -> Bool { gewaehlterKopf.map { anhangLaedt.contains($0.id + "#" + teil.nummer) } ?? false }

    /// Quick Look (Leertaste, Doppelklick, ⌘Y).
    func ansehen(_ teil: MIMETeil? = nil) {
        guard ort != nil, let kopf = gewaehlterKopf, let i = inhalt, !i.anhaenge.isEmpty else {
            app?.hinweis = String(localized: "Wähle zuerst eine E-Mail mit Anhang.")
            return
        }
        let gewaehlt = teil ?? i.anhaenge.first { $0.nummer == anhangAuswahl } ?? i.anhaenge[0]
        Task {
            do { quickLook = try await anhangLaden(gewaehlt, von: kopf) } catch { app?.hinweis = MailModell.satz(error) }
        }
    }

    /// „Sichern…“: ein Anhang an einen Ort, den die Person im Sichern-Fenster wählt.
    func sichernUnter(_ teil: MIMETeil) {
        guard let kopf = gewaehlterKopf else { return }
        let fenster = NSSavePanel()
        fenster.nameFieldStringValue = Self.name(teil)
        fenster.canCreateDirectories = true
        fenster.begin { antwort in
            guard antwort == .OK, let ziel = fenster.url else { return }
            Task { @MainActor in
                do { try await self.sichern(teil, von: kopf, nach: ziel) } catch { self.app?.hinweis = MailModell.satz(error) }
            }
        }
    }

    /// „Alle Anhänge sichern…“: in einen Ordner; vorhandene Dateien werden nicht überschrieben (Name mit Zahl).
    func alleSichern() {
        guard ort != nil, let kopf = gewaehlterKopf, let i = inhalt, !i.anhaenge.isEmpty else {
            app?.hinweis = String(localized: "Wähle zuerst eine E-Mail mit Anhang.")
            return
        }
        if i.anhaenge.count == 1 { sichernUnter(i.anhaenge[0]); return }
        let fenster = NSOpenPanel()
        fenster.canChooseFiles = false
        fenster.canChooseDirectories = true
        fenster.canCreateDirectories = true
        fenster.prompt = String(localized: "Hier sichern")
        fenster.begin { antwort in
            guard antwort == .OK, let ordner = fenster.url else { return }
            Task { @MainActor in
                for teil in i.anhaenge {
                    do { try await self.sichern(teil, von: kopf, nach: Self.frei(ordner.appending(path: Self.name(teil)))) } catch {
                        self.app?.hinweis = MailModell.satz(error)
                        return
                    }
                }
            }
        }
    }

    /// Ein Name, unter dem noch nichts liegt: „Rechnung.pdf“, „Rechnung 2.pdf“ …
    static func frei(_ url: URL) -> URL {
        guard FileManager.default.fileExists(atPath: url.path) else { return url }
        let basis = url.deletingPathExtension().lastPathComponent, endung = url.pathExtension
        for n in 2...999 {
            let neu = url.deletingLastPathComponent().appending(path: endung.isEmpty ? "\(basis) \(n)" : "\(basis) \(n).\(endung)")
            if !FileManager.default.fileExists(atPath: neu.path) { return neu }
        }
        return url
    }

    /// Sichert einen Anhang an `ziel` (das Sichern-Fenster hat schon gefragt, ob ersetzt werden darf).
    func sichern(_ teil: MIMETeil, von kopf: Mailkopf, nach ziel: URL) async throws {
        let quelle = try await anhangLaden(teil, von: kopf)
        if FileManager.default.fileExists(atPath: ziel.path) { try FileManager.default.removeItem(at: ziel) }
        try FileManager.default.copyItem(at: quelle, to: ziel)
        try Self.quarantaene(ziel)
    }
}
