import AppKit
import SwiftUI
import TagwerkKit
import UserNotifications

// S-062: Solange Mothership offen ist, sieht es alle fünf Minuten im Eingang jedes Postfachs nach (STATUS mit UIDNEXT, eine
// kurze Sitzung, nie mehr als eine je Postfach gleichzeitig). Neue ungelesene Mails: Mitteilung des Mac (je Postfach
// abschaltbar, gefragt wird erst beim Einschalten), Zahl in der Seitenleiste und im Dock. Dazu „Aufgabe daraus machen“.

/// Mitteilungen des Mac, austauschbar für Prüfungen.
@MainActor
protocol Mitteilungsweg: AnyObject {
    /// Fragt einmal um Erlaubnis (erst wenn die Person Mitteilungen einschaltet); true, wenn erlaubt.
    func erlauben() async -> Bool
    func zeigen(id: String, titel: String, text: String)
    /// Mitteilungen zu Mails, die inzwischen gelesen sind, gehen aus der Mitteilungszentrale.
    func entfernen(ids: [String])
}

final class SystemMitteilungen: NSObject, Mitteilungsweg, UNUserNotificationCenterDelegate {
    override init() {
        super.init()
        // Vor der ersten Mitteilung: auch wenn Mothership vorne ist, zeigt der Mac das Banner (sonst bliebe es stumm).
        UNUserNotificationCenter.current().delegate = self
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func entfernen(ids: [String]) {
        guard !ids.isEmpty else { return }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
    }

    func erlauben() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func zeigen(id: String, titel: String, text: String) {
        let inhalt = UNMutableNotificationContent()
        inhalt.title = titel
        inhalt.body = text
        inhalt.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: inhalt, trigger: nil))
    }
}

/// Im Prüflauf: fragt niemanden und zeigt nichts, schreibt nur mit.
final class TestMitteilungen: Mitteilungsweg {
    var erlaubt = true
    private(set) var gefragt = 0
    private(set) var gezeigt: [(id: String, titel: String, text: String)] = []
    private(set) var entfernt: [String] = []
    func erlauben() async -> Bool { gefragt += 1; return erlaubt }
    func entfernen(ids: [String]) { entfernt += ids }
    func zeigen(id: String, titel: String, text: String) { gezeigt.append((id, titel, text)) }
}

extension PostModell {
    /// Nachsehen alle fünf Minuten (im Prüflauf nie von selbst: der Selbsttest ruft `nachNeuenSehen`).
    func wacheStarten() {
        guard !Store.isOverridden, wache == nil else { return }
        wache = Task { [weak self] in
            while !Task.isCancelled {
                await self?.nachNeuenSehen()
                try? await Task.sleep(for: Eingangswache.abstand)
            }
        }
    }

    /// Einmal nachsehen, je Postfach nacheinander. Fragt nie um Erlaubnis; Fehler bleiben still (das nächste Mal geht es).
    /// Gibt die neuen Mails zurück (für den Selbsttest).
    @discardableResult
    func nachNeuenSehen() async -> [Mailkopf] {
        guard let app else { return [] }
        var alleNeuen: [Mailkopf] = []
        for konto in konten {
            let bekannt = bekannteUID[konto.id]
            guard let (naechste, zeilen, neue) = try? await app.mail.sitzung(konto, was: String(localized: "Auf neue E-Mails prüfen"), fragen: false,
                                                                            { v -> (Int?, [IMAP.Antwort], [Mailkopf]) in
                let (s, z) = try await v.befehl(#"STATUS "INBOX" (UIDNEXT UNSEEN MESSAGES)"#)
                guard case .ok = s else { throw MailFehler.server("STATUS") }
                let naechste = IMAP.naechsteUID(z)
                guard let bereich = Eingangswache.neue(bekannt: bekannt, jetzt: naechste) else { return (naechste, z, []) }
                try await v.ordnerOeffnen("INBOX", schreibend: false)
                let (s2, z2) = try await v.befehl("UID SEARCH UID \(bereich.lowerBound):*")
                guard case .ok = s2 else { return (naechste, z, []) }
                let uids = z2.flatMap { IMAP.uids($0.zeile) }.filter { $0 >= bereich.lowerBound }
                guard !uids.isEmpty else { return (naechste, z, []) }
                let (s3, z3) = try await v.befehl(Mailliste.fetchBefehl(uids, gmail: v.faehigkeiten.contains("X-GM-EXT-1")))
                guard case .ok = s3 else { return (naechste, z, []) }
                return (naechste, z, z3.compactMap { Mailliste.kopf($0, konto: konto.id, ordner: "INBOX") })
            }) else { continue }
            if let naechste { bekannteUID[konto.id] = naechste }
            if var liste = ordner[konto.id] {
                liste = Ordnerliste.zahlenDazu(liste, zeilen)
                ordner[konto.id] = liste
            }
            let ungelesen = neue.filter { !$0.gelesen }
            if konto.mitteilungen {
                for k in ungelesen {
                    mitteilungen.zeigen(id: k.messageID ?? k.id, titel: k.von.anzeige.isEmpty ? konto.bezeichnung : k.von.anzeige,
                                        text: k.betreff.isEmpty ? String(localized: "(ohne Betreff)") : k.betreff)
                }
            }
            alleNeuen += neue
            if !neue.isEmpty {
                switch ort {
                case .alleEingaenge?: neuLadenStarten()
                case .ordner(konto.id, "INBOX")?: neuLadenStarten()
                default: break
                }
            }
        }
        dockAuffrischen()
        return alleNeuen
    }
}

extension AppModel {
    /// „Aufgabe daraus machen“ (⌃⌘T): mit KI ein Vorschlag aus der Mail, ohne KI der Betreff als Titel; ⌘Z nimmt sie zurück.
    func aufgabeAusMail(undo: UndoManager? = Hauptfenster.undo) async {
        guard post.ort != nil, let kopf = post.gewaehlterKopf else { hinweis = String(localized: "Wähle zuerst eine E-Mail."); return }
        if let fehler = eintragsFehler(.erinnerungen) { hinweis = fehler; return }
        guard let liste = erinnerungsListen.first else { return }
        let betreff = kopf.betreff.isEmpty ? String(localized: "(ohne Betreff)") : kopf.betreff
        var aufgabe = Aufgabe(titel: betreff)
        // S-087: der Text einer E-Mail geht nie zu Claude, nur an die KI auf diesem Mac.
        if ki.zustand == .bereit, let anbieter = anbieterAufDemMac {
            let text = await post.originalText(kopf)
            let mail = Mail(uid: kopf.uid, absender: kopf.von.anzeige, betreff: kopf.betreff, datum: kopf.datum, text: text)
            let jetzt = Date.now
            if let gelesen = try? await anbieter.aufgabenLesen(Mailaufgaben.hinweis + "\n\n" + Mailaufgaben.fuerKI([mail]), jetzt: jetzt),
               let erste = Notizaufgaben.vorschlaege(aus: gelesen, vorhanden: aufgaben, jetzt: jetzt, kalender: kalender).first {
                aufgabe = erste
            }
        }
        aufgabe.listeID = liste.id
        aufgabe.liste = liste.titel
        aufgabe.notiz = String(localized: "Aus der E-Mail „\(betreff)“ von \(kopf.von.voll)")
        do {
            _ = try aufgabeEintragen(aufgabe, undo: undo, auswaehlen: false)
            undo?.setActionName(String(localized: "Aufgabe aus E-Mail"))
            hinweis = String(localized: "„\(aufgabe.titel)“ steht in deinen Erinnerungen; ⌘Z nimmt sie zurück.")
        } catch {
            hinweis = String(localized: "Die Aufgabe ließ sich nicht sichern. Versuch es noch einmal.")
        }
    }
}
