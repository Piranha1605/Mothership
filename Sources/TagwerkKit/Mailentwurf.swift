import Foundation

// S-059, S-060: eine Mail schreiben. Antworten, Allen antworten, Weiterleiten (Empfänger, Betreff, Zitat, Kopfzeilen nach
// RFC 5322 §3.6.4), die Nachricht als MIME (UTF-8, quoted-printable, base64 für Anhänge, RFC 2047/2231, Zeilen ≤ 998)
// und zurück (Entwürfe). Was gesendet wird, entscheidet die Person mit „Senden“; hier liegen nur die Regeln.

/// Eine Datei im Anhang einer neuen Mail.
public struct Anhangdatei: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var typ: String
    public var daten: Data
    public init(id: UUID = UUID(), name: String, typ: String, daten: Data) { self.id = id; self.name = name; self.typ = typ; self.daten = daten }
}

/// Was im Schreibfenster steht.
public struct Mailentwurf: Codable, Sendable, Equatable {
    public enum Art: String, Codable, Sendable { case neu, antwort, allenAntworten, weiterleiten }
    public var konto: UUID
    public var art: Art
    public var an: String
    public var kopie: String
    public var blindkopie: String
    public var betreff: String
    public var text: String
    public var anhaenge: [Anhangdatei]
    public var inReplyTo: String?
    public var references: [String]

    public init(konto: UUID, art: Art = .neu, an: String = "", kopie: String = "", blindkopie: String = "", betreff: String = "",
                text: String = "", anhaenge: [Anhangdatei] = [], inReplyTo: String? = nil, references: [String] = []) {
        self.konto = konto; self.art = art; self.an = an; self.kopie = kopie; self.blindkopie = blindkopie; self.betreff = betreff
        self.text = text; self.anhaenge = anhaenge; self.inReplyTo = inReplyTo; self.references = references
    }

    /// Ist noch nichts eingegeben (außer Signatur und Zitat, die Mothership selbst einsetzt)?
    public func istLeer(gegenueber anfang: Mailentwurf) -> Bool { self == anfang }
}

/// Adressen in den Feldern An, Kopie, Blindkopie: lesen und prüfen.
public enum Adressfeld {
    /// „Anna <a@x.de>, b@y.de; "Müller, Jürgen" <j@z.de>“ → gültige Adressen und was keine Adresse ist.
    public static func lesen(_ feld: String) -> (gueltig: [Adresse], ungueltig: [String]) {
        var gueltig: [Adresse] = [], ungueltig: [String] = []
        var stueck = ""
        var inZitat = false, inKlammer = false
        func fertig() {
            let s = stueck.trimmingCharacters(in: .whitespacesAndNewlines)
            stueck = ""
            guard !s.isEmpty else { return }
            if let auf = s.lastIndex(of: "<"), let zu = s[auf...].firstIndex(of: ">") {
                let adresse = s[s.index(after: auf)..<zu].trimmingCharacters(in: .whitespaces)
                let name = s[..<auf].trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"")))
                if istAdresse(adresse) { gueltig.append(Adresse(name: name, adresse: adresse)) } else { ungueltig.append(s) }
            } else if istAdresse(s) {
                gueltig.append(Adresse(name: "", adresse: s))
            } else {
                ungueltig.append(s)
            }
        }
        for c in feld {
            if c == "\"" { inZitat.toggle() }
            if c == "<", !inZitat { inKlammer = true }
            if c == ">", !inZitat { inKlammer = false }
            if (c == "," || c == ";" || c == "\n"), !inZitat, !inKlammer { fertig(); continue }
            stueck.append(c)
        }
        fertig()
        return (gueltig, ungueltig)
    }

    /// Eine Adresse, wie sie in RCPT TO darf: ein @, kein Leerraum, keine Steuerzeichen, eine Domain mit Punkt.
    public static func istAdresse(_ s: String) -> Bool {
        let teile = s.split(separator: "@", omittingEmptySubsequences: false)
        guard teile.count == 2, !teile[0].isEmpty, teile[0].count <= 64, s.count <= 254 else { return false }
        let verboten = CharacterSet.whitespacesAndNewlines.union(.controlCharacters).union(CharacterSet(charactersIn: "<>()[],;:\"\\"))
        guard s.unicodeScalars.allSatisfy({ !verboten.contains($0) }) else { return false }
        let domain = teile[1].split(separator: ".", omittingEmptySubsequences: false)
        return domain.count >= 2 && domain.allSatisfy { !$0.isEmpty && !$0.hasPrefix("-") && !$0.hasSuffix("-") } && (domain.last?.count ?? 0) >= 2
    }

    /// „Anna <a@x.de>, b@y.de“ für ein Feld.
    public static func text(_ adressen: [Adresse]) -> String {
        adressen.map { $0.name.isEmpty ? $0.adresse : "\($0.name.contains(",") ? "\"\($0.name)\"" : $0.name) <\($0.adresse)>" }
            .joined(separator: ", ")
    }
}

/// Antworten, Allen antworten, Weiterleiten.
public enum Antwortregeln {
    /// „AW: “ und „WG: “ (deutsch, wie Apple Mail auf Deutsch), „Re: “ und „Fwd: “ auf Englisch.
    public static var antwortPraefix: String { String(localized: "AW: ") }
    public static var weiterPraefix: String { String(localized: "WG: ") }

    static let antwortMuster = #"^(?:re|aw|antw|sv|vs)(?:\[\d+\])?\s*:\s*"#
    static let weiterMuster = #"^(?:fw|fwd|wg|tr)(?:\[\d+\])?\s*:\s*"#

    /// Der Betreff einer Antwort oder Weiterleitung, ohne Vorsilben zu doppeln: „AW: AW: Re: x“ wird „AW: x“.
    public static func betreff(_ original: String, weiterleiten: Bool) -> String {
        var s = original.trimmingCharacters(in: .whitespaces)
        let muster = weiterleiten ? weiterMuster : antwortMuster
        while let r = s.range(of: muster, options: [.regularExpression, .caseInsensitive]) {
            s.removeSubrange(r)
            s = s.trimmingCharacters(in: .whitespaces)
        }
        return (weiterleiten ? weiterPraefix : antwortPraefix) + s
    }

    /// „Am 1. Dez. 2026 um 14:03 schrieb Jürgen Müller <j@x.de>:“ und jede Zeile mit „> “.
    public static func zitat(_ text: String, von: Adresse, datum: Date?) -> String {
        let wann = datum.map { $0.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Textsprache.locale)) } ?? ""
        let kopf = wann.isEmpty ? String(localized: "\(von.voll) schrieb:") : String(localized: "Am \(wann) schrieb \(von.voll):")
        let zeilen = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.isEmpty ? ">" : ($0.hasPrefix(">") ? ">" + $0 : "> " + $0) }
        return kopf + "\n" + zeilen.joined(separator: "\n")
    }

    /// Text mit Signatur (abgetrennt mit „-- “, RFC 3676 §4.3) und, wenn es eins gibt, dem Zitat darunter.
    public static func text(signatur: String, darunter: String?) -> String {
        var t = "\n\n"
        if !signatur.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { t += "-- \n" + signatur + "\n\n" }
        if let darunter { t += darunter }
        return t
    }

    /// References der Antwort: die References der Mail (sonst ihr In-Reply-To), dann ihre Message-ID (RFC 5322 §3.6.4).
    public static func references(von k: Mailkopf) -> [String] {
        var r = k.references.isEmpty ? [k.inReplyTo].compactMap { $0 } : k.references
        if let id = k.messageID, !r.contains(where: { $0.caseInsensitiveCompare(id) == .orderedSame }) { r.append(id) }
        return r
    }

    /// Antworten an Reply-To, sonst an den Absender; war die Mail von mir selbst, an ihre Empfänger. Allen antworten: dazu
    /// alle anderen Empfänger in Kopie, ohne eigene Adressen und ohne Doppelte (groß/klein egal).
    public static func antwort(auf k: Mailkopf, text original: String, konto: Mailkonto, eigene: Set<String>, alle: Bool) -> Mailentwurf {
        let mein = Set(eigene.map { $0.lowercased() })
        func istMein(_ a: Adresse) -> Bool { mein.contains(a.adresse.lowercased()) }
        var an: [Adresse] = !k.antwortAn.isEmpty ? k.antwortAn : (istMein(k.von) ? k.an : [k.von])
        an = eindeutig(an.filter { !istMein($0) || an.count == 1 })
        var kopie: [Adresse] = []
        if alle {
            let schon = Set(an.map { $0.adresse.lowercased() })
            kopie = eindeutig((k.an + k.kopie + (istMein(k.von) ? [] : [k.von])).filter { !istMein($0) && !schon.contains($0.adresse.lowercased()) })
        }
        return Mailentwurf(konto: konto.id, art: alle ? .allenAntworten : .antwort, an: Adressfeld.text(an), kopie: Adressfeld.text(kopie),
                           betreff: betreff(k.betreff, weiterleiten: false),
                           text: text(signatur: konto.signatur, darunter: zitat(original, von: k.von, datum: k.datum)),
                           inReplyTo: k.messageID, references: references(von: k))
    }

    /// Weiterleiten: ohne Empfänger, „WG: “, die Angaben der Mail über ihrem Text, ihre Anhänge dabei.
    public static func weiterleiten(_ k: Mailkopf, text original: String, konto: Mailkonto, anhaenge: [Anhangdatei]) -> Mailentwurf {
        var kopf = String(localized: "---------- Weitergeleitete Nachricht ----------") + "\n"
        kopf += String(localized: "Von: \(k.von.voll)") + "\n"
        if let d = k.datum { kopf += String(localized: "Datum: \(d.formatted(Date.FormatStyle(date: .long, time: .shortened, locale: Textsprache.locale)))") + "\n" }
        kopf += String(localized: "Betreff: \(k.betreff)") + "\n"
        if !k.an.isEmpty { kopf += String(localized: "An: \(k.an.map(\.voll).joined(separator: ", "))") + "\n" }
        return Mailentwurf(konto: konto.id, art: .weiterleiten, betreff: betreff(k.betreff, weiterleiten: true),
                           text: text(signatur: konto.signatur, darunter: kopf + "\n" + original), anhaenge: anhaenge,
                           inReplyTo: nil, references: [])
    }

    static func eindeutig(_ a: [Adresse]) -> [Adresse] {
        var gesehen: Set<String> = []
        return a.filter { gesehen.insert($0.adresse.lowercased()).inserted }
    }
}

/// Die Nachricht als MIME und zurück.
public enum Mailbau {
    /// Wie groß die Nachricht nach dem Kodieren höchstens sein darf (SMTP SIZE nach docs/research/email.md).
    public static func grenze(_ anbieter: Mailanbieter) -> Int {
        switch anbieter {
        case .gmail: 35_882_577
        case .ionos: 70_000_000
        case .eigener: 25_000_000
        }
    }

    /// `<UUID@domain>` (RFC 5322 §3.6.4), mit der Domain des Absenders.
    public static func messageID(adresse: String, uuid: UUID = UUID()) -> String {
        "\(uuid.uuidString.lowercased())@\(Mailkonto.domain(adresse) ?? "mothership.local")"
    }

    /// „Mon, 01 Dec 2026 14:03:00 +0100“ (RFC 5322 §3.3).
    public static func datum(_ d: Date, zeitzone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zeitzone
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return f.string(from: d)
    }

    /// Die ganze Nachricht. `mitBlindkopie`: nur für Entwürfe (beim Senden steht Bcc nie in der Nachricht, RFC 5322 §3.6.3).
    public static func nachricht(_ e: Mailentwurf, von: Adresse, datum: Date, messageID: String, mitBlindkopie: Bool,
                                 zeitzone: TimeZone = .current, grenzen: (String, String, String)? = nil) -> Data {
        let g = grenzen ?? ("Mothership-m-" + UUID().uuidString, "Mothership-a-" + UUID().uuidString, "")
        var kopf = ""
        kopf += zeile("From", adresse(von))
        let an = Adressfeld.lesen(e.an).gueltig, kopie = Adressfeld.lesen(e.kopie).gueltig, bcc = Adressfeld.lesen(e.blindkopie).gueltig
        if !an.isEmpty { kopf += liste("To", an.map(adresse)) }
        if !kopie.isEmpty { kopf += liste("Cc", kopie.map(adresse)) }
        if mitBlindkopie, !bcc.isEmpty { kopf += liste("Bcc", bcc.map(adresse)) }
        kopf += zeile("Subject", wort(e.betreff))
        kopf += zeile("Date", Self.datum(datum, zeitzone: zeitzone))
        kopf += zeile("Message-ID", "<\(messageID)>")
        if let r = e.inReplyTo { kopf += zeile("In-Reply-To", "<\(r)>") }
        if !e.references.isEmpty { kopf += liste("References", e.references.map { "<\($0)>" }, trenner: " ") }
        kopf += "MIME-Version: 1.0\r\n"
        let text = e.text.replacingOccurrences(of: "\r\n", with: "\n")
        let textTeil = "Content-Type: text/plain; charset=utf-8\r\nContent-Transfer-Encoding: quoted-printable\r\n\r\n" + qp(text)
        let htmlTeil = "Content-Type: text/html; charset=utf-8\r\nContent-Transfer-Encoding: quoted-printable\r\n\r\n" + qp(html(text))
        let alternative = "Content-Type: multipart/alternative; boundary=\"\(g.1)\"\r\n\r\n"
            + "--\(g.1)\r\n" + textTeil + "\r\n--\(g.1)\r\n" + htmlTeil + "\r\n--\(g.1)--\r\n"
        guard !e.anhaenge.isEmpty else { return Data((kopf + alternative).utf8) }
        var d = Data((kopf + "Content-Type: multipart/mixed; boundary=\"\(g.0)\"\r\n\r\n--\(g.0)\r\n" + alternative).utf8)
        for a in e.anhaenge {
            // Dateinamen vom Mac sind oft zerlegt (NFD, „u“ + „¨“); in der Mail steht die übliche Form (NFC).
            let name = Mailanzeige.sichererName(a.name.precomposedStringWithCanonicalMapping, ersatz: String(localized: "Anhang"))
            let typ = a.typ.isEmpty || a.typ.contains("\r") || a.typ.contains("\n") ? "application/octet-stream" : a.typ
            var t = "\r\n--\(g.0)\r\nContent-Type: \(typ); name=\"\(ascii(name))\"\r\nContent-Transfer-Encoding: base64\r\n"
            t += "Content-Disposition: attachment; filename=\"\(ascii(name))\";\r\n filename*=UTF-8''\(prozent(name))\r\n\r\n"
            d += Data(t.utf8)
            d += a.daten.base64EncodedData(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
        }
        d += Data("\r\n--\(g.0)--\r\n".utf8)
        return d
    }

    // MARK: Kopfzeilen

    static func zeile(_ name: String, _ wert: String) -> String { "\(name): \(wert)\r\n" }

    /// Eine Liste in einer Kopfzeile, nach höchstens 76 Zeichen umbrochen (Fortsetzung mit Leerzeichen).
    static func liste(_ name: String, _ werte: [String], trenner: String = ",") -> String {
        var ergebnis = name + ":"
        var laenge = ergebnis.count
        for (i, w) in werte.enumerated() {
            let stueck = " " + w + (i < werte.count - 1 ? trenner.trimmingCharacters(in: .whitespaces) : "")
            if laenge + stueck.count > 76, laenge > name.count + 1 {
                ergebnis += "\r\n"
                laenge = 0
            }
            ergebnis += stueck
            laenge += stueck.count
        }
        return ergebnis + "\r\n"
    }

    /// „Name <adresse>“, der Name in Anführungszeichen oder als kodiertes Wort.
    static func adresse(_ a: Adresse) -> String {
        guard !a.name.isEmpty else { return "<\(a.adresse)>" }
        if a.name.unicodeScalars.allSatisfy({ $0.isASCII && $0.value >= 0x20 }) {
            return "\"\(a.name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\" <\(a.adresse)>"
        }
        return "\(wort(a.name)) <\(a.adresse)>"
    }

    /// RFC 2047: Text mit Umlauten als „=?UTF-8?B?…?=“, jedes Wort höchstens 75 Zeichen, nie mitten in einem Zeichen geteilt.
    public static func wort(_ text: String) -> String {
        let sauber = text.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        if sauber.unicodeScalars.allSatisfy({ $0.isASCII }), !sauber.contains("=?") { return sauber }
        var woerter: [String] = []
        var stueck = ""
        for z in sauber {
            if (stueck + String(z)).utf8.count > 45 {
                woerter.append("=?UTF-8?B?" + Data(stueck.utf8).base64EncodedString() + "?=")
                stueck = ""
            }
            stueck.append(z)
        }
        if !stueck.isEmpty { woerter.append("=?UTF-8?B?" + Data(stueck.utf8).base64EncodedString() + "?=") }
        return woerter.joined(separator: "\r\n ")
    }

    /// Ein ASCII-Name für alte Programme („Grüße.pdf“ → „Grusse.pdf“), ohne Anführungszeichen.
    static func ascii(_ name: String) -> String {
        let lateinisch = name.applyingTransform(StringTransform("Any-Latin; Latin-ASCII"), reverse: false) ?? name
        return String(lateinisch.unicodeScalars.map { $0.isASCII && $0.value >= 0x20 && $0 != "\"" && $0 != "\\" ? Character($0) : "_" })
    }

    static func prozent(_ name: String) -> String {
        let erlaubt = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return name.addingPercentEncoding(withAllowedCharacters: erlaubt) ?? name
    }

    /// quoted-printable (RFC 2045 §6.7): Zeilen höchstens 76 Zeichen, CRLF, Leerzeichen am Zeilenende kodiert.
    public static func qp(_ text: String) -> String {
        var aus: [String] = []
        for zeile in text.split(separator: "\n", omittingEmptySubsequences: false) {
            var stuecke: [String] = []
            let bytes = Array(zeile.utf8)
            for (i, b) in bytes.enumerated() {
                let letztes = i == bytes.count - 1
                if (b >= 33 && b <= 126 && b != 61) || ((b == 32 || b == 9) && !letztes) {
                    stuecke.append(String(UnicodeScalar(b)))
                } else {
                    stuecke.append(String(format: "=%02X", b))
                }
            }
            var zeileAus = ""
            var laenge = 0
            for s in stuecke {
                if laenge + s.count > 75 {
                    aus.append(zeileAus + "=")
                    zeileAus = ""
                    laenge = 0
                }
                zeileAus += s
                laenge += s.count
            }
            aus.append(zeileAus)
        }
        return aus.joined(separator: "\r\n")
    }

    /// Eine einfache HTML-Fassung desselben Texts: Zitate als blockquote, Zeilenumbrüche als <br>.
    static func html(_ text: String) -> String {
        func esc(_ s: Substring) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        var t = "<!DOCTYPE html><html><head><meta charset=\"utf-8\"></head><body style=\"font-family:-apple-system,Helvetica,sans-serif\">"
        var imZitat = false
        for zeile in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let zitat = zeile.hasPrefix(">")
            if zitat != imZitat {
                t += zitat ? "<blockquote type=\"cite\" style=\"margin:0 0 0 8px;border-left:2px solid #ccc;padding-left:8px\">" : "</blockquote>"
                imZitat = zitat
            }
            let inhalt = zitat ? zeile.drop { $0 == ">" }.drop { $0 == " " } : zeile[...]
            t += esc(Substring(inhalt)) + "<br>\n"
        }
        if imZitat { t += "</blockquote>" }
        return t + "</body></html>"
    }

    // MARK: Zurück (Entwürfe)

    /// Ein gesicherter Entwurf wieder als Entwurf: Empfänger, Betreff, Text, Anhänge, Antwort-Verweise.
    public static func entwurf(aus nachricht: Data, konto: UUID) -> Mailentwurf {
        let kopf = MIME.kopf(nachricht)
        var e = Mailentwurf(konto: konto)
        // Erst zerlegen, dann die kodierten Namen lesen: „=?UTF-8?…?=“ kann ein Komma enthalten („Müller, Jürgen“).
        e.an = Adressfeld.text(MIME.adressen(kopf["to"] ?? ""))
        e.kopie = Adressfeld.text(MIME.adressen(kopf["cc"] ?? ""))
        e.blindkopie = Adressfeld.text(MIME.adressen(kopf["bcc"] ?? ""))
        e.betreff = MIME.wort(kopf["subject"] ?? "")
        e.inReplyTo = Mailliste.ids(kopf["in-reply-to"] ?? "").first
        e.references = Mailliste.ids(kopf["references"] ?? "")
        if e.inReplyTo != nil { e.art = .antwort }
        let rumpf = koerper(nachricht)
        var text: String?
        func gehen(_ k: [String: String], _ d: Data) {
            let art = (k["content-type"] ?? "text/plain").lowercased()
            let p = parameterListe(k["content-type"] ?? "")
            if art.hasPrefix("multipart/"), let grenze = p["boundary"] {
                for t in MIME.teile(d, grenze: grenze) { gehen(t.kopf, t.koerper) }
                return
            }
            let anordnung = k["content-disposition"] ?? ""
            let ap = parameterListe(anordnung)
            let name = MIME.parameterWert("filename", in: ap) ?? MIME.parameterWert("name", in: p)
            if anordnung.lowercased().hasPrefix("attachment") || !art.hasPrefix("text/") {
                let typ = art.split(separator: ";").first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? "application/octet-stream"
                e.anhaenge.append(Anhangdatei(name: name ?? String(localized: "Anhang"), typ: typ,
                                              daten: MIME.entpacken(d, kodierung: k["content-transfer-encoding"] ?? "7bit")))
            } else if text == nil, art.hasPrefix("text/plain") {
                let t = MIME.entpacken(d, kodierung: k["content-transfer-encoding"] ?? "7bit")
                text = MIME.dekodieren(t, p["charset"] ?? "utf-8").replacingOccurrences(of: "\r\n", with: "\n")
            }
        }
        gehen(kopf, rumpf)
        var t = text ?? ""
        if t.hasSuffix("\n") { t.removeLast() }
        e.text = t
        return e
    }

    static func koerper(_ nachricht: Data) -> Data {
        let b = [UInt8](nachricht)
        var i = 0
        while i + 3 < b.count {
            if b[i] == 13, b[i + 1] == 10, b[i + 2] == 13, b[i + 3] == 10 { return Data(b[(i + 4)...]) }
            i += 1
        }
        return Data()
    }

    /// Parameter einer Kopfzeile („a; name="x"; filename*=…“), Namen klein.
    static func parameterListe(_ zeile: String) -> [String: String] {
        var p: [String: String] = [:]
        for teil in zeile.split(separator: ";").dropFirst() {
            let paar = teil.split(separator: "=", maxSplits: 1)
            guard paar.count == 2 else { continue }
            p[paar[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] =
                paar[1].trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"")))
        }
        return p
    }
}

/// SMTP (RFC 5321) ohne Netz: Empfänger, Punkte am Zeilenanfang, Anmeldung.
public enum SMTP {
    /// Alle Empfänger für RCPT TO: An, Kopie und Blindkopie, ohne Doppelte.
    public static func empfaenger(_ e: Mailentwurf) -> [String] {
        Antwortregeln.eindeutig(Adressfeld.lesen(e.an).gueltig + Adressfeld.lesen(e.kopie).gueltig + Adressfeld.lesen(e.blindkopie).gueltig)
            .map(\.adresse)
    }

    /// Dot-Stuffing (RFC 5321 §4.5.2): eine Zeile, die mit „.“ beginnt, bekommt einen zweiten; dazu CRLF am Ende.
    public static func punktgesichert(_ d: Data) -> Data {
        var aus = [UInt8]()
        aus.reserveCapacity(d.count + 64)
        var zeilenanfang = true
        for b in d {
            if zeilenanfang, b == UInt8(ascii: ".") { aus.append(b) }
            aus.append(b)
            zeilenanfang = b == 10
        }
        if !(aus.count >= 2 && aus[aus.count - 2] == 13 && aus[aus.count - 1] == 10) { aus += [13, 10] }
        return Data(aus)
    }

    /// AUTH PLAIN (RFC 4616): base64 von „\0Benutzer\0Passwort“.
    public static func plain(_ benutzer: String, _ passwort: String) -> String {
        Data([0] + Array(benutzer.utf8) + [0] + Array(passwort.utf8)).base64EncodedString()
    }

    /// Steuerzeichen in einer Adresse würden einen zweiten Befehl einschleusen.
    public static func sicher(_ adresse: String) -> Bool {
        Adressfeld.istAdresse(adresse) && !adresse.unicodeScalars.contains { $0.value < 0x20 }
    }
}
