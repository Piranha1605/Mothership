import Foundation

// S-055 bis S-058: Antworten des Postfachs als Werte lesen (Listen in Klammern, Texte, eingebettete Daten),
// daraus FETCH-Felder und den Aufbau einer Mail (BODYSTRUCTURE). Ohne Netz; die Verbindung baut die App.

/// Ein Wert in einer Antwort des Postfachs (RFC 3501 §4): Wort, Text, eingebettete Daten, Liste oder NIL.
public indirect enum IMAPWert: Equatable, Sendable {
    case atom(String)
    case text(String)
    case daten(Data)
    case liste([IMAPWert])
    case nichts

    /// Der Wert als Text (Wort, Text in Anführungszeichen oder eingebettete Daten als UTF-8).
    public var string: String? {
        switch self {
        case .atom(let s), .text(let s): s
        case .daten(let d): String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1)
        default: nil
        }
    }

    public var zahl: Int? { if case .atom(let s) = self { Int(s) } else { nil } }

    public var liste: [IMAPWert]? { if case .liste(let l) = self { l } else { nil } }

    /// Die Bytes eines Werts: eingebettete Daten, sonst der Text als UTF-8.
    public var bytes: Data? {
        switch self {
        case .daten(let d): d
        case .text(let s), .atom(let s): Data(s.utf8)
        default: nil
        }
    }

    /// Alle Werte einer Antwort, die eingebetteten Daten an ihrer Stelle.
    public static func lesen(_ antwort: IMAP.Antwort) -> [IMAPWert] {
        var leser = Leser(zeichen: Array(antwort.zeile.unicodeScalars), literale: antwort.literale)
        return leser.werte(bis: nil)
    }

    private struct Leser {
        let zeichen: [Unicode.Scalar]
        let literale: [Data]
        var i = 0

        init(zeichen: [Unicode.Scalar], literale: [Data]) { self.zeichen = zeichen; self.literale = literale }

        mutating func werte(bis ende: Unicode.Scalar?) -> [IMAPWert] {
            var ergebnis: [IMAPWert] = []
            while i < zeichen.count {
                let c = zeichen[i]
                if c == " " { i += 1; continue }
                if let ende, c == ende { i += 1; return ergebnis }
                switch c {
                case "(": i += 1; ergebnis.append(.liste(werte(bis: ")")))
                case ")": i += 1  // eine Klammer zu viel: überspringen
                case "\"": ergebnis.append(.text(zitat()))
                case "\u{1}": ergebnis.append(literal())
                default: ergebnis.append(atom())
                }
            }
            return ergebnis
        }

        mutating func zitat() -> String {
            i += 1
            var s = String.UnicodeScalarView()
            while i < zeichen.count, zeichen[i] != "\"" {
                if zeichen[i] == "\\", i + 1 < zeichen.count { i += 1 }
                s.append(zeichen[i])
                i += 1
            }
            i += 1
            return String(s)
        }

        mutating func literal() -> IMAPWert {
            i += 1
            var zahl = ""
            while i < zeichen.count, zeichen[i] != "\u{1}" { zahl.unicodeScalars.append(zeichen[i]); i += 1 }
            i += 1
            guard let n = Int(zahl), literale.indices.contains(n) else { return .nichts }
            return .daten(literale[n])
        }

        /// Ein Wort bis zum Leerzeichen oder zur Klammer; „BODY[HEADER.FIELDS (FROM TO)]“ samt Klammern darin bleibt ein Wort.
        mutating func atom() -> IMAPWert {
            var s = String.UnicodeScalarView()
            while i < zeichen.count {
                let c = zeichen[i]
                if c == "[" {
                    var tiefe = 0
                    while i < zeichen.count {
                        let d = zeichen[i]
                        if d == "[" { tiefe += 1 } else if d == "]" { tiefe -= 1 }
                        s.append(d)
                        i += 1
                        if tiefe == 0 { break }
                    }
                    continue
                }
                if c == " " || c == "(" || c == ")" || c == "\"" || c == "\u{1}" { break }
                s.append(c)
                i += 1
            }
            let wort = String(s)
            return wort.uppercased() == "NIL" ? .nichts : .atom(wort)
        }
    }
}

extension IMAP {
    /// „* OK [UIDVALIDITY 7] …“ aus der Antwort auf SELECT oder EXAMINE (RFC 3501 §2.3.1.1). Ändert sie sich, gehören
    /// die gemerkten UIDs zu anderen Mails.
    public static func uidGueltigkeit(_ antworten: [IMAP.Antwort]) -> Int? {
        for a in antworten {
            guard let r = a.zeile.range(of: "[UIDVALIDITY ", options: .caseInsensitive) else { continue }
            if let n = Int(a.zeile[r.upperBound...].prefix { $0.isNumber }) { return n }
        }
        return nil
    }
}

/// Ein Stück eines Befehls: Text oder eingebettete Daten (für Umlaute in der Suche, RFC 3501 §4.3).
public enum Befehlsteil: Equatable, Sendable {
    case text(String)
    case literal(Data)
}

/// Die Felder einer FETCH-Antwort.
public struct Fetchdaten: Sendable, Equatable {
    public var nummer: Int
    /// Namen groß, „BODY[…]“ ohne „<0>“ und ohne Anführungszeichen.
    public var felder: [String: IMAPWert]

    public init?(_ antwort: IMAP.Antwort) {
        let werte = IMAPWert.lesen(antwort)
        guard werte.count >= 4, werte[0] == .atom("*"), let n = werte[1].zahl, werte[2].string?.uppercased() == "FETCH",
              let liste = werte[3].liste else { return nil }
        nummer = n
        var f: [String: IMAPWert] = [:]
        var k = 0
        while k + 1 < liste.count {
            if let name = liste[k].string { f[Self.name(name)] = liste[k + 1] }
            k += 2
        }
        felder = f
    }

    static func name(_ roh: String) -> String {
        var n = roh.uppercased().replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: ".PEEK", with: "")
        if let spitz = n.range(of: "]<") { n = String(n[..<spitz.lowerBound]) + "]" }
        return n
    }

    public var uid: Int? { felder["UID"]?.zahl }

    public var flags: Set<String> { Set((felder["FLAGS"]?.liste ?? []).compactMap { $0.string?.lowercased() }) }

    public var groesse: Int? { felder["RFC822.SIZE"]?.zahl }

    /// Gmails Kennung der Unterhaltung (X-GM-THRID).
    public var gmailFaden: String? { felder["X-GM-THRID"]?.string }

    /// Gmails Kennung der Nachricht (X-GM-MSGID), gleich in jedem Ordner.
    public var gmailNachricht: String? { felder["X-GM-MSGID"]?.string }

    public var aufbau: MIMETeil? { felder["BODYSTRUCTURE"].flatMap { MIMETeil.aus($0) } }

    /// Die Bytes eines Abschnitts: „1.2“, „HEADER“, „TEXT“, „HEADER.FIELDS“ (gleich welche Felder).
    public func abschnitt(_ name: String) -> Data? {
        let gesucht = "BODY[\(name.uppercased())"
        if name.uppercased() == "HEADER.FIELDS" {
            return felder.first { $0.key.hasPrefix(gesucht) }?.value.bytes
        }
        return felder[gesucht + "]"]?.bytes
    }

    /// INTERNALDATE: „28-Nov-2026 09:12:00 +0100“ (der Tag auch mit Leerzeichen davor).
    public var eingang: Date? {
        guard let text = felder["INTERNALDATE"]?.string else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "d-MMM-yyyy HH:mm:ss Z"
        return f.date(from: text.trimmingCharacters(in: .whitespaces))
    }
}

/// Ein Teil einer Mail nach BODYSTRUCTURE (RFC 3501 §7.4.2): Art, Nummer für BODY[…], Kodierung, Größe, Name.
public struct MIMETeil: Sendable, Equatable, Hashable {
    /// „1“, „1.2“; leer für den äußeren Teil einer Mail aus mehreren Teilen.
    public var nummer: String
    public var typ: String
    public var untertyp: String
    /// Parameter von Content-Type, Namen klein.
    public var parameter: [String: String]
    /// Content-ID ohne spitze Klammern.
    public var inhaltsID: String?
    public var kodierung: String
    /// Bytes, wie sie im Postfach liegen (kodiert).
    public var groesse: Int
    /// „attachment“ oder „inline“.
    public var anordnung: String?
    public var anordnungParameter: [String: String]
    public var teile: [MIMETeil]

    public init(nummer: String, typ: String, untertyp: String, parameter: [String: String] = [:], inhaltsID: String? = nil,
                kodierung: String = "7bit", groesse: Int = 0, anordnung: String? = nil, anordnungParameter: [String: String] = [:],
                teile: [MIMETeil] = []) {
        self.nummer = nummer; self.typ = typ; self.untertyp = untertyp; self.parameter = parameter; self.inhaltsID = inhaltsID
        self.kodierung = kodierung; self.groesse = groesse; self.anordnung = anordnung; self.anordnungParameter = anordnungParameter
        self.teile = teile
    }

    public var mimeTyp: String { "\(typ)/\(untertyp)" }
    public var zeichensatz: String { parameter["charset"] ?? "utf-8" }
    public var istMehrteilig: Bool { typ == "multipart" }

    /// Der Dateiname (Content-Disposition, sonst Content-Type „name“), RFC 2231 und RFC 2047 gelesen.
    public var dateiname: String? {
        (MIME.parameterWert("filename", in: anordnungParameter) ?? MIME.parameterWert("name", in: parameter))
            .flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Ungefähr so groß wird der Teil nach dem Dekodieren (base64 macht ein Drittel größer).
    public var geschaetzteGroesse: Int { kodierung == "base64" ? groesse * 3 / 4 : groesse }

    /// Alle Teile ohne Unterteile, in Reihenfolge.
    public var blaetter: [MIMETeil] { istMehrteilig ? teile.flatMap(\.blaetter) : [self] }

    public static func aus(_ wert: IMAPWert, nummer: String = "") -> MIMETeil? {
        guard let l = wert.liste, !l.isEmpty else { return nil }
        if l[0].liste != nil {
            var kinder: [MIMETeil] = []
            var k = 0
            while k < l.count, l[k].liste != nil {
                if let kind = aus(l[k], nummer: nummer.isEmpty ? "\(k + 1)" : "\(nummer).\(k + 1)") { kinder.append(kind) }
                k += 1
            }
            let untertyp = (k < l.count ? l[k].string : nil)?.lowercased() ?? "mixed"
            let parameter = k + 1 < l.count ? parameterListe(l[k + 1]) : [:]
            let (anordnung, ap) = k + 2 < l.count ? anordnungLesen(l[k + 2]) : (nil, [:])
            return MIMETeil(nummer: nummer, typ: "multipart", untertyp: untertyp, parameter: parameter,
                            anordnung: anordnung, anordnungParameter: ap, teile: kinder)
        }
        guard l.count >= 7 else { return nil }
        let typ = (l[0].string ?? "application").lowercased()
        let untertyp = (l[1].string ?? "octet-stream").lowercased()
        var ext = 7
        if typ == "text" { ext = 8 }
        if typ == "message", untertyp == "rfc822" { ext = 10 }
        let (anordnung, ap) = ext + 1 < l.count ? anordnungLesen(l[ext + 1]) : (nil, [:])
        let cid = l[3].string.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "<> ")) }
        return MIMETeil(nummer: nummer.isEmpty ? "1" : nummer, typ: typ, untertyp: untertyp, parameter: parameterListe(l[2]),
                        inhaltsID: cid, kodierung: (l[5].string ?? "7bit").lowercased(), groesse: l[6].zahl ?? 0,
                        anordnung: anordnung, anordnungParameter: ap)
    }

    static func parameterListe(_ w: IMAPWert) -> [String: String] {
        guard let l = w.liste else { return [:] }
        var p: [String: String] = [:]
        var k = 0
        while k + 1 < l.count {
            if let name = l[k].string?.lowercased(), let wert = l[k + 1].string { p[name] = wert }
            k += 2
        }
        return p
    }

    static func anordnungLesen(_ w: IMAPWert) -> (String?, [String: String]) {
        guard let l = w.liste, let art = l.first?.string?.lowercased() else { return (nil, [:]) }
        return (art, l.count > 1 ? parameterListe(l[1]) : [:])
    }
}
