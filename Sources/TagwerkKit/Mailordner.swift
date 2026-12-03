import Foundation

// S-055: die Ordner eines Postfachs. Besondere Ordner erkennt Mothership nur an SPECIAL-USE (RFC 6154), nie am Namen
// (Gmail-Namen sind übersetzt, IONOS-Namen hängen vom Programm ab); nur „INBOX“ ist durch IMAP selbst festgelegt.
// Namen kommen in „modified UTF-7“ (RFC 3501 §5.1.3).

/// Was ein besonderer Ordner ist.
public enum Ordnerrolle: String, Codable, Sendable, CaseIterable {
    case eingang, entwuerfe, gesendet, archiv, spam, papierkorb, alle, wichtig, markiert

    /// Das Attribut aus RFC 6154 (Gmail dazu \Important).
    static let attribute: [String: Ordnerrolle] = [
        "\\sent": .gesendet, "\\drafts": .entwuerfe, "\\trash": .papierkorb, "\\junk": .spam, "\\archive": .archiv,
        "\\all": .alle, "\\flagged": .markiert, "\\important": .wichtig,
    ]

    public var name: String {
        switch self {
        case .eingang: String(localized: "Eingang")
        case .entwuerfe: String(localized: "Entwürfe")
        case .gesendet: String(localized: "Gesendet")
        case .archiv: String(localized: "Archiv")
        case .spam: String(localized: "Spam")
        case .papierkorb: String(localized: "Papierkorb")
        case .alle: String(localized: "Alle Nachrichten")
        case .wichtig: String(localized: "Wichtig")
        case .markiert: String(localized: "Markiert")
        }
    }

    public var symbol: String {
        switch self {
        case .eingang: "tray"
        case .entwuerfe: "doc"
        case .gesendet: "paperplane"
        case .archiv: "archivebox"
        case .spam: "xmark.bin"
        case .papierkorb: "trash"
        case .alle: "tray.full"
        case .wichtig: "exclamationmark.circle"
        case .markiert: "flag"
        }
    }

    /// Ob die Seitenleiste die Zahl der ungelesenen zeigt (in Gesendet, Entwürfen und „Alle“ hilft sie nicht).
    public var zeigtUngelesene: Bool { ![.gesendet, .entwuerfe, .alle, .papierkorb].contains(self) }
}

/// Ein Ordner im Postfach.
public struct Mailordner: Codable, Sendable, Equatable, Hashable, Identifiable {
    /// Der Name, wie ihn das Postfach kennt (modified UTF-7), für SELECT und STATUS.
    public var pfad: String
    public var trenner: String?
    public var rolle: Ordnerrolle?
    public var waehlbar: Bool
    public var gesamt: Int?
    public var ungelesen: Int?
    /// Wie tief unter anderen sichtbaren Ordnern.
    public var ebene: Int

    public var id: String { pfad }

    public init(pfad: String, trenner: String? = "/", rolle: Ordnerrolle? = nil, waehlbar: Bool = true,
                gesamt: Int? = nil, ungelesen: Int? = nil, ebene: Int = 0) {
        self.pfad = pfad; self.trenner = trenner; self.rolle = rolle; self.waehlbar = waehlbar
        self.gesamt = gesamt; self.ungelesen = ungelesen; self.ebene = ebene
    }

    /// Der lesbare Pfad, „Rechnungen/2026“.
    public var lesbarerPfad: String { UTF7Mod.dekodieren(pfad) }

    /// Besondere Ordner mit Motherships Namen, eigene mit dem letzten Stück ihres Pfads.
    public var name: String {
        if let rolle { return rolle.name }
        let lesbar = lesbarerPfad
        guard let t = trenner, !t.isEmpty, let letztes = lesbar.components(separatedBy: t).last, !letztes.isEmpty else { return lesbar }
        return letztes
    }

    public var symbol: String { rolle?.symbol ?? "folder" }
}

/// Modified UTF-7 für Ordnernamen: „Entw&APw-rfe“ ↔ „Entwürfe“, „&-“ ↔ „&“.
public enum UTF7Mod {
    public static func dekodieren(_ text: String) -> String {
        var ergebnis = ""
        var rest = Substring(text)
        while let amp = rest.firstIndex(of: "&") {
            ergebnis += rest[..<amp]
            let nach = rest[rest.index(after: amp)...]
            guard let ende = nach.firstIndex(of: "-") else { ergebnis += rest[amp...]; return ergebnis }
            let kodiert = nach[..<ende]
            if kodiert.isEmpty {
                ergebnis += "&"
            } else {
                var b64 = kodiert.replacingOccurrences(of: ",", with: "/")
                b64 += String(repeating: "=", count: (4 - b64.count % 4) % 4)
                if let daten = Data(base64Encoded: b64), daten.count % 2 == 0, let s = String(data: daten, encoding: .utf16BigEndian) {
                    ergebnis += s
                } else {
                    ergebnis += "&" + kodiert + "-"
                }
            }
            rest = nach[nach.index(after: ende)...]
        }
        return ergebnis + rest
    }

    public static func kodieren(_ text: String) -> String {
        var ergebnis = ""
        var puffer = ""
        func leeren() {
            guard !puffer.isEmpty else { return }
            let daten = puffer.data(using: .utf16BigEndian) ?? Data()
            let b64 = daten.base64EncodedString().replacingOccurrences(of: "/", with: ",").replacingOccurrences(of: "=", with: "")
            ergebnis += "&" + b64 + "-"
            puffer = ""
        }
        for skalar in text.unicodeScalars {
            if skalar.value >= 0x20 && skalar.value <= 0x7e {
                leeren()
                ergebnis += skalar == "&" ? "&-" : String(skalar)
            } else {
                puffer.unicodeScalars.append(skalar)
            }
        }
        leeren()
        return ergebnis
    }
}

/// Ordner aus LIST- und STATUS-Antworten.
public enum Ordnerliste {
    /// Mit LIST-STATUS und SPECIAL-USE (IONOS) in einem Befehl; sonst (Gmail) einfaches LIST, dann STATUS je Ordner.
    public static func befehl(faehigkeiten: Set<String>) -> (befehl: String, mitStatus: Bool) {
        if faehigkeiten.contains("LIST-STATUS"), faehigkeiten.contains("SPECIAL-USE") {
            return (#"LIST "" "*" RETURN (SPECIAL-USE STATUS (MESSAGES UNSEEN))"#, true)
        }
        return (#"LIST "" "*""#, false)
    }

    /// Die Fähigkeiten aus „* CAPABILITY IMAP4rev1 …“, groß geschrieben.
    public static func faehigkeiten(_ antworten: [IMAP.Antwort]) -> Set<String> {
        var f: Set<String> = []
        for a in antworten where a.zeile.uppercased().hasPrefix("* CAPABILITY ") {
            f.formUnion(a.zeile.split(separator: " ").dropFirst(2).map { $0.uppercased() })
        }
        return f
    }

    /// Liest LIST- und STATUS-Zeilen; Ordner in ihrer Reihenfolge, Zahlen aus STATUS dazu.
    public static func lesen(_ antworten: [IMAP.Antwort]) -> [Mailordner] {
        var ordner: [Mailordner] = []
        for a in antworten {
            let w = IMAPWert.lesen(a)
            guard w.count >= 5, w[0] == .atom("*"), let art = w[1].string?.uppercased(), art == "LIST" || art == "XLIST",
                  let attribute = w[2].liste, let pfad = w[4].string else { continue }
            let attr = Set(attribute.compactMap { $0.string?.lowercased() })
            let rolle: Ordnerrolle? = pfad.uppercased() == "INBOX" ? .eingang : attr.lazy.compactMap { Ordnerrolle.attribute[$0] }.first
            let waehlbar = !attr.contains("\\noselect") && !attr.contains("\\nonexistent")
            ordner.append(Mailordner(pfad: pfad, trenner: w[3].string, rolle: rolle, waehlbar: waehlbar))
        }
        return zahlenDazu(ordner, antworten)
    }

    /// Die Zahlen aus STATUS-Zeilen („* STATUS "INBOX" (MESSAGES 7 UNSEEN 3)“) je Ordner.
    static func zahlen(_ antworten: [IMAP.Antwort]) -> [String: (gesamt: Int?, ungelesen: Int?)] {
        var zahlen: [String: (gesamt: Int?, ungelesen: Int?)] = [:]
        for a in antworten {
            let w = IMAPWert.lesen(a)
            guard w.count >= 4, w[0] == .atom("*"), w[1].string?.uppercased() == "STATUS", let pfad = w[2].string, let felder = w[3].liste else { continue }
            var z: (gesamt: Int?, ungelesen: Int?) = (nil, nil)
            var k = 0
            while k + 1 < felder.count {
                switch felder[k].string?.uppercased() {
                case "MESSAGES": z.gesamt = felder[k + 1].zahl
                case "UNSEEN": z.ungelesen = felder[k + 1].zahl
                default: break
                }
                k += 2
            }
            zahlen[pfad] = z
        }
        return zahlen
    }

    /// STATUS-Zahlen (aus derselben oder einer eigenen Antwort) in eine Liste übernehmen.
    public static func zahlenDazu(_ ordner: [Mailordner], _ antworten: [IMAP.Antwort]) -> [Mailordner] {
        let z = zahlen(antworten)
        return ordner.map { o in
            var o = o
            if let n = z[o.pfad] { o.gesamt = n.gesamt ?? o.gesamt; o.ungelesen = n.ungelesen ?? o.ungelesen }
            return o
        }
    }

    /// Was die Seitenleiste zeigt, in ihrer Reihenfolge: nur wählbare Ordner, erst die besonderen (Eingang, Entwürfe,
    /// Gesendet, Archiv, Spam, Papierkorb, dann Gmails „Alle“, „Wichtig“, „Markiert“), dann die eigenen nach Pfad,
    /// Unterordner eingerückt unter ihrem sichtbaren Ordner.
    public static func sortiert(_ ordner: [Mailordner]) -> [Mailordner] {
        let waehlbar = ordner.filter(\.waehlbar)
        let pfade = Set(waehlbar.filter { $0.rolle == nil }.map(\.pfad))
        let besondere = waehlbar.filter { $0.rolle != nil }
            .sorted { (Ordnerrolle.allCases.firstIndex(of: $0.rolle!) ?? 0) < (Ordnerrolle.allCases.firstIndex(of: $1.rolle!) ?? 0) }
        let eigene = waehlbar.filter { $0.rolle == nil }
            .sorted { $0.lesbarerPfad.localizedStandardCompare($1.lesbarerPfad) == .orderedAscending }
            .map { o -> Mailordner in
                var o = o
                o.ebene = 0
                if let t = o.trenner, !t.isEmpty {
                    let teile = o.pfad.components(separatedBy: t)
                    for n in 1..<max(1, teile.count) where pfade.contains(teile.prefix(n).joined(separator: t)) { o.ebene += 1 }
                }
                return o
            }
        // Zweimal dieselbe Rolle (selten): nur die erste ist besonders, die anderen gelten als eigene Ordner.
        var gesehen: Set<Ordnerrolle> = []
        let eindeutig = besondere.map { o -> Mailordner in
            var o = o
            if let r = o.rolle, !gesehen.insert(r).inserted { o.rolle = nil }
            return o
        }
        return eindeutig + eigene
    }
}
