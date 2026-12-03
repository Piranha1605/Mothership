import AppKit
import SwiftUI
import TagwerkKit
import UniformTypeIdentifiers

// S-059, S-060: schreiben, antworten, weiterleiten; Entwürfe. Gesendet wird nur mit „Senden“ (⌘↩), über SMTP durch die
// Internet-Pforte (Erlaubnis „E-Mail“, Empfänger im Protokoll, der Text nie). Danach legt Mothership die Mail in
// „Gesendet“ ab, wenn das Postfach es nicht selbst tut (Einstellung je Postfach), und entfernt den alten Entwurf.

/// Wo ein geöffneter Entwurf auf dem Server liegt.
struct Entwurfsquelle: Equatable {
    var konto: UUID
    var ordner: String
    var uid: Int
    var gueltigkeit: Int?
}

/// Ein Schreibfenster.
@MainActor
@Observable
final class SchreibModell: Identifiable {
    let id = UUID()
    var entwurf: Mailentwurf
    /// Was beim Öffnen (oder letzten Sichern) dastand: nur was danach dazukam, fragt beim Schließen nach.
    private(set) var anfang: Mailentwurf
    var quelle: Entwurfsquelle?
    /// Für Entwürfe dieselbe Message-ID, damit Mothership den gesicherten Entwurf wiederfindet (Gmail ohne APPENDUID).
    let messageID: String
    private(set) var sendet = false
    private(set) var sichert = false
    var fehler: String?
    private(set) var gesendet = false

    init(_ entwurf: Mailentwurf, adresse: String, quelle: Entwurfsquelle? = nil) {
        self.entwurf = entwurf
        anfang = entwurf
        self.quelle = quelle
        messageID = Mailbau.messageID(adresse: adresse)
    }

    var geaendert: Bool { entwurf != anfang }
    var titel: String { entwurf.betreff.isEmpty ? String(localized: "Neue E-Mail") : entwurf.betreff }

    func gesichert() { anfang = entwurf }
    fileprivate func setzen(sendet: Bool? = nil, sichert: Bool? = nil, gesendet: Bool? = nil) {
        if let sendet { self.sendet = sendet }
        if let sichert { self.sichert = sichert }
        if let gesendet { self.gesendet = gesendet }
    }

    /// Ungültige Adressen in An, Kopie, Blindkopie.
    var ungueltig: [String] {
        [entwurf.an, entwurf.kopie, entwurf.blindkopie].flatMap { Adressfeld.lesen($0).ungueltig }
    }
}

extension PostModell {
    // MARK: Öffnen

    /// Das Postfach für eine neue Mail: das der offenen Stelle, sonst das erste.
    private var schreibKonto: Mailkonto? {
        if case .ordner(let k, _) = ort, let konto = konto(k) { return konto }
        if let k = gewaehlterKopf, let konto = konto(k.konto) { return konto }
        return konten.first
    }

    @discardableResult
    func schreiben(_ e: Mailentwurf, quelle: Entwurfsquelle? = nil) -> SchreibModell? {
        guard let app, let konto = konto(e.konto) else { return nil }
        let m = SchreibModell(e, adresse: konto.adresse, quelle: quelle)
        SchreibFenster.zeigen(m, app: app)
        return m
    }

    /// „Neue E-Mail“ (⌥⇧⌘N).
    @discardableResult
    func neueMail() -> SchreibModell? {
        guard let konto = schreibKonto else {
            app?.hinweis = MailFehler.keinPostfach.satz
            return nil
        }
        return schreiben(Mailentwurf(konto: konto.id, text: Antwortregeln.text(signatur: konto.signatur, darunter: nil)))
    }

    /// „Antworten“ (⌥⌘A) und „Allen antworten“ (⌃⌥⌘A) auf die gewählte Mail.
    @discardableResult
    func antworten(alle: Bool) async -> SchreibModell? {
        guard ort != nil, let k = gewaehlterKopf, let konto = konto(k.konto) else { app?.hinweis = String(localized: "Wähle zuerst eine E-Mail."); return nil }
        let text = await originalText(k)
        let eigene = Set(konten.map { $0.adresse.lowercased() })
        return schreiben(Antwortregeln.antwort(auf: k, text: text, konto: konto, eigene: eigene, alle: alle))
    }

    /// „Weiterleiten“ (⌃⌥⌘F), mit den Anhängen der Mail.
    @discardableResult
    func weiterleiten() async -> SchreibModell? {
        guard ort != nil, let k = gewaehlterKopf, let konto = konto(k.konto) else { app?.hinweis = String(localized: "Wähle zuerst eine E-Mail."); return nil }
        let text = await originalText(k)
        var dateien: [Anhangdatei] = []
        var fehlen: [String] = []
        for teil in k.aufbau.map({ Mailanzeige.teile($0).anhaenge }) ?? [] {
            do {
                let url = try await anhangLaden(teil, von: k)
                dateien.append(Anhangdatei(name: Self.name(teil), typ: teil.mimeTyp, daten: try Data(contentsOf: url)))
            } catch {
                fehlen.append(Self.name(teil))
            }
        }
        let m = schreiben(Antwortregeln.weiterleiten(k, text: text, konto: konto, anhaenge: dateien))
        // Der Hinweis steht im Schreibfenster selbst: dort sieht man, was fehlt, bevor man sendet.
        if !fehlen.isEmpty {
            m?.fehler = fehlen.count == 1 ? String(localized: "„\(fehlen[0])“ ließ sich nicht laden und fehlt im Anhang.")
                : String(localized: "\(fehlen.count) Anhänge ließen sich nicht laden und fehlen: \(fehlen.joined(separator: ", "))")
        }
        return m
    }

    /// Der Text der Mail fürs Zitat: aus der geöffneten Mail, sonst vom Server.
    func originalText(_ k: Mailkopf) async -> String {
        if let i = inhalt, i.id == k.id {
            switch i.art {
            case .text(let t): return t
            case .html(let h): return MIME.text(kopf: ["content-type": "text/html; charset=utf-8"], koerper: Data(h.utf8))
            case .leer: return ""
            }
        }
        guard let app, let konto = konto(k.konto), let aufbau = k.aufbau, let teil = Mailliste.textteil(aufbau) else { return "" }
        let roh = try? await app.mail.sitzung(konto, was: String(localized: "E-Mail zum Zitieren laden (nur lesen)"), fragen: true) { v in
            try await v.ordnerOeffnen(k.ordner, schreibend: false, erwartet: k.uidGueltigkeit)
            let (_, z) = try await v.befehl("UID FETCH \(k.uid) (BODY.PEEK[\(teil.nummer)])")
            return z.lazy.compactMap { Fetchdaten($0) }.first { $0.uid == k.uid }?.abschnitt(teil.nummer)
        }
        guard let d = roh ?? nil else { return "" }
        let text = Mailanzeige.text(d, teil: teil)
        return teil.untertyp == "html" ? MIME.text(kopf: ["content-type": "text/html; charset=utf-8"], koerper: Data(text.utf8)) : text
    }

    /// S-060: Doppelklick auf einen Entwurf öffnet ihn im Schreibfenster.
    @discardableResult
    func entwurfOeffnen(_ k: Mailkopf) async -> SchreibModell? {
        guard let app, let konto = konto(k.konto) else { return nil }
        do {
            let roh = try await app.mail.sitzung(konto, was: String(localized: "Entwurf öffnen (nur lesen)"), fragen: true) { v in
                try await v.ordnerOeffnen(k.ordner, schreibend: false, erwartet: k.uidGueltigkeit)
                let (s, z) = try await v.befehl("UID FETCH \(k.uid) (BODY.PEEK[])")
                guard case .ok = s, let d = z.lazy.compactMap({ Fetchdaten($0) }).first(where: { $0.uid == k.uid })?.abschnitt("") else {
                    throw MailFehler.server("FETCH")
                }
                return d
            }
            return schreiben(Mailbau.entwurf(aus: roh, konto: konto.id),
                             quelle: Entwurfsquelle(konto: konto.id, ordner: k.ordner, uid: k.uid, gueltigkeit: k.uidGueltigkeit))
        } catch {
            app.hinweis = MailModell.satz(error)
            return nil
        }
    }

    /// Ist die gewählte Mail ein Entwurf (liegt sie im Ordner Entwürfe)?
    func istEntwurf(_ k: Mailkopf) -> Bool {
        ordner[k.konto]?.first { $0.pfad == k.ordner }?.rolle == .entwuerfe
    }

    // MARK: Senden und Sichern

    private func rollenordner(_ rolle: Ordnerrolle, _ konto: Mailkonto) async -> String? {
        if let p = ordner[konto.id]?.first(where: { $0.rolle == rolle })?.pfad { return p }
        await ordnerLaden(konto)
        return ordner[konto.id]?.first { $0.rolle == rolle }?.pfad
    }

    /// „Senden“ (⌘↩): prüfen, senden, ablegen, Entwurf entfernen. Bei einem Fehler bleibt das Fenster mit dem Text offen.
    func senden(_ m: SchreibModell) async -> Bool {
        guard let app, !m.sendet, !m.gesendet else { return false }
        // Läuft gerade „Als Entwurf sichern“, erst das abwarten: sonst bliebe der eben gesicherte Entwurf liegen.
        while m.sichert { try? await Task.sleep(for: .milliseconds(50)) }
        guard let konto = konto(m.entwurf.konto) else { m.fehler = MailFehler.keinPostfach.satz; return false }
        if let falsch = m.ungueltig.first { m.fehler = String(localized: "„\(falsch)“ ist keine gültige Adresse."); return false }
        let empfaenger = SMTP.empfaenger(m.entwurf)
        guard !empfaenger.isEmpty else { m.fehler = String(localized: "Gib mindestens einen Empfänger an."); return false }
        let absender = Adresse(name: konto.absendername, adresse: konto.adresse)
        // Dieselbe Message-ID und dasselbe Datum für die gesendete Nachricht und die Kopie in „Gesendet“; die Kopie trägt die
        // Blindkopie (wie bei Apple Mail), die gesendete Nachricht nie.
        let messageID = Mailbau.messageID(adresse: konto.adresse), datum = Date.now
        let grenzen = ("Mothership-m-" + UUID().uuidString, "Mothership-a-" + UUID().uuidString, "")
        let nachricht = Mailbau.nachricht(m.entwurf, von: absender, datum: datum, messageID: messageID, mitBlindkopie: false, grenzen: grenzen)
        let kopie = Mailbau.nachricht(m.entwurf, von: absender, datum: datum, messageID: messageID, mitBlindkopie: true, grenzen: grenzen)
        guard nachricht.count <= Mailbau.grenze(konto.anbieter) else {
            m.fehler = String(localized: "Die Mail ist mit Anhängen zu groß für dieses Postfach (höchstens \(Mailbau.grenze(konto.anbieter).formatted(.byteCount(style: .file))) nach dem Kodieren).")
            return false
        }
        m.fehler = nil
        m.setzen(sendet: true)
        defer { m.setzen(sendet: false) }
        do {
            try await app.mail.smtpSenden(konto, nachricht: nachricht, empfaenger: empfaenger)
        } catch {
            m.fehler = MailModell.satz(error)
            return false
        }
        m.setzen(gesendet: true)
        // Gmail legt selbst ab; IONOS und andere: Mothership mit APPEND (\Seen), wie in Einstellungen > E-Mail eingestellt.
        if konto.gesendetAblegen {
            if let gesendet = await rollenordner(.gesendet, konto) {
                do {
                    _ = try await app.mail.sitzung(konto, was: String(localized: "Gesendete E-Mail in „Gesendet“ ablegen"), fragen: true) { v in
                        guard let name = IMAP.zitat(gesendet) else { throw MailFehler.server(gesendet) }
                        let (s, _) = try await v.befehl(teile: [.text("APPEND \(name) (\\Seen) "), .literal(kopie)])
                        guard case .ok = s else { throw MailFehler.server("APPEND") }
                    }
                } catch {
                    app.hinweis = String(localized: "Gesendet. Ablegen in „Gesendet“ ging nicht: \(MailModell.satz(error))")
                }
            } else {
                app.hinweis = String(localized: "Gesendet. Dieses Postfach hat keinen Ordner „Gesendet“, darum liegt keine Kopie dort.")
            }
        }
        if let q = m.quelle { await entwurfEntfernen(q, konto: konto) }
        if ort != nil { neuLadenStarten() }
        await ordnerLaden(konto)
        return true
    }

    /// „Als Entwurf sichern“ (⌘S, und beim Schließen): APPEND in Entwürfe mit \Draft \Seen, dann den alten entfernen.
    func entwurfSichern(_ m: SchreibModell) async -> Bool {
        // Während des Sendens (oder danach) wird nichts mehr als Entwurf gesichert.
        guard !m.sendet, !m.gesendet, !m.sichert else { return false }
        guard let app, let konto = konto(m.entwurf.konto) else { m.fehler = MailFehler.keinPostfach.satz; return false }
        guard let entwuerfe = await rollenordner(.entwuerfe, konto) else {
            m.fehler = String(localized: "Dieses Postfach hat keinen Ordner „Entwürfe“.")
            return false
        }
        let nachricht = Mailbau.nachricht(m.entwurf, von: Adresse(name: konto.absendername, adresse: konto.adresse), datum: .now,
                                          messageID: m.messageID, mitBlindkopie: true)
        m.setzen(sichert: true)
        defer { m.setzen(sichert: false) }
        let alt = m.quelle
        do {
            let (uid, gueltigkeit) = try await app.mail.sitzung(konto, was: String(localized: "Entwurf sichern"), fragen: true) { v -> (Int?, Int?) in
                guard let name = IMAP.zitat(entwuerfe) else { throw MailFehler.server(entwuerfe) }
                let (s, _) = try await v.befehl(teile: [.text("APPEND \(name) (\\Draft \\Seen) "), .literal(nachricht)])
                guard case .ok = s else { throw MailFehler.server("APPEND") }
                var uid = IMAP.anhaengeUID(v.letzterStatus)
                try await v.ordnerOeffnen(entwuerfe, schreibend: true)
                if uid == nil, let suche = Ordnen.suche(messageID: m.messageID) {
                    // Ohne UIDPLUS (Gmail): über die Message-ID; die neueste ist der eben gesicherte.
                    uid = IMAP.uids(try await v.befehl(suche).1.first { $0.zeile.uppercased().hasPrefix("* SEARCH") }?.zeile ?? "")
                        .filter { $0 != alt?.uid }.max()
                }
                // Den alten Entwurf nur, solange seine UID noch dieselbe Mail meint (UIDVALIDITY unverändert).
                if let alt, alt.ordner == entwuerfe, alt.uid != uid, alt.gueltigkeit == nil || alt.gueltigkeit == v.uidGueltigkeit,
                   let befehle = Ordnen.entwurfEntfernen(uid: alt.uid, ordner: self.ordner[konto.id] ?? [], faehigkeiten: v.faehigkeiten) {
                    for b in befehle { _ = try await v.befehl(b) }
                }
                return (uid, v.uidGueltigkeit)
            }
            m.quelle = uid.map { Entwurfsquelle(konto: konto.id, ordner: entwuerfe, uid: $0, gueltigkeit: gueltigkeit) }
            m.gesichert()
            m.fehler = nil
            if case .ordner(konto.id, entwuerfe) = ort { neuLadenStarten() }
            return true
        } catch {
            m.fehler = MailModell.satz(error)
            return false
        }
    }

    /// Ein alter Entwurf geht (nach dem Senden): IONOS endgültig nur diese UID, Gmail in den Papierkorb.
    func entwurfEntfernen(_ q: Entwurfsquelle, konto: Mailkonto) async {
        guard let app else { return }
        _ = try? await app.mail.sitzung(konto, was: String(localized: "Gesendeten Entwurf entfernen"), fragen: true) { v in
            try await v.ordnerOeffnen(q.ordner, schreibend: true, erwartet: q.gueltigkeit)
            guard let befehle = Ordnen.entwurfEntfernen(uid: q.uid, ordner: self.ordner[konto.id] ?? [], faehigkeiten: v.faehigkeiten) else { return }
            for b in befehle { _ = try await v.befehl(b) }
        }
    }
}

/// Ein eigenes Fenster je Mail (kein Blatt): man kann nebenbei in der Liste nachsehen.
final class SchreibFenster: NSWindowController, NSWindowDelegate {
    private(set) static var offen: [SchreibFenster] = []
    /// Das Schreibfenster, das das Schlüsselfenster ist (Menü „Senden“, „Anhang hinzufügen…“, „Als Entwurf sichern“). Kein
    /// Ersatz: ⌘↩ sendet nie ein Fenster, das nicht vorne ist.
    static var vorne: SchreibFenster? {
        let schluessel = schluesselfenster()
        return offen.first { $0.window != nil && $0.window === schluessel }
    }

    /// Das Schlüsselfenster des Mac; Prüfläufe im Hintergrund haben keins und setzen es hier selbst.
    static var schluesselfenster: () -> NSWindow? = { NSApp.keyWindow }

    /// Das Menü folgt dem Schlüsselfenster.
    static func menuNachfuehren() { MenuState.shared.schreibfensterVorne = vorne != nil }

    let modell: SchreibModell
    private weak var app: AppModel?
    private var schliessenErlaubt = false

    static func zeigen(_ m: SchreibModell, app: AppModel) {
        let f = SchreibFenster(m, app: app)
        offen.append(f)
        f.showWindow(nil)
        menuNachfuehren()
    }

    private init(_ m: SchreibModell, app: AppModel) {
        modell = m
        self.app = app
        let wirt = NSHostingController(rootView: SchreibAnsicht(modell: m).environment(app))
        wirt.sceneBridgingOptions = [.toolbars]
        let fenster = NSWindow(contentViewController: wirt)
        fenster.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        fenster.toolbarStyle = .unified
        fenster.setContentSize(NSSize(width: 640, height: 560))
        fenster.contentMinSize = NSSize(width: 440, height: 360)
        fenster.isReleasedWhenClosed = false
        fenster.identifier = NSUserInterfaceItemIdentifier("schreiben")
        fenster.title = m.titel
        if let haupt = Hauptfenster.fenster {
            fenster.setFrameTopLeftPoint(NSPoint(x: haupt.frame.minX + 80 + CGFloat(Self.offen.count * 24), y: haupt.frame.maxY - 60))
        } else {
            fenster.center()
        }
        super.init(window: fenster)
        fenster.delegate = self
    }

    required init?(coder: NSCoder) { nil }

    /// Ungesendet und geändert: „Als Entwurf sichern?“; sonst zu.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // Während Senden oder Sichern bleibt das Fenster offen: ein Fehler darf nicht mit ihm verschwinden.
        if modell.sendet || modell.sichert { NSSound.beep(); return false }
        if schliessenErlaubt || modell.gesendet || !modell.geaendert { return true }
        let frage = NSAlert()
        frage.messageText = String(localized: "Als Entwurf sichern?")
        frage.informativeText = String(localized: "Sonst geht verloren, was du geschrieben hast. Entwürfe liegen im Ordner „Entwürfe“ des Postfachs.")
        frage.addButton(withTitle: String(localized: "Sichern"))
        frage.addButton(withTitle: String(localized: "Nicht sichern"))
        frage.addButton(withTitle: String(localized: "Abbrechen"))
        frage.beginSheetModal(for: sender) { [weak self] antwort in
            guard let self else { return }
            switch antwort {
            case .alertFirstButtonReturn:
                Task { @MainActor in if await self.app?.post.entwurfSichern(self.modell) == true { self.ohneFrageSchliessen() } }
            case .alertSecondButtonReturn: self.ohneFrageSchliessen()
            default: break
            }
        }
        return false
    }

    func ohneFrageSchliessen() {
        schliessenErlaubt = true
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        Self.offen.removeAll { $0 === self }
        Task { @MainActor in Self.menuNachfuehren() }
    }

    func windowDidBecomeKey(_ notification: Notification) { Self.menuNachfuehren() }
    func windowDidResignKey(_ notification: Notification) { Task { @MainActor in Self.menuNachfuehren() } }

    // MARK: Beenden (⌘Q)

    enum Entscheidung { case sichern, nichtSichern, abbrechen }

    /// Was beim Beenden nicht verloren gehen darf: geänderte, ungesendete Fenster, und Fenster, die gerade senden.
    static var offeneArbeit: [SchreibFenster] { offen.filter { $0.modell.sendet || $0.modell.sichert || (!$0.modell.gesendet && $0.modell.geaendert) } }

    /// ⌘Q: erst laufendes Senden abwarten, dann je geändertem Fenster „Als Entwurf sichern?“ (wie Mail.app nacheinander).
    /// true: beenden. Abbrechen oder ein Entwurf, der sich nicht sichern ließ: nicht beenden (das Fenster zeigt den Grund).
    static func vorDemBeenden(entscheiden: (SchreibFenster) async -> Entscheidung) async -> Bool {
        for f in offen where f.modell.sendet || f.modell.sichert {
            for _ in 0..<3600 where f.modell.sendet || f.modell.sichert { try? await Task.sleep(for: .milliseconds(100)) }
        }
        for f in offen where !f.modell.gesendet && f.modell.geaendert {
            switch await entscheiden(f) {
            case .abbrechen: return false
            case .nichtSichern: f.ohneFrageSchliessen()
            case .sichern:
                guard await f.app?.post.entwurfSichern(f.modell) == true else { return false }
                f.ohneFrageSchliessen()
            }
        }
        return true
    }

    /// Die Frage als Blatt am Schreibfenster, das dafür nach vorne kommt.
    static func fragen(_ f: SchreibFenster) async -> Entscheidung {
        guard let w = f.window else { return .nichtSichern }
        w.makeKeyAndOrderFront(nil)
        let frage = NSAlert()
        frage.messageText = String(localized: "Als Entwurf sichern?")
        frage.informativeText = String(localized: "Mothership wird beendet. Sonst geht verloren, was du in „\(f.modell.titel)“ geschrieben hast.")
        frage.addButton(withTitle: String(localized: "Sichern"))
        frage.addButton(withTitle: String(localized: "Nicht sichern"))
        frage.addButton(withTitle: String(localized: "Abbrechen"))
        let antwort = await withCheckedContinuation { (weiter: CheckedContinuation<NSApplication.ModalResponse, Never>) in
            frage.beginSheetModal(for: w) { weiter.resume(returning: $0) }
        }
        switch antwort {
        case .alertFirstButtonReturn: return .sichern
        case .alertSecondButtonReturn: return .nichtSichern
        default: return .abbrechen
        }
    }

    /// „Senden“: gesendet, dann zu; sonst bleibt das Fenster mit dem Satz offen (es lässt sich währenddessen nicht schließen).
    func senden() {
        Task { @MainActor in if await app?.post.senden(modell) == true { ohneFrageSchliessen() } }
    }

    func sichern() { Task { @MainActor in _ = await app?.post.entwurfSichern(modell) } }

    func anhangWaehlen() {
        guard let window else { return }
        let fenster = NSOpenPanel()
        fenster.allowsMultipleSelection = true
        fenster.canChooseDirectories = false
        fenster.beginSheetModal(for: window) { [weak self] antwort in
            guard antwort == .OK, let self else { return }
            let urls = fenster.urls
            Task { @MainActor in self.modell.anhaengen(urls) }
        }
    }
}

extension SchreibModell {
    /// Dateien anhängen (Knopf, Ziehen). Ordner und zu große Dateien (über 50 MB) bleiben draußen, mit Satz.
    func anhaengen(_ urls: [URL]) {
        for url in urls {
            guard let werte = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey]), werte.isDirectory != true else {
                fehler = String(localized: "„\(url.lastPathComponent)“ ist ein Ordner; Mothership hängt nur Dateien an.")
                continue
            }
            guard (werte.fileSize ?? 0) <= 50_000_000, let daten = try? Data(contentsOf: url) else {
                fehler = String(localized: "„\(url.lastPathComponent)“ ist zu groß oder nicht lesbar.")
                continue
            }
            let typ = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            entwurf.anhaenge.append(Anhangdatei(name: url.lastPathComponent, typ: typ, daten: daten))
        }
    }
}

/// Das Schreibfenster: Von, An, Kopie, Blindkopie, Betreff, Text, Anhänge. Knöpfe in der Leiste; Kürzel im Menü E-Mail.
struct SchreibAnsicht: View {
    @Environment(AppModel.self) private var model
    @Bindable var modell: SchreibModell
    @State private var zielt = false
    private enum Feld: Hashable { case an, text }
    /// Neue Mail: der Blick geht auf „An“; Antwort und Weiterleitung mit Empfänger: auf den Text (wie in Apple Mail).
    @FocusState private var fokus: Feld?

    var body: some View {
        VStack(spacing: 0) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Space.sm, verticalSpacing: Space.sm) {
                GridRow {
                    Text("Von:").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                    Picker("Von", selection: $modell.entwurf.konto) {
                        ForEach(model.mail.konten) { k in Text("\(k.bezeichnung) – \(k.adresse)").tag(k.id) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .disabled(modell.quelle != nil)
                }
                feld(String(localized: "An:"), $modell.entwurf.an, fokus: .an)
                feld(String(localized: "Kopie:"), $modell.entwurf.kopie)
                feld(String(localized: "Blindkopie:"), $modell.entwurf.blindkopie)
                feld(String(localized: "Betreff:"), $modell.entwurf.betreff, prompt: "")
            }
            .padding(Space.lg)
            if let falsch = modell.ungueltig.first {
                Label(String(localized: "„\(falsch)“ ist keine gültige Adresse."), systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.orange)
                    .padding(.horizontal, Space.lg).padding(.bottom, Space.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            TextEditor(text: $modell.entwurf.text)
                .focused($fokus, equals: .text)
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(Space.md)
            if !modell.entwurf.anhaenge.isEmpty {
                Divider()
                ScrollView(.horizontal) {
                    HStack(spacing: Space.sm) {
                        ForEach(modell.entwurf.anhaenge) { a in
                            HStack(spacing: Space.xs) {
                                Image(systemName: "paperclip").foregroundStyle(.secondary)
                                Text(a.name).lineLimit(1).truncationMode(.middle)
                                Text(a.daten.count.formatted(.byteCount(style: .file))).foregroundStyle(.secondary)
                                Button("Anhang entfernen", systemImage: "xmark.circle.fill") {
                                    modell.entwurf.anhaenge.removeAll { $0.id == a.id }
                                }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .help("„\(a.name)“ nicht mitschicken")
                            }
                            .font(.callout)
                            .padding(.horizontal, Space.sm)
                            .padding(.vertical, Space.xs)
                            .background(.quaternary, in: Capsule())
                        }
                    }
                    .padding(.horizontal, Space.lg)
                    .padding(.vertical, Space.sm)
                }
            }
            if modell.fehler != nil || modell.sendet || modell.sichert {
                Divider()
                HStack(spacing: Space.sm) {
                    if modell.sendet || modell.sichert { ProgressView().controlSize(.small) }
                    if let f = modell.fehler {
                        Label(f, systemImage: "exclamationmark.triangle").foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(modell.sendet ? String(localized: "Wird gesendet …") : String(localized: "Wird gesichert …")).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .font(.callout)
                .padding(.horizontal, Space.lg)
                .padding(.vertical, Space.sm)
            }
        }
        .overlay { if zielt { RoundedRectangle(cornerRadius: 8).stroke(.tint, lineWidth: 2).padding(Space.xs) } }
        .onDrop(of: [.fileURL], isTargeted: $zielt) { anbieter in
            for p in anbieter {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in modell.anhaengen([url]) }
                }
            }
            return true
        }
        .onChange(of: modell.titel, initial: true) { _, titel in
            SchreibFenster.offen.first { $0.modell === modell }?.window?.title = titel
        }
        .task {
            try? await Task.sleep(for: .milliseconds(150))
            fokus = modell.entwurf.an.isEmpty ? .an : .text
        }
        .toolbar {
            ToolbarItem {
                Button("Senden", systemImage: "paperplane") { SchreibFenster.offen.first { $0.modell === modell }?.senden() }
                    .disabled(modell.sendet || modell.gesendet)
                    .help("Senden (⌘↩)")
            }
            ToolbarItem {
                Button("Anhang hinzufügen…", systemImage: "paperclip") { SchreibFenster.offen.first { $0.modell === modell }?.anhangWaehlen() }
                    .help("Anhang hinzufügen (⇧⌘A) oder Dateien ins Fenster ziehen")
            }
            ToolbarItem {
                Button("Als Entwurf sichern", systemImage: "square.and.arrow.down") { SchreibFenster.offen.first { $0.modell === modell }?.sichern() }
                    .disabled(modell.sichert)
                    .help("Als Entwurf sichern (⌘S)")
            }
        }
        .gridArea("schreiben", inset: 0)
    }

    private func feld(_ titel: String, _ text: Binding<String>, prompt: String = "name@example.com", fokus feld: Feld? = nil) -> some View {
        GridRow {
            Text(titel).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            TextField(titel, text: text, prompt: Text(prompt))
                .labelsHidden()
                .textFieldStyle(.plain)
                .focused($fokus, equals: feld)
        }
    }
}
