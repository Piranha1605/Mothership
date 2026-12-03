import AppKit
import SwiftUI
import TagwerkKit

// S-032: Ein Agent liest neue E-Mails direkt aus dem Postfach (IMAP über TLS) und schlägt Aufgaben vor.
// Nur lesen: EXAMINE (Postfach schreibgeschützt geöffnet) und BODY.PEEK (nichts wird als gelesen markiert).
// S-054: mehrere Postfächer; der Agent liest die Eingänge aller Postfächer.

/// Ein Vorschlag aus den Mails, abzuhaken wie im Blatt „Aufgaben aus Notiz“.
struct Mailvorschlag: Identifiable, Equatable {
    let id = UUID()
    var aufgabe: Aufgabe
    var gewaehlt = true
}

/// Die Postfächer der Person: Angaben in den Einstellungen, Passwörter im Schlüsselbund (Konto = Adresse).
@MainActor
@Observable
final class MailModell {
    @ObservationIgnored weak var app: AppModel?

    private(set) var konten: [Mailkonto] = []
    /// Postfächer, deren Passwort im Schlüsselbund liegt (beim Start einmal gelesen, danach mitgeführt).
    private(set) var mitPasswort: Set<UUID> = []
    /// S-054: beim Start zog das alte eine Postfach in die Liste um.
    private(set) var umgezogen = false
    /// Je E-Mail-Agent: bis wann gelesen und welche Vorschläge noch warten; gesichert, damit nichts verloren geht.
    var vorschlaege: [UUID: [Mailvorschlag]] = [:] { didSet { standSichern() } }
    var seit: [UUID: Date] = [:] { didSet { standSichern() } }
    /// Je Agent und Postfach: Beginn des letzten Abrufs, der dieses Postfach gelesen hat (`Mailstand.postfaecher`).
    var seitPostfach: [UUID: [UUID: Date]] = [:] { didSet { standSichern() } }
    /// Zählt jedes Mal, wenn sich Server, Adresse oder Passwort eines Postfachs ändern (dann verbindet Mothership neu).
    private(set) var verbindungsStand = 0

    /// „Verbindung prüfen“, getrennt für Empfangen (IMAP) und Senden (SMTP).
    enum Stand: Equatable { case nie, laeuft, ok(String), fehler(String) }
    struct Pruefung: Equatable { var imap: Stand = .nie; var smtp: Stand = .nie }
    var pruefungen: [UUID: Pruefung] = [:]
    /// Das Postfach, dessen Angaben Einstellungen > E-Mail zeigt.
    var einstellungenGewaehlt: UUID?
    /// Ruft `AppModel`, wenn Postfächer dazukommen, gehen oder sich ändern (die Seite E-Mail lädt dann neu).
    @ObservationIgnored var geaendert: (() -> Void)?

    private func standSichern() {
        var alles: [String: Mailstand] = [:]
        for id in Set(vorschlaege.keys).union(seit.keys).union(seitPostfach.keys) {
            alles[id.uuidString] = Mailstand(seit: seit[id], postfaecher: (seitPostfach[id] ?? [:]).reduce(into: [:]) { $0[$1.key.uuidString] = $1.value },
                                             vorschlaege: (vorschlaege[id] ?? []).map { Mailstand.Vorschlag($0.aufgabe) })
        }
        Preferences.saveJSON(alles, for: .mailstand)
    }

    init() {
        let gemerkt: [String: Mailstand] = Preferences.json(.mailstand) ?? [:]
        for (schluessel, stand) in gemerkt {
            guard let id = UUID(uuidString: schluessel) else { continue }
            if let s = stand.seit { seit[id] = s }
            let jePostfach = stand.postfaecher.reduce(into: [UUID: Date]()) { r, e in if let k = UUID(uuidString: e.key) { r[k] = e.value } }
            if !jePostfach.isEmpty { seitPostfach[id] = jePostfach }
            if !stand.vorschlaege.isEmpty { vorschlaege[id] = stand.vorschlaege.map { Mailvorschlag(aufgabe: $0.aufgabe) } }
        }
        // S-054: das eine Postfach aus S-032 zieht beim ersten Start in die Liste um (ohne neues Passwort: der Schlüssel
        // im Schlüsselbund ist weiter die Adresse). Der alte Eintrag bleibt liegen, für eine ältere Mothership.
        let (liste, umgezogen) = Mailkonten.laden(liste: Preferences.json(.mailKonten), alt: Preferences.json(.postfach))
        konten = liste
        self.umgezogen = umgezogen
        if umgezogen { Preferences.saveJSON(konten, for: .mailKonten) }
        for k in konten {
            if case .gefunden = Schluesselbund.lesen(dienst: Schluesselbund.maildienst, konto: k.adresse) { mitPasswort.insert(k.id) }
        }
    }

    /// Sichert die Liste. `neuVerbinden`: Postfächer kamen dazu oder gingen, Server oder Passwort änderten sich; dann lädt
    /// die Seite E-Mail neu. Name, Signatur und Ablage ändern nichts an der Verbindung.
    private func sichern(neuVerbinden: Bool = true) {
        Preferences.saveJSON(konten, for: .mailKonten)
        app?.internet.pforte.mailServer = Mailkonten.server(konten)
        guard neuVerbinden else { return }
        verbindungsStand += 1
        geaendert?()
    }

    /// Der Stand eines Agenten als `Mailstand` (für `Mailstand.seit(postfach:jetzt:)`).
    func stand(_ agent: UUID) -> Mailstand {
        Mailstand(seit: seit[agent], postfaecher: (seitPostfach[agent] ?? [:]).reduce(into: [:]) { $0[$1.key.uuidString] = $1.value })
    }

    static func satz(_ problem: Mailkonto.Problem) -> String {
        switch problem {
        case .adresse: String(localized: "Das sieht nicht wie eine E-Mail-Adresse aus.")
        case .imap: String(localized: "Prüf den Server für Empfangen (IMAP): nur Buchstaben, Ziffern, Punkte und Bindestriche.")
        case .smtp: String(localized: "Prüf den Server für Senden (SMTP): nur Buchstaben, Ziffern, Punkte und Bindestriche.")
        case .doppelt: String(localized: "Dieses Postfach ist schon eingerichtet.")
        }
    }

    /// „Postfach hinzufügen“: sichert Angaben und Passwort. Das Einrichten ist die Erlaubnis für „E-Mail“.
    func hinzufuegen(_ neu: Mailkonto, passwort: String) -> String? {
        if let problem = Mailkonto.pruefen(neu, andere: konten) { return Self.satz(problem) }
        guard !passwort.isEmpty else { return String(localized: "Gib das Passwort für diese Adresse ein.") }
        guard Schluesselbund.sichern(neu.passwort(passwort), dienst: Schluesselbund.maildienst, konto: neu.adresse) else {
            return String(localized: "Mothership konnte das Passwort nicht im Schlüsselbund ablegen.")
        }
        konten.append(neu)
        mitPasswort.insert(neu.id)
        sichern()
        if app?.internet.pforte.erlaubnis(.mail) == .nieGefragt { app?.internet.pforte.setzen(.mail, .erlaubt) }
        return nil
    }

    /// Name, Signatur, Server und „Gesendetes selbst ablegen“ ändern; die Adresse bleibt.
    @discardableResult
    func aendern(_ konto: Mailkonto) -> String? {
        guard let i = konten.firstIndex(where: { $0.id == konto.id }) else { return nil }
        var neu = konto
        neu.adresse = konten[i].adresse
        if let problem = Mailkonto.pruefen(neu, andere: konten) { return Self.satz(problem) }
        guard neu != konten[i] else { return nil }
        let serverNeu = Mailkonto.brauchtNeueVerbindung(konten[i], neu)
        konten[i] = neu
        if serverNeu { pruefungen[konto.id] = nil }
        sichern(neuVerbinden: serverNeu)
        return nil
    }

    func passwortSetzen(_ id: UUID, _ passwort: String) -> String? {
        guard let konto = konten.first(where: { $0.id == id }), !passwort.isEmpty else { return nil }
        // Dasselbe Passwort noch einmal: nichts zu tun, keine neue Anmeldung.
        if case .gefunden(let bisher) = Schluesselbund.lesen(dienst: Schluesselbund.maildienst, konto: konto.adresse),
           bisher == konto.passwort(passwort) { return nil }
        guard Schluesselbund.sichern(konto.passwort(passwort), dienst: Schluesselbund.maildienst, konto: konto.adresse) else {
            return String(localized: "Mothership konnte das Passwort nicht im Schlüsselbund ablegen.")
        }
        mitPasswort.insert(id)
        pruefungen[id] = nil
        verbindungsStand += 1
        geaendert?()
        return nil
    }

    /// Entfernt das Postfach aus Mothership und sein Passwort aus dem Schlüsselbund; die Mails bleiben auf dem Server.
    func entfernen(_ id: UUID) {
        guard let konto = konten.first(where: { $0.id == id }) else { return }
        Schluesselbund.loeschen(dienst: Schluesselbund.maildienst, konto: konto.adresse)
        konten.removeAll { $0.id == id }
        mitPasswort.remove(id)
        pruefungen[id] = nil
        sichern()
    }

    /// „Verbindung prüfen“: Empfangen (anmelden, Ordner zählen) und Senden (anmelden, nichts senden), getrennt gemeldet.
    func pruefen(_ id: UUID) async {
        guard let konto = konten.first(where: { $0.id == id }) else { return }
        pruefungen[id] = Pruefung(imap: .laeuft, smtp: .laeuft)
        do {
            let anzahl = try await sitzung(konto, was: String(localized: "Verbindung prüfen (anmelden, Ordner zählen)"), fragen: true) { v in
                let (befehl, _) = Ordnerliste.befehl(faehigkeiten: v.faehigkeiten)
                let (status, zeilen) = try await v.befehl(befehl)
                guard case .ok = status else { throw MailFehler.server("LIST") }
                return Ordnerliste.sortiert(Ordnerliste.lesen(zeilen)).count
            }
            pruefungen[id]?.imap = .ok(anzahl == 1 ? String(localized: "Empfangen: verbunden, 1 Ordner")
                                       : String(localized: "Empfangen: verbunden, \(anzahl) Ordner"))
        } catch {
            pruefungen[id]?.imap = .fehler(String(localized: "Empfangen: \(Self.satz(error))"))
        }
        do {
            try await smtpPruefen(konto)
            pruefungen[id]?.smtp = .ok(String(localized: "Senden: Anmeldung klappt (gesendet wurde nichts)"))
        } catch {
            pruefungen[id]?.smtp = .fehler(String(localized: "Senden: \(Self.satz(error))"))
        }
    }

    /// Ein Satz zu einem Fehler: Postfach, Internet (Bilder) oder Datei (Anhang sichern) beim Namen genannt.
    static func satz(_ fehler: Error) -> String {
        if let f = fehler as? MailFehler { return f.satz }
        if let f = fehler as? InternetFehler {
            switch f {
            case .nichtErlaubt: return MailFehler.nichtErlaubt.satz
            case .keineVerbindung: return MailFehler.keineVerbindung.satz
            case .abgebrochen: return String(localized: "Abgebrochen.")
            case .falschesZiel, .fehlgeschlagen: return String(localized: "Das Bild ließ sich nicht laden.")
            }
        }
        let ns = fehler as NSError
        if fehler is CocoaError || ns.domain == NSCocoaErrorDomain || ns.domain == NSPOSIXErrorDomain {
            return String(localized: "Mothership konnte die Datei nicht sichern: \(ns.localizedDescription)")
        }
        return MailFehler.keineVerbindung.satz
    }

    /// Holt die Mails seit `seit` aus dem Eingang jedes Postfachs (je höchstens 30, neueste zuerst) und sagt, wie viele
    /// ältere es darüber hinaus gab. Nur lesen. Geht ein Postfach nicht, liest Mothership die anderen; gehen alle nicht,
    /// kommt der Fehler des ersten.
    func abrufen(seit seitFuer: (Mailkonto) -> Date, fragen: Bool) async throws
        -> (mails: [Mail], ausgelassen: Int, fehler: [String], gelesen: Set<UUID>) {
        guard let app, !konten.isEmpty else { throw MailFehler.keinPostfach }
        var alle: [Mail] = []
        var ausgelassen = 0
        var fehler: [(Mailkonto, Error)] = []
        var gelesen: Set<UUID> = []
        for konto in konten {
            let seit = seitFuer(konto)
            do {
                let (mails, mehr) = try await sitzung(konto, was: String(localized: "Neue E-Mails abrufen (nur lesen)"), fragen: fragen) { v in
                    try await v.ordnerOeffnen("INBOX", schreibend: false)
                    // Einen Tag früher fragen: das Postfach rechnet „seit“ in seiner eigenen Zeitzone; genau gefiltert wird danach.
                    let frueher = app.kalender.date(byAdding: .day, value: -1, to: seit) ?? seit
                    let (suche, zeilen) = try await v.befehl("UID SEARCH SINCE \(IMAP.tag(frueher, kalender: app.kalender))")
                    guard case .ok = suche else { throw MailFehler.server("SEARCH") }
                    let gefunden = zeilen.flatMap { IMAP.uids($0.zeile) }.sorted()
                    let uids = Array(gefunden.suffix(Mailaufgaben.grenze))
                    var mails: [Mail] = []
                    if !uids.isEmpty {
                        let liste = uids.map(String.init).joined(separator: ",")
                        let (holen, antworten) = try await v.befehl("UID FETCH \(liste) (UID INTERNALDATE BODY.PEEK[HEADER] BODY.PEEK[TEXT]<0.20000>)")
                        guard case .ok = holen else { throw MailFehler.server("FETCH") }
                        mails = antworten.compactMap { IMAP.mail($0, kalender: app.kalender) }.filter { mail in mail.datum.map { seit < $0 } ?? true }
                    }
                    // Ausgelassen: was die Suche mehr fand als die 30 neuesten (grob: auch etwas zu Alte zählen nicht mit).
                    return (mails, Swift.max(0, gefunden.count - uids.count))
                }
                alle += mails
                ausgelassen += mehr
                gelesen.insert(konto.id)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                fehler.append((konto, error))
            }
        }
        if fehler.count == konten.count, let erster = fehler.first?.1 { throw erster }
        return (alle.sorted { ($1.datum ?? .distantPast) < ($0.datum ?? .distantPast) }, ausgelassen,
                fehler.map { String(localized: "„\($0.0.bezeichnung)“: \(Self.satz($0.1))") }, gelesen)
    }
}

extension AppModel {
    /// Der E-Mail-Agent: neue Mails seit dem letzten Lauf (höchstens eine Woche), mit KI Aufgaben-Vorschläge,
    /// ohne KI die Liste der Mails. Er fragt nie selbst um Erlaubnis.
    func mailsDurchsehen(_ agent: Agent, modell: Modelleintrag?) async throws -> Agentenantwort {
        guard !mail.konten.isEmpty else { throw AgentenFehler.mail(MailFehler.keinPostfach.satz) }
        let jetzt = Date.now
        // Je Postfach ab dem Beginn seines letzten erfolgreichen Abrufs: so fehlt keine Mail, die während eines Laufs ankam
        // oder in einem Postfach lag, das beim letzten Mal nicht erreichbar war.
        let stand = mail.stand(agent.id)
        let gelesenBis = Date.now
        let mails: [Mail], ausgelassen: Int, fehler: [String], gelesenePostfaecher: Set<UUID>
        do {
            (mails, ausgelassen, fehler, gelesenePostfaecher) = try await mail.abrufen(seit: { stand.seit(postfach: $0.id, jetzt: jetzt) }, fragen: false)
        } catch let f as MailFehler {
            throw AgentenFehler.mail(f.satz)
        }
        for id in gelesenePostfaecher { mail.seitPostfach[agent.id, default: [:]][id] = gelesenBis }
        // Ein Postfach ging nicht: die anderen sind gelesen, der Satz sagt, welches fehlt.
        let liste = ([Mailaufgaben.ohneKI(mails, ausgelassen: ausgelassen)] + fehler).joined(separator: "\n")
        guard !mails.isEmpty else { return Agentenantwort(text: liste) }
        let bereit = KIPruefung.zustand(ki.einstellungen, apple: Store.isOverridden ? .verfuegbar : ki.appleStand, chat: modell) == .bereit
        guard bereit, let anbieter = try? agentenAnbieter(modell, aufDemMac: true),
              let gelesen = try? await anbieter.aufgabenLesen(Mailaufgaben.hinweis + "\nAuftrag der Person: \(agent.auftrag)\n\n"
                                                              + Mailaufgaben.fuerKI(mails), jetzt: jetzt) else {
            return Agentenantwort(text: liste)
        }
        let vorschlaege = Notizaufgaben.vorschlaege(aus: gelesen, vorhanden: aufgaben, jetzt: jetzt, kalender: kalender)
        // Was noch auf einen Klick wartet, bleibt; Neues kommt dazu.
        let wartend = (mail.vorschlaege[agent.id] ?? []).map(\.aufgabe)
        let alle = Mailaufgaben.zusammenfuehren(wartend, vorschlaege)
        mail.vorschlaege[agent.id] = (mail.vorschlaege[agent.id] ?? []) + alle.dropFirst(wartend.count).map { Mailvorschlag(aufgabe: $0) }
        let satz = switch vorschlaege.count {
        case 0: String(localized: "Daraus ist nichts zu tun.")
        case 1: String(localized: "Mothership schlägt 1 Aufgabe vor; hak ab, was angelegt werden soll.")
        default: String(localized: "Mothership schlägt \(vorschlaege.count) Aufgaben vor; hak ab, was angelegt werden soll.")
        }
        return Agentenantwort(text: liste + "\n\n" + satz)
    }

    /// „N Aufgaben anlegen“ unter der Antwort eines E-Mail-Agenten; ⌘Z nimmt sie zurück.
    func mailAufgabenAnlegen(_ agentID: UUID, undo: UndoManager? = Hauptfenster.undo) {
        guard let zeilen = mail.vorschlaege[agentID] else { return }
        if let fehler = eintragsFehler(.erinnerungen) { hinweis = fehler; return }
        guard let liste = erinnerungsListen.first else { return }
        var angelegt: Set<UUID> = []
        for zeile in zeilen where zeile.gewaehlt {
            var aufgabe = zeile.aufgabe
            aufgabe.listeID = liste.id
            aufgabe.liste = liste.titel
            aufgabe.notiz = String(localized: "Aus einer E-Mail")
            if (try? aufgabeEintragen(aufgabe, undo: undo)) != nil { angelegt.insert(zeile.id) }
        }
        guard !angelegt.isEmpty else { hinweis = String(localized: "Die Aufgaben ließen sich nicht sichern. Versuch es noch einmal."); return }
        undo?.setActionName(angelegt.count == 1 ? String(localized: "Aufgabe anlegen") : String(localized: "Aufgaben anlegen"))
        mail.vorschlaege[agentID]?.removeAll { angelegt.contains($0.id) }
        AccessibilityNotification.Announcement(angelegt.count == 1 ? String(localized: "1 Aufgabe angelegt")
                                               : String(localized: "\(angelegt.count) Aufgaben angelegt")).post()
    }

    /// Ein fertiger E-Mail-Agent: täglich um 8 Uhr, nur „E-Mails lesen“.
    func mailAgentAnlegen() {
        var neu = Agent(name: String(localized: "E-Mails"), auftrag: String(localized: "Sieh meine neuen E-Mails durch und schlag vor, was ich tun muss."),
                        rechte: [.mails])
        neu.start = .taeglich(stunde: 8, minute: 0)
        agenten.hinzufuegen(neu, vorn: true)
        agenten.gewaehlt = neu.id
        sidebar = .agenten
    }
}

/// Unter der Antwort eines E-Mail-Agenten: die vorgeschlagenen Aufgaben zum Abhaken.
struct MailVorschlagAnsicht: View {
    @Environment(AppModel.self) private var model
    let agentID: UUID

    var body: some View {
        let vorschlaege = model.mail
        let zeilen = vorschlaege.vorschlaege[agentID] ?? []
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(zeilen) { z in
                Toggle(isOn: Binding(get: { vorschlaege.vorschlaege[agentID]?.first { $0.id == z.id }?.gewaehlt ?? false }, set: { an in
                    if let i = vorschlaege.vorschlaege[agentID]?.firstIndex(where: { $0.id == z.id }) { vorschlaege.vorschlaege[agentID]?[i].gewaehlt = an }
                })) {
                    if let faellig = z.aufgabe.faellig {
                        Text("\(z.aufgabe.titel) · \(faellig.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: .tagwerk)))")
                    } else {
                        Text(z.aufgabe.titel)
                    }
                }
                .toggleStyle(.checkbox)
            }
            let n = zeilen.filter(\.gewaehlt).count
            Button(n == 1 ? String(localized: "1 Aufgabe anlegen") : String(localized: "\(n) Aufgaben anlegen")) { model.mailAufgabenAnlegen(agentID) }
                .buttonStyle(.borderedProminent)
                .disabled(n == 0)
                .help("Legt die gewählten Aufgaben in deinen Erinnerungen an; ⌘Z nimmt sie zurück")
        }
        .padding(.top, Space.xs)
    }
}

