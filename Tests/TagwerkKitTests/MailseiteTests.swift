import Foundation
import Testing
@testable import TagwerkKit

/// Eine Antwort des Postfachs aus Text, „{n}“ mit den Daten dahinter wie auf der Leitung.
private func antwort(_ teile: [Any]) throws -> IMAP.Antwort {
    var puffer = Data()
    for teil in teile {
        if let s = teil as? String { puffer += Data(s.utf8) } else if let d = teil as? Data { puffer += Data("{\(d.count)}\r\n".utf8) + d }
    }
    puffer += Data("\r\n".utf8)
    return try #require(IMAP.antwort(puffer))
}

private func antworten(_ text: String) throws -> [IMAP.Antwort] {
    try text.split(separator: "\n").map { try antwort([String($0)]) }
}

@Suite("S-054 Mehrere Postfächer")
struct MailkontoTests {
    @Test("S-054 Gmail und IONOS werden an der Adresse erkannt, mit Servern, Ports und Gesendet-Ablage")
    func erkennen() {
        #expect(Mailkonto.erkennen("anna@gmail.com") == .gmail)
        #expect(Mailkonto.erkennen(" Anna@GoogleMail.com ") == .gmail)
        #expect(Mailkonto.erkennen("info@ionos.de") == .ionos)
        #expect(Mailkonto.erkennen("anna@mueller-design.de") == .eigener)
        #expect(Mailkonto.erkennen("kaputt") == .eigener)
        let g = Mailkonto.neu(adresse: "anna@gmail.com", anbieter: .gmail)
        #expect(g.imap == Mailserver("imap.gmail.com", 993) && g.smtp == Mailserver("smtp.gmail.com", 465) && !g.gesendetAblegen)
        let i = Mailkonto.neu(adresse: "anna@mueller-design.de", anbieter: .ionos)
        #expect(i.imap == Mailserver("imap.ionos.de", 993) && i.smtp == Mailserver("smtp.ionos.de", 465) && i.gesendetAblegen)
        #expect(i.bezeichnung == "IONOS" && g.bezeichnung == "Gmail")
        let gmx = Mailkonto.neu(adresse: "tom@gmx.de", anbieter: .eigener)
        #expect(gmx.imap.host == "imap.gmx.net" && gmx.smtp.host == "smtp.gmx.net" && gmx.gesendetAblegen)
        let eigen = Mailkonto.neu(adresse: "tom@example.org", anbieter: .eigener)
        #expect(eigen.imap.host == "imap.example.org" && eigen.smtp.host == "smtp.example.org" && eigen.bezeichnung == "example.org")
        #expect(g.passwort("abcd efgh ijkl mnop") == "abcdefghijklmnop" && i.passwort("a b") == "a b")
    }

    @Test("S-054 das alte Postfach zieht einmal in die Liste um; die Adresse bleibt der Schlüssel")
    func umzug() {
        let alt = Postfach(adresse: "anna@gmail.com", server: "imap.gmail.com")
        let (konten, umgezogen) = Mailkonten.laden(liste: nil, alt: alt)
        #expect(umgezogen && konten.count == 1 && konten[0].anbieter == .gmail && konten[0].adresse == "anna@gmail.com")
        // Gibt es die Liste schon (auch leer, weil alle entfernt wurden), zieht nichts mehr um.
        #expect(Mailkonten.laden(liste: [], alt: alt) == ([], false))
        #expect(Mailkonten.laden(liste: nil, alt: nil) == ([], false))
        let eigen = Mailkonto.ausAltem(Postfach(adresse: "a@example.org", server: "mail.example.org", port: 143))
        #expect(eigen.anbieter == .eigener && eigen.imap == Mailserver("mail.example.org", 143) && eigen.smtp.host == "smtp.example.org")
        let ionos = Mailkonto.ausAltem(Postfach(adresse: "a@mueller-design.de", server: "imap.ionos.de"))
        #expect(ionos.anbieter == .ionos && ionos.gesendetAblegen)
    }

    @Test("S-054 gespeicherte Postfächer lesen, auch ältere ohne alle Felder; Prüfung; Server für die Pforte")
    func speichern() throws {
        let k = Mailkonto.neu(adresse: "anna@gmail.com", anbieter: .gmail)
        let zurueck = try JSONDecoder().decode(Mailkonto.self, from: JSONEncoder().encode(k))
        #expect(zurueck == k)
        let knapp = try JSONDecoder().decode(Mailkonto.self, from: Data(#"{"adresse":"x@y.de","anbieter":"ionos"}"#.utf8))
        #expect(knapp.adresse == "x@y.de" && knapp.gesendetAblegen && knapp.bezeichnung == "IONOS")
        #expect(Mailkonto.pruefen(k) == nil)
        var zweiter = Mailkonto.neu(adresse: "ANNA@gmail.com", anbieter: .gmail)
        #expect(Mailkonto.pruefen(zweiter, andere: [k]) == .doppelt)
        zweiter.smtp.host = "smtp gmail"
        #expect(Mailkonto.pruefen(zweiter) == .smtp)
        #expect(Mailkonto.pruefen(Mailkonto.neu(adresse: "anna", anbieter: .gmail)) == .adresse)
        #expect(Mailkonten.server([k, Mailkonto.neu(adresse: "a@b.de", anbieter: .ionos)])
                == ["imap.gmail.com", "smtp.gmail.com", "imap.ionos.de", "smtp.ionos.de"])
    }
}

@Suite("S-055 Ordner")
struct MailordnerTests {
    @Test("S-055 modified UTF-7 hin und zurück")
    func utf7() {
        #expect(UTF7Mod.dekodieren("Entw&APw-rfe") == "Entwürfe")
        #expect(UTF7Mod.kodieren("Entwürfe") == "Entw&APw-rfe")
        #expect(UTF7Mod.dekodieren("Steuer &- Belege") == "Steuer & Belege")
        #expect(UTF7Mod.kodieren("Steuer & Belege") == "Steuer &- Belege")
        #expect(UTF7Mod.dekodieren("B&APw-ro/&AMQ-pfel") == "Büro/Äpfel")
        for s in ["日本語", "Grüße & Küsse", "~peter/mail/台北", "INBOX", "a&b"] {
            #expect(UTF7Mod.dekodieren(UTF7Mod.kodieren(s)) == s)
        }
        // Kaputtes bleibt stehen, statt zu verschwinden.
        #expect(UTF7Mod.dekodieren("A&B") == "A&B")
    }

    static let gmail = """
    * LIST (\\HasNoChildren) "/" "INBOX"
    * LIST (\\HasChildren \\Noselect) "/" "[Gmail]"
    * LIST (\\All \\HasNoChildren) "/" "[Gmail]/Alle Nachrichten"
    * LIST (\\Drafts \\HasNoChildren) "/" "[Gmail]/Entw&APw-rfe"
    * LIST (\\HasNoChildren \\Sent) "/" "[Gmail]/Gesendet"
    * LIST (\\Flagged \\HasNoChildren) "/" "[Gmail]/Markiert"
    * LIST (\\HasNoChildren \\Trash) "/" "[Gmail]/Papierkorb"
    * LIST (\\HasNoChildren \\Junk) "/" "[Gmail]/Spam"
    * LIST (\\HasNoChildren \\Important) "/" "[Gmail]/Wichtig"
    * LIST (\\HasNoChildren) "/" "Steuer &- Belege"
    * LIST (\\HasNoChildren) "/" "Rechnungen"
    * STATUS "INBOX" (MESSAGES 7 UNSEEN 3)
    * STATUS "Rechnungen" (MESSAGES 2 UNSEEN 1)
    """

    @Test("S-055 Gmails LIST: besondere Ordner über SPECIAL-USE, [Gmail] selbst nicht wählbar, Zahlen aus STATUS")
    func gmailListe() throws {
        let ordner = Ordnerliste.sortiert(Ordnerliste.lesen(try antworten(Self.gmail)))
        #expect(ordner.map(\.name) == ["Eingang", "Entwürfe", "Gesendet", "Spam", "Papierkorb", "Alle Nachrichten", "Wichtig", "Markiert",
                                       "Rechnungen", "Steuer & Belege"])
        #expect(ordner.first?.ungelesen == 3 && ordner.first?.gesamt == 7)
        #expect(ordner.first { $0.name == "Rechnungen" }?.ungelesen == 1)
        #expect(ordner.first { $0.rolle == .entwuerfe }?.pfad == "[Gmail]/Entw&APw-rfe")
        #expect(!ordner.contains { $0.pfad == "[Gmail]" })
        // Gmail ohne LIST-STATUS: die Zahlen kommen aus je einem STATUS-Befehl danach.
        let ohneZahlen = Ordnerliste.lesen(try antworten(Self.gmail.components(separatedBy: "\n* STATUS")[0]))
        #expect(ohneZahlen.allSatisfy { $0.ungelesen == nil })
        let nachher = Ordnerliste.zahlenDazu(ohneZahlen, try antworten("* STATUS \"[Gmail]/Spam\" (MESSAGES 1 UNSEEN 1)"))
        #expect(nachher.first { $0.rolle == .spam }?.ungelesen == 1 && nachher.first { $0.rolle == .eingang }?.ungelesen == nil)
    }

    @Test("S-055 IONOS mit LIST-STATUS: ein Ordner „Sent“ ohne Attribut ist kein Gesendet-Ordner; Unterordner eingerückt")
    func ionosListe() throws {
        let zeilen = try antworten("""
        * LIST (\\HasNoChildren) "/" INBOX
        * STATUS INBOX (MESSAGES 4 UNSEEN 2)
        * LIST (\\HasNoChildren \\Drafts) "/" "Entw&APw-rfe"
        * LIST (\\HasNoChildren \\Sent) "/" "Gesendete Objekte"
        * LIST (\\HasNoChildren) "/" "Sent"
        * LIST (\\HasChildren) "/" "Rechnungen"
        * LIST (\\HasNoChildren) "/" "Rechnungen/2026"
        * STATUS "Rechnungen/2026" (MESSAGES 1 UNSEEN 1)
        * LIST (\\HasNoChildren \\Archive) "/" "Archiv"
        * LIST (\\HasNoChildren \\Junk) "/" "Spam"
        * LIST (\\HasNoChildren \\Trash) "/" "Papierkorb"
        """) + [try antwort(["* LIST (\\HasNoChildren) \"/\" ", Data("B&APw-ro".utf8)])]
        let ordner = Ordnerliste.sortiert(Ordnerliste.lesen(zeilen))
        #expect(ordner.map(\.name) == ["Eingang", "Entwürfe", "Gesendet", "Archiv", "Spam", "Papierkorb", "Büro", "Rechnungen", "2026", "Sent"])
        #expect(ordner.first { $0.pfad == "Sent" }?.rolle == nil)
        #expect(ordner.first { $0.pfad == "Gesendete Objekte" }?.rolle == .gesendet)
        #expect(ordner.first { $0.pfad == "Rechnungen/2026" }.map { $0.ebene == 1 && $0.ungelesen == 1 } == true)
        #expect(ordner.first?.ungelesen == 2)
    }

    @Test("S-055 Befehl nach Fähigkeiten: IONOS in einem Zug, Gmail mit STATUS je Ordner")
    func befehl() throws {
        let f = Ordnerliste.faehigkeiten(try antworten("* CAPABILITY IMAP4rev1 LIST-STATUS SPECIAL-USE MOVE"))
        #expect(f.contains("LIST-STATUS") && f.contains("MOVE"))
        #expect(Ordnerliste.befehl(faehigkeiten: f).mitStatus)
        #expect(Ordnerliste.befehl(faehigkeiten: f).befehl.contains("RETURN (SPECIAL-USE STATUS"))
        #expect(Ordnerliste.befehl(faehigkeiten: ["IMAP4REV1", "X-GM-EXT-1"]) == (#"LIST "" "*""#, false))
    }
}

@Suite("S-056 Liste")
struct MaillisteTests {
    static let kopf = """
    From: =?UTF-8?Q?Mia_M=C3=BCller?= <mia@example.com>\r
    To: Anna <anna@gmail.com>, "Weber, Tom" <tom@example.com>\r
    Cc: lena@example.com\r
    Subject: Fotos vom Wochenende\r
    Date: Sun, 29 Nov 2026 10:00:00 +0000\r
    Message-ID: <fotos-1@example.com>\r
    References: <a@x> <B@X>\r
    In-Reply-To: <b@x>\r
    \r

    """

    static let aufbau = #"(((("TEXT" "PLAIN" ("CHARSET" "utf-8") NIL NIL "QUOTED-PRINTABLE" 120 4 NIL NIL NIL NIL)("TEXT" "HTML" ("CHARSET" "utf-8") NIL NIL "QUOTED-PRINTABLE" 300 8 NIL NIL NIL NIL) "ALTERNATIVE" ("BOUNDARY" "alt") NIL NIL NIL)("IMAGE" "PNG" ("NAME" "foto.png") "<foto1@x>" NIL "BASE64" 800 NIL ("INLINE" ("FILENAME" "foto.png")) NIL NIL) "RELATED" ("BOUNDARY" "rel") NIL NIL NIL)("APPLICATION" "PDF" ("NAME" "x.pdf") NIL NIL "BASE64" 1000 NIL ("ATTACHMENT" ("FILENAME*" "UTF-8''Gr%C3%BC%C3%9Fe.pdf")) NIL NIL) "MIXED" ("BOUNDARY" "mix") NIL NIL NIL)"#

    @Test("S-056 Kopfzeilen, Zustand, Größe und Aufbau aus einer FETCH-Antwort")
    func fetch() throws {
        let konto = UUID()
        let a = try antwort([#"* 5 FETCH (UID 106 FLAGS (\Seen \Flagged) INTERNALDATE "29-Nov-2026 10:00:05 +0000" RFC822.SIZE 4321 BODYSTRUCTURE "#
                             + Self.aufbau + " BODY[HEADER.FIELDS (FROM TO CC SUBJECT DATE MESSAGE-ID IN-REPLY-TO REFERENCES)] ",
                             Data(Self.kopf.utf8), " X-GM-THRID 1784000000000000001)"])
        let k = try #require(Mailliste.kopf(a, konto: konto, ordner: "INBOX"))
        #expect(k.uid == 106 && k.gelesen && k.markiert && k.groesse == 4321 && k.gmailFaden == "1784000000000000001")
        #expect(k.von == Adresse(name: "Mia Müller", adresse: "mia@example.com"))
        #expect(k.an.map(\.anzeige) == ["Anna", "Weber, Tom"] && k.kopie.map(\.adresse) == ["lena@example.com"])
        #expect(k.betreff == "Fotos vom Wochenende" && k.messageID == "fotos-1@example.com")
        #expect(k.references == ["a@x", "B@X"] && k.inReplyTo == "b@x")
        #expect(k.datum == Date(timeIntervalSince1970: 1_795_946_405))
        #expect(k.hatAnhang)
        let aufbau = try #require(k.aufbau)
        #expect(aufbau.teile.count == 2 && aufbau.teile[0].teile[0].teile[1].nummer == "1.1.2")
        #expect(Mailliste.textteil(aufbau)?.nummer == "1.1.1")
        #expect(Mailliste.fetchBefehl([3, 4, 5, 9], gmail: true).hasPrefix("UID FETCH 3:5,9 (UID FLAGS"))
        #expect(Mailliste.fetchBefehl([1], gmail: false).hasSuffix("REFERENCES)])"))
    }

    @Test("S-056 nur die nächsten 50, neueste zuerst; Datum aus der Kopfzeile")
    func seiten() {
        let alle = Array(1...120)
        #expect(Mailliste.naechste(alle, geladen: 0) == Array((71...120).reversed()))
        #expect(Mailliste.naechste(alle, geladen: 100) == Array((1...20).reversed()))
        #expect(Mailliste.menge([7, 1, 2, 3, 9, 8]) == "1:3,7:9")
        #expect(Mailliste.datumLesen("Sun, 29 Nov 2026 10:00:00 +0000 (UTC)") == Date(timeIntervalSince1970: 1_795_946_400))
        #expect(Mailliste.datumLesen("29 Nov 2026 11:00:00 +0100") == Date(timeIntervalSince1970: 1_795_946_400))
    }

    private func k(_ uid: Int, _ betreff: String, stunde: Double, id: String? = nil, refs: [String] = [], antwortAuf: String? = nil,
                   faden: String? = nil, konto: UUID = MaillisteTests.konto) -> Mailkopf {
        Mailkopf(konto: konto, ordner: "INBOX", uid: uid, von: Adresse(name: "X", adresse: "x@y"), betreff: betreff,
                 datum: Date(timeIntervalSince1970: stunde * 3600), gelesen: true, markiert: false, messageID: id,
                 inReplyTo: antwortAuf, references: refs, gmailFaden: faden)
    }
    static let konto = UUID()

    @Test("S-056 Unterhaltungen über References, In-Reply-To, Gmail-Faden und (nur für Antworten ohne Verweis) den Betreff")
    func unterhaltungen() {
        let anderes = UUID()
        let liste = [
            k(1, "Logo-Entwurf", stunde: 1, id: "logo-1@x"),
            k(2, "AW: Logo-Entwurf", stunde: 5, id: "logo-3@x", refs: ["logo-1@x", "logo-2@x"]),
            k(3, "Sommerfest", stunde: 2, faden: "77"),
            k(4, "Re: Sommerfest", stunde: 3, faden: "77"),
            k(5, "Rechnung", stunde: 4, id: "r@x"),
            k(6, "Re: Termin", stunde: 6),
            k(7, "Termin", stunde: 0.5),
            k(8, "Rechnung", stunde: 7, id: "r2@x"),
            k(9, "AW: Logo-Entwurf", stunde: 8, id: "fremd@x", refs: ["logo-1@x"], konto: anderes),
        ]
        let z = Mailliste.unterhaltungen(liste)
        #expect(z.map(\.kopf.uid) == [9, 8, 6, 2, 5, 4])
        #expect(z.first { $0.kopf.uid == 2 }?.weitere?.map(\.kopf.uid) == [1])
        #expect(z.first { $0.kopf.uid == 4 }?.anzahl == 2)
        #expect(z.first { $0.kopf.uid == 6 }?.weitere?.map(\.kopf.uid) == [7])
        // Gleicher Betreff ohne Antwort ist keine Unterhaltung, und nichts geht über ein Postfach hinaus.
        #expect(z.first { $0.kopf.uid == 8 }?.weitere == nil && z.first { $0.kopf.uid == 9 }?.weitere == nil)
        #expect(Mailliste.basisBetreff("AW: Re[2]: WG:  Angebot (fwd)") == "angebot")
        #expect(Mailliste.basisBetreff("Rechnung: Dezember") == "rechnung: dezember")
    }

    @Test("S-056 Suche als IMAP SEARCH in Absender und Betreff; Umlaute als eingebettete Daten")
    func suche() {
        #expect(Mailliste.suche("  Angebot ") == [.text(#"UID SEARCH OR FROM "Angebot" SUBJECT "Angebot""#)])
        #expect(Mailliste.suche("Jürgen") == [.text("UID SEARCH CHARSET UTF-8 OR FROM "), .literal(Data("Jürgen".utf8)),
                                              .text(" SUBJECT "), .literal(Data("Jürgen".utf8))])
        #expect(Mailliste.suche("a\"b") == [.text(#"UID SEARCH OR FROM "a\"b" SUBJECT "a\"b""#)])
        #expect(Mailliste.suche("   ") == nil)
        #expect(Mailliste.suche("x\r\nA1 LOGOUT") == nil)
    }

    @Test("S-056 Adressen mit Komma im Namen, kodierten Namen und Gruppen")
    func adressen() {
        let a = MIME.adressen(#""Müller, Jürgen" <j@x.de>, =?UTF-8?Q?L=C3=A9a?= <lea@x.de>, tom@x.de, Team: <t@x.de>;"#)
        #expect(a == [Adresse(name: "Müller, Jürgen", adresse: "j@x.de"), Adresse(name: "Léa", adresse: "lea@x.de"),
                      Adresse(name: "", adresse: "tom@x.de"), Adresse(name: "", adresse: "t@x.de")])
        #expect(MIME.adressen("undisclosed-recipients:;").isEmpty)
    }

    @Test("S-056 der Anfang einer Mail aus abgeschnittenem Text, HTML ohne Tags")
    func vorschau() {
        let text = MIMETeil(nummer: "1", typ: "text", untertyp: "plain", parameter: ["charset": "utf-8"], kodierung: "quoted-printable")
        #expect(Mailliste.vorschau(Data("Hallo Anna,=0D=0Abitte schick mir das Angebot f=C3=BCr 2027 und =C3".utf8), teil: text)
                == "Hallo Anna, bitte schick mir das Angebot für 2027 und")
        let html = MIMETeil(nummer: "2", typ: "text", untertyp: "html", parameter: ["charset": "iso-8859-1"], kodierung: "base64")
        let b64 = Data("<p>Gr\u{fc}\u{df}e</p><p>von Tom</p>".data(using: .isoLatin1)!.base64EncodedString().utf8)
        #expect(Mailliste.vorschau(b64.prefix(b64.count - 1), teil: html) == "Grüße von Tom")
        #expect(Mailliste.vorschau(b64.prefix(24), teil: html) == "Grüße von")
    }
}

@Suite("S-057 Lesen")
struct MailanzeigeTests {
    @Test("S-057 welcher Teil angezeigt wird: HTML aus alternative, cid-Bilder aus related, der Rest Anhang")
    func teile() throws {
        let aufbau = try #require(MIMETeil.aus(IMAPWert.lesen(try antwort([MaillisteTests.aufbau]))[0]))
        let t = Mailanzeige.teile(aufbau)
        #expect(t.haupt?.nummer == "1.1.2" && t.haupt?.untertyp == "html")
        #expect(t.eingebettet.map(\.nummer) == ["1.2"] && t.eingebettet.first?.inhaltsID == "foto1@x")
        #expect(t.anhaenge.map(\.nummer) == ["2"])
        // Eine einfache Mail ist Teil 1; eine weitergeleitete Mail ist ein Anhang.
        let einfach = try #require(MIMETeil.aus(IMAPWert.lesen(try antwort([#"("TEXT" "PLAIN" ("CHARSET" "iso-8859-1") NIL NIL "8BIT" 42 2 NIL NIL NIL NIL)"#]))[0]))
        #expect(einfach.nummer == "1" && Mailanzeige.teile(einfach).haupt?.zeichensatz == "iso-8859-1")
        let weiter = try #require(MIMETeil.aus(IMAPWert.lesen(try antwort([
            #"(("TEXT" "PLAIN" NIL NIL NIL "7BIT" 10 1 NIL NIL NIL NIL)("MESSAGE" "RFC822" NIL NIL NIL "7BIT" 500 NIL ("TEXT" "PLAIN" NIL NIL NIL "7BIT" 20 1) 12 NIL NIL NIL NIL) "MIXED" NIL NIL NIL NIL)"#]))[0]))
        #expect(Mailanzeige.teile(weiter).haupt?.nummer == "1" && Mailanzeige.teile(weiter).anhaenge.map(\.mimeTyp) == ["message/rfc822"])
        // Ein Text als Anhang wird nicht angezeigt.
        let textAnhang = MIMETeil(nummer: "2", typ: "text", untertyp: "plain", anordnung: "attachment", anordnungParameter: ["filename": "notiz.txt"])
        let gemischt = MIMETeil(nummer: "", typ: "multipart", untertyp: "mixed",
                                teile: [MIMETeil(nummer: "1", typ: "text", untertyp: "plain"), textAnhang])
        #expect(Mailanzeige.teile(gemischt).anhaenge == [textAnhang])
    }

    @Test("S-057 sicheres HTML: keine Skripte, Inhaltsregel ganz vorn, cid als data:, Fernbilder bleiben gesperrt")
    func sicher() throws {
        let html = """
        <html><head><meta http-equiv="refresh" content="0;url=https://boese.example"><link rel="stylesheet" href="https://x.example/a.css">
        <script>alert(1)</script></head><body onload="alert(2)"><img src="cid:foto1@x"><img src="https://bilder.example.com/banner.png?a=1&amp;b=2">
        <div style="background:url('https://bilder.example.com/bg.png')"><a href="https://shop.example/angebot">Zum Shop</a>
        <a href="javascript:alert(3)">x</a><iframe src="https://x.example"></iframe></div></body></html>
        """
        let png = Data([0x89, 0x50, 0x4E, 0x47, 1, 2])
        let sicher = Mailanzeige.sicheresHTML(html, eingebettet: ["foto1@x": ("image/png", png)])
        #expect(sicher.hasPrefix("<!DOCTYPE html><meta charset=\"utf-8\"><meta http-equiv=\"Content-Security-Policy\""))
        #expect(!sicher.contains("<script") && !sicher.contains("alert(1)") && !sicher.contains("onload") && !sicher.contains("refresh"))
        #expect(!sicher.lowercased().contains("javascript:") && !sicher.contains("<iframe") && !sicher.contains("<link"))
        #expect(sicher.contains("src=\"data:image/png;base64,\(png.base64EncodedString())\""))
        #expect(sicher.contains("https://bilder.example.com/banner.png"))
        #expect(Mailanzeige.fernadressen(html) == ["https://x.example/a.css", "https://bilder.example.com/banner.png?a=1&b=2",
                                                   "https://x.example", "https://bilder.example.com/bg.png"])
        #expect(Mailanzeige.ladbareBilder(html) == [URL(string: "https://bilder.example.com/banner.png?a=1&b=2")!])
        // Nach „Bilder laden“: nur die geholten Bilder kommen als data:, der Rest bleibt gesperrt.
        let geladen = Mailanzeige.sicheresHTML(html, eingebettet: [:], freigegeben: ["https://bilder.example.com/banner.png?a=1&b=2": ("image/png", png)])
        #expect(!geladen.contains("banner.png") && geladen.contains("bg.png") && geladen.contains("cid:foto1@x"))
        #expect(Mailanzeige.sperrliste.contains("https?") && !Mailanzeige.sperrliste.contains("|"))
        let regeln = try #require(try JSONSerialization.jsonObject(with: Data(Mailanzeige.sperrliste.utf8)) as? [[String: Any]])
        #expect(regeln.count == 3)
        #expect(Mailanzeige.inhaltsregel.hasPrefix("default-src 'none'; img-src data:;"))
    }

    @Test("S-057 Bildart an den ersten Bytes; alles andere ist kein Bild")
    func bildart() {
        #expect(Mailanzeige.bildart(Data([0x89, 0x50, 0x4E, 0x47, 0x0D])) == "image/png")
        #expect(Mailanzeige.bildart(Data([0xFF, 0xD8, 0xFF, 0xE0])) == "image/jpeg")
        #expect(Mailanzeige.bildart(Data("GIF89a".utf8)) == "image/gif")
        #expect(Mailanzeige.bildart(Data("<svg onload=x>".utf8)) == nil)
    }

    @MainActor
    @Test("S-057 Bilder einer Mail gehen nur über die Pforte, nur von freigegebenen Rechnern, nur mit Erlaubnis „E-Mail“")
    func bilderDurchDiePforte() async throws {
        struct Bild: Transport { func laden(_ url: URL) async throws -> Data { Data([0x89, 0x50, 0x4E, 0x47]) } }
        let pforte = Internetpforte(transport: Bild(), erlaubnisse: [.mail: .erlaubt])
        let url = URL(string: "https://bilder.example.com/banner.png")!
        await #expect(throws: InternetFehler.falschesZiel("bilder.example.com")) {
            _ = try await pforte.anfrage(url, zweck: .mail, was: "Bild")
        }
        pforte.mailBildZiele = ["bilder.example.com"]
        #expect(try await pforte.anfrage(url, zweck: .mail, was: "Bild").count == 4)
        await #expect(throws: InternetFehler.falschesZiel("bilder.example.com")) {
            _ = try await pforte.anfrage(URL(string: "http://bilder.example.com/x.png")!, zweck: .mail, was: "Bild")
        }
        #expect(pforte.protokoll.count == 1 && pforte.protokoll[0].zweck == .mail && pforte.protokoll[0].ziel == "bilder.example.com")
        pforte.setzen(.mail, .verboten)
        await #expect(throws: InternetFehler.nichtErlaubt(.mail)) { _ = try await pforte.anfrage(url, zweck: .mail, was: "Bild") }
    }
}

@Suite("S-058 Anhänge")
struct MailanhangTests {
    @Test("S-058 Dateinamen nach RFC 2231 (auch in Stücken und Latin-1) und RFC 2047")
    func dateinamen() {
        #expect(MIME.parameterWert("filename", in: ["filename*": "UTF-8''Gr%C3%BC%C3%9Fe.pdf"]) == "Grüße.pdf")
        #expect(MIME.parameterWert("filename", in: ["filename*0*": "UTF-8'de'Rechnung%20", "filename*1*": "2026-11%E2%80%93", "filename*2": "A.pdf"])
                == "Rechnung 2026-11–A.pdf")
        #expect(MIME.parameterWert("filename", in: ["filename*": "iso-8859-1''M%FCller.txt"]) == "Müller.txt")
        #expect(MIME.parameterWert("name", in: ["name": "=?UTF-8?B?R3LDvMOfZS5wZGY=?="]) == "Grüße.pdf")
        #expect(MIME.parameterWert("filename", in: [:]) == nil)
        let teil = MIMETeil(nummer: "2", typ: "application", untertyp: "pdf", parameter: ["name": "alt.pdf"], kodierung: "base64",
                            groesse: 400, anordnung: "attachment", anordnungParameter: ["filename*": "UTF-8''neu.pdf"])
        #expect(teil.dateiname == "neu.pdf" && teil.geschaetzteGroesse == 300)
    }

    @Test("S-058 base64 und quoted-printable dekodieren, Byte für Byte")
    func dekodieren() {
        let bytes = Data((0...255).map { UInt8($0) })
        let b64 = Data(bytes.base64EncodedString(options: .lineLength76Characters).utf8)
        #expect(MIME.entpacken(b64, kodierung: "BASE64") == bytes)
        #expect(MIME.entpacken(Data("Gr=C3=BC=\r\n=C3=9Fe=3D".utf8), kodierung: "quoted-printable") == Data("Grüße=".utf8))
        #expect(MIME.entpacken(Data("a=FFb".utf8), kodierung: "quoted-printable") == Data([0x61, 0xFF, 0x62]))
        #expect(MIME.entpacken(Data("roh".utf8), kodierung: "8bit") == Data("roh".utf8))
    }

    @Test("S-058 ein Dateiname aus einer Mail landet nie außerhalb des gewählten Ordners")
    func sichererName() {
        #expect(Mailanzeige.sichererName("../../etc/passwd", ersatz: "Anhang") == "passwd")
        #expect(Mailanzeige.sichererName(".versteckt", ersatz: "Anhang") == "versteckt")
        #expect(Mailanzeige.sichererName("a:b\u{0}.pdf", ersatz: "Anhang") == "a-b.pdf")
        #expect(Mailanzeige.sichererName("  ", ersatz: "Anhang") == "Anhang")
    }
}

@Suite("S-054 bis S-058 aus der Prüfung")
struct MailPruefungTests {
    @Test("S-054 neu verbinden nur bei anderer Adresse oder anderen Servern, nicht bei Name, Signatur oder Ablage")
    func neuVerbinden() {
        let alt = Mailkonto.neu(adresse: "anna@gmail.com", anbieter: .gmail)
        var neu = alt
        neu.bezeichnung = "Privat"; neu.signatur = "Anna"; neu.absendername = "Anna M."; neu.gesendetAblegen = true
        #expect(!Mailkonto.brauchtNeueVerbindung(alt, neu))
        neu.imap.port = 994
        #expect(Mailkonto.brauchtNeueVerbindung(alt, neu))
        var smtp = alt
        smtp.smtp.host = "smtp.gmail.co"
        #expect(Mailkonto.brauchtNeueVerbindung(alt, smtp))
    }

    @Test("S-054 der E-Mail-Agent merkt sich je Postfach, bis wann er gelesen hat; nie mehr als eine Woche zurück")
    func seitJePostfach() throws {
        let jetzt = Date(timeIntervalSince1970: 1_800_000_000)
        let a = UUID(), b = UUID()
        let stand = Mailstand(seit: jetzt.addingTimeInterval(-3_600), postfaecher: [a.uuidString: jetzt.addingTimeInterval(-60)])
        #expect(stand.seit(postfach: a, jetzt: jetzt) == jetzt.addingTimeInterval(-60))
        // Ein Postfach ohne eigenen Stand (etwa nach einem Fehler) liest ab dem alten gemeinsamen Stand.
        #expect(stand.seit(postfach: b, jetzt: jetzt) == jetzt.addingTimeInterval(-3_600))
        #expect(Mailstand().seit(postfach: b, jetzt: jetzt) == jetzt.addingTimeInterval(-86_400))
        #expect(Mailstand(postfaecher: [b.uuidString: jetzt.addingTimeInterval(-30 * 86_400)]).seit(postfach: b, jetzt: jetzt)
                == jetzt.addingTimeInterval(-7 * 86_400))
        let zurueck = try JSONDecoder().decode(Mailstand.self, from: JSONEncoder().encode(stand))
        #expect(zurueck == stand)
        // Ältere gespeicherte Stände ohne „postfaecher“ lesen sich weiter.
        let alt = try JSONDecoder().decode(Mailstand.self, from: Data(#"{"vorschlaege":[]}"#.utf8))
        #expect(alt.postfaecher.isEmpty)
    }

    @Test("S-057 UIDVALIDITY aus der Antwort auf SELECT oder EXAMINE")
    func uidGueltigkeit() throws {
        let zeilen = try ["* 4 EXISTS", "* OK [UIDVALIDITY 3857529045] UIDs valid", "* OK [UIDNEXT 4392] Predicted next UID"].map { try antwort([$0]) }
        #expect(IMAP.uidGueltigkeit(zeilen) == 3_857_529_045)
        #expect(IMAP.uidGueltigkeit(try [antwort(["* 4 EXISTS"])]) == nil)
    }

    @Test("S-057 „Bilder laden“ nur über https mit Rechnernamen: keine IP-Adressen, kein lokales Netz, kein Benutzer, kein Anschluss")
    func bildAdressen() {
        let gut = ["https://bilder.example.com/a.png", "https://cdn.shop.example/x?y=1", "https://BILDER.example.com:443/a.png"]
        let schlecht = ["http://bilder.example.com/a.png", "https://127.0.0.1/a.png", "https://[::1]/a.png", "https://192.168.1.20/a.png",
                        "https://localhost/a.png", "https://drucker.local/a.png", "https://nas.home.arpa/a.png", "https://router.lan/x",
                        "https://intranet/a.png", "https://0x7f.1/a.png", "https://2130706433/a.png", "https://a:b@bilder.example.com/x",
                        "https://bilder.example.com:8443/a.png", "https://10.0.0.1.nip/a.png".replacingOccurrences(of: ".nip", with: "")]
        for s in gut { #expect(Mailanzeige.bildAdresseErlaubt(URL(string: s)!), "\(s)") }
        for s in schlecht { #expect(!Mailanzeige.bildAdresseErlaubt(URL(string: s)!), "\(s)") }
        #expect(Mailanzeige.ladbareBilder(#"<img src="https://127.0.0.1/p.gif"><img src="https://bilder.example.com/b.png">"#)
                == [URL(string: "https://bilder.example.com/b.png")!])
    }

    @MainActor
    @Test("S-057 Bilder einer Mail folgen keiner Weiterleitung und gehen nie an IP-Adressen, auch wenn freigegeben")
    func keineWeiterleitung() async throws {
        final class Netz: Transport, @unchecked Sendable {
            var ohne = 0, mit = 0
            func laden(_ url: URL) async throws -> Data { mit += 1; return Data([0x89, 0x50, 0x4E, 0x47]) }
            func ladenOhneWeiterleitung(_ url: URL) async throws -> Data { ohne += 1; throw URLError(.badServerResponse) }
        }
        let netz = Netz()
        let pforte = Internetpforte(transport: netz, erlaubnisse: [.mail: .erlaubt, .wetter: .erlaubt])
        pforte.mailBildZiele = ["bilder.example.com", "127.0.0.1"]
        await #expect(throws: InternetFehler.self) { _ = try await pforte.anfrage(URL(string: "https://bilder.example.com/umleitung")!, zweck: .mail, was: "Bild") }
        #expect(netz.ohne == 1 && netz.mit == 0)
        await #expect(throws: InternetFehler.falschesZiel("127.0.0.1")) { _ = try await pforte.anfrage(URL(string: "https://127.0.0.1/x.png")!, zweck: .mail, was: "Bild") }
        // Andere Zwecke bleiben, wie sie waren.
        _ = try await pforte.anfrage(URL(string: "https://api.open-meteo.com/v1/forecast")!, zweck: .wetter, was: "Wetter")
        #expect(netz.mit == 1 && netz.ohne == 1)
    }

    @Test("S-058 Dateinamen ohne Richtungs- und Steuerzeichen, höchstens 255 Bytes, Endung bleibt")
    func dateinamen() {
        #expect(Mailanzeige.sichererName("Rechnung\u{202E}fdp.exe", ersatz: "Anhang") == "Rechnungfdp.exe")
        #expect(Mailanzeige.sichererName("\u{2066}a\u{2069}\u{200E}b\u{200F}.pdf", ersatz: "Anhang") == "ab.pdf")
        #expect(Mailanzeige.sichererName("x\u{7F}\u{85}y.txt", ersatz: "Anhang") == "xy.txt")
        let lang = String(repeating: "ü", count: 200) + ".pdf"
        let kurz = Mailanzeige.sichererName(lang, ersatz: "Anhang")
        #expect(kurz.utf8.count <= 255 && kurz.hasSuffix(".pdf") && kurz.hasPrefix("üüü"))
        #expect(Mailanzeige.sichererName(String(repeating: "a", count: 300), ersatz: "Anhang").utf8.count == 255)
    }
}
