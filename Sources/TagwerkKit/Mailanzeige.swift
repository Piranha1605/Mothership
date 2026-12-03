import Foundation

// S-057, S-058: welcher Teil einer Mail angezeigt wird, welche Teile Anhänge sind, und wie HTML sicher wird:
// keine Skripte, nichts aus dem Internet (erst nach „Bilder laden“, und dann holt Mothership die Bilder selbst über die
// Internet-Pforte), eingebettete Bilder (cid:) als data:-Adressen. Regeln nach docs/research/email.md, Abschnitt 7.

/// Die Teile einer Mail, wie Mothership sie zeigt.
public struct Mailteile: Sendable, Equatable {
    /// Der Teil mit dem Text (HTML bevorzugt, sonst reiner Text).
    public var haupt: MIMETeil?
    /// Bilder, die das HTML über cid: einbindet (multipart/related).
    public var eingebettet: [MIMETeil] = []
    public var anhaenge: [MIMETeil] = []

    public init(haupt: MIMETeil? = nil, eingebettet: [MIMETeil] = [], anhaenge: [MIMETeil] = []) {
        self.haupt = haupt; self.eingebettet = eingebettet; self.anhaenge = anhaenge
    }
}

public enum Mailanzeige {
    /// Welcher Teil angezeigt wird und was Anhang ist (RFC 2046 §5.1.4: in „alternative“ gilt der letzte; RFC 2387).
    public static func teile(_ aufbau: MIMETeil) -> Mailteile {
        if istAnhang(aufbau) { return Mailteile(haupt: nil, anhaenge: [aufbau]) }
        switch (aufbau.typ, aufbau.untertyp) {
        case ("text", "plain"), ("text", "html"):
            return Mailteile(haupt: aufbau)
        case ("multipart", "alternative"):
            for kind in aufbau.teile.reversed() {
                let z = teile(kind)
                if z.haupt != nil { return z }
            }
            return Mailteile()
        case ("multipart", "related"):
            let start = aufbau.parameter["start"].map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "<> ")) }
            let wurzelIndex = aufbau.teile.firstIndex { start != nil && $0.inhaltsID == start } ?? 0
            guard aufbau.teile.indices.contains(wurzelIndex) else { return Mailteile() }
            var z = teile(aufbau.teile[wurzelIndex])
            for (i, kind) in aufbau.teile.enumerated() where i != wurzelIndex {
                if kind.istMehrteilig { z.anhaenge += teile(kind).anhaenge }
                else if kind.anordnung == "attachment" { z.anhaenge.append(kind) }
                else { z.eingebettet.append(kind) }
            }
            return z
        case ("multipart", _):
            var z = Mailteile()
            for kind in aufbau.teile {
                let k = teile(kind)
                if z.haupt == nil, let h = k.haupt {
                    z.haupt = h
                    z.eingebettet += k.eingebettet
                } else if let h = k.haupt, h.dateiname != nil {
                    z.anhaenge.append(h)
                }
                z.anhaenge += k.anhaenge
            }
            return z
        default:
            return Mailteile(haupt: nil, anhaenge: [aufbau])
        }
    }

    /// Ein Teil, der nicht angezeigt wird: ausdrücklich Anhang, oder weder Text noch mehrteilig.
    static func istAnhang(_ t: MIMETeil) -> Bool {
        if t.istMehrteilig { return false }
        if t.anordnung == "attachment" { return true }
        return !(t.typ == "text" && (t.untertyp == "plain" || t.untertyp == "html"))
    }

    /// Der Text eines Teils: Kodierung lösen, dann mit seinem Zeichensatz lesen.
    public static func text(_ roh: Data, teil: MIMETeil) -> String {
        MIME.dekodieren(MIME.entpacken(roh, kodierung: teil.kodierung), teil.zeichensatz)
    }

    // MARK: Sicheres HTML

    /// Zweite Schicht neben der Sperrliste in der Ansicht: das HTML selbst erlaubt nur data:-Bilder und Stile im Text.
    public static let inhaltsregel = "default-src 'none'; img-src data:; style-src 'unsafe-inline'; font-src data:; media-src data:"

    /// Für WKContentRuleListStore: alles aus dem Netz sperren (auch nach „Bilder laden“; Bilder kommen dann als data:).
    /// Eine Regel je Schema: WebKits Regeln kennen kein „|“ (sonst lässt sich die Liste nicht übersetzen).
    public static let sperrliste = #"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}},"#
        + #"{"trigger":{"url-filter":"^ftp://"},"action":{"type":"block"}},{"trigger":{"url-filter":"^wss?://"},"action":{"type":"block"}}]"#

    /// Das HTML einer Mail, sicher zum Anzeigen: ohne Skripte, Rahmen, Umleitungen und Ereignis-Attribute, cid:-Bilder und
    /// freigegebene Bilder als data:-Adressen, Inhaltsregel ganz vorn (gilt damit für alles danach).
    public static func sicheresHTML(_ html: String, eingebettet: [String: (typ: String, daten: Data)],
                                    freigegeben: [String: (typ: String, daten: Data)] = [:]) -> String {
        var t = html
        let weg = [
            #"<script\b[\s\S]*?</script\s*>"#, #"<script\b[^>]*>"#, #"<iframe\b[\s\S]*?</iframe\s*>"#, #"<iframe\b[^>]*>"#,
            #"<object\b[\s\S]*?</object\s*>"#, #"<embed\b[^>]*>"#, #"<meta\b[^>]*http-equiv[^>]*>"#, #"<base\b[^>]*>"#,
            #"<link\b[^>]*>"#, #"<form\b[^>]*>"#, #"</form\s*>"#,
        ]
        for muster in weg { t = t.replacingOccurrences(of: muster, with: "", options: [.regularExpression, .caseInsensitive]) }
        // on…="…" (onload, onclick …): Skripte sind ohnehin aus, doppelt hält besser.
        t = t.replacingOccurrences(of: #"\son[a-z]+\s*=\s*("[^"]*"|'[^']*'|[^\s>]+)"#, with: "", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: #"javascript:"#, with: "blockiert:", options: .caseInsensitive)
        t = ersetzen(t, muster: #"cid:([^"'\s)>]+)"#) { cid in
            let schluessel = (cid.removingPercentEncoding ?? cid).lowercased()
            return eingebettet[schluessel].map(datenAdresse)
        }
        if !freigegeben.isEmpty {
            t = ersetzen(t, muster: #"(https?://[^"'\s)>]+)"#) { url in
                freigegeben[url.replacingOccurrences(of: "&amp;", with: "&")].map(datenAdresse)
            }
        }
        let kopf = """
        <!DOCTYPE html><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="\(inhaltsregel)">\
        <meta name="color-scheme" content="light"><style>html{background:#fff;color:#000}\
        body{margin:16px;font:-apple-system-body;font-size:14px;overflow-wrap:break-word}img{max-width:100%;height:auto}</style>
        """
        return kopf + t
    }

    static func datenAdresse(_ bild: (typ: String, daten: Data)) -> String {
        "data:\(bild.typ);base64,\(bild.daten.base64EncodedString())"
    }

    /// Ersetzt jeden Treffer der ersten Gruppe, wenn `neu` etwas liefert; sonst bleibt er.
    static func ersetzen(_ text: String, muster: String, _ neu: (String) -> String?) -> String {
        guard let r = try? NSRegularExpression(pattern: muster, options: [.caseInsensitive]) else { return text }
        let ns = text as NSString
        var ergebnis = ""
        var pos = 0
        for treffer in r.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            ergebnis += ns.substring(with: NSRange(location: pos, length: treffer.range.location - pos))
            let gruppe = ns.substring(with: treffer.range(at: 1))
            ergebnis += neu(gruppe) ?? ns.substring(with: treffer.range)
            pos = treffer.range.location + treffer.range.length
        }
        return ergebnis + ns.substring(from: pos)
    }

    /// Was die Mail aus dem Internet laden wollte (Bilder, Hintergründe, Stilvorlagen); jedes einmal.
    public static func fernadressen(_ html: String) -> [String] {
        let muster = [#"\b(?:src|background|href)\s*=\s*["']?(https?://[^"'\s>]+)"#, #"url\(\s*["']?(https?://[^"')\s]+)"#]
        var gesehen: Set<String> = []
        var ergebnis: [String] = []
        for m in muster {
            guard let r = try? NSRegularExpression(pattern: m, options: [.caseInsensitive]) else { continue }
            let ns = html as NSString
            for t in r.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
                let ganz = ns.substring(with: t.range).lowercased()
                // Links (<a href>) sind kein Inhalt, der von selbst lädt.
                if ganz.hasPrefix("href"), !istStilvorlage(html, bei: t.range.location) { continue }
                let url = ns.substring(with: t.range(at: 1)).replacingOccurrences(of: "&amp;", with: "&")
                if gesehen.insert(url).inserted { ergebnis.append(url) }
            }
        }
        return ergebnis
    }

    static func istStilvorlage(_ html: String, bei stelle: Int) -> Bool {
        let ns = html as NSString
        let anfang = ns.range(of: "<", options: .backwards, range: NSRange(location: 0, length: stelle))
        guard anfang.location != NSNotFound else { return false }
        return ns.substring(with: NSRange(location: anfang.location, length: min(5, ns.length - anfang.location))).lowercased() == "<link"
    }

    /// Die Bilder, die „Bilder laden“ holt: nur über https, nur aus <img src> (Stilvorlagen bleiben gesperrt), höchstens 30.
    public static func ladbareBilder(_ html: String) -> [URL] {
        guard let r = try? NSRegularExpression(pattern: #"<img\b[^>]*\bsrc\s*=\s*["']?(https://[^"'\s>]+)"#, options: [.caseInsensitive]) else { return [] }
        let ns = html as NSString
        var gesehen: Set<String> = []
        return r.matches(in: html, range: NSRange(location: 0, length: ns.length)).compactMap { t -> URL? in
            let s = ns.substring(with: t.range(at: 1)).replacingOccurrences(of: "&amp;", with: "&")
            guard gesehen.insert(s).inserted, let url = URL(string: s), bildAdresseErlaubt(url) else { return nil }
            return url
        }
        .prefix(30).map { $0 }
    }

    /// Die Art eines Bildes an seinen ersten Bytes; nil für alles, was kein Bild ist.
    public static func bildart(_ d: Data) -> String? {
        let b = [UInt8](d.prefix(12))
        if b.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "image/png" }
        if b.starts(with: [0xFF, 0xD8, 0xFF]) { return "image/jpeg" }
        if b.starts(with: Array("GIF8".utf8)) { return "image/gif" }
        if b.count >= 12, b.starts(with: Array("RIFF".utf8)), Array(b[8..<12]) == Array("WEBP".utf8) { return "image/webp" }
        return nil
    }

    /// Zeichen, die die Leserichtung umdrehen („Rechnung‮fdp.exe“ sähe aus wie „Rechnungexe.pdf“).
    static func istRichtungszeichen(_ s: Unicode.Scalar) -> Bool {
        (0x202A...0x202E).contains(s.value) || (0x2066...0x2069).contains(s.value) || s.value == 0x200E || s.value == 0x200F
            || s.value == 0x061C
    }

    /// Ein Dateiname, der sicher in einen Ordner passt: ohne Pfad, ohne Punkt am Anfang, ohne Steuer- und Richtungszeichen,
    /// höchstens 255 Bytes UTF-8 (die Endung bleibt), nicht leer.
    public static func sichererName(_ name: String, ersatz: String) -> String {
        let letztes = name.replacingOccurrences(of: "\\", with: "/").split(separator: "/").last.map(String.init) ?? ""
        var skalare = String.UnicodeScalarView()
        for u in letztes.unicodeScalars where !(u.value < 0x20 || u.value == 0x7F || (0x80...0x9F).contains(u.value) || istRichtungszeichen(u)) {
            skalare.append(u)
        }
        var s = String(skalare).replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: .whitespaces)
        while s.hasPrefix(".") { s.removeFirst() }
        guard !s.isEmpty else { return ersatz }
        guard s.utf8.count > 255 else { return s }
        let endung = (s as NSString).pathExtension
        let mitPunkt = endung.isEmpty || endung.utf8.count > 16 ? "" : "." + endung
        var basis = mitPunkt.isEmpty ? s : String(s.dropLast(mitPunkt.count))
        while basis.utf8.count + mitPunkt.utf8.count > 255 { basis.removeLast() }
        return basis + mitPunkt
    }

    /// Darf „Bilder laden“ diese Adresse holen? Nur https mit Rechnernamen auf dem Standard-Anschluss: keine IP-Adressen,
    /// keine Namen im lokalen Netz, kein Benutzer in der Adresse.
    public static func bildAdresseErlaubt(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.port == nil || url.port == 443,
              let roh = url.host(percentEncoded: false)?.lowercased(), !roh.isEmpty else { return false }
        let host = roh.trimmingCharacters(in: CharacterSet(charactersIn: "[]."))
        guard !host.contains(":"), host.contains(".") else { return false }
        let teile = host.split(separator: ".")
        // 127.0.0.1, 0x7f.1, 2130706433.x: Zahlen in jedem Teil sind eine Adresse, kein Name.
        if teile.allSatisfy({ t in t.allSatisfy(\.isNumber) || t.hasPrefix("0x") }) { return false }
        if let letzter = teile.last, letzter.allSatisfy(\.isNumber) { return false }
        let lokal = ["localhost", "local", "localdomain", "internal", "intranet", "lan", "home", "corp", "home.arpa"]
        return !lokal.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}

extension MIME {
    /// Ein Parameter mit RFC 2231 (filename*=UTF-8''Gr%C3%BC%C3%9Fe.pdf, auch in Stücken filename*0*=…; filename*1*=…)
    /// oder RFC 2047 (=?UTF-8?Q?…?=). Namen in `p` klein.
    public static func parameterWert(_ name: String, in p: [String: String]) -> String? {
        if let v = p[name + "*"] { return rfc2231([(v, true)]) }
        var stuecke: [(String, Bool)] = []
        var n = 0
        while true {
            if let v = p["\(name)*\(n)*"] { stuecke.append((v, true)) }
            else if let v = p["\(name)*\(n)"] { stuecke.append((v, false)) }
            else { break }
            n += 1
        }
        if !stuecke.isEmpty { return rfc2231(stuecke) }
        return p[name].map { wort($0) }
    }

    static func rfc2231(_ stuecke: [(wert: String, kodiert: Bool)]) -> String {
        var bytes = Data()
        var zeichensatz = "utf-8"
        for (i, stueck) in stuecke.enumerated() {
            var wert = stueck.wert
            if i == 0, stueck.kodiert {
                let teile = wert.split(separator: "'", maxSplits: 2, omittingEmptySubsequences: false)
                if teile.count == 3 {
                    if !teile[0].isEmpty { zeichensatz = String(teile[0]) }
                    wert = String(teile[2])
                }
            }
            bytes += stueck.kodiert ? prozent(wert) : Data(wert.utf8)
        }
        return dekodieren(bytes, zeichensatz)
    }

    static func prozent(_ s: String) -> Data {
        var bytes: [UInt8] = []
        let quelle = Array(s.utf8)
        var i = 0
        while i < quelle.count {
            if quelle[i] == UInt8(ascii: "%"), i + 2 < quelle.count,
               let b = UInt8(String(decoding: quelle[(i + 1)...(i + 2)], as: UTF8.self), radix: 16) {
                bytes.append(b); i += 3
            } else {
                bytes.append(quelle[i]); i += 1
            }
        }
        return Data(bytes)
    }

    /// Die Bytes eines Teils nach seiner Kodierung (base64, quoted-printable, sonst unverändert).
    /// `abgeschnitten`: nur der Anfang ist da (Vorschau); base64 nimmt dann nur ganze Vierergruppen.
    public static func entpacken(_ daten: Data, kodierung: String, abgeschnitten: Bool = false) -> Data {
        switch kodierung.lowercased() {
        case "base64":
            if !abgeschnitten, let schnell = Data(base64Encoded: daten, options: .ignoreUnknownCharacters) { return schnell }
            let sauber = String(decoding: daten, as: UTF8.self).filter { $0.isLetter || $0.isNumber || $0 == "+" || $0 == "/" || $0 == "=" }
                .filter(\.isASCII)
            let ohneGleich = sauber.replacingOccurrences(of: "=", with: "")
            let ganz = abgeschnitten ? String(ohneGleich.prefix(ohneGleich.count / 4 * 4)) : auffuellen(ohneGleich)
            return Data(base64Encoded: ganz) ?? Data(base64Encoded: String(ohneGleich.prefix(ohneGleich.count / 4 * 4))) ?? Data()
        case "quoted-printable":
            return qpBytes([UInt8](daten))
        default:
            return daten
        }
    }

    static func qpBytes(_ quelle: [UInt8]) -> Data {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(quelle.count)
        var i = 0
        func hex(_ b: UInt8) -> UInt8? {
            switch b {
            case 48...57: b - 48
            case 65...70: b - 55
            case 97...102: b - 87
            default: nil
            }
        }
        while i < quelle.count {
            let b = quelle[i]
            if b == UInt8(ascii: "=") {
                if i + 2 < quelle.count, quelle[i + 1] == 13, quelle[i + 2] == 10 { i += 3; continue }
                if i + 1 < quelle.count, quelle[i + 1] == 10 { i += 2; continue }
                if i + 2 < quelle.count, let h = hex(quelle[i + 1]), let l = hex(quelle[i + 2]) { bytes.append(h << 4 | l); i += 3; continue }
                if i + 2 >= quelle.count { break }
            }
            bytes.append(b)
            i += 1
        }
        return Data(bytes)
    }
}
