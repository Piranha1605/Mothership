import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-059 bis S-062 Schreiben, Entwürfe, Ordnen")
struct MailschreibenTests {
    static let konto: Mailkonto = {
        var k = Mailkonto.neu(adresse: "anna@mueller-design.de", anbieter: .ionos)
        k.signatur = "Anna Müller"
        return k
    }()

    static func kopf(von: Adresse = Adresse(name: "Kunde Becker", adresse: "becker@example.net")) -> Mailkopf {
        var k = Mailkopf(konto: konto.id, ordner: "INBOX", uid: 202, von: von,
                         an: [Adresse(name: "Anna Müller", adresse: "Anna@mueller-design.de"), Adresse(name: "Tom", adresse: "tom@example.net")],
                         kopie: [Adresse(name: "", adresse: "becker@example.net"), Adresse(name: "Lena", adresse: "lena@example.net")],
                         betreff: "AW: Logo-Entwurf", datum: Date(timeIntervalSince1970: 1_796_000_000), gelesen: true, markiert: false,
                         messageID: "logo-3@example.net", inReplyTo: "logo-2@mueller-design.de", references: ["logo-1@example.net", "logo-2@mueller-design.de"])
        k.antwortAn = []
        return k
    }

    @Test("S-059 Betreff ohne doppelte Vorsilben: AW: und WG:")
    func betreff() {
        #expect(Antwortregeln.betreff("AW: Re: aw: Logo", weiterleiten: false) == "AW: Logo")
        #expect(Antwortregeln.betreff("Logo", weiterleiten: false) == "AW: Logo")
        #expect(Antwortregeln.betreff("WG: Fwd: Logo", weiterleiten: true) == "WG: Logo")
        #expect(Antwortregeln.betreff("AW: Logo", weiterleiten: true) == "WG: AW: Logo")
    }

    @Test("S-059 Antworten, Allen antworten: Empfänger ohne mich und ohne Doppelte, Zitat, In-Reply-To und References")
    func antworten() {
        let k = Self.kopf()
        let e = Antwortregeln.antwort(auf: k, text: "Danke.\nGruß", konto: Self.konto, eigene: ["anna@mueller-design.de"], alle: false)
        #expect(e.an == "Kunde Becker <becker@example.net>" && e.kopie.isEmpty && e.betreff == "AW: Logo-Entwurf")
        #expect(e.inReplyTo == "logo-3@example.net" && e.references == ["logo-1@example.net", "logo-2@mueller-design.de", "logo-3@example.net"])
        #expect(e.text.hasPrefix("\n\n-- \nAnna Müller\n\n") && e.text.contains("schrieb Kunde Becker <becker@example.net>:\n> Danke.\n> Gruß"))
        let alle = Antwortregeln.antwort(auf: k, text: "x", konto: Self.konto, eigene: ["anna@mueller-design.de"], alle: true)
        #expect(Adressfeld.lesen(alle.kopie).gueltig.map(\.adresse) == ["tom@example.net", "lena@example.net"])
        var mitReplyTo = k
        mitReplyTo.antwortAn = [Adresse(name: "", adresse: "team@example.net")]
        #expect(Antwortregeln.antwort(auf: mitReplyTo, text: "", konto: Self.konto, eigene: [], alle: false).an == "team@example.net")
        // Ohne References: In-Reply-To, dann die Message-ID.
        var ohne = k
        ohne.references = []
        #expect(Antwortregeln.references(von: ohne) == ["logo-2@mueller-design.de", "logo-3@example.net"])
        // Meine eigene gesendete Mail: die Antwort geht an ihre Empfänger.
        let eigene = Self.kopf(von: Adresse(name: "Anna", adresse: "anna@mueller-design.de"))
        #expect(Antwortregeln.antwort(auf: eigene, text: "", konto: Self.konto, eigene: ["anna@mueller-design.de"], alle: false).an == "Tom <tom@example.net>")
    }

    @Test("S-059 Weiterleiten: ohne Empfänger, WG:, Angaben der Mail, Anhänge dabei, keine Antwort-Verweise")
    func weiterleiten() {
        let pdf = Anhangdatei(name: "Rechnung.pdf", typ: "application/pdf", daten: Data("%PDF".utf8))
        let e = Antwortregeln.weiterleiten(Self.kopf(), text: "Original", konto: Self.konto, anhaenge: [pdf])
        #expect(e.an.isEmpty && e.betreff == "WG: AW: Logo-Entwurf" && e.anhaenge == [pdf] && e.inReplyTo == nil && e.references.isEmpty)
        #expect(e.text.contains("Weitergeleitete Nachricht") && e.text.contains("Von: Kunde Becker <becker@example.net>") && e.text.hasSuffix("Original"))
    }

    @Test("S-059 Adressen prüfen: gültige, ungültige, Namen mit Komma")
    func adressen() {
        let (g, u) = Adressfeld.lesen(#"Anna <a@x.de>, b@y.de; "Müller, Jürgen" <j@z.de>, kaputt, c@d, e@f.g h"#)
        #expect(g.map(\.adresse) == ["a@x.de", "b@y.de", "j@z.de"] && g[2].name == "Müller, Jürgen")
        #expect(u == ["kaputt", "c@d", "e@f.g h"])
        #expect(!Adressfeld.istAdresse("a@b.de\r\nRCPT TO:<x@y.de>") && Adressfeld.istAdresse("anna.mueller+mail@sub.example.co.uk"))
        #expect(Adressfeld.text([Adresse(name: "Müller, Jürgen", adresse: "j@z.de"), Adresse(name: "", adresse: "b@y.de")]) == #""Müller, Jürgen" <j@z.de>, b@y.de"#)
    }

    @Test("S-059 MIME: Kopfzeilen, UTF-8, quoted-printable, base64-Anhang mit RFC 2231, keine Zeile über 998, kein Bcc beim Senden")
    func mime() {
        var e = Mailentwurf(konto: Self.konto.id, an: "Jürgen Müller <j@x.de>", kopie: "c@x.de", blindkopie: "geheim@x.de",
                            betreff: "Grüße zum Jahresende – mit einem langen Betreff, der über mehrere kodierte Wörter geht",
                            text: String(repeating: "ä", count: 600) + "\n.Punkt am Anfang\nZeile mit Leerzeichen am Ende ",
                            inReplyTo: "a@x", references: ["r1@x", "a@x"])
        e.anhaenge = [Anhangdatei(name: "Grüße.pdf", typ: "application/pdf", daten: Data((0..<3000).map { UInt8($0 % 256) }))]
        let d = Mailbau.nachricht(e, von: Adresse(name: "Anna Müller", adresse: "anna@mueller-design.de"),
                                  datum: Date(timeIntervalSince1970: 1_796_000_000), messageID: "m1@mueller-design.de", mitBlindkopie: false,
                                  zeitzone: TimeZone(identifier: "Europe/Berlin")!)
        let s = String(decoding: d, as: UTF8.self)
        let zeilen = s.components(separatedBy: "\r\n")
        #expect(zeilen.allSatisfy { $0.utf8.count <= 998 } && zeilen.filter { !$0.hasPrefix(" ") }.allSatisfy { $0.utf8.count <= 998 })
        #expect(!s.contains("\n\n") && !s.replacingOccurrences(of: "\r\n", with: "").contains("\n"))
        #expect(s.contains("From: =?UTF-8?B?") && s.contains("<anna@mueller-design.de>") && s.contains("Date: Mon, 30 Nov 2026 01:53:20 +0100\r\n"))
        #expect(s.contains("Message-ID: <m1@mueller-design.de>\r\n") && s.contains("In-Reply-To: <a@x>\r\n") && s.contains("References: <r1@x> <a@x>"))
        #expect(!s.contains("geheim@x.de") && !s.contains("Bcc:"))
        #expect(s.contains("filename*=UTF-8''Gr%C3%BC%C3%9Fe.pdf") && s.contains("filename=\"Grusse.pdf\""))
        #expect(s.contains("multipart/mixed") && s.contains("multipart/alternative") && s.contains("text/html; charset=utf-8"))
        let k = MIME.kopf(d)
        #expect(MIME.wort(k["subject"] ?? "") == e.betreff && MIME.adressen(k["from"] ?? "").first?.name == "Anna Müller")
        #expect(Mailbau.wort(e.betreff).components(separatedBy: "\r\n ").allSatisfy { $0.count <= 75 })
        // Zurück gelesen (wie ein Entwurf): derselbe Text, derselbe Anhang.
        let zurueck = Mailbau.entwurf(aus: d, konto: Self.konto.id)
        #expect(zurueck.text == e.text && zurueck.betreff == e.betreff && zurueck.anhaenge.map(\.daten) == e.anhaenge.map(\.daten)
                && zurueck.anhaenge.first?.name == "Grüße.pdf" && zurueck.references == ["r1@x", "a@x"] && zurueck.inReplyTo == "a@x")
    }

    @Test("S-060 ein Entwurf als Nachricht (mit Blindkopie) und zurück, ohne Anhang auch")
    func entwurf() {
        let e = Mailentwurf(konto: Self.konto.id, an: "a@x.de, Tom <t@x.de>", kopie: "", blindkopie: "b@x.de", betreff: "Plan", text: "Zeile 1\n\nZeile 3")
        let d = Mailbau.nachricht(e, von: Adresse(name: "", adresse: "anna@mueller-design.de"), datum: .now, messageID: "d@x", mitBlindkopie: true)
        let z = Mailbau.entwurf(aus: d, konto: e.konto)
        #expect(z.text == e.text && z.betreff == "Plan" && Adressfeld.lesen(z.an).gueltig.map(\.adresse) == ["a@x.de", "t@x.de"]
                && z.blindkopie == "b@x.de" && z.anhaenge.isEmpty && z.art == .neu)
    }

    @Test("S-059 SMTP: alle Empfänger einmal, Punkte am Zeilenanfang verdoppelt, AUTH PLAIN")
    func smtp() {
        let e = Mailentwurf(konto: Self.konto.id, an: "a@x.de, A@x.de", kopie: "c@x.de", blindkopie: "b@x.de, c@x.de")
        #expect(SMTP.empfaenger(e) == ["a@x.de", "c@x.de", "b@x.de"])
        #expect(SMTP.punktgesichert(Data(".a\r\nb\r\n..c".utf8)) == Data("..a\r\nb\r\n...c\r\n".utf8))
        #expect(SMTP.plain("a@x.de", "pw") == Data("\0a@x.de\0pw".utf8).base64EncodedString())
    }

    static let gmailOrdner = [
        Mailordner(pfad: "INBOX", rolle: .eingang), Mailordner(pfad: "[Gmail]/Alle Nachrichten", rolle: .alle),
        Mailordner(pfad: "[Gmail]/Papierkorb", rolle: .papierkorb), Mailordner(pfad: "Rechnungen"),
    ]
    static let ionosOrdner = [
        Mailordner(pfad: "INBOX", rolle: .eingang), Mailordner(pfad: "Archiv", rolle: .archiv), Mailordner(pfad: "Papierkorb", rolle: .papierkorb),
        Mailordner(pfad: "Rechnungen/2026"),
    ]

    @Test("S-061 Plan je Server: MOVE, COPY+\\Deleted+UID EXPUNGE mit UIDPLUS, sonst nichts")
    func planOhneGmail() throws {
        let move = try Ordnen.plan(.archivieren, quelle: "INBOX", uids: [3, 4, 5], ordner: Self.ionosOrdner, faehigkeiten: ["MOVE", "UIDPLUS"]).get()
        #expect(move.befehle == [#"UID MOVE 3:5 "Archiv""#] && move.ziel == "Archiv" && move.weg == .verschieben)
        let kopie = try Ordnen.plan(.loeschen, quelle: "INBOX", uids: [7], ordner: Self.ionosOrdner, faehigkeiten: ["UIDPLUS"]).get()
        #expect(kopie.befehle == [#"UID COPY 7 "Papierkorb""#, #"UID STORE 7 +FLAGS.SILENT (\Deleted)"#, "UID EXPUNGE 7"])
        #expect(Ordnen.plan(.loeschen, quelle: "INBOX", uids: [7], ordner: Self.ionosOrdner, faehigkeiten: []) == .failure(.unsicher))
        #expect(Ordnen.plan(.archivieren, quelle: "Archiv", uids: [7], ordner: Self.ionosOrdner, faehigkeiten: ["MOVE"]) == .failure(.gleicherOrdner))
        #expect(Ordnen.plan(.archivieren, quelle: "INBOX", uids: [7], ordner: [Mailordner(pfad: "INBOX", rolle: .eingang)], faehigkeiten: ["MOVE"]) == .failure(.keinArchiv))
        #expect(Ordnen.plan(.verschieben(ziel: "Gibts nicht"), quelle: "INBOX", uids: [7], ordner: Self.ionosOrdner, faehigkeiten: ["MOVE"]) == .failure(.unbekannterOrdner))
        // ⌘Z: aus dem Ziel zurück in die Quelle, mit den neuen UIDs.
        let zurueck = try Ordnen.zurueck(move, uids: [41, 42, 43], ordner: Self.ionosOrdner, faehigkeiten: ["MOVE"]).get()
        #expect(zurueck.befehle == [#"UID MOVE 41:43 "INBOX""#] && zurueck.quelle == "Archiv")
    }

    @Test("S-061 Gmail: Archivieren nimmt \\Inbox weg, Löschen kopiert in den Papierkorb, nie \\Deleted; ⌘Z über Labels")
    func planGmail() throws {
        let f: Set<String> = ["X-GM-EXT-1", "IMAP4REV1"]
        let archiv = try Ordnen.plan(.archivieren, quelle: "INBOX", uids: [101], ordner: Self.gmailOrdner, faehigkeiten: f).get()
        #expect(archiv.befehle == [#"UID STORE 101 -X-GM-LABELS (\Inbox)"#] && archiv.ziel == "[Gmail]/Alle Nachrichten")
        let loeschen = try Ordnen.plan(.loeschen, quelle: "Rechnungen", uids: [108], ordner: Self.gmailOrdner, faehigkeiten: f).get()
        #expect(loeschen.befehle == [#"UID COPY 108 "[Gmail]/Papierkorb""#] && loeschen.weg == .labels(weg: [#""Rechnungen""#], dazu: [#"\Trash"#]))
        let schieben = try Ordnen.plan(.verschieben(ziel: "Rechnungen"), quelle: "INBOX", uids: [107], ordner: Self.gmailOrdner, faehigkeiten: f).get()
        #expect(schieben.befehle == [#"UID COPY 107 "Rechnungen""#, #"UID STORE 107 -X-GM-LABELS (\Inbox)"#])
        #expect(!(archiv.befehle + loeschen.befehle + schieben.befehle).contains { $0.contains("Deleted") || $0.contains("EXPUNGE") })
        let zurueck = try Ordnen.zurueck(loeschen, uids: [108], ordner: Self.gmailOrdner, faehigkeiten: f).get()
        #expect(zurueck.befehle == [#"UID STORE 108 +X-GM-LABELS ("Rechnungen")"#, #"UID STORE 108 -X-GM-LABELS (\Trash)"#] && zurueck.quelle == "[Gmail]/Papierkorb")
        #expect(try Ordnen.zurueck(archiv, uids: [101], ordner: Self.gmailOrdner, faehigkeiten: f).get().befehle == [#"UID STORE 101 +X-GM-LABELS (\Inbox)"#])
        #expect(Ordnen.plan(.archivieren, quelle: "[Gmail]/Alle Nachrichten", uids: [1], ordner: Self.gmailOrdner, faehigkeiten: f) == .failure(.schonArchiviert))
        #expect(Ordnen.suche(messageID: "a@x") == #"UID SEARCH HEADER Message-ID "<a@x>""#)
        #expect(Ordnen.suche(gmailID: "1784000000000000101") == "UID SEARCH X-GM-MSGID 1784000000000000101")
        #expect(Ordnen.suche(gmailID: "1 OR ALL") == nil)
        #expect(Ordnen.entwurfEntfernen(uid: 5, ordner: Self.gmailOrdner, faehigkeiten: f) == [#"UID COPY 5 "[Gmail]/Papierkorb""#])
        #expect(Ordnen.entwurfEntfernen(uid: 5, ordner: Self.ionosOrdner, faehigkeiten: ["MOVE", "UIDPLUS"])
                == [#"UID STORE 5 +FLAGS.SILENT (\Deleted)"#, "UID EXPUNGE 5"])
        #expect(Ordnen.entwurfEntfernen(uid: 5, ordner: Self.ionosOrdner, faehigkeiten: []) == nil)
    }

    @Test("S-061 Rückgängig-Ziel aus COPYUID und APPENDUID; S-062 neue UIDs aus UIDNEXT")
    func uids() {
        #expect(IMAP.kopieUIDs(["* OK [COPYUID 7 3:5,9 41:44] moved"]) == [3: 41, 4: 42, 5: 43, 9: 44])
        #expect(IMAP.kopieUIDs(["T4 OK [COPYUID 7 3 9] done"]) == [3: 9] && IMAP.kopieUIDs(["T4 OK done"]).isEmpty)
        #expect(IMAP.anhaengeUID("T5 OK [APPENDUID 7 312] APPEND fertig") == 312)
        #expect(Eingangswache.neue(bekannt: nil, jetzt: 210) == nil && Eingangswache.neue(bekannt: 206, jetzt: 206) == nil)
        #expect(Eingangswache.neue(bekannt: 206, jetzt: 209) == 206...208)
    }

    @Test("S-059 Message-IDs bleiben in ihrer Schreibweise (In-Reply-To, References); verglichen wird ohne Groß/klein")
    func messageIDSchreibweise() {
        #expect(Mailliste.ids("<AbC.123@Example.NET> <x@y>") == ["AbC.123@Example.NET", "x@y"])
        var k = Self.kopf()
        k.messageID = "Logo-3@Example.net"
        k.references = ["logo-1@example.net", "LOGO-3@example.NET"]
        let e = Antwortregeln.antwort(auf: k, text: "", konto: Self.konto, eigene: [], alle: false)
        #expect(e.inReplyTo == "Logo-3@Example.net" && e.references == ["logo-1@example.net", "LOGO-3@example.NET"])
        // Unterhaltungen finden einander trotzdem.
        let a = Mailkopf(konto: Self.konto.id, ordner: "INBOX", uid: 1, von: Adresse(name: "", adresse: "a@x"), betreff: "x", datum: nil,
                         gelesen: true, markiert: false, messageID: "Erste@X")
        let b = Mailkopf(konto: Self.konto.id, ordner: "INBOX", uid: 2, von: Adresse(name: "", adresse: "a@x"), betreff: "y", datum: nil,
                         gelesen: true, markiert: false, messageID: "zweite@x", inReplyTo: "erste@x")
        #expect(Mailliste.unterhaltungen([a, b]).count == 1)
        // Der Entwurf behält die Schreibweise.
        let d = Mailbau.nachricht(Mailentwurf(konto: Self.konto.id, an: "a@x.de", inReplyTo: "AbC@X", references: ["AbC@X"]),
                                  von: Adresse(name: "", adresse: "anna@mueller-design.de"), datum: .now, messageID: "m@x", mitBlindkopie: true)
        let z = Mailbau.entwurf(aus: d, konto: Self.konto.id)
        #expect(z.inReplyTo == "AbC@X" && z.references == ["AbC@X"])
    }

    @Test("S-060 ein Name mit Komma und Umlaut übersteht den Entwurf hin und zurück")
    func nameMitKomma() {
        let e = Mailentwurf(konto: Self.konto.id, an: #""Müller, Jürgen" <j@x.de>, Tom <t@x.de>"#, kopie: #""Weber, Tom" <w@x.de>"#,
                            blindkopie: #""Schäfer, Ö" <s@x.de>"#)
        let d = Mailbau.nachricht(e, von: Adresse(name: "", adresse: "anna@mueller-design.de"), datum: .now, messageID: "m@x", mitBlindkopie: true)
        let z = Mailbau.entwurf(aus: d, konto: Self.konto.id)
        #expect(Adressfeld.lesen(z.an).gueltig == [Adresse(name: "Müller, Jürgen", adresse: "j@x.de"), Adresse(name: "Tom", adresse: "t@x.de")])
        #expect(Adressfeld.lesen(z.kopie).gueltig == [Adresse(name: "Weber, Tom", adresse: "w@x.de")])
        #expect(Adressfeld.lesen(z.blindkopie).gueltig == [Adresse(name: "Schäfer, Ö", adresse: "s@x.de")] && Adressfeld.lesen(z.an).ungueltig.isEmpty)
    }

    @Test("S-061 Gmail: Archivieren nur aus dem Eingang (\\Inbox weg); in Gesendet, Entwürfen und eigenen Labels: schon archiviert")
    func gmailArchivNurEingang() {
        let f: Set<String> = ["X-GM-EXT-1"]
        let ordner = Self.gmailOrdner + [Mailordner(pfad: "[Gmail]/Gesendet", rolle: .gesendet)]
        for quelle in ["Rechnungen", "[Gmail]/Gesendet", "[Gmail]/Papierkorb"] {
            #expect(Ordnen.plan(.archivieren, quelle: quelle, uids: [1], ordner: ordner, faehigkeiten: f) == .failure(.schonArchiviert))
        }
        #expect(IMAP.kopieGueltigkeit(["T4 OK [COPYUID 38505 3 9] done"]) == 38_505 && IMAP.kopieGueltigkeit(["T4 OK"]) == nil)
    }
}
