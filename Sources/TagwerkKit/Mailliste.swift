import Foundation

// S-056: die Liste eines Ordners. Mothership holt nur Kopfzeilen und den Aufbau (BODYSTRUCTURE), dazu den Anfang des
// Textteils; Unterhaltungen über Message-ID, References und In-Reply-To (bei Gmail X-GM-THRID). Suche auf dem Server.

/// Eine Adresse mit Namen: „Jürgen Müller <j@example.com>“.
public struct Adresse: Sendable, Equatable, Hashable, Codable {
    public var name: String
    public var adresse: String
    public init(name: String, adresse: String) { self.name = name; self.adresse = adresse }

    /// Der Name, ohne Namen die Adresse.
    public var anzeige: String { name.isEmpty ? adresse : name }
    /// „Name <adresse>“ oder nur die Adresse.
    public var voll: String { name.isEmpty ? adresse : "\(name) <\(adresse)>" }
}

/// Eine Mail in der Liste: was die Zeile, Info und das Öffnen brauchen.
public struct Mailkopf: Sendable, Equatable, Hashable, Identifiable {
    public var konto: UUID
    public var ordner: String
    public var uid: Int
    public var von: Adresse
    public var an: [Adresse]
    public var kopie: [Adresse]
    /// Reply-To: dorthin geht eine Antwort, wenn es gesetzt ist (RFC 5322 §3.6.2).
    public var antwortAn: [Adresse] = []
    public var betreff: String
    public var datum: Date?
    public var gelesen: Bool
    public var markiert: Bool
    public var groesse: Int
    public var messageID: String?
    public var inReplyTo: String?
    public var references: [String]
    public var gmailFaden: String?
    public var aufbau: MIMETeil?
    /// Der Anfang des Texts, ohne Zeilenumbrüche.
    public var vorschau: String
    /// UIDVALIDITY des Ordners beim Laden: nur solange sie gleich ist, meint `uid` diese Mail.
    public var uidGueltigkeit: Int?

    public var id: String { Self.kennung(konto: konto, ordner: ordner, uid: uid) }

    public static func kennung(konto: UUID, ordner: String, uid: Int) -> String { "\(konto.uuidString)|\(ordner)|\(uid)" }

    public var hatAnhang: Bool { aufbau.map { !Mailanzeige.teile($0).anhaenge.isEmpty } ?? false }

    public init(konto: UUID, ordner: String, uid: Int, von: Adresse, an: [Adresse] = [], kopie: [Adresse] = [], betreff: String,
                datum: Date?, gelesen: Bool, markiert: Bool, groesse: Int = 0, messageID: String? = nil, inReplyTo: String? = nil,
                references: [String] = [], gmailFaden: String? = nil, aufbau: MIMETeil? = nil, vorschau: String = "") {
        self.konto = konto; self.ordner = ordner; self.uid = uid; self.von = von; self.an = an; self.kopie = kopie
        self.betreff = betreff; self.datum = datum; self.gelesen = gelesen; self.markiert = markiert; self.groesse = groesse
        self.messageID = messageID; self.inReplyTo = inReplyTo; self.references = references; self.gmailFaden = gmailFaden
        self.aufbau = aufbau; self.vorschau = vorschau; self.uidGueltigkeit = nil
    }
}

/// Eine Zeile der Liste: eine Mail oder eine Unterhaltung (die neueste Mail, die älteren darunter).
public struct Mailzeile: Sendable, Equatable, Identifiable {
    public var kopf: Mailkopf
    /// Die älteren Mails der Unterhaltung, neueste zuerst; nil für eine einzelne Mail.
    public var weitere: [Mailzeile]?
    public var id: String { kopf.id }

    public var anzahl: Int { 1 + (weitere?.count ?? 0) }
    public var alle: [Mailkopf] { [kopf] + (weitere ?? []).map(\.kopf) }
    public var ungelesen: Bool { alle.contains { !$0.gelesen } }
    public var markiert: Bool { alle.contains { $0.markiert } }
    public var hatAnhang: Bool { alle.contains { $0.hatAnhang } }
}

public enum Mailliste {
    /// So viele Mails holt Mothership auf einmal; mehr beim Rollen.
    public static let seite = 50

    static let kopfFelder = "FROM TO CC SUBJECT DATE MESSAGE-ID IN-REPLY-TO REPLY-TO REFERENCES"

    /// Kopfzeilen, Zustand, Größe und Aufbau, ohne etwas als gelesen zu markieren (PEEK).
    public static func fetchBefehl(_ uids: [Int], gmail: Bool) -> String {
        "UID FETCH \(menge(uids)) (UID FLAGS INTERNALDATE RFC822.SIZE BODYSTRUCTURE BODY.PEEK[HEADER.FIELDS (\(kopfFelder))]\(gmail ? " X-GM-THRID" : ""))"
    }

    /// „3,5:9,12“ aus UIDs.
    public static func menge(_ uids: [Int]) -> String {
        let s = Array(Set(uids)).sorted()
        var teile: [String] = []
        var i = 0
        while i < s.count {
            var j = i
            while j + 1 < s.count, s[j + 1] == s[j] + 1 { j += 1 }
            teile.append(j > i ? "\(s[i]):\(s[j])" : "\(s[i])")
            i = j + 1
        }
        return teile.joined(separator: ",")
    }

    /// Die nächsten UIDs zum Laden, neueste (größte) zuerst.
    public static func naechste(_ alle: [Int], geladen: Int, anzahl: Int = seite) -> [Int] {
        Array(alle.sorted(by: >).dropFirst(geladen).prefix(anzahl))
    }

    public static func kopf(_ a: IMAP.Antwort, konto: UUID, ordner: String) -> Mailkopf? {
        guard let f = Fetchdaten(a), let uid = f.uid else { return nil }
        let k = MIME.kopf(f.abschnitt("HEADER.FIELDS") ?? Data())
        let flags = f.flags
        let datum = f.eingang ?? k["date"].flatMap(datumLesen)
        var kopf = Mailkopf(konto: konto, ordner: ordner, uid: uid, von: MIME.adressen(k["from"] ?? "").first ?? Adresse(name: "", adresse: ""),
                        an: MIME.adressen(k["to"] ?? ""), kopie: MIME.adressen(k["cc"] ?? ""),
                        betreff: MIME.wort(k["subject"] ?? "").trimmingCharacters(in: .whitespaces),
                        datum: datum, gelesen: flags.contains("\\seen"), markiert: flags.contains("\\flagged"),
                        groesse: f.groesse ?? 0, messageID: ids(k["message-id"] ?? "").first,
                        inReplyTo: ids(k["in-reply-to"] ?? "").first, references: ids(k["references"] ?? ""),
                        gmailFaden: f.gmailFaden, aufbau: f.aufbau)
        kopf.antwortAn = MIME.adressen(k["reply-to"] ?? "")
        return kopf
    }

    /// „<a@b> <C@d>“ → [„a@b“, „C@d“] in der Schreibweise der Mail: so gehen sie in In-Reply-To und References zurück
    /// (RFC 5322 vergleicht Message-IDs genau). Klein geschrieben wird nur zum Vergleichen (Unterhaltungen).
    public static func ids(_ text: String) -> [String] {
        var ergebnis: [String] = []
        var rest = Substring(text)
        while let auf = rest.firstIndex(of: "<"), let zu = rest[auf...].firstIndex(of: ">") {
            let id = rest[rest.index(after: auf)..<zu].trimmingCharacters(in: .whitespaces)
            if !id.isEmpty { ergebnis.append(id) }
            rest = rest[rest.index(after: zu)...]
        }
        return ergebnis
    }

    /// Datum aus der Kopfzeile „Date“ (RFC 5322), mit und ohne Wochentag.
    public static func datumLesen(_ text: String) -> Date? {
        let sauber = text.replacingOccurrences(of: #"\s*\([^)]*\)\s*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, d MMM yyyy HH:mm:ss Z", "d MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm Z", "EEE, d MMM yyyy HH:mm:ss zzz"] {
            f.dateFormat = format
            if let d = f.date(from: sauber) { return d }
        }
        return nil
    }

    /// Der Textteil für den Anfang in der Liste: erst reiner Text, sonst der Teil, der angezeigt wird.
    public static func textteil(_ aufbau: MIMETeil) -> MIMETeil? {
        if let rein = aufbau.blaetter.first(where: { $0.mimeTyp == "text/plain" && $0.anordnung != "attachment" }) { return rein }
        return Mailanzeige.teile(aufbau).haupt
    }

    /// Der Anfang eines Textteils (die ersten Bytes, kodiert), eine Zeile ohne Umbrüche.
    public static func vorschau(_ roh: Data, teil: MIMETeil, laenge: Int = 160) -> String {
        var bytes = MIME.entpacken(roh, kodierung: teil.kodierung, abgeschnitten: true)
        if ["utf-8", "utf8"].contains(teil.zeichensatz.lowercased()) { bytes = ganzesUTF8(bytes) }
        var text = MIME.dekodieren(bytes, teil.zeichensatz)
        if teil.untertyp == "html" {
            // Abgeschnitten mitten in einem Tag: das halbe Tag fällt weg.
            text = MIME.ohneHTML(text.replacingOccurrences(of: "<[^>]*$", with: "", options: .regularExpression))
        }
        let eineZeile = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        return String(eineZeile.prefix(laenge))
    }

    /// Ohne ein angeschnittenes Zeichen am Ende (die Vorschau holt nur die ersten Bytes).
    static func ganzesUTF8(_ d: Data) -> Data {
        let b = [UInt8](d)
        var i = b.count - 1
        var folge = 0
        while i >= 0, b[i] & 0xC0 == 0x80, folge < 3 { i -= 1; folge += 1 }
        guard i >= 0 else { return d }
        let lead = b[i]
        let noetig = lead >= 0xF0 ? 3 : lead >= 0xE0 ? 2 : lead >= 0xC0 ? 1 : 0
        return folge < noetig ? Data(b[..<i]) : d
    }

    // MARK: Unterhaltungen

    /// „Re: AW: Fwd: Angebot“ → „angebot“ (RFC 5256 §2.1, dazu die deutschen „AW:“ und „WG:“).
    public static func basisBetreff(_ betreff: String) -> String {
        var s = betreff.trimmingCharacters(in: .whitespaces)
        let muster = #"^(?:re|aw|fw|fwd|wg|antw|sv|vs)(?:\[\d+\])?\s*:\s*"#
        while let r = s.range(of: muster, options: [.regularExpression, .caseInsensitive]) {
            s.removeSubrange(r)
            s = s.trimmingCharacters(in: .whitespaces)
        }
        if let r = s.range(of: #"\s*\(fwd\)$"#, options: [.regularExpression, .caseInsensitive]) { s.removeSubrange(r) }
        return s.lowercased()
    }

    static func istAntwort(_ betreff: String) -> Bool { basisBetreff(betreff) != betreff.trimmingCharacters(in: .whitespaces).lowercased() }

    /// Gruppiert Mails zu Unterhaltungen (nur innerhalb eines Postfachs): Message-ID mit References und In-Reply-To,
    /// Gmails X-GM-THRID; eine Antwort ohne References findet ihre Unterhaltung über den Betreff.
    /// Neueste Unterhaltung oben, in ihr die neueste Mail zuerst.
    public static func unterhaltungen(_ koepfe: [Mailkopf]) -> [Mailzeile] {
        var eltern = Array(koepfe.indices)
        func wurzel(_ i: Int) -> Int {
            var i = i
            while eltern[i] != i { eltern[i] = eltern[eltern[i]]; i = eltern[i] }
            return i
        }
        func verbinden(_ a: Int, _ b: Int) { let x = wurzel(a), y = wurzel(b); if x != y { eltern[y] = x } }
        var schluessel: [String: Int] = [:]
        func merken(_ s: String, _ i: Int) { if let j = schluessel[s] { verbinden(i, j) } else { schluessel[s] = i } }
        let ohneVerweis = Set(koepfe.filter { istAntwort($0.betreff) && $0.references.isEmpty && $0.inReplyTo == nil }
            .map { "\($0.konto)|b|\(basisBetreff($0.betreff))" })
        for (i, k) in koepfe.enumerated() {
            let vorsilbe = "\(k.konto)|"
            for id in [k.messageID].compactMap({ $0 }) + k.references + [k.inReplyTo].compactMap({ $0 }) { merken(vorsilbe + "m|" + id.lowercased(), i) }
            if let faden = k.gmailFaden { merken(vorsilbe + "g|" + faden, i) }
            let betreffSchluessel = vorsilbe + "b|" + basisBetreff(k.betreff)
            if ohneVerweis.contains(betreffSchluessel), !basisBetreff(k.betreff).isEmpty { merken(betreffSchluessel, i) }
        }
        var gruppen: [Int: [Mailkopf]] = [:]
        for (i, k) in koepfe.enumerated() { gruppen[wurzel(i), default: []].append(k) }
        func neuer(_ a: Mailkopf, _ b: Mailkopf) -> Bool {
            let x = a.datum ?? .distantPast, y = b.datum ?? .distantPast
            return x != y ? y < x : b.uid < a.uid
        }
        return gruppen.values.map { gruppe -> Mailzeile in
            let sortiert = gruppe.sorted(by: neuer)
            let weitere = sortiert.dropFirst().map { Mailzeile(kopf: $0, weitere: nil) }
            return Mailzeile(kopf: sortiert[0], weitere: weitere.isEmpty ? nil : Array(weitere))
        }
        .sorted { neuer($0.kopf, $1.kopf) }
    }

    // MARK: Suche

    /// Suche in Absender und Betreff auf dem Server (IMAP SEARCH). Umlaute gehen als eingebettete Daten mit CHARSET UTF-8.
    /// nil, wenn es nichts zu suchen gibt oder Steuerzeichen darin stehen.
    public static func suche(_ text: String) -> [Befehlsteil]? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.unicodeScalars.contains(where: { $0.value < 0x20 }) else { return nil }
        if let z = IMAP.zitat(t) { return [.text("UID SEARCH OR FROM \(z) SUBJECT \(z)")] }
        let d = Data(t.utf8)
        return [.text("UID SEARCH CHARSET UTF-8 OR FROM "), .literal(d), .text(" SUBJECT "), .literal(d)]
    }
}

extension MIME {
    /// „Anna <a@x>, "Müller, Jürgen" <j@x>, c@x“ → drei Adressen; Gruppen ohne Adressen fallen weg.
    public static func adressen(_ text: String) -> [Adresse] {
        var stuecke: [String] = []
        var aktuell = ""
        var inZitat = false, inKlammer = false
        for c in text {
            if c == "\"" { inZitat.toggle() }
            if c == "<", !inZitat { inKlammer = true }
            if c == ">", !inZitat { inKlammer = false }
            if (c == "," || c == ";"), !inZitat, !inKlammer { stuecke.append(aktuell); aktuell = ""; continue }
            aktuell.append(c)
        }
        stuecke.append(aktuell)
        return stuecke.compactMap { stueck -> Adresse? in
            var s = stueck.trimmingCharacters(in: .whitespaces)
            // „Gruppe: a@x“: der Name der Gruppe fällt weg.
            if let doppel = s.firstIndex(of: ":"), !s[..<doppel].contains("<"), !s[..<doppel].contains("\"") {
                s = s[s.index(after: doppel)...].trimmingCharacters(in: .whitespaces)
            }
            guard !s.isEmpty else { return nil }
            if let auf = s.lastIndex(of: "<"), let zu = s[auf...].firstIndex(of: ">") {
                let adresse = s[s.index(after: auf)..<zu].trimmingCharacters(in: .whitespaces)
                let name = wort(String(s[..<auf])).trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"")))
                guard !adresse.isEmpty else { return nil }
                return Adresse(name: name.replacingOccurrences(of: "\\\"", with: "\""), adresse: adresse)
            }
            guard s.contains("@") else { return nil }
            return Adresse(name: "", adresse: s)
        }
    }
}
