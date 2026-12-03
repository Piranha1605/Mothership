import AppKit
import TagwerkKit

/// Selbsttest für Version 7, Teil B (S-059 bis S-062) mit den Schein-Postfächern aus tools/fake-imap.py: senden (Schein-SMTP,
/// die Nachricht liegt in APP_MAIL_GESENDET), Gesendet-Ablage, Entwürfe, archivieren/löschen/verschieben mit ⌘Z, neue Mail
/// mit Mitteilung, Aufgabe aus einer Mail. Braucht die beiden Postfächer aus `version7`.
extension SelfTest {
    /// Die zuletzt beim Schein-SMTP angekommene Nachricht und ihr Umschlag.
    static func letzteGesendete() -> (eml: String, von: String, an: [String])? {
        guard let ordner = ProcessInfo.processInfo.environment["APP_MAIL_GESENDET"],
              let namen = try? FileManager.default.contentsOfDirectory(atPath: ordner).filter({ $0.hasSuffix(".eml") }).sorted(),
              let letzte = namen.last else { return nil }
        let basis = URL(fileURLWithPath: ordner).appending(path: letzte)
        guard let eml = try? String(contentsOf: basis, encoding: .utf8),
              let json = try? Data(contentsOf: basis.deletingPathExtension().appendingPathExtension("json")),
              let umschlag = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else { return nil }
        return (eml, umschlag["von"] as? String ?? "", umschlag["an"] as? [String] ?? [])
    }

    /// Zeigt eine Stelle und wartet, bis ihre Liste geladen ist.
    static func zeigen(_ model: AppModel, _ ort: MailOrt) async {
        if model.post.ort == ort { model.post.neuLadenStarten() } else { model.post.ort = ort }
        await model.post.ladenAbwarten()
    }

    /// Wie `betreffe`, aber gesucht (große Ordner wie Gmails „Alle Nachrichten“ zeigen erst die neuesten 50).
    static func gesucht(_ model: AppModel, _ ort: MailOrt, _ text: String) async -> [String] {
        await zeigen(model, ort)
        model.post.suchtext = text
        model.post.suchen()
        await model.post.ladenAbwarten()
        let b = model.post.koepfe.map(\.betreff)
        model.post.suchtext = ""
        await model.post.ladenAbwarten()
        return b
    }

    static func betreffe(_ model: AppModel, _ ort: MailOrt) async -> [String] {
        await zeigen(model, ort)
        return model.post.koepfe.map(\.betreff)
    }

    static func version7b(model: AppModel) async {
        let mail = model.mail, post = model.post, pforte = model.internet.pforte
        guard let gmail = mail.konten.first(where: { $0.adresse == "anna@gmail.com" }),
              let ionos = mail.konten.first(where: { $0.adresse == "anna@mueller-design.de" }) else {
            print("SKIP S-059 bis S-062 keine Schein-Postfächer")
            return
        }
        // S-059: Neue E-Mail aus dem IONOS-Eingang: Absender IONOS, Signatur darunter, ein eigenes Fenster.
        await zeigen(model, .ordner(konto: ionos.id, pfad: "INBOX"))
        guard let neu = post.neueMail() else { return check("S-059 „Neue E-Mail“ öffnet ein Schreibfenster", false) }
        check("S-059 „Neue E-Mail“ öffnet ein eigenes Fenster mit Postfach und Signatur",
              SchreibFenster.offen.count == 1 && SchreibFenster.offen.first?.window?.isSheet == false && neu.entwurf.konto == ionos.id
              && neu.entwurf.text.contains("-- \nAnna Müller · Müller Design"))
        neu.entwurf.an = "kaputt"
        let ging = await post.senden(neu)
        check("S-059 eine falsche Adresse: nicht gesendet, das Fenster bleibt mit einem Satz", !ging && neu.fehler == "„kaputt“ ist keine gültige Adresse."
              && SchreibFenster.offen.count == 1)
        let anhangOrdner = URL(fileURLWithPath: "/tmp/Tagwerk-self-schreiben", isDirectory: true)
        try? FileManager.default.createDirectory(at: anhangOrdner, withIntermediateDirectories: true)
        let datei = anhangOrdner.appending(path: "Grüße.txt")
        try? Data("Viele Grüße aus dem Büro\n".utf8).write(to: datei)
        neu.entwurf.an = "Anna <anna@gmail.com>"
        neu.entwurf.blindkopie = "geheim@example.org"
        neu.entwurf.betreff = "Grüße aus dem Büro"
        neu.entwurf.text = "Hallo Anna,\n.Punkt am Anfang\n" + neu.entwurf.text
        neu.anhaengen([datei])
        try? FileManager.default.removeItem(at: anhangOrdner)
        // Ohne Erlaubnis „E-Mail“: das Fenster bleibt mit dem Text offen.
        pforte.setzen(.mail, .verboten)
        let verboten = await post.senden(neu)
        check("S-059 ohne Erlaubnis „E-Mail“ geht nichts raus, Text und Fenster bleiben",
              !verboten && neu.fehler == MailFehler.nichtErlaubt.satz && neu.entwurf.betreff == "Grüße aus dem Büro" && !neu.gesendet)
        pforte.setzen(.mail, .erlaubt)
        let ablagenVorher = pforte.protokoll.filter { $0.was.contains("in „Gesendet“ ablegen") }.count
        SchreibFenster.offen.first?.senden()
        await lange { SchreibFenster.offen.isEmpty }
        let gesendet = letzteGesendete()
        check("S-059 „Senden“ schickt über SMTP an alle Empfänger (Blindkopie nur im Umschlag) und schließt das Fenster",
              SchreibFenster.offen.isEmpty && gesendet?.von == "anna@mueller-design.de"
              && gesendet?.an.sorted() == ["anna@gmail.com", "geheim@example.org"], "\(String(describing: gesendet?.an)) \(neu.fehler ?? "")")
        let eml = gesendet?.eml ?? ""
        check("S-059 die Nachricht: kein Bcc, kodierter Betreff, Anhang mit RFC 2231, Message-ID, Punkt am Zeilenanfang heil",
              !eml.contains("geheim") && !eml.contains("Bcc:") && eml.contains("Subject: =?UTF-8?B?") && eml.contains("Message-ID: <")
              && eml.contains("filename*=UTF-8''Gr%C3%BC%C3%9Fe.txt") && eml.contains("\r\n.Punkt am Anfang") && eml.contains("Date: "),
              ["geheim", "Bcc:", "Subject: =?UTF-8?B?", "Message-ID: <", "filename*=UTF-8''Gr%C3%BC%C3%9Fe.txt", "\r\n.Punkt am Anfang", "Date: "]
                .map { "\($0)=\(eml.contains($0))" }.joined(separator: " ") + String(eml.suffix(700)))
        check("S-059 im Protokoll stehen die Empfänger, nie der Text",
              pforte.protokoll.contains { $0.was.contains("anna@gmail.com, geheim@example.org") && !$0.was.contains("Hallo") && $0.ausgang == .fertig })
        let b1 = await betreffe(model, .ordner(konto: ionos.id, pfad: "Gesendete Objekte"))
        check("S-059 IONOS: Mothership legt die gesendete Mail selbst in „Gesendete Objekte“ ab",
              b1.contains("Grüße aus dem Büro")
              && pforte.protokoll.filter { $0.was.contains("in „Gesendet“ ablegen") }.count == ablagenVorher + 1,
              "\(b1) \(model.hinweis ?? "") \(pforte.protokoll.prefix(6).map { "\($0.was) \($0.ausgang)" })")
        // Gmail: legt selbst ab; Mothership hängt nichts an (sonst läge die Mail doppelt da).
        await zeigen(model, .ordner(konto: gmail.id, pfad: "INBOX"))
        if let g = post.neueMail() {
            g.entwurf.an = "anna@mueller-design.de"
            g.entwurf.betreff = "Von Gmail"
            g.entwurf.text = "Test"
            let ok = await post.senden(g)
            SchreibFenster.offen.first { $0.modell === g }?.ohneFrageSchliessen()
            let b2 = await betreffe(model, .ordner(konto: gmail.id, pfad: "[Gmail]/Gesendet"))
            check("S-059 Gmail: gesendet, Gmail legt selbst in „Gesendet“ ab, Mothership hängt nichts an",
                  ok && b2.filter { $0 == "Von Gmail" }.count == 1
                  && pforte.protokoll.filter { $0.was.contains("in „Gesendet“ ablegen") }.count == ablagenVorher + 1)
        }

        // Antworten, Allen antworten, Weiterleiten.
        await zeigen(model, .ordner(konto: gmail.id, pfad: "INBOX"))
        if let angebot = post.koepfe.first(where: { $0.uid == 101 }) {
            post.auswahl = angebot.id
            await lange { post.inhalt?.id == angebot.id }
            let a = await post.antworten(alle: false)
            check("S-059 Antworten: an den Absender, „AW:“, Zitat, In-Reply-To", a?.entwurf.an == "Jürgen Müller <j@example.com>"
                  && a?.entwurf.betreff == "AW: Angebot für 2027" && a?.entwurf.text.contains("> bitte schick mir bis Freitag") == true
                  && a?.entwurf.inReplyTo == "angebot-1@example.com" && a?.entwurf.konto == gmail.id, "\(String(describing: a?.entwurf))")
            if let a { SchreibFenster.offen.first { $0.modell === a }?.ohneFrageSchliessen() }
        }
        if let fest = post.koepfe.first(where: { $0.uid == 105 }) {
            post.auswahl = fest.id
            await lange { post.inhalt?.id == fest.id }
            let a = await post.antworten(alle: true)
            check("S-059 Allen antworten: Absender in An, die anderen in Kopie, ich nicht", a?.entwurf.an == "Tom Weber <tom@example.com>"
                  && a?.entwurf.kopie == "Lena <lena@example.com>", "\(String(describing: a?.entwurf.an)) | \(String(describing: a?.entwurf.kopie))")
            if let a { SchreibFenster.offen.first { $0.modell === a }?.ohneFrageSchliessen() }
        }
        if let fotos = post.koepfe.first(where: { $0.uid == 106 }) {
            post.auswahl = fotos.id
            await lange { post.inhalt?.id == fotos.id }
            let w = await post.weiterleiten()
            check("S-059 Weiterleiten: „WG:“, ohne Empfänger, mit dem Anhang der Mail", w?.entwurf.betreff == "WG: Fotos vom Wochenende"
                  && w?.entwurf.an.isEmpty == true && w?.entwurf.anhaenge.map(\.name) == ["Grüße.pdf"] && w?.entwurf.anhaenge.first?.daten == scheinPDF)
            if let w { SchreibFenster.offen.first { $0.modell === w }?.ohneFrageSchliessen() }
        }

        // S-060: Entwürfe. Schließen fragt; sichern, ein zweites Mal sichern ersetzt, öffnen, senden: der Entwurf ist weg.
        await zeigen(model, .ordner(konto: ionos.id, pfad: "INBOX"))
        guard let e = post.neueMail(), let fenster = SchreibFenster.offen.first(where: { $0.modell === e }), let w = fenster.window else {
            return check("S-060 Schreibfenster für den Entwurf", false)
        }
        e.entwurf.betreff = "Plan Q1"
        e.entwurf.text = "Entwurf eins"
        check("S-060 ungesendet schließen fragt „Als Entwurf sichern?“", !fenster.windowShouldClose(w) && w.attachedSheet != nil)
        if let blatt = w.attachedSheet { w.endSheet(blatt) }
        try? await Task.sleep(for: .milliseconds(200))
        check("S-060 „Abbrechen“ lässt das Fenster offen", SchreibFenster.offen.contains { $0 === fenster })
        let gesichert = await post.entwurfSichern(e)
        let ersteUID = e.quelle?.uid
        check("S-060 Entwurf sichern legt ihn in „Entwürfe“ (APPEND mit \\Draft), danach fragt Schließen nicht mehr",
              gesichert && ersteUID != nil && !e.geaendert && fenster.windowShouldClose(w))
        e.entwurf.text = "Entwurf zwei"
        _ = await post.entwurfSichern(e)
        let entwuerfe = await betreffe(model, .ordner(konto: ionos.id, pfad: "Entw&APw-rfe"))
        check("S-060 ein zweites Sichern ersetzt den alten Entwurf", entwuerfe.filter { $0 == "Plan Q1" }.count == 1 && e.quelle?.uid != ersteUID,
              "\(entwuerfe)")
        fenster.ohneFrageSchliessen()
        if let k = post.koepfe.first(where: { $0.betreff == "Plan Q1" }), let wieder = await post.entwurfOeffnen(k) {
            check("S-060 ein Entwurf öffnet sich zum Weiterschreiben", wieder.entwurf.text == "Entwurf zwei" && wieder.quelle?.uid == k.uid
                  && wieder.entwurf.betreff == "Plan Q1")
            wieder.entwurf.an = "anna@gmail.com"
            let ok = await post.senden(wieder)
            SchreibFenster.offen.first { $0.modell === wieder }?.ohneFrageSchliessen()
            let b3 = await betreffe(model, .ordner(konto: ionos.id, pfad: "Entw&APw-rfe"))
            check("S-060 nach dem Senden ist der Entwurf weg", ok && !b3.contains("Plan Q1"))
        } else {
            check("S-060 der Entwurf steht in „Entwürfe“", false)
        }
        // Gmail ohne APPENDUID: der Entwurf wird über seine Message-ID gefunden; der alte geht in den Papierkorb (nie \Deleted).
        if let g = post.neueMail(), g.entwurf.konto == ionos.id {
            g.entwurf.konto = gmail.id
            g.entwurf.betreff = "Gmail-Entwurf"
            _ = await post.entwurfSichern(g)
            let erste = g.quelle?.uid
            g.entwurf.text = "zweite Fassung"
            _ = await post.entwurfSichern(g)
            let liste = await betreffe(model, .ordner(konto: gmail.id, pfad: "[Gmail]/Entw&APw-rfe"))
            let b4 = await betreffe(model, .ordner(konto: gmail.id, pfad: "[Gmail]/Papierkorb"))
            check("S-060 Gmail: Entwurf über die Message-ID gefunden, der alte im Papierkorb", erste != nil && g.quelle?.uid != erste
                  && liste.filter { $0 == "Gmail-Entwurf" }.count == 1
                  && b4.contains("Gmail-Entwurf"))
            SchreibFenster.offen.first { $0.modell === g }?.ohneFrageSchliessen()
        }

        // S-061: archivieren, löschen, verschieben, mehrere, ⌘Z; IONOS mit MOVE, Gmail über Labels.
        let rueck = UndoManager()
        rueck.groupsByEvent = false
        func tun(_ f: () -> Void) { rueck.beginUndoGrouping(); f(); rueck.endUndoGrouping() }
        await zeigen(model, .ordner(konto: ionos.id, pfad: "INBOX"))
        if let termin = post.koepfe.first(where: { $0.betreff == "Termin Steuerberatung" }) {
            tun { post.ordnen(.archivieren, ids: [termin.id], undo: rueck) }
            check("S-061 Archivieren: sofort aus der Liste", !post.koepfe.contains { $0.id == termin.id })
            await post.reiheLeer()
            let b5 = await betreffe(model, .ordner(konto: ionos.id, pfad: "Archiv"))
            let b6 = await betreffe(model, .ordner(konto: ionos.id, pfad: "INBOX"))
            check("S-061 IONOS: mit MOVE im Archiv, nicht mehr im Eingang",
                  b5.contains("Termin Steuerberatung")
                  && !b6.contains("Termin Steuerberatung"))
            rueck.undo()
            await post.reiheLeer()
            let b7 = await betreffe(model, .ordner(konto: ionos.id, pfad: "INBOX"))
            let b8 = await betreffe(model, .ordner(konto: ionos.id, pfad: "Archiv"))
            check("S-061 ⌘Z holt sie aus dem Archiv zurück (Ziel-UID aus COPYUID)",
                  b7.contains("Termin Steuerberatung")
                  && !b8.contains("Termin Steuerberatung"))
        }
        await zeigen(model, .ordner(konto: ionos.id, pfad: "INBOX"))
        if let rechnung = post.koepfe.first(where: { $0.betreff == "Ihre Rechnung 2026-11" }) {
            check("S-061 Ziehen auf „Rechnungen/2026“ verschiebt", post.ziehen([rechnung.id], nach: ionos.id, pfad: "Rechnungen/2026"))
            await post.reiheLeer()
            let b9 = await betreffe(model, .ordner(konto: ionos.id, pfad: "Rechnungen/2026"))
            check("S-061 verschoben in den Unterordner", b9.contains("Ihre Rechnung 2026-11"))
        }
        // Gmail: zwei auf einmal löschen (COPY in den Papierkorb), ⌘Z.
        await zeigen(model, .ordner(konto: gmail.id, pfad: "INBOX"))
        let zwei = post.koepfe.filter { ["Alt", "Rechnung Dezember"].contains($0.betreff) }
        post.gewaehlt = Set(zwei.map(\.id))
        check("S-061 zwei gewählt: keine einzelne Mail offen, Menü kann beide löschen", zwei.count == 2 && post.auswahl == nil
              && MenuState.shared.mailMehrere && !MenuState.shared.mailGewaehlt,
              "\(zwei.map(\.betreff)) \(post.koepfe.map(\.betreff)) \(String(describing: post.auswahl)) \(MenuState.shared.mailMehrere) \(MenuState.shared.mailGewaehlt)")
        tun { post.ordnen(.loeschen, undo: rueck) }
        await post.reiheLeer()
        let korb = await betreffe(model, .ordner(konto: gmail.id, pfad: "[Gmail]/Papierkorb"))
        let b10 = await betreffe(model, .ordner(konto: gmail.id, pfad: "INBOX"))
        check("S-061 Gmail: beide im Papierkorb, nicht mehr im Eingang (ohne \\Deleted und EXPUNGE)",
              korb.contains("Alt") && korb.contains("Rechnung Dezember")
              && b10.allSatisfy { !["Alt", "Rechnung Dezember"].contains($0) })
        rueck.undo()
        await post.reiheLeer()
        let zurueck = await betreffe(model, .ordner(konto: gmail.id, pfad: "INBOX"))
        let b11 = await betreffe(model, .ordner(konto: gmail.id, pfad: "[Gmail]/Papierkorb"))
        check("S-061 ⌘Z holt beide zurück (über die Message-ID gesucht)", zurueck.contains("Alt") && zurueck.contains("Rechnung Dezember")
              && !b11.contains("Alt"))
        await zeigen(model, .ordner(konto: gmail.id, pfad: "INBOX"))
        if let fest = post.koepfe.first(where: { $0.betreff == "Sommerfest" }) {
            tun { post.ordnen(.archivieren, ids: [fest.id], undo: rueck) }
            await post.reiheLeer()
            let b12 = await betreffe(model, .ordner(konto: gmail.id, pfad: "INBOX"))
            let b13 = await gesucht(model, .ordner(konto: gmail.id, pfad: "[Gmail]/Alle Nachrichten"), "Sommerfest")
            check("S-061 Gmail archivieren: nicht mehr im Eingang, weiter in „Alle Nachrichten“",
                  !b12.contains("Sommerfest")
                  && b13.contains("Sommerfest"))
            rueck.undo()
            await post.reiheLeer()
            let b14 = await betreffe(model, .ordner(konto: gmail.id, pfad: "INBOX"))
            check("S-061 ⌘Z: wieder im Eingang", b14.contains("Sommerfest"))
        }
        await zeigen(model, .ordner(konto: gmail.id, pfad: "INBOX"))
        if let alt = post.koepfe.first(where: { $0.betreff == "Alt" }) {
            model.hinweis = nil
            post.ordnen(.verschieben(ziel: "Gibt es nicht"), ids: [alt.id], undo: nil)
            await post.reiheLeer()
            check("S-061 geht es auf dem Server nicht, kommt die Mail zurück in die Liste, mit Satz",
                  post.koepfe.contains { $0.id == alt.id } && model.hinweis == Ordnungsproblem.unbekannterOrdner.satz, model.hinweis ?? "")
            model.hinweis = nil
        }

        // S-062: neue Mail im Eingang: Mitteilung (wenn eingeschaltet), Zahl steigt; nie gefragt, solange niemand einschaltet.
        let test = post.mitteilungen as? TestMitteilungen
        await post.nachNeuenSehen()
        check("S-062 beim ersten Nachsehen keine Mitteilung für alte Mails, nicht um Erlaubnis gefragt",
              test?.gezeigt.isEmpty == true && test?.gefragt == 0 && post.bekannteUID[gmail.id] != nil)
        var mitMitteilung = mail.konten.first { $0.id == gmail.id } ?? gmail
        mitMitteilung.mitteilungen = true
        _ = mail.aendern(mitMitteilung)
        let vorher = post.ordner[gmail.id]?.first { $0.rolle == .eingang }?.ungelesen ?? 0
        post.ort = .ordner(konto: ionos.id, pfad: "INBOX")
        if let m = post.neueMail() {
            m.entwurf.an = "anna@gmail.com"
            m.entwurf.betreff = "Neue Nachricht für die Mitteilung"
            _ = await post.senden(m)
            SchreibFenster.offen.first { $0.modell === m }?.ohneFrageSchliessen()
        }
        let neue = await post.nachNeuenSehen()
        check("S-062 neue Mail: Mitteilung angefordert (Absender, Betreff), Zahl in Seitenleiste und Dock steigt",
              neue.contains { $0.betreff == "Neue Nachricht für die Mitteilung" }
              && test?.gezeigt.contains { $0.titel == "Anna Müller" && $0.text == "Neue Nachricht für die Mitteilung" } == true
              && post.ordner[gmail.id]?.first { $0.rolle == .eingang }?.ungelesen == vorher + 1 && post.dockZahl == post.eingaengeUngelesen,
              "\(test?.gezeigt.map(\.titel) ?? []) \(vorher)")
        // Aus der Prüfung: ist die Mail gelesen, geht ihre Mitteilung aus der Mitteilungszentrale.
        await zeigen(model, .ordner(konto: gmail.id, pfad: "INBOX"))
        if let n = post.koepfe.first(where: { $0.betreff == "Neue Nachricht für die Mitteilung" }) {
            post.auswahl = n.id
            await lange { post.inhalt?.id == n.id }
            await post.reiheLeer()
            check("S-062 gelesen: die Mitteilung zu dieser Mail wird entfernt", n.messageID.map { test?.entfernt.contains($0) == true } == true)
        }
        mitMitteilung.mitteilungen = false
        _ = mail.aendern(mitMitteilung)

        // S-062: Aufgabe aus einer Mail: ohne KI der Betreff, mit KI der Vorschlag; ⌘Z.
        await model.testdatenNeu(zugriff: .erlaubt)
        await zeigen(model, .ordner(konto: gmail.id, pfad: "INBOX"))
        if let angebot = post.koepfe.first(where: { $0.uid == 101 }) {
            post.auswahl = angebot.id
            await lange { post.inhalt?.id == angebot.id }
            let vorherAufgaben = model.aufgaben.count
            model.ki.einstellungen.an = false
            rueck.beginUndoGrouping()
            await model.aufgabeAusMail(undo: rueck)
            rueck.endUndoGrouping()
            check("S-062 ohne KI: der Betreff als Aufgabe, mit Verweis auf die Mail",
                  model.aufgaben.count == vorherAufgaben + 1 && model.aufgaben.contains { $0.titel == "Angebot für 2027" && $0.notiz.contains("Aus der E-Mail") })
            rueck.undo()
            check("S-062 ⌘Z nimmt die Aufgabe zurück", model.aufgaben.count == vorherAufgaben)
            model.ki.einstellungen.an = true
            if let ki = model.chat.anbieter as? TestKI {
                ki.notizAufgaben = [Erkennung(art: "aufgabe", titel: "Angebot an Jürgen schicken", dringlichkeit: "hoch")]
                rueck.beginUndoGrouping()
                await model.aufgabeAusMail(undo: rueck)
                rueck.endUndoGrouping()
                check("S-062 mit KI: ihr Vorschlag aus dem Text der Mail", model.aufgaben.contains { $0.titel == "Angebot an Jürgen schicken" }
                      && ki.gelesen.contains("bis Freitag das Angebot"), ki.gelesen.prefix(200).description)
                rueck.undo()
                ki.notizAufgaben = []
            }
        }
        model.hinweis = nil
        await pruefungTeilB(model: model, gmail: gmail, ionos: ionos)
        model.sidebar = .startseite
    }

    /// Aus der Prüfung von Teil B: ⌘↩ nur im Schlüsselfenster, ⌘Q fragt, nach „250“ gesendet, Sichern und Senden nacheinander,
    /// die Kopie in „Gesendet“ mit Blindkopie.
    static func pruefungTeilB(model: AppModel, gmail: Mailkonto, ionos: Mailkonto) async {
        let post = model.post, mail = model.mail
        for f in SchreibFenster.offen { f.ohneFrageSchliessen() }
        await zeigen(model, .ordner(konto: ionos.id, pfad: "INBOX"))

        // 1: nur das Schlüsselfenster ist „vorne“; ist das Hauptfenster vorne, sendet ⌘↩ nichts. (Im Hintergrund hat der Mac
        // kein Schlüsselfenster: der Prüflauf sagt selbst, welches es wäre.)
        guard let m1 = post.neueMail(), let f1 = SchreibFenster.offen.first(where: { $0.modell === m1 }) else { return check("Schreibfenster", false) }
        guard let m3 = post.neueMail(), let f3 = SchreibFenster.offen.first(where: { $0.modell === m3 }) else { return check("Schreibfenster", false) }
        SchreibFenster.schluesselfenster = { Hauptfenster.fenster }
        SchreibFenster.menuNachfuehren()
        check("S-059 zwei Schreibfenster offen, das Hauptfenster vorne: keines ist „vorne“, Senden, ⌘S und ⇧⌘A sind aus",
              SchreibFenster.vorne == nil && !MenuState.shared.schreibfensterVorne)
        SchreibFenster.schluesselfenster = { f1.window }
        SchreibFenster.menuNachfuehren()
        check("S-059 ⌘↩ meint genau das Schlüsselfenster, nicht das zuletzt geöffnete", SchreibFenster.vorne === f1 && SchreibFenster.vorne !== f3
              && MenuState.shared.schreibfensterVorne)
        SchreibFenster.schluesselfenster = { NSApp.keyWindow }
        SchreibFenster.menuNachfuehren()
        f3.ohneFrageSchliessen()

        // 2: ⌘Q mit geändertem Fenster: Abbrechen behält es, Sichern legt einen Entwurf ab, Nicht sichern schließt nur.
        m1.entwurf.betreff = "Beenden-Probe"
        m1.entwurf.text = "Noch nicht fertig"
        let abbrechen = await SchreibFenster.vorDemBeenden { _ in .abbrechen }
        check("S-060 ⌘Q mit ungesichertem Text: „Abbrechen“ beendet nicht, das Fenster bleibt", !abbrechen && SchreibFenster.offen.contains { $0 === f1 })
        let sichern = await SchreibFenster.vorDemBeenden { _ in .sichern }
        let entwuerfe = await betreffe(model, .ordner(konto: ionos.id, pfad: "Entw&APw-rfe"))
        check("S-060 ⌘Q, „Sichern“: der Text liegt als Entwurf in „Entwürfe“, dann darf Mothership beenden",
              sichern && !SchreibFenster.offen.contains { $0 === f1 } && entwuerfe.contains("Beenden-Probe"), "\(entwuerfe)")
        if let m2 = post.neueMail() {
            m2.entwurf.betreff = "Nicht sichern"
            let ok = await SchreibFenster.vorDemBeenden { _ in .nichtSichern }
            let danach = await betreffe(model, .ordner(konto: ionos.id, pfad: "Entw&APw-rfe"))
            check("S-060 ⌘Q, „Nicht sichern“: Fenster zu, kein Entwurf", ok && SchreibFenster.offen.isEmpty && !danach.contains("Nicht sichern"))
        }

        // 3: der Server trennt nach „250“: gesendet, einmal zugestellt, kein Fehler im Fenster.
        await zeigen(model, .ordner(konto: ionos.id, pfad: "INBOX"))
        let vorherZugestellt = (try? FileManager.default.contentsOfDirectory(atPath: ProcessInfo.processInfo.environment["APP_MAIL_GESENDET"] ?? ""))?
            .filter { $0.hasSuffix(".eml") }.count ?? 0
        if let m = post.neueMail() {
            m.entwurf.an = "anna@gmail.com"
            m.entwurf.betreff = "Schein: Verbindung nach 250 trennen"
            let ok = await post.senden(m)
            let nachher = (try? FileManager.default.contentsOfDirectory(atPath: ProcessInfo.processInfo.environment["APP_MAIL_GESENDET"] ?? ""))?
                .filter { $0.hasSuffix(".eml") }.count ?? 0
            check("S-059 trennt der Server nach „250“, gilt die Mail als gesendet (einmal zugestellt, kein Fehler)",
                  ok && m.gesendet && m.fehler == nil && nachher == vorherZugestellt + 1, "\(vorherZugestellt) → \(nachher) \(m.fehler ?? "")")
            SchreibFenster.offen.first { $0.modell === m }?.ohneFrageSchliessen()
        }
        // Antwortet der Server nach dem „.“ nicht mehr, heißt es „vielleicht gesendet“, und das Fenster bleibt.
        MailModell.smtpGrundzeit = .seconds(2)
        if let m = post.neueMail() {
            m.entwurf.an = "anna@gmail.com"
            m.entwurf.betreff = "Schein: keine Antwort nach dem Punkt"
            let ok = await post.senden(m)
            check("S-059 Zeit abgelaufen nach dem „.“: „vielleicht schon gesendet“, das Fenster bleibt mit dem Text",
                  !ok && !m.gesendet && m.fehler == MailFehler.vielleichtGesendet.satz && SchreibFenster.offen.contains { $0.modell === m },
                  m.fehler ?? "")
            SchreibFenster.offen.first { $0.modell === m }?.ohneFrageSchliessen()
        }
        MailModell.smtpGrundzeit = .seconds(60)

        // 4: Sichern und Senden laufen nacheinander; während des Sendens kein Entwurf und kein Schließen.
        if let m = post.neueMail(), let f = SchreibFenster.offen.first(where: { $0.modell === m }), let w = f.window {
            m.entwurf.an = "anna@gmail.com"
            m.entwurf.betreff = "Sichern und gleich senden"
            async let gesichert = post.entwurfSichern(m)
            try? await Task.sleep(for: .milliseconds(5))
            let gesendet = await post.senden(m)
            _ = await gesichert
            let liste = await betreffe(model, .ordner(konto: ionos.id, pfad: "Entw&APw-rfe"))
            check("S-060 „Sichern“ und gleich „Senden“: gesendet, kein Entwurf bleibt liegen", gesendet && !liste.contains("Sichern und gleich senden"), "\(liste)")
            f.ohneFrageSchliessen()
            _ = w
        }
        if let m = post.neueMail(), let f = SchreibFenster.offen.first(where: { $0.modell === m }), let w = f.window {
            m.entwurf.an = "anna@gmail.com"
            // Ein Server, der nach dem „.“ schweigt: so dauert das Senden zwei Sekunden lang.
            m.entwurf.betreff = "Schein: keine Antwort nach dem Punkt"
            MailModell.smtpGrundzeit = .seconds(2)
            let senden = Task { await post.senden(m) }
            for _ in 0..<200 where !m.sendet { try? await Task.sleep(for: .milliseconds(5)) }
            let sichern = await post.entwurfSichern(m)
            let schliessen = f.windowShouldClose(w)
            check("S-060 während des Sendens: kein Entwurf, das Fenster lässt sich nicht schließen (ein Fehler bliebe sichtbar)",
                  m.sendet && !sichern && !schliessen && w.attachedSheet == nil)
            _ = await senden.value
            MailModell.smtpGrundzeit = .seconds(60)
            f.ohneFrageSchliessen()
        }

        // Die Kopie in „Gesendet“ (IONOS) trägt die Blindkopie, die gesendete Nachricht nicht (siehe S-059 oben).
        await zeigen(model, .ordner(konto: ionos.id, pfad: "Gesendete Objekte"))
        if let k = post.koepfe.first(where: { $0.betreff == "Grüße aus dem Büro" }) {
            let kopf = try? await mail.sitzung(ionos, was: "Selbsttest: Kopf der Kopie in „Gesendet“", fragen: false) { v -> String in
                try await v.ordnerOeffnen(k.ordner, schreibend: false)
                let (_, z) = try await v.befehl("UID FETCH \(k.uid) (BODY.PEEK[HEADER])")
                return z.compactMap { Fetchdaten($0)?.abschnitt("HEADER") }.first.map { String(decoding: $0, as: UTF8.self) } ?? ""
            }
            check("S-059 die Kopie in „Gesendet“ nennt die Blindkopie (wie Apple Mail)", kopf?.contains("Bcc: <geheim@example.org>") == true, kopf ?? "")
        }
    }
}