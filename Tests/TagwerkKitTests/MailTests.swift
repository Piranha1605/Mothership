import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-032 E-Mails abrufen")
struct MailTests {
    let kal = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)

    static let kopf = "From: =?ISO-8859-1?Q?J=FCrgen_M=FCller?= <j@example.com>\r\nSubject: =?UTF-8?Q?Angebot_f=C3=BCr?=\r\n =?UTF-8?Q?_2027?=\r\nDate: Sat, 28 Nov 2026 09:12:00 +0100\r\nContent-Type: multipart/alternative; boundary=\"b1\"\r\n\r\n"
    static let text = "--b1\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Transfer-Encoding: quoted-printable\r\n\r\nHallo Anna,=0D=0Abitte schick mir bis Freitag das Angebot f=C3=BCr 2027.\r\n--b1\r\nContent-Type: text/html; charset=utf-8\r\n\r\n<p>Hallo</p>\r\n--b1--\r\n"

    @Test("S-032 Kopfzeilen mit Umlauten werden lesbar, auch über mehrere Zeilen")
    func kopf() {
        let k = MIME.kopf(Data(Self.kopf.utf8))
        #expect(MIME.wort(k["from"] ?? "") == "Jürgen Müller <j@example.com>")
        #expect(MIME.wort(k["subject"] ?? "") == "Angebot für 2027")
        #expect(MIME.absender(k["from"] ?? "") == "Jürgen Müller")
        #expect(MIME.wort("=?utf-8?B?R3LDvMOfZQ==?=") == "Grüße")
    }

    @Test("S-032 Aus einer Mail mit Text und HTML nimmt Mothership den Text; HTML allein wird zu Text")
    func koerper() {
        let k = MIME.kopf(Data(Self.kopf.utf8))
        #expect(MIME.text(kopf: k, koerper: Data(Self.text.utf8)) == "Hallo Anna,\r\nbitte schick mir bis Freitag das Angebot für 2027.")
        let html = MIME.text(kopf: ["content-type": "text/html; charset=iso-8859-1"],
                             koerper: Data("<html><style>p{}</style><p>Gr&uuml;&szlig;e,<br>Tom &amp; Ina</p></html>".utf8))
        #expect(html == "Grüße,\nTom & Ina")
        let b64 = MIME.text(kopf: ["content-type": "text/plain; charset=utf-8", "content-transfer-encoding": "base64"],
                            koerper: Data("SGFsbG8gV2VsdA==".utf8))
        #expect(b64 == "Hallo Welt")
        // Abgeschnittene Mail (Mothership holt höchstens 20 000 Zeichen): was da ist, wird gelesen.
        let halb = String(Self.text.prefix(120))
        #expect(MIME.text(kopf: k, koerper: Data(halb.utf8)).hasPrefix("Hallo Anna,"))
    }

    @Test("S-032 Antworten des Postfachs werden mit eingebetteten Daten richtig zerlegt")
    func imap() throws {
        let h = Data(Self.kopf.utf8), t = Data(Self.text.utf8)
        var puffer = Data("* 12 FETCH (UID 345 INTERNALDATE \"28-Nov-2026 09:12:00 +0100\" BODY[HEADER] {\(h.count)}\r\n".utf8)
        puffer += h
        puffer += Data(" BODY[TEXT]<0> {\(t.count)}\r\n".utf8) + t + Data(")\r\nA4 OK FETCH fertig\r\n".utf8)
        let erste = try #require(IMAP.antwort(puffer))
        let mail = try #require(IMAP.mail(erste, kalender: kal))
        #expect(mail.uid == 345 && mail.betreff == "Angebot für 2027" && mail.absender == "Jürgen Müller")
        #expect(mail.text.contains("bis Freitag das Angebot"))
        #expect(mail.datum == kal.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 9, minute: 12)))
        let rest = puffer.dropFirst(erste.laenge)
        let zweite = try #require(IMAP.antwort(Data(rest)))
        #expect(IMAP.status(zweite.zeile, tag: "A4") == .ok)
        // Unvollständig: erst lesen, wenn die eingebetteten Daten ganz da sind.
        #expect(IMAP.antwort(puffer.prefix(200)) == nil)
        #expect(IMAP.uids("* SEARCH 340 345 1002") == [340, 345, 1002])
        #expect(IMAP.uids("* SEARCH") == [])
    }

    @Test("S-032 Anmeldedaten werden sicher in Anführungszeichen gesetzt; Zeilenumbrüche gibt es nicht")
    func zitat() {
        #expect(IMAP.zitat(#"ab"c\d"#) == #""ab\"c\\d""#)
        #expect(IMAP.zitat("a\r\nb") == nil)
        #expect(IMAP.status("A1 NO [AUTHENTICATIONFAILED] Invalid credentials", tag: "A1") == .nein("[AUTHENTICATIONFAILED] Invalid credentials"))
    }

    @Test("S-032 Zur Adresse findet Mothership den Server; Gmail-App-Passwörter dürfen Leerzeichen haben")
    func postfach() {
        #expect(Postfach.vorschlag(fuer: "anna@gmail.com").server == "imap.gmail.com")
        #expect(Postfach.vorschlag(fuer: "Anna@GoogleMail.com").server == "imap.gmail.com")
        #expect(Postfach.vorschlag(fuer: "anna@icloud.com").server == "imap.mail.me.com")
        #expect(Postfach.vorschlag(fuer: "anna@gmx.de").server == "imap.gmx.net")
        #expect(Postfach.vorschlag(fuer: "anna@web.de").server == "imap.web.de")
        #expect(Postfach.vorschlag(fuer: "anna@firma.de").server == "imap.firma.de")
        #expect(Postfach.vorschlag(fuer: "keine-adresse").server == "")
        #expect(Postfach.vorschlag(fuer: "anna@gmail.com").passwort("abcd efgh ijkl mnop") == "abcdefghijklmnop")
        #expect(Postfach.vorschlag(fuer: "anna@firma.de").passwort("mit leer") == "mit leer")
        #expect(Postfach.pruefen(Postfach(adresse: "anna@gmail.com", server: "imap.gmail.com")) == nil)
        #expect(Postfach.pruefen(Postfach(adresse: "anna", server: "imap.gmail.com")) == .adresse)
        #expect(Postfach.pruefen(Postfach(adresse: "anna@x.de", server: "x y")) == .server)
    }

    @Test("S-032 Ohne KI zählt der Agent die neuen Mails mit Absender und Betreff auf")
    func ohneKI() {
        let mails = [Mail(uid: 1, absender: "Jürgen Müller", betreff: "Angebot für 2027", datum: nil, text: "x"),
                     Mail(uid: 2, absender: "Ina", betreff: "", datum: nil, text: "y")]
        let satz = Mailaufgaben.ohneKI(mails)
        #expect(satz.contains("2 neue E-Mails") && satz.contains("Jürgen Müller: Angebot für 2027") && satz.contains("Ina: (ohne Betreff)"))
        #expect(Mailaufgaben.ohneKI([]) == "Keine neuen E-Mails.")
        let fuerKI = Mailaufgaben.fuerKI(mails)
        #expect(fuerKI.contains("Von: Jürgen Müller") && fuerKI.contains("Betreff: Angebot für 2027"))
    }

    @Test("S-032 Ein Teil in ISO-8859-1 behält seine Umlaute; Passwörter mit Umlauten sendet Mothership nicht")
    func zeichensatz() {
        var koerper = Data("--x\r\nContent-Type: text/plain; charset=iso-8859-1\r\nContent-Transfer-Encoding: 8bit\r\n\r\n".utf8)
        koerper += Data([0x47, 0x72, 0xFC, 0xDF, 0x65]) + Data("\r\n--x--\r\n".utf8)
        #expect(MIME.text(kopf: ["content-type": "multipart/mixed; boundary=x"], koerper: koerper) == "Grüße")
        #expect(IMAP.zitat("pässwort") == nil)
    }

    @Test("S-032 Wartende Vorschläge bleiben über einen Neustart; gleiche kommen nicht doppelt")
    func stand() throws {
        let a = Aufgabe(titel: "Angebot schicken", dringlichkeit: .hoch)
        let zusammen = Mailaufgaben.zusammenfuehren([a], [Aufgabe(titel: "angebot SCHICKEN"), Aufgabe(titel: "Rechnung zahlen")])
        #expect(zusammen.map(\.titel) == ["Angebot schicken", "Rechnung zahlen"])
        let stand = Mailstand(seit: Date(timeIntervalSince1970: 1_000), vorschlaege: zusammen.map(Mailstand.Vorschlag.init))
        let wieder = try JSONDecoder().decode(Mailstand.self, from: JSONEncoder().encode(stand))
        #expect(wieder == stand && wieder.vorschlaege.first?.aufgabe.dringlichkeit == .hoch)
        #expect(try JSONDecoder().decode(Mailstand.self, from: Data("{}".utf8)) == Mailstand())
        #expect(Mailaufgaben.ohneKI([Mail(uid: 1, absender: "A", betreff: "B", datum: nil, text: "")], ausgelassen: 3).contains("3 ältere Mails"))
    }
}
