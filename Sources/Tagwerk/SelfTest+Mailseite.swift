import AppKit
import TagwerkKit

/// Selbsttest für Version 7, Teil A (S-054 bis S-058): zwei Schein-Postfächer (tools/fake-imap.py), echt über das Netz
/// auf 127.0.0.1, durch die Internet-Pforte. Am Ende bleiben beide eingerichtet (das schmale Fenster zeigt die Seite E-Mail).
extension SelfTest {
    /// Die Datei, die der Schein-Server als Anhang schickt (tools/fake-imap.py, PDF).
    static let scheinPDF = Data("%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[]/Count 0>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF\n".utf8)

    /// Wartet höchstens fünf Sekunden (das Netz zu 127.0.0.1 ist schnell, aber nicht sofort).
    static func lange(bis bedingung: () -> Bool) async {
        for _ in 0..<100 where !bedingung() { try? await Task.sleep(for: .milliseconds(50)) }
    }

    static func version7(model: AppModel) async {
        guard let gmail = ScheinPost.gmail(), let ionos = ScheinPost.ionos() else {
            print("SKIP S-054 bis S-058 keine Schein-Postfächer")
            return
        }
        let mail = model.mail, post = model.post, pforte = model.internet.pforte
        ScheinPost.alleEntfernen(model)

        // S-054: zwei Postfächer einrichten, prüfen, ändern, entfernen.
        check("S-054 Gmail wird an der Adresse erkannt, IONOS mit eigener Domain wählt die Person",
              Mailkonto.erkennen(gmail.adresse) == .gmail && Mailkonto.erkennen(ionos.adresse) == .eigener)
        check("S-054 zwei Postfächer einrichten", mail.hinzufuegen(gmail, passwort: "abcd efgh ijkl mnop") == nil
              && mail.hinzufuegen(ionos, passwort: ScheinPost.ionosPasswort) == nil && mail.konten.count == 2)
        check("S-054 dasselbe Postfach ein zweites Mal geht nicht",
              mail.hinzufuegen(Mailkonto.neu(adresse: "Anna@gmail.com", anbieter: .gmail), passwort: "x") == MailModell.satz(.doppelt))
        check("S-054 die Pforte kennt die Server beider Postfächer, Gesendetes legt nur IONOS selbst ab",
              pforte.mailServer == ["127.0.0.1"] && !gmail.gesendetAblegen && ionos.gesendetAblegen)
        await mail.pruefen(gmail.id)
        await mail.pruefen(ionos.id)
        func ok(_ s: MailModell.Stand?) -> Bool { if case .ok = s { true } else { false } }
        check("S-054 „Verbindung prüfen“ meldet Empfangen und Senden getrennt, für beide (Gmail-Passwort ohne Leerzeichen)",
              ok(mail.pruefungen[gmail.id]?.imap) && ok(mail.pruefungen[gmail.id]?.smtp) && ok(mail.pruefungen[ionos.id]?.imap)
              && ok(mail.pruefungen[ionos.id]?.smtp), "\(mail.pruefungen)")
        check("S-054 die SMTP-Prüfung steht im Protokoll und sendet nichts",
              pforte.protokoll.contains { $0.zweck == .mail && $0.was.contains("SMTP") && $0.ausgang == .fertig })
        var umbenannt = ionos
        umbenannt.bezeichnung = "Büro"
        umbenannt.gesendetAblegen = false
        check("S-054 Name und „Gesendetes selbst ablegen“ ändern", mail.aendern(umbenannt) == nil
              && mail.konten.first { $0.id == ionos.id }.map { $0.bezeichnung == "Büro" && !$0.gesendetAblegen } == true)
        mail.aendern(ionos)
        _ = mail.passwortSetzen(ionos.id, "falsch")
        await mail.pruefen(ionos.id)
        check("S-054 ein falsches Passwort meldet IMAP und SMTP je mit Satz",
              mail.pruefungen[ionos.id]?.imap == .fehler("Empfangen: " + MailFehler.anmeldung(gmail: false).satz)
              && mail.pruefungen[ionos.id]?.smtp == .fehler("Senden: " + MailFehler.anmeldung(gmail: false).satz))
        _ = mail.passwortSetzen(ionos.id, ScheinPost.ionosPasswort)

        // Der E-Mail-Agent liest weiter, jetzt beide Eingänge.
        let agent = Agent(name: "E-Mails", auftrag: "Sieh meine Mails durch.", rechte: [.mails])
        model.agenten.hinzufuegen(agent, vorn: true)
        model.ki.einstellungen.an = false
        await model.agenten.laufen(agent.id)
        let text = model.agenten.ergebnisse[agent.id]?.text ?? ""
        check("S-054 der Agent liest die neuen Mails beider Postfächer", text.contains("4 neue E-Mails")
              && text.contains("Jürgen Müller: Angebot für 2027") && text.contains("Kanzlei Weber: Termin Steuerberatung"),
              text + (model.agenten.fehler[agent.id] ?? ""))
        model.agenten.loeschen(agent.id, undo: nil)
        // Aus der Prüfung: ein Postfach, das nicht geht, rückt nicht weiter; seine Mails kommen beim nächsten Lauf.
        let zweiter = Agent(name: "E-Mails 2", auftrag: "Sieh meine Mails durch.", rechte: [.mails])
        model.agenten.hinzufuegen(zweiter, vorn: true)
        _ = mail.passwortSetzen(ionos.id, "falsch")
        await model.agenten.laufen(zweiter.id)
        let teilweise = model.agenten.ergebnisse[zweiter.id]?.text ?? ""
        check("S-054 geht ein Postfach nicht, liest der Agent das andere und sagt, welches fehlt",
              teilweise.contains("2 neue E-Mails") && teilweise.contains("Jürgen Müller") && teilweise.contains("„IONOS“")
              && mail.seitPostfach[zweiter.id]?[gmail.id] != nil && mail.seitPostfach[zweiter.id]?[ionos.id] == nil, teilweise)
        _ = mail.passwortSetzen(ionos.id, ScheinPost.ionosPasswort)
        await model.agenten.laufen(zweiter.id)
        let nachgeholt = model.agenten.ergebnisse[zweiter.id]?.text ?? ""
        check("S-054 beim nächsten Lauf holt er die Mails des Postfachs nach, das vorher fehlte, und nur diese",
              nachgeholt.contains("2 neue E-Mails") && nachgeholt.contains("Kanzlei Weber") && !nachgeholt.contains("Jürgen"), nachgeholt)
        model.ki.einstellungen.an = true
        model.agenten.loeschen(zweiter.id, undo: nil)

        // S-055: Seitenleiste mit Ordnern, erkannt über SPECIAL-USE, Namen in modified UTF-7, Zahlen.
        post.ort = .alleEingaenge
        check("S-055 die Seite E-Mail ist offen, keine andere Seite gewählt", model.sidebar == nil && model.modelle.seite == nil
              && MenuState.shared.aufMailseite)
        await post.ordnerLaden(gmail)
        await post.ordnerLaden(ionos)
        let g = post.ordner[gmail.id] ?? [], i = post.ordner[ionos.id] ?? []
        check("S-055 Gmail: besondere Ordner über SPECIAL-USE, dann eigene; [Gmail] selbst nicht",
              g.map(\.name) == ["Eingang", "Entwürfe", "Gesendet", "Spam", "Papierkorb", "Alle Nachrichten", "Wichtig", "Markiert",
                                "Rechnungen", "Steuer & Belege"], "\(g.map(\.name))")
        check("S-055 IONOS: „Gesendete Objekte“ ist Gesendet, „Sent“ ohne Attribut ein eigener Ordner, Umlaute gelesen, Unterordner eingerückt",
              i.map(\.name) == ["Eingang", "Entwürfe", "Gesendet", "Archiv", "Spam", "Papierkorb", "Büro", "Rechnungen", "2026", "Sent"]
              && i.first { $0.pfad == "Sent" }?.rolle == nil && i.first { $0.pfad == "Rechnungen/2026" }?.ebene == 1, "\(i.map(\.name))")
        check("S-055 zählt ein Ordner nicht (STATUS NO), bleibt die Liste ganz und die anderen Zahlen stehen",
              g.count == 10 && g.first { $0.pfad == "Steuer &- Belege" }?.ungelesen == nil && g.first { $0.pfad == "Rechnungen" }?.ungelesen == 1)
        check("S-055 die Zahl der ungelesenen je Ordner und für alle Eingänge",
              g.first?.ungelesen == 3 && i.first?.ungelesen == 2 && post.eingaengeUngelesen == 5
              && g.first { $0.rolle == .spam }?.ungelesen == 1 && i.first { $0.pfad == "Rechnungen/2026" }?.ungelesen == 1,
              "\(g.map { "\($0.name)=\($0.ungelesen ?? -1)" }) \(i.map { "\($0.name)=\($0.ungelesen ?? -1)" })")

        // S-056: Liste aller Eingänge: nur Kopfzeilen, Unterhaltungen zusammen, neueste oben.
        await lange { !post.laedt && !post.koepfe.isEmpty }
        check("S-056 alle Eingänge: Mails beider Postfächer, Unterhaltungen zusammen, neueste oben",
              post.koepfe.count == 11 && post.zeilen.count == 9 && post.zeilen.first?.kopf.betreff == "Newsletter November",
              "\(post.koepfe.count) \(post.zeilen.map(\.kopf.betreff)) \(post.fehler)")
        check("S-056 Gmails Unterhaltung (X-GM-THRID) und die von IONOS (References) stehen je in einer Zeile",
              post.zeilen.first { $0.kopf.betreff == "Re: Sommerfest" }?.anzahl == 2
              && post.zeilen.first { $0.kopf.betreff == "AW: Logo-Entwurf" }?.anzahl == 2)
        check("S-056 Absender, Anfang, Büroklammer, Fähnchen, ungelesen",
              post.zeilen.first { $0.kopf.uid == 101 }.map { $0.kopf.von.anzeige == "Jürgen Müller" && $0.kopf.vorschau.hasPrefix("Hallo Anna, bitte schick mir")
                  && $0.ungelesen && !$0.hatAnhang } == true
              && post.zeilen.first { $0.kopf.uid == 106 }.map { $0.hatAnhang && $0.markiert && !$0.ungelesen } == true
              && post.zeilen.first { $0.kopf.uid == 205 }?.hatAnhang == true)
        post.suchtext = "Jürgen"
        post.suchen()
        await lange { !post.laedt && post.suche == "Jürgen" && post.zeilen.count == 1 }
        check("S-056 Suche auf dem Server, auch mit Umlaut", post.zeilen.map(\.kopf.uid) == [101], "\(post.zeilen.map(\.kopf.uid)) \(post.fehler)")
        post.suchtext = "Logo"
        post.suchen()
        await lange { !post.laedt && post.zeilen.first?.kopf.uid == 202 }
        check("S-056 Suche im Betreff findet die Unterhaltung", post.zeilen.count == 1 && post.zeilen.first?.anzahl == 2)
        post.suchtext = ""
        await lange { !post.laedt && post.koepfe.count == 11 }
        check("S-056 ein leeres Suchfeld zeigt wieder alles", post.suche == nil && post.koepfe.count == 11)
        post.ort = .ordner(konto: gmail.id, pfad: "[Gmail]/Alle Nachrichten")
        await lange { !post.laedt && !post.koepfe.isEmpty }
        check("S-056 erst 50, die neuesten zuerst", post.koepfe.count == 50 && post.mehrDa && post.zeilen.first?.kopf.betreff == "Benachrichtigung 120"
              && post.zeilen.last?.kopf.betreff == "Benachrichtigung 71", "\(post.koepfe.count) \(post.zeilen.first?.kopf.betreff ?? "")")
        // Aus der Prüfung: geht das Nachladen nicht, hängt nichts; der Satz steht da, und ein neuer Versuch geht.
        pforte.setzen(.mail, .verboten)
        await post.mehrLaden()
        check("S-056 Nachladen ohne Erlaubnis: Satz statt Kreisel, die Liste bleibt",
              post.nachladeFehler == MailFehler.nichtErlaubt.satz && !post.laedtMehr && post.koepfe.count == 50 && post.mehrDa)
        pforte.setzen(.mail, .erlaubt)
        for _ in 0..<5 where post.mehrDa { await post.mehrLaden() }
        // In Gmails „Alle Nachrichten“ liegt alles außer Papierkorb, Spam und Entwürfen (die 120 Erinnerungen und mehr).
        let gesamt = post.ordner[gmail.id]?.first { $0.rolle == .alle }?.gesamt
        check("S-056 beim Rollen kommen die nächsten, bis alle da sind", post.koepfe.count == gesamt && post.koepfe.count > 120
              && !post.mehrDa && post.nachladeFehler == nil, "\(post.koepfe.count) \(String(describing: gesamt))")
        post.ort = .ordner(konto: ionos.id, pfad: "Sent")
        await lange { !post.laedt }
        check("S-056 ein leerer Ordner", post.zeilen.isEmpty && post.fehler.isEmpty && post.titel == "Sent")
        post.ort = .alleEingaenge
        await lange { !post.laedt && post.koepfe.count == 11 }
        let vorAbruf = pforte.protokoll.count
        await post.abrufen()
        check("S-056 „Neu abrufen“ holt Ordner und Liste, jeder Abruf im Protokoll", post.koepfe.count == 11
              && pforte.protokoll.count >= vorAbruf + 4 && pforte.protokoll.prefix(4).allSatisfy { $0.zweck == .mail && $0.ausgang == .fertig })

        // S-057: lesen. HTML sicher, Bilder aus dem Internet erst nach „Bilder laden“ und dann über die Pforte.
        guard let newsletter = post.koepfe.first(where: { $0.uid == 102 && $0.konto == gmail.id }) else {
            return check("S-057 der Newsletter ist in der Liste", false)
        }
        post.auswahl = newsletter.id
        await lange { post.inhalt?.id == newsletter.id }
        let html = post.inhalt?.sicheresHTML ?? ""
        // Aus Teil B: WebKit übersetzte die Sperrliste nicht (kein „|“ in Regeln); ohne sie hielte nur die Inhaltsregel dicht.
        let sperre = await MailWebAnsicht.Koordinator.sperre()
        check("S-057 WebKit übersetzt die Sperrliste für alles aus dem Netz", sperre != nil)
        check("S-057 HTML wird sicher gezeigt: Inhaltsregel vorn, kein Fernbild geladen, drei gesperrte Adressen",
              html.contains("Content-Security-Policy") && !html.contains("data:image") && html.contains("https://bilder.example.com/banner.png")
              && post.inhalt?.fernadressen.count == 3 && !(post.inhalt?.bilderGeladen ?? true), "\(post.inhalt?.fernadressen ?? [])")
        check("S-057 kein Bild ging ins Internet, bevor jemand „Bilder laden“ drückt",
              !pforte.protokoll.contains { $0.ziel == "bilder.example.com" })
        check("S-057 Öffnen setzt gelesen, auch die Zahl der ungelesenen sinkt",
              post.gewaehlterKopf?.gelesen == true && post.ordner[gmail.id]?.first?.ungelesen == 2 && !MenuState.shared.mailMarkiert
              && MenuState.shared.mailGelesen, "\(post.ordner[gmail.id]?.first?.ungelesen ?? -1)")
        let ohneVorher = TestDaten.transport.ohneWeiterleitung
        await post.bilderLaden()
        let geladen = post.inhalt?.sicheresHTML ?? ""
        check("S-057 Bilder gehen ohne Weiterleitung hinaus (zwei Bilder, zwei Anfragen)", TestDaten.transport.ohneWeiterleitung == ohneVorher + 2,
              "\(TestDaten.transport.ohneWeiterleitung - ohneVorher)")
        check("S-057 „Bilder laden“ holt die Bilder über die Pforte (Erlaubnis E-Mail, Protokoll) und setzt sie als data: ein",
              post.inhalt?.bilderGeladen == true && geladen.contains("data:image/png;base64") && !geladen.contains("banner.png")
              && pforte.protokoll.contains { $0.zweck == .mail && $0.ziel == "bilder.example.com" && $0.ausgang == .fertig }
              && pforte.mailBildZiele.isEmpty)
        await post.neuLaden()
        check("S-057 der Schein-Server hat \\Seen gespeichert",
              post.koepfe.first { $0.id == newsletter.id }?.gelesen == true)
        post.auswahl = newsletter.id
        await lange { post.inhalt?.id == newsletter.id }
        let ungelesen = await post.setzen(newsletter, gelesen: false)
        let markiert = await post.setzen(post.gewaehlterKopf ?? newsletter, markiert: true)
        check("S-057 ⇧⌘U und ⇧⌘L ändern den Zustand sofort", ungelesen && markiert && post.gewaehlterKopf?.gelesen == false
              && post.gewaehlterKopf?.markiert == true && MenuState.shared.mailMarkiert && !MenuState.shared.mailGelesen)
        await post.neuLaden()
        check("S-057 ungelesen und markiert stehen danach auch auf dem Server",
              post.koepfe.first { $0.id == newsletter.id }.map { !$0.gelesen && $0.markiert } == true)
        if let n = post.koepfe.first(where: { $0.id == newsletter.id }) { await post.setzen(n, markiert: false) }
        // Der Schein-Server lehnt alles ab, was die Stories nicht erlauben (hier: \Deleted, Verschieben).
        let abgelehnt = try? await mail.sitzung(gmail, was: "Selbsttest: verbotene Befehle", fragen: false) { v -> Bool in
            try await v.ordnerOeffnen("INBOX", schreibend: true)
            let loeschen = try await v.befehl("UID STORE 101 +FLAGS.SILENT (\\Deleted)").0
            let schieben = try await v.befehl("UID MOVE 101 \"[Gmail]/Papierkorb\"").0
            if case .schlecht = loeschen, case .schlecht = schieben { return true }
            return false
        }
        check("S-057 der Schein-Server lehnt Löschen und Verschieben ab", abgelehnt == true)

        // Aus der Prüfung: dreimal schnell ⇧⌘U kommt in dieser Reihenfolge auf dem Server an (Endzustand: ungelesen).
        post.auswahl = newsletter.id
        await lange { post.inhalt?.id == newsletter.id }
        let vorDreimal = post.gewaehlterKopf?.gelesen ?? false
        post.gelesenUmschalten()
        post.gelesenUmschalten()
        post.gelesenUmschalten()
        await post.reiheLeer()
        let lokal = post.gewaehlterKopf?.gelesen
        await post.neuLaden()
        check("S-057 dreimal schnell ⇧⌘U: Mothership und Server landen beim selben Endzustand",
              lokal == !vorDreimal && post.koepfe.first { $0.id == newsletter.id }?.gelesen == !vorDreimal)
        if let n = post.koepfe.first(where: { $0.id == newsletter.id }), !n.gelesen { await post.setzen(n, gelesen: true) }

        // Aus der Prüfung: ändert sich die UIDVALIDITY, wirkt Mothership auf keine (falsche) Mail und lädt die Liste neu.
        if let angebot = post.koepfe.first(where: { $0.uid == 101 && $0.konto == gmail.id }) {
            _ = try? await mail.sitzung(gmail, was: "Selbsttest: UIDVALIDITY ändern", fragen: false) { v in
                _ = try await v.befehl("XSCHEIN UIDVALIDITY \"INBOX\"")
            }
            let ging = await post.setzen(angebot, markiert: true)
            check("S-057 nach geänderter UIDVALIDITY: nichts gesetzt, ein Satz dazu", !ging && model.hinweis == MailFehler.veraltet.satz)
            await lange { !post.laedt && !post.koepfe.isEmpty && post.koepfe.first { $0.uid == 101 && $0.konto == gmail.id }?.uidGueltigkeit != angebot.uidGueltigkeit }
            let neu = post.koepfe.first { $0.uid == 101 && $0.konto == gmail.id }
            check("S-057 die Liste ist neu geladen, die Mail auf dem Server unverändert",
                  neu?.markiert == false && neu?.uidGueltigkeit == (angebot.uidGueltigkeit ?? 0) + 1, "\(String(describing: neu?.uidGueltigkeit))")
            model.hinweis = nil
        }

        // Aus der Prüfung: Name und Signatur ändern verbindet nicht neu; ein anderer Server schon (erst wenn übernommen).
        await lange { !post.laedt }
        let standVorher = mail.verbindungsStand, protokollVorher = pforte.protokoll.count
        var anders = mail.konten.first { $0.id == ionos.id } ?? ionos
        anders.bezeichnung = "Büro"
        anders.signatur = "Gruß, Anna"
        _ = mail.aendern(anders)
        _ = mail.passwortSetzen(ionos.id, ScheinPost.ionosPasswort)
        try? await Task.sleep(for: .milliseconds(500))
        check("S-054 Name, Signatur und dasselbe Passwort: keine neue Anmeldung, nichts neu geladen",
              mail.verbindungsStand == standVorher && pforte.protokoll.count == protokollVorher && !post.laedt)
        anders.imap.port += 1
        _ = mail.aendern(anders)
        check("S-054 ein anderer Server verbindet neu", mail.verbindungsStand == standVorher + 1)
        _ = mail.aendern(ionos)
        await lange { !post.laedt }

        guard let angebot = post.koepfe.first(where: { $0.uid == 101 && $0.konto == gmail.id }) else { return check("S-057 Mail 101 ist da", false) }
        post.auswahl = angebot.id
        await lange { post.inhalt?.id == angebot.id }
        if case .text(let t) = post.inhalt?.art {
            check("S-057 eine Text-Mail kommt als Text", t.contains("bitte schick mir bis Freitag das Angebot für 2027"))
        } else {
            check("S-057 eine Text-Mail kommt als Text", false, "\(String(describing: post.inhalt?.art))")
        }

        // S-058: Anhänge erst beim Ansehen oder Sichern laden, gleicher Inhalt; RFC 2231 im Namen.
        guard let fotos = post.koepfe.first(where: { $0.uid == 106 && $0.konto == gmail.id }) else { return check("S-058 Mail 106 ist da", false) }
        post.auswahl = fotos.id
        await lange { post.inhalt?.id == fotos.id }
        let fotoHTML = post.inhalt?.sicheresHTML ?? ""
        check("S-057 ein eingebettetes Bild (cid:) kommt aus der Mail, ohne Internet", fotoHTML.contains("data:image/png;base64") && !fotoHTML.contains("cid:"))
        let anhaenge = post.inhalt?.anhaenge ?? []
        check("S-058 der Anhang heißt nach RFC 2231 „Grüße.pdf“ und ist noch nicht geladen",
              anhaenge.map(PostModell.name) == ["Grüße.pdf"] && !pforte.protokoll.contains { $0.was.contains("Grüße.pdf") })
        let ordner = URL(fileURLWithPath: "/tmp/Tagwerk-self-anhaenge", isDirectory: true)
        try? FileManager.default.removeItem(at: ordner)
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        if let pdf = anhaenge.first {
            let ziel = ordner.appending(path: PostModell.name(pdf))
            do { try await post.sichern(pdf, von: fotos, nach: ziel) } catch { check("S-058 Sichern", false, "\(error)") }
            check("S-058 „Sichern…“ legt den Anhang ab, mit gleichem Inhalt", (try? Data(contentsOf: ziel)) == scheinPDF
                  && pforte.protokoll.contains { $0.was.contains("Grüße.pdf") && $0.ausgang == .fertig })
            post.ansehen(pdf)
            await lange { post.quickLook != nil }
            check("S-058 Ansehen gibt Quick Look die geladene Datei", post.quickLook.map { FileManager.default.fileExists(atPath: $0.path) } == true)
            check("S-058 gesicherte und für Quick Look geladene Anhänge tragen die Quarantäne mit „Mothership“",
                  PostModell.quarantaeneHerkunft(ziel) == "Mothership" && post.quickLook.map(PostModell.quarantaeneHerkunft) == "Mothership")
            do {
                try await post.sichern(pdf, von: fotos, nach: ordner.appending(path: "gibt-es-nicht/x/Grüße.pdf"))
                check("S-058 ein Ordner, den es nicht gibt, ist ein Fehler", false)
            } catch {
                check("S-058 geht Sichern nicht, nennt der Satz die Datei, nicht das Postfach",
                      MailModell.satz(error).hasPrefix("Mothership konnte die Datei nicht sichern"), MailModell.satz(error))
            }
            post.quickLook = nil
        }
        guard let rechnung = post.koepfe.first(where: { $0.uid == 205 && $0.konto == ionos.id }) else { return check("S-058 Mail 205 ist da", false) }
        post.auswahl = rechnung.id
        await lange { post.inhalt?.id == rechnung.id }
        if let pdf = post.inhalt?.anhaenge.first {
            let ziel = ordner.appending(path: PostModell.name(pdf))
            try? await post.sichern(pdf, von: rechnung, nach: ziel)
            check("S-058 ein Name in Stücken (RFC 2231) und base64 werden richtig gelesen",
                  PostModell.name(pdf) == "Rechnung 2026-11–A.pdf" && (try? Data(contentsOf: ziel)) == scheinPDF)
        } else {
            check("S-058 die IONOS-Rechnung hat einen Anhang", false)
        }
        try? FileManager.default.removeItem(at: ordner)

        // Wer die Seite verlässt, lässt keine unsichtbare Auswahl zurück, auf die ein Menübefehl wirken könnte.
        model.sidebar = .startseite
        model.post.gelesenUmschalten()
        check("S-057 nach dem Verlassen der Seite wirkt ⇧⌘U auf nichts", post.ort == nil && post.auswahl == nil && !MenuState.shared.aufMailseite
              && model.hinweis == "Wähle zuerst eine E-Mail.")
        model.hinweis = nil
        // Ein entferntes Postfach verschwindet aus der Seitenleiste; die Stelle springt auf „Alle Eingänge“.
        post.ort = .ordner(konto: ionos.id, pfad: "INBOX")
        mail.entfernen(ionos.id)
        check("S-054 Entfernen: Postfach, Passwort und Ordner sind weg, die Seite zeigt alle Eingänge",
              mail.konten.count == 1 && post.ordner[ionos.id] == nil && post.ort == .alleEingaenge
              && { if case .keiner = Schluesselbund.lesen(dienst: Schluesselbund.maildienst, konto: ionos.adresse) { true } else { false } }())
        _ = mail.hinzufuegen(ionos, passwort: ScheinPost.ionosPasswort)
        await post.ordnerLaden(ionos)
        model.sidebar = .startseite
    }
}
