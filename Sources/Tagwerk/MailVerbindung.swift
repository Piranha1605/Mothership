import Foundation
import Network
import TagwerkKit

// S-032, S-054: die Leitung zum Postfach (IMAP über TLS, SMTP über TLS nur zum Prüfen), immer durch die Internet-Pforte:
// jede Sitzung braucht die Erlaubnis „E-Mail“, geht nur an die Server der eingetragenen Postfächer und steht im Protokoll.

/// Warum es mit dem Postfach nicht ging, in einem Satz.
enum MailFehler: Error, Equatable {
    case keinPostfach
    case keineVerbindung
    case unsicher
    case anmeldung(gmail: Bool)
    case server(String)
    case zeit
    case nichtErlaubt
    case schluesselbund
    case umlaute
    case keinPasswort
    /// Die UIDVALIDITY des Ordners hat sich geändert: die gemerkten Nummern meinen andere Mails.
    case veraltet
    /// S-059: der Server hat die Mail nicht angenommen (mit seinem Satz), einen Empfänger nicht, oder jetzt nicht.
    case versand(String)
    case empfaenger(String)
    case spaeter
    /// S-061: ein Satz, warum Ordnen nicht geht.
    case ordnen(String)
    /// S-059: die Zeit lief ab, nachdem die ganze Mail beim Server war, aber bevor er „angenommen“ sagte.
    case vielleichtGesendet

    var satz: String {
        switch self {
        case .keinPostfach: String(localized: "Richte zuerst dein Postfach ein: Einstellungen > E-Mail.")
        case .keineVerbindung: String(localized: "Das Postfach ist gerade nicht erreichbar. Ist der Mac mit dem Internet verbunden?")
        case .unsicher: String(localized: "Die Verbindung zum Postfach war nicht sicher; Mothership hat abgebrochen.")
        case .anmeldung(true): String(localized: "Google hat die Anmeldung abgelehnt. Nimm ein App-Passwort, nicht dein normales Google-Passwort, und prüf die Adresse.")
        case .anmeldung(false): String(localized: "Das Postfach hat die Anmeldung abgelehnt. Prüf Adresse und Passwort; manche Anbieter verlangen ein App-Passwort oder das Einschalten von IMAP.")
        case .server(let text): String(localized: "Das Postfach meldet einen Fehler: \(text)")
        case .zeit: String(localized: "Das Postfach hat zu lange nicht geantwortet. Versuch es später noch einmal.")
        case .nichtErlaubt: String(localized: "Erlaube „E-Mail“ in den Einstellungen unter Internet.")
        case .schluesselbund: String(localized: "Mothership kommt gerade nicht an das Passwort im Schlüsselbund. Versuch es nach dem Entsperren des Mac noch einmal.")
        case .umlaute: String(localized: "Das Passwort enthält Umlaute oder Sonderzeichen, die das Postfach so nicht annimmt. Nimm ein App-Passwort.")
        case .keinPasswort: String(localized: "Gib das Passwort für dieses Postfach unter Einstellungen > E-Mail einmal neu ein.")
        case .veraltet: String(localized: "Der Ordner hat sich auf dem Server geändert; Mothership lädt die Liste neu. Versuch es danach noch einmal.")
        case .versand(let text): String(localized: "Der Server hat die Mail nicht angenommen: \(text)")
        case .empfaenger(let a): String(localized: "Der Server nimmt die Adresse „\(a)“ nicht an. Prüf sie und sende noch einmal.")
        case .ordnen(let satz): satz
        case .vielleichtGesendet: String(localized: "Die E-Mail wurde vielleicht schon gesendet: Der Server hat nach dem Empfang nicht mehr geantwortet. Sieh im Ordner „Gesendet“ (oder beim Empfänger) nach, bevor du noch einmal sendest.")
        case .spaeter: String(localized: "Der Server nimmt gerade keine Mail an (etwa weil die Sendegrenze je Stunde erreicht ist). Versuch es später noch einmal.")
        }
    }
}

/// Eine Verbindung zum Postfach: TLS (im Prüfmodus zu 127.0.0.1 auch ohne), Befehle und vollständige Antworten.
final class MailVerbindung {
    private let verbindung: NWConnection
    private var puffer = Data()
    private var naechstes = 1
    /// Was das Postfach nach der Anmeldung kann (CAPABILITY), groß geschrieben.
    var faehigkeiten: Set<String> = []
    /// Der Ordner, der gerade offen ist, und ob schreibend (SELECT) oder nur lesend (EXAMINE).
    private(set) var offen: (pfad: String, schreibend: Bool)?
    /// UIDVALIDITY des offenen Ordners.
    private(set) var uidGueltigkeit: Int?
    /// Die Statuszeile des letzten Befehls („T7 OK [COPYUID …] fertig“): dort stehen COPYUID und APPENDUID.
    private(set) var letzterStatus = ""

    init(host: String, port: Int, tls: Bool) {
        let parameter: NWParameters = tls ? NWParameters(tls: NWProtocolTLS.Options(), tcp: NWProtocolTCP.Options()) : .tcp
        verbindung = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: UInt16(port)) ?? 993, using: parameter)
    }

    private final class Einmal { var fertig = false }

    func oeffnen() async throws {
        let einmal = Einmal()
        try await withCheckedThrowingContinuation { (weiter: CheckedContinuation<Void, Error>) in
            verbindung.stateUpdateHandler = { zustand in
                MainActor.assumeIsolated {
                    guard !einmal.fertig else { return }
                    switch zustand {
                    case .ready: einmal.fertig = true; weiter.resume()
                    case .failed(let fehler): einmal.fertig = true; weiter.resume(throwing: Self.einordnen(fehler))
                    case .waiting: einmal.fertig = true; weiter.resume(throwing: MailFehler.keineVerbindung)
                    case .cancelled: einmal.fertig = true; weiter.resume(throwing: MailFehler.zeit)
                    default: break
                    }
                }
            }
            verbindung.start(queue: .main)
        }
    }

    nonisolated static func einordnen(_ fehler: NWError) -> MailFehler {
        if case .tls = fehler { return .unsicher }
        return .keineVerbindung
    }

    func schliessen() { verbindung.cancel() }

    /// Die nächste vollständige Antwort des Postfachs.
    func lesen() async throws -> IMAP.Antwort {
        while true {
            if let antwort = IMAP.antwort(puffer) {
                puffer.removeFirst(antwort.laenge)
                return antwort
            }
            guard puffer.count < 60_000_000 else { throw MailFehler.server("zu groß") }
            puffer += try await empfangen()
        }
    }

    /// SMTP: eine ganze Antwort („250-…“ bis „250 …“); Code und letzte Zeile.
    func smtpAntwort() async throws -> (code: Int, text: String) {
        while true {
            let a = try await lesen()
            let z = a.zeile
            guard z.count >= 3, let code = Int(z.prefix(3)) else { throw MailFehler.server(String(z.prefix(80))) }
            if z.count == 3 || z[z.index(z.startIndex, offsetBy: 3)] == " " { return (code, z) }
        }
    }

    private func empfangen() async throws -> Data {
        try await withCheckedThrowingContinuation { weiter in
            verbindung.receive(minimumIncompleteLength: 1, maximumLength: 262_144) { daten, _, ende, fehler in
                if let daten, !daten.isEmpty { weiter.resume(returning: daten) }
                else if let fehler { weiter.resume(throwing: Self.einordnen(fehler)) }
                else if ende { weiter.resume(throwing: MailFehler.keineVerbindung) }
                else { weiter.resume(returning: Data()) }
            }
        }
    }

    func senden(_ daten: Data) async throws {
        try await withCheckedThrowingContinuation { (weiter: CheckedContinuation<Void, Error>) in
            verbindung.send(content: daten, completion: .contentProcessed { fehler in
                if let fehler { weiter.resume(throwing: Self.einordnen(fehler)) } else { weiter.resume() }
            })
        }
    }

    /// Schickt einen Befehl und sammelt die Antworten bis zu seinem Ausgang.
    func befehl(_ text: String) async throws -> (IMAP.Status, [IMAP.Antwort]) {
        try await befehl(teile: [.text(text)])
    }

    /// Ein Befehl mit eingebetteten Daten: vor jedem Stück „{n}“ wartet Mothership auf „+“ (RFC 3501 §7.5).
    func befehl(teile: [Befehlsteil]) async throws -> (IMAP.Status, [IMAP.Antwort]) {
        let tag = "T\(naechstes)"
        naechstes += 1
        var zeile = Data((tag + " ").utf8)
        var gesammelt: [IMAP.Antwort] = []
        for teil in teile {
            switch teil {
            case .text(let t): zeile += Data(t.utf8)
            case .literal(let d):
                zeile += Data("{\(d.count)}\r\n".utf8)
                try await senden(zeile)
                zeile = Data()
                while true {
                    let a = try await lesen()
                    if a.zeile.hasPrefix("+") { break }
                    if let status = IMAP.status(a.zeile, tag: tag) { letzterStatus = a.zeile; return (status, gesammelt) }
                    gesammelt.append(a)
                }
                zeile = d
            }
        }
        try await senden(zeile + Data("\r\n".utf8))
        while true {
            let antwort = try await lesen()
            if let status = IMAP.status(antwort.zeile, tag: tag) { letzterStatus = antwort.zeile; return (status, gesammelt) }
            gesammelt.append(antwort)
        }
    }

    /// Öffnet einen Ordner: SELECT nur, wenn Mothership darin etwas ändern soll (gelesen, markiert), sonst EXAMINE.
    /// `erwartet`: die UIDVALIDITY, unter der die UIDs gemerkt wurden; ist sie anders, wirkt Mothership auf nichts.
    func ordnerOeffnen(_ pfad: String, schreibend: Bool, erwartet: Int? = nil) async throws {
        if offen == nil || offen?.pfad != pfad || (schreibend && offen?.schreibend == false) {
            guard let name = IMAP.zitat(pfad) else { throw MailFehler.server(pfad) }
            let (status, zeilen) = try await befehl("\(schreibend ? "SELECT" : "EXAMINE") \(name)")
            guard case .ok = status else { throw MailFehler.server(UTF7Mod.dekodieren(pfad)) }
            offen = (pfad, schreibend)
            uidGueltigkeit = IMAP.uidGueltigkeit(zeilen)
        }
        if let erwartet, let jetzt = uidGueltigkeit, erwartet != jetzt { throw MailFehler.veraltet }
    }
}

/// Merkt, ob eine Sitzung an ihrer Zeitgrenze abgebrochen wurde.
private final class Zeitwache { var abgelaufen = false }

extension MailModell {
    /// Im Prüfmodus ein Schein-Postfach auf 127.0.0.1 (tools/fake-imap.py), ohne TLS; sonst immer TLS.
    func ziel(_ s: Mailserver) -> (host: String, port: Int, tls: Bool) {
        if Store.isOverridden, s.host == "127.0.0.1" { return (s.host, s.port, false) }
        return (s.host, s.port, true)
    }

    /// Das Passwort aus dem Schlüsselbund, schon in Anführungszeichen für LOGIN.
    private func anmeldung(_ konto: Mailkonto) throws -> (benutzer: String, kennwort: String, roh: String) {
        let passwort: String
        switch Schluesselbund.lesen(dienst: Schluesselbund.maildienst, konto: konto.adresse) {
        case .gefunden(let wert): passwort = wert
        case .keiner: throw MailFehler.keinPasswort
        case .gesperrt: throw MailFehler.schluesselbund
        }
        guard let benutzer = IMAP.zitat(konto.adresse) else { throw MailFehler.anmeldung(gmail: konto.istGmail) }
        guard let kennwort = IMAP.zitat(passwort) else { throw MailFehler.umlaute }
        return (benutzer, kennwort, passwort)
    }

    /// Eine Sitzung mit dem Postfach: Erlaubnis und Protokoll über die Pforte, anmelden, `arbeit`, abmelden.
    /// Nach `dauer` ist Schluss, egal wo es hängt; ein Abbruch der Aufgabe schließt sofort.
    func sitzung<T>(_ konto: Mailkonto, was: String, fragen: Bool, dauer: Duration = .seconds(30),
                    _ arbeit: (MailVerbindung) async throws -> T) async throws -> T {
        guard let app else { throw MailFehler.keinPostfach }
        let (benutzer, kennwort, _) = try anmeldung(konto)
        let pforte = app.internet.pforte
        pforte.mailServer = Mailkonten.server(konten)
        let id: UUID
        do {
            id = try await pforte.verbindungBeginnen(.mail, ziel: konto.imap.host, adresse: "\(konto.imap.host):\(konto.imap.port)",
                                                    was: was, fragen: fragen)
        } catch { throw MailFehler.nichtErlaubt }
        var ausgang = Ausgang.fehlgeschlagen
        defer { pforte.verbindungBeenden(id, ausgang) }
        let (host, port, tls) = ziel(konto.imap)
        let v = MailVerbindung(host: host, port: port, tls: tls)
        let merker = Zeitwache()
        let wache = Task { @MainActor in
            try? await Task.sleep(for: dauer)
            if !Task.isCancelled { merker.abgelaufen = true; v.schliessen() }
        }
        defer { wache.cancel(); v.schliessen() }
        return try await withTaskCancellationHandler {
            do {
                try await v.oeffnen()
                _ = try await v.lesen()  // Begrüßung
                switch try await v.befehl("LOGIN \(benutzer) \(kennwort)").0 {
                case .ok: break
                case .nein, .schlecht: throw MailFehler.anmeldung(gmail: konto.istGmail)
                }
                // Nach der Anmeldung kann ein Postfach mehr als davor (Gmail: MOVE, UIDPLUS).
                v.faehigkeiten = Ordnerliste.faehigkeiten(try await v.befehl("CAPABILITY").1)
                let ergebnis = try await arbeit(v)
                _ = try? await v.befehl("LOGOUT")
                ausgang = .fertig
                return ergebnis
            } catch let f as MailFehler {
                if Task.isCancelled { ausgang = .abgebrochen; throw CancellationError() }
                if merker.abgelaufen || f == .zeit { ausgang = .abgebrochen; throw MailFehler.zeit }
                ausgang = f == .keineVerbindung ? .keineVerbindung : .fehlgeschlagen
                throw f
            } catch {
                ausgang = .abgebrochen
                throw error
            }
        } onCancel: {
            Task { @MainActor in v.schliessen() }
        }
    }

    /// „Verbindung prüfen“ für SMTP: anmelden und wieder gehen; gesendet wird nichts.
    func smtpPruefen(_ konto: Mailkonto) async throws {
        try await smtpSitzung(konto, was: String(localized: "Versand prüfen (SMTP, es wird nichts gesendet)"), dauer: .seconds(20)) { _ in }
    }

    /// Grundzeit für eine SMTP-Sitzung; dazu kommt Zeit je Größe (der Selbsttest kürzt sie, um das Ablaufen zu prüfen).
    static var smtpGrundzeit: Duration = .seconds(60)

    /// Wie weit eine Mail beim Server ist: nach dem „.“ liegt sie dort, nach „250“ hat er sie angenommen.
    private final class Versandstand { var punkt = false; var angenommen = false }

    /// S-059: eine Mail senden. Im Protokoll stehen die Empfänger, nie der Text. Nach „250“ auf DATA gilt sie als gesendet,
    /// was danach auch schiefgeht (QUIT); läuft die Zeit zwischen „.“ und Antwort ab, sagt der Fehler: vielleicht gesendet.
    func smtpSenden(_ konto: Mailkonto, nachricht: Data, empfaenger: [String]) async throws {
        guard SMTP.sicher(konto.adresse), !empfaenger.isEmpty, empfaenger.allSatisfy(SMTP.sicher) else { throw MailFehler.server("RCPT") }
        let stand = Versandstand()
        // Bis 70 MB: Grundzeit und eine Sekunde je 50 KB (langsamer Upload), höchstens eine halbe Stunde.
        let dauer = min(Self.smtpGrundzeit + .seconds(nachricht.count / 50_000), .seconds(1_800))
        do {
            try await smtpVersand(konto, nachricht: nachricht, empfaenger: empfaenger, dauer: dauer, stand: stand)
        } catch {
            if stand.angenommen { return }
            if stand.punkt { throw MailFehler.vielleichtGesendet }
            throw error
        }
    }

    private func smtpVersand(_ konto: Mailkonto, nachricht: Data, empfaenger: [String], dauer: Duration, stand: Versandstand) async throws {
        try await smtpSitzung(konto, was: String(localized: "E-Mail senden an \(empfaenger.joined(separator: ", "))"), dauer: dauer) { v in
            try await v.senden(Data("MAIL FROM:<\(konto.adresse)>\r\n".utf8))
            let von = try await v.smtpAntwort()
            guard von.code == 250 else { throw Self.versandFehler(von) }
            for r in empfaenger {
                try await v.senden(Data("RCPT TO:<\(r)>\r\n".utf8))
                let a = try await v.smtpAntwort()
                guard a.code == 250 || a.code == 251 else { throw a.code >= 500 ? MailFehler.empfaenger(r) : Self.versandFehler(a) }
            }
            try await v.senden(Data("DATA\r\n".utf8))
            let bereit = try await v.smtpAntwort()
            guard bereit.code == 354 else { throw Self.versandFehler(bereit) }
            try await v.senden(SMTP.punktgesichert(nachricht) + Data(".\r\n".utf8))
            stand.punkt = true
            let fertig = try await v.smtpAntwort()
            guard fertig.code == 250 else { throw Self.versandFehler(fertig) }
            stand.angenommen = true
        }
    }

    static func versandFehler(_ a: (code: Int, text: String)) -> MailFehler {
        // 450 bei IONOS: Sendegrenze je Stunde erreicht (docs/research/email.md §9): später noch einmal, kein Fehler der Mail.
        (400..<500).contains(a.code) ? .spaeter : .versand(String(a.text.dropFirst(4).prefix(160)))
    }

    /// Eine SMTP-Sitzung durch die Pforte: TLS, 220, EHLO, AUTH PLAIN, `arbeit`, QUIT.
    private func smtpSitzung(_ konto: Mailkonto, was: String, dauer: Duration, _ arbeit: (MailVerbindung) async throws -> Void) async throws {
        guard let app else { throw MailFehler.keinPostfach }
        let (_, _, roh) = try anmeldung(konto)
        let pforte = app.internet.pforte
        pforte.mailServer = Mailkonten.server(konten)
        let id: UUID
        do {
            id = try await pforte.verbindungBeginnen(.mail, ziel: konto.smtp.host, adresse: "\(konto.smtp.host):\(konto.smtp.port)", was: was, fragen: true)
        } catch { throw MailFehler.nichtErlaubt }
        var ausgang = Ausgang.fehlgeschlagen
        defer { pforte.verbindungBeenden(id, ausgang) }
        let (host, port, tls) = ziel(konto.smtp)
        let v = MailVerbindung(host: host, port: port, tls: tls)
        let merker = Zeitwache()
        let wache = Task { @MainActor in
            try? await Task.sleep(for: dauer)
            if !Task.isCancelled { merker.abgelaufen = true; v.schliessen() }
        }
        defer { wache.cancel(); v.schliessen() }
        do {
            try await v.oeffnen()
            guard try await v.smtpAntwort().code == 220 else { throw MailFehler.server("SMTP") }
            try await v.senden(Data("EHLO mothership.local\r\n".utf8))
            guard try await v.smtpAntwort().code == 250 else { throw MailFehler.server("EHLO") }
            // AUTH PLAIN: base64 von „\0Benutzer\0Passwort“ (RFC 4616); Umlaute gehen hier als UTF-8.
            try await v.senden(Data("AUTH PLAIN \(SMTP.plain(konto.adresse, roh))\r\n".utf8))
            guard try await v.smtpAntwort().code == 235 else { throw MailFehler.anmeldung(gmail: konto.istGmail) }
            try await arbeit(v)
            // Was nach der Arbeit kommt, ist Höflichkeit: ein Fehler beim QUIT ändert nichts mehr.
            try? await v.senden(Data("QUIT\r\n".utf8))
            _ = try? await v.smtpAntwort()
            ausgang = .fertig
        } catch let f as MailFehler {
            if merker.abgelaufen { ausgang = .abgebrochen; throw MailFehler.zeit }
            ausgang = f == .keineVerbindung ? .keineVerbindung : .fehlgeschlagen
            throw f
        }
    }
}
