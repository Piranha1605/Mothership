import AppKit
import SwiftUI
import TagwerkKit

/// Was ein Agent zuletzt geliefert hat (nur gelungene Läufe werden gespeichert).
struct Agentenergebnis: Codable, Equatable {
    var text: String
    var zeit: Date
    /// Die Quellen einer Recherche (S-034).
    var quellen: [Quelle] = []

    init(text: String, zeit: Date, quellen: [Quelle] = []) { self.text = text; self.zeit = zeit; self.quellen = quellen }

    private enum CodingKeys: String, CodingKey { case text, zeit, quellen }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = (try? c.decodeIfPresent(String.self, forKey: .text)) ?? ""
        zeit = (try? c.decodeIfPresent(Date.self, forKey: .zeit)) ?? .distantPast
        quellen = (try? c.decodeIfPresent([Quelle].self, forKey: .quellen)) ?? []
    }
}

/// Was ein Lauf liefert: der Text und, nach einer Recherche, die Quellen.
struct Agentenantwort {
    var text: String
    var quellen: [Quelle] = []
}

/// Die Agenten (S-030): anlegen, ändern, löschen, laufen lassen. Sie laufen nur, solange Mothership offen ist.
@Observable
final class AgentenModell {
    /// Gesichert eine Sekunde nach der letzten Änderung (nicht bei jedem Tastendruck) und beim Beenden.
    var liste: Agentenliste = Preferences.json(.agenten) ?? Agentenliste() {
        didSet { spaeterSichern() }
    }
    var gewaehlt: UUID?
    private(set) var laeuft: Set<UUID> = []
    /// Die letzte gelungene Antwort je Agent; sie zählt auch für „täglich“.
    private(set) var ergebnisse: [UUID: Agentenergebnis] = Preferences.json(.agentenErgebnisse) ?? [:] {
        didSet { Preferences.saveJSON(ergebnisse, for: .agentenErgebnisse) }
    }
    /// Agent „Quellen beobachten“: das letzte Ergebnis je Agent (Befunde, Neuigkeiten ohne Bezug, Hinweise).
    private(set) var wachergebnisse: [UUID: Wachergebnis] = Preferences.json(.quellenErgebnisse) ?? [:] {
        didSet { Preferences.saveJSON(wachergebnisse, for: .quellenErgebnisse) }
    }
    /// Agent „Quellen beobachten“: je Agent, wann jede Quelle zuletzt geholt wurde und was erledigt ist.
    var quellenStand: [UUID: QuellenStand] = Preferences.json(.quellenStand) ?? [:] {
        didSet { Preferences.saveJSON(quellenStand, for: .quellenStand) }
    }
    /// Speichert das Ergebnis eines Laufs „Quellen beobachten“ (`QuellenAgent.swift`).
    func wachergebnisMerken(_ ergebnis: Wachergebnis, fuer id: UUID) { wachergebnisse[id] = ergebnis }
    /// Agent „Quellen beobachten“: die angehakten Befund-ids je Agent (`QuellenAnsicht.swift`). Nicht gespeichert.
    var quellenAuswahl: [UUID: Set<String>] = [:]
    /// Warum der letzte Lauf nicht ging (nicht gespeichert; die letzte gute Antwort bleibt daneben stehen).
    private(set) var fehler: [UUID: String] = [:]
    /// Was ein Dateien-Agent verschieben möchte (S-033); erst nach Bestätigung. Nicht gespeichert.
    var plaene: [UUID: [Planzeile]] = [:]
    /// Führt einen Agenten aus und gibt seine Antwort zurück (vom AppModel: Daten, Modell, KI).
    @ObservationIgnored var ausfuehren: (Agent) async throws -> Agentenantwort = { _ in Agentenantwort(text: "") }
    /// Läuft ein Agent fertig, sagt er es hier (S-031: Morgenüberblick in den Chat).
    @ObservationIgnored var fertig: (Agent, Agentenergebnis) -> Void = { _, _ in }
    @ObservationIgnored private var uhr: Task<Void, Never>?
    @ObservationIgnored private var laeufe: [UUID: Task<Void, Never>] = [:]
    /// Wann ein Lauf zuletzt versucht wurde: nach einem Fehler erst zehn Minuten später wieder von selbst.
    @ObservationIgnored private var versucht: [UUID: Date] = [:]
    /// Seit wann „täglich um“ so eingestellt ist: heute zählt erst die nächste Uhrzeit.
    @ObservationIgnored private var geplantAb: [UUID: Date] = [:]
    @ObservationIgnored private var sichern: Task<Void, Never>?

    static let antwortGrenze = 8000
    static let wiederNach: TimeInterval = 600

    init() {
        // Ein Morgenüberblick aus 1.5 konnte „Dateien“ oder „E-Mails“ haben und ordnete dann Dateien statt den Tag
        // zusammenzufassen. Diese Erlaubnisse fallen weg, und mit ihnen seine letzte (falsche) Antwort.
        if let i = liste.agenten.firstIndex(where: Morgenueberblick.istMorgenueberblick) {
            let sauber = Agentenpruefung.bereinigt(liste.agenten[i])
            if sauber != liste.agenten[i] {
                // Im eigenen init rufen Zuweisungen kein didSet auf: darum hier selbst sichern.
                liste.agenten[i] = sauber
                ergebnisse[sauber.id] = nil
                Preferences.saveJSON(liste, for: .agenten)
                Preferences.saveJSON(ergebnisse, for: .agentenErgebnisse)
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.jetztSichern() }
        }
    }

    private func spaeterSichern() {
        sichern?.cancel()
        sichern = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.jetztSichern()
        }
    }

    func jetztSichern() {
        sichern?.cancel()
        Preferences.saveJSON(liste, for: .agenten)
    }

    var agenten: [Agent] { liste.agenten }

    func agent(_ id: UUID?) -> Agent? { liste.agenten.first { $0.id == id } }

    /// Ändert einen Agenten (live, wie in Notizen). Wird „täglich um“ eingestellt, zählt heute erst die nächste Zeit.
    func aendern(_ agent: Agent) {
        guard let i = liste.agenten.firstIndex(where: { $0.id == agent.id }), liste.agenten[i] != agent else { return }
        if liste.agenten[i].start != agent.start || (!liste.agenten[i].an && agent.an) { geplantAb[agent.id] = .now }
        liste.agenten[i] = agent
    }

    /// Nimmt einen fertigen Agenten auf (mitgeliefert); „täglich“ zählt ab jetzt, er läuft nicht sofort von selbst.
    func hinzufuegen(_ agent: Agent, vorn: Bool) {
        guard self.agent(agent.id) == nil else { return }
        geplantAb[agent.id] = .now
        if vorn { liste.agenten.insert(agent, at: 0) } else { liste.agenten.append(agent) }
    }

    /// Neuer Agent: mit Platzhalter-Namen, gewählt, die Person schreibt den Auftrag.
    @discardableResult
    func neu() -> UUID {
        let agent = Agent(name: String(localized: "Neuer Agent"), auftrag: "")
        liste.agenten.append(agent)
        gewaehlt = agent.id
        return agent.id
    }

    /// Löscht einen Agenten (ein laufender hört auf); ⌘Z holt ihn mit seiner letzten Antwort zurück.
    func loeschen(_ id: UUID, undo: UndoManager?) {
        guard let i = liste.agenten.firstIndex(where: { $0.id == id }) else { return }
        stoppen(id)
        let agent = liste.agenten.remove(at: i)
        let ergebnis = ergebnisse.removeValue(forKey: id)
        let wache = wachergebnisse.removeValue(forKey: id)
        let stand = quellenStand.removeValue(forKey: id)
        fehler[id] = nil
        plaene[id] = nil
        if gewaehlt == id { gewaehlt = nil }
        AccessibilityNotification.Announcement(String(localized: "„\(agent.name)“ gelöscht")).post()
        undo?.registerUndo(withTarget: self) { [weak undo] modell in
            modell.liste.agenten.insert(agent, at: min(i, modell.liste.agenten.count))
            if let ergebnis { modell.ergebnisse[agent.id] = ergebnis }
            if let wache { modell.wachergebnisse[agent.id] = wache }
            if let stand { modell.quellenStand[agent.id] = stand }
            modell.gewaehlt = agent.id
            undo?.registerUndo(withTarget: modell) { [weak undo] m in m.loeschen(agent.id, undo: undo) }
            undo?.setActionName(String(localized: "Agent löschen"))
        }
        undo?.setActionName(String(localized: "Agent löschen"))
    }

    /// „Jetzt laufen lassen“ und die Uhr. Ein Agent läuft nie zweimal zugleich; verschiedene laufen nebeneinander.
    func laufen(_ id: UUID) async {
        guard let agent = agent(id), !laeuft.contains(id) else { return }
        if let fehlt = Agentenpruefung.fehlt(agent) {
            fehler[id] = fehlt
            return
        }
        laeuft.insert(id)
        fehler[id] = nil
        versucht[id] = .now
        AccessibilityNotification.Announcement(String(localized: "„\(agent.name)“ arbeitet")).post()
        let lauf = Task { [weak self] in
            guard let self else { return }
            var satz: String?
            var antwort = Agentenantwort(text: "")
            do {
                antwort = try await ausfuehren(agent)
            } catch is CancellationError {
                satz = String(localized: "Gestoppt.")
            } catch let f as AgentenFehler {
                satz = f.satz
            } catch let f as KIFehler {
                satz = f.satz
            } catch {
                satz = Task.isCancelled ? String(localized: "Gestoppt.") : KIFehler.anderer.satz
            }
            if Task.isCancelled, satz == nil { satz = String(localized: "Gestoppt.") }
            laeuft.remove(id)
            laeufe[id] = nil
            // Gelöscht, während er lief: nichts mehr schreiben.
            guard self.agent(id) != nil else { return }
            if let satz {
                fehler[id] = satz
                AccessibilityNotification.Announcement(satz).post()
            } else {
                let ergebnis = Agentenergebnis(text: String(antwort.text.prefix(Self.antwortGrenze)), zeit: .now, quellen: antwort.quellen)
                ergebnisse[id] = ergebnis
                AccessibilityNotification.Announcement(String(localized: "„\(agent.name)“ ist fertig")).post()
                fertig(agent, ergebnis)
            }
        }
        laeufe[id] = lauf
        await lauf.value
    }

    /// „Stoppen“: der Agent hört auf, seine letzte gute Antwort bleibt.
    func stoppen(_ id: UUID) {
        laeufe[id]?.cancel()
    }

    /// Welche Agenten jetzt von selbst laufen sollen (für die Uhr und den Selbsttest).
    func faellige(jetzt: Date, kalender: Calendar) -> [Agent] {
        agenten.filter { agent in
            guard Agentenpruefung.fehlt(agent) == nil, !laeuft.contains(agent.id) else { return false }
            if let v = versucht[agent.id], jetzt.timeIntervalSince(v) < Self.wiederNach { return false }
            return Agentenpruefung.faellig(agent, zuletzt: ergebnisse[agent.id]?.zeit, geplantAb: geplantAb[agent.id], jetzt: jetzt,
                                           kalender: kalender)
        }
    }

    /// Nach dem ersten Laden: die Agenten „Wenn Mothership startet“; dann jede halbe Minute die täglichen, jeder für sich.
    /// Die Uhr schreibt nur, wenn ein Agent wirklich läuft (sonst blieben Tooltips stehen).
    func uhrStarten(kalender: Calendar) {
        guard uhr == nil else { return }
        for agent in agenten where Agentenpruefung.beimStart(agent) && Agentenpruefung.fehlt(agent) == nil {
            Task { await laufen(agent.id) }
        }
        uhr = Task { [weak self] in
            while !Task.isCancelled {
                for agent in self?.faellige(jetzt: .now, kalender: kalender) ?? [] {
                    Task { await self?.laufen(agent.id) }
                }
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }
}

/// Warum ein Agent nicht laufen konnte.
enum AgentenFehler: Error {
    case keinModell
    case kiAus
    /// Der Abruf der E-Mails ging nicht (S-032), mit dem Satz dazu.
    case mail(String)
    /// Agent „Quellen beobachten“ ohne Quellen und Projekt.
    case nichtEingerichtet
    /// Agent „Quellen beobachten“: „GitHub“ darf nicht ins Internet (ein Agent fragt nicht nach).
    case githubAus

    var satz: String {
        switch self {
        case .keinModell: String(localized: "Für diesen Agenten ist kein Modell da. Wähle eins beim Agenten oder in den Einstellungen unter KI.")
        case .kiAus: String(localized: "Die KI ist ausgeschaltet oder nicht bereit. Agenten brauchen die KI.")
        case .mail(let satz): satz
        case .nichtEingerichtet: String(localized: "Agent ist nicht eingerichtet. Trag beim Agenten die Quellen und das Projekt ein.")
        case .githubAus: String(localized: "Erlaube „GitHub“ in den Einstellungen unter Internet; vorher holt der Agent keine Neuigkeiten.")
        }
    }
}

extension AppModel {
    /// Führt einen Agenten aus: nur mit den Daten, die er darf, mit seinem Modell, in einer eigenen Sitzung (der Chat
    /// bleibt, wie er ist). Gibt die ganze Antwort zurück.
    func agentAusfuehren(_ agent: Agent) async throws -> Agentenantwort {
        let v = ki.verwaltung
        let modell = agent.modell.flatMap({ id in v.modelle.first { $0.id == id } }) ?? v.modell(fuer: .chat)
        switch Agentenpruefung.arbeit(agent) {
        case .morgenueberblick:
            // Geht auch ohne KI, und auch wenn die KI scheitert: dann fasst Mothership selbst zusammen (S-031).
            // Immer nur den Tag, nie Dateien oder Mails, auch wenn das gespeichert ist.
            let agent = Agentenpruefung.bereinigt(agent)
            let bereit = KIPruefung.zustand(ki.einstellungen, apple: Store.isOverridden ? .verfuegbar : ki.appleStand, chat: modell) == .bereit
            if bereit, let antwort = try? await mitKI(agent, modell: modell) { return antwort }
            return Agentenantwort(text: morgenueberblickOhneKI(agent))
        case .dateienOrdnen:
            // Schlägt vor, was er wohin verschieben würde (S-033); ohne KI nach Art der Datei.
            return try await dateienOrdnen(agent, modell: modell)
        case .mailsDurchsehen:
            // Liest neue Mails und schlägt Aufgaben vor; ohne KI zählt er sie auf (S-032).
            return try await mailsDurchsehen(agent, modell: modell)
        case .quellenBeobachten:
            // Holt Neuigkeiten von GitHub und lässt Claude sie gegen eine Kopie des Projekts prüfen.
            return try await agenten.quellenBeobachten(agent, umgebung: quellenUmgebung())
        case .antworten:
            return try await mitKI(agent, modell: modell)
        }
    }

    /// Der Morgenüberblick ohne KI: heute aus dem Kalender (nicht der gerade angezeigte Monat), nur was er darf.
    private func morgenueberblickOhneKI(_ agent: Agent) -> String {
        var ohneZugriff: Set<Agentenrecht> = []
        var heuteTermine: [Termin] = []
        if agent.rechte.contains(.termine) {
            if zugriff[.kalender] == .erlaubt {
                let heute = kalender.startOfDay(for: .now)
                heuteTermine = (try? speicher.termine(von: heute, bis: kalender.date(byAdding: .day, value: 1, to: heute) ?? heute)) ?? []
            } else {
                ohneZugriff.insert(.termine)
            }
        }
        var offene: [Aufgabe] = []
        if agent.rechte.contains(.aufgaben) {
            if zugriff[.erinnerungen] == .erlaubt { offene = aufgaben } else { ohneZugriff.insert(.aufgaben) }
        }
        return Morgenueberblick.ohneKI(termine: heuteTermine, aufgaben: offene, ohneZugriff: ohneZugriff, jetzt: .now, kalender: kalender)
    }

    /// Ein frischer Anbieter für einen Agenten-Lauf (eigene Sitzung).
    /// `aufDemMac`: der Lauf liest E-Mails; die gehen nie zu Claude, dann übernimmt die Apple-KI.
    func agentenAnbieter(_ modell: Modelleintrag?, aufDemMac: Bool = false) throws -> KIAnbieter {
        let v = ki.verwaltung
        guard ki.einstellungen.an else { throw AgentenFehler.kiAus }
        guard let modell else { throw AgentenFehler.keinModell }
        if Store.isOverridden { return agentenTestKI }
        // S-087: Claude über das Abo (ein Agent fragt nie nach; ohne Erlaubnis scheitert der Lauf mit Satz).
        if modell.herkunft == .claude, !aufDemMac {
            return ClaudeKI(ort: { [weak self] in await self?.claude.bereiterOrt() }, pforte: internet.pforte,
                            was: String(localized: "Claude: Lauf eines Agenten"))
        }
        if modell.herkunft == .programm {
            guard let adresse = Programmadresse.pruefen(v.adresse) else { throw AgentenFehler.keinModell }
            return ProgrammKI(adresse: adresse, modell: modell.name, art: v.programmArt, leitung: ki.leitung)
        }
        guard ki.appleStand == .verfuegbar else { throw AgentenFehler.kiAus }
        return AppleKI()
    }

    private func mitKI(_ agent: Agent, modell: Modelleintrag?) async throws -> Agentenantwort {
        let anbieter = try agentenAnbieter(modell)
        var daten = Agentendaten()
        if agent.rechte.contains(.termine) {
            if zugriff[.kalender] == .erlaubt {
                let bereich = Chatkontext.zeitraum(jetzt: .now, kalender: kalender)
                daten.termine = (try? speicher.termine(von: bereich.start, bis: bereich.end)) ?? []
            } else {
                daten.ohneZugriff.insert(.termine)
            }
        }
        if agent.rechte.contains(.aufgaben) {
            if zugriff[.erinnerungen] == .erlaubt { daten.aufgaben = aufgaben } else { daten.ohneZugriff.insert(.aufgaben) }
        }
        if agent.rechte.contains(.internet) {
            // Nur mit Erlaubnis „Recherche“: ein Agent, der von selbst läuft, fragt nicht nach (niemand wäre da).
            if internet.pforte.erlaubnis(.recherche) == .erlaubt {
                do {
                    daten.fundstellen = try await wikipedia(Recherche.suchbegriffe(agent.auftrag), fuer: String(localized: "Agent „\(agent.name)“"))
                } catch {
                    daten.rechercheFehlgeschlagen = true
                }
            } else {
                daten.ohneZugriff.insert(.internet)
            }
        }
        if agent.rechte.contains(.notizen) {
            // Aus dem Suchverzeichnis: kein Laden ganzer Notizen mit Bildern.
            notizen.jetztSichern()
            daten.notizen = notizen.liste.prefix(Agentenkontext.notizGrenze).map { (titel: $0.titel, text: $0.volltext) }
        }
        let anweisungen = Agentenkontext.anweisungen(agent, daten: daten, jetzt: .now, kalender: kalender)
        var antwort = ""
        for try await teil in anbieter.antworten(frage: agent.auftrag, anweisungen: anweisungen, neuerChat: true) { antwort = teil }
        // Die Quellen einer Recherche stehen als Links unter der Antwort.
        return Agentenantwort(text: antwort, quellen: daten.fundstellen.map(\.quelle))
    }

    /// Beim ersten Start: der Morgenüberblick als mitgelieferter Agent. Löscht die Person ihn, kommt er nicht wieder.
    func morgenueberblickAnlegen() {
        let schon = Store.isOverridden ? false : (Preferences.bool(.morgenAngelegt) ?? false)
        guard !schon, !agenten.agenten.contains(where: Morgenueberblick.istMorgenueberblick) else { return }
        // Läuft erst zur nächsten Uhrzeit, nicht gleich nach dem Update (sonst „Guten Morgen!“ am Abend).
        agenten.hinzufuegen(Morgenueberblick.agent, vorn: true)
        Preferences.save(true, for: .morgenAngelegt)
    }

    /// Ein Agent ist fertig: der Morgenüberblick erscheint auch im Chat.
    func agentFertig(_ agent: Agent, _ ergebnis: Agentenergebnis) {
        guard Morgenueberblick.istMorgenueberblick(agent) else { return }
        chat.agentNachricht(ergebnis.text, ueberschrift: agent.name, quellen: ergebnis.quellen)
    }

    /// „Jetzt erstellen“ in der Kachel: den Morgenüberblick laufen lassen; ist er gelöscht, wieder anlegen.
    func morgenueberblickJetzt() {
        agenten.hinzufuegen(Morgenueberblick.agent, vorn: true)
        Task { await agenten.laufen(Morgenueberblick.kennung) }
    }

    /// Ablage > „Neuer Agent“ (⌃⌘N).
    func neuerAgent() {
        sidebar = .agenten
        agenten.neu()
    }

    /// Darstellung > „Agent jetzt laufen lassen“ (⌃⌘R): der gewählte Agent auf der Seite Agenten.
    func agentLaufenLassen() {
        guard sidebar == .agenten, let id = agenten.gewaehlt else { hinweis = String(localized: "Wähle zuerst einen Agenten."); return }
        Task { await agenten.laufen(id) }
    }

    /// Ob Mothership lesen darf, was eine Erlaubnis meint; sonst der Satz dazu.
    func agentenZugriffssatz(_ recht: Agentenrecht) -> String? {
        switch recht {
        case .termine where zugriff[.kalender] != .erlaubt: String(localized: "Mothership darf den Kalender gerade nicht lesen; der Agent sagt das dann.")
        case .aufgaben where zugriff[.erinnerungen] != .erlaubt: String(localized: "Mothership darf die Erinnerungen gerade nicht lesen; der Agent sagt das dann.")
        case .mails where mail.konten.isEmpty:
            String(localized: "Richte zuerst dein Postfach ein: Einstellungen > E-Mail.")
        case .mails where mail.konten.contains(where: { !mail.mitPasswort.contains($0.id) }):
            String(localized: "Gib dein App-Passwort unter Einstellungen > E-Mail einmal neu ein.")
        case .mails where internet.pforte.erlaubnis(.mail) != .erlaubt:
            String(localized: "Erlaube „E-Mail“ in den Einstellungen unter Internet; vorher liest der Agent keine Mails.")
        case .internet where internet.pforte.erlaubnis(.recherche) != .erlaubt:
            String(localized: "Erlaube „Recherche“ in den Einstellungen unter Internet; vorher sucht der Agent nicht.")
        default: nil
        }
    }
}

extension Agentenstart {
    var beschreibung: String {
        switch self {
        case .vonHand: String(localized: "Von Hand")
        case .taeglich(let h, let m):
            // Die Uhrzeit in der Schreibweise des Mac („07:00“ oder „7:00 AM“).
            String(localized: "Täglich um \(Self.uhrzeit(h, m)) Uhr")
        case .beimStart: String(localized: "Wenn Mothership startet")
        }
    }
}

extension Agentenstart {
    /// „07:00“ auf Deutsch, „7:00 AM“ auf Englisch.
    static func uhrzeit(_ h: Int, _ m: Int) -> String {
        var teile = DateComponents()
        teile.hour = h
        teile.minute = m
        let kalender = Monatsraster.kalender()
        guard let datum = kalender.date(from: teile) else { return String(format: "%02d:%02d", h, m) }
        return datum.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale.tagwerk, calendar: kalender))
    }
}

