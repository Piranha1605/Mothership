import Foundation

// S-054: mehrere Postfächer. Gmail und IONOS werden erkannt (Server, Ports, TLS nach docs/research/email.md),
// andere bekommen eigene Angaben. Das Passwort liegt im Schlüsselbund (Konto = Adresse), nie hier.

/// Wer das Postfach betreibt; bestimmt Server, Ports und ob Mothership Gesendetes selbst ablegt.
public enum Mailanbieter: String, Codable, Sendable, CaseIterable, Identifiable {
    case gmail, ionos, eigener
    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .gmail: "Gmail"
        case .ionos: "IONOS"
        case .eigener: String(localized: "Anderer Anbieter")
        }
    }
}

/// Ein Server mit Anschluss; immer mit TLS von Anfang an (993, 465), RFC 8314.
public struct Mailserver: Codable, Sendable, Equatable, Hashable {
    public var host: String
    public var port: Int
    public init(_ host: String, _ port: Int) { self.host = host; self.port = port }
}

/// Ein Postfach der Person.
public struct Mailkonto: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: UUID
    public var adresse: String
    /// Der Name in der Seitenleiste: „Gmail“, „IONOS“ oder was die Person wählt.
    public var bezeichnung: String
    /// Der Name, der beim Senden vor der Adresse steht (Teil B).
    public var absendername: String
    public var anbieter: Mailanbieter
    public var imap: Mailserver
    public var smtp: Mailserver
    public var signatur: String
    /// Eine Kopie gesendeter Mails selbst in „Gesendet“ ablegen. Gmail tut das selbst (aus), IONOS nicht (an).
    public var gesendetAblegen: Bool
    /// S-062: eine Mitteilung des Mac bei neuer Mail in diesem Eingang (aus, bis die Person es einschaltet).
    public var mitteilungen: Bool = false

    public init(id: UUID = UUID(), adresse: String, bezeichnung: String, absendername: String = "", anbieter: Mailanbieter,
                imap: Mailserver, smtp: Mailserver, signatur: String = "", gesendetAblegen: Bool) {
        self.id = id; self.adresse = adresse; self.bezeichnung = bezeichnung; self.absendername = absendername
        self.anbieter = anbieter; self.imap = imap; self.smtp = smtp; self.signatur = signatur; self.gesendetAblegen = gesendetAblegen
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        adresse = try c.decodeIfPresent(String.self, forKey: .adresse) ?? ""
        anbieter = (try? c.decodeIfPresent(Mailanbieter.self, forKey: .anbieter)) ?? .eigener
        bezeichnung = try c.decodeIfPresent(String.self, forKey: .bezeichnung) ?? anbieter.name
        absendername = try c.decodeIfPresent(String.self, forKey: .absendername) ?? ""
        imap = try c.decodeIfPresent(Mailserver.self, forKey: .imap) ?? Mailserver("", 993)
        smtp = try c.decodeIfPresent(Mailserver.self, forKey: .smtp) ?? Mailserver("", 465)
        signatur = try c.decodeIfPresent(String.self, forKey: .signatur) ?? ""
        gesendetAblegen = try c.decodeIfPresent(Bool.self, forKey: .gesendetAblegen) ?? (anbieter != .gmail)
        mitteilungen = try c.decodeIfPresent(Bool.self, forKey: .mitteilungen) ?? false
    }

    /// Adressen, an denen Mothership den Anbieter erkennt. IONOS-Postfächer haben meist eine eigene Domain: dann wählt die
    /// Person „IONOS“ selbst.
    static let gmailDomains: Set<String> = ["gmail.com", "googlemail.com"]
    static let ionosDomains: Set<String> = ["ionos.de", "ionos.com", "ionos.at", "ionos.es", "ionos.fr", "ionos.it", "ionos.co.uk"]

    public static func domain(_ adresse: String) -> String? {
        let teile = adresse.trimmingCharacters(in: .whitespaces).split(separator: "@", omittingEmptySubsequences: false)
        guard teile.count == 2, !teile[0].isEmpty, teile[1].contains(".") else { return nil }
        return teile[1].lowercased()
    }

    public static func erkennen(_ adresse: String) -> Mailanbieter {
        guard let d = domain(adresse) else { return .eigener }
        if gmailDomains.contains(d) { return .gmail }
        if ionosDomains.contains(d) { return .ionos }
        return .eigener
    }

    /// Ein neues Postfach mit den Angaben des Anbieters; bei anderen Anbietern „imap.“ und „smtp.“ vor der Domain
    /// (bekannte wie GMX aus der alten Liste).
    public static func neu(adresse: String, anbieter: Mailanbieter) -> Mailkonto {
        let a = adresse.trimmingCharacters(in: .whitespaces)
        switch anbieter {
        case .gmail:
            return Mailkonto(adresse: a, bezeichnung: "Gmail", anbieter: .gmail, imap: Mailserver("imap.gmail.com", 993),
                             smtp: Mailserver("smtp.gmail.com", 465), gesendetAblegen: false)
        case .ionos:
            return Mailkonto(adresse: a, bezeichnung: "IONOS", anbieter: .ionos, imap: Mailserver("imap.ionos.de", 993),
                             smtp: Mailserver("smtp.ionos.de", 465), gesendetAblegen: true)
        case .eigener:
            let d = domain(a) ?? ""
            let imap = Postfach.vorschlag(fuer: a).server
            return Mailkonto(adresse: a, bezeichnung: d.isEmpty ? String(localized: "Postfach") : d, anbieter: .eigener,
                             imap: Mailserver(imap, 993), smtp: Mailserver(smtpVorschlag(imap: imap, domain: d), 465), gesendetAblegen: true)
        }
    }

    static func smtpVorschlag(imap: String, domain: String) -> String {
        if imap.hasPrefix("imap.") { return "smtp." + imap.dropFirst(5) }
        if imap.hasPrefix("secureimap.") { return "securesmtp." + imap.dropFirst(11) }
        return domain.isEmpty ? imap : "smtp.\(domain)"
    }

    /// S-054: das eine Postfach aus S-032 zieht in die Liste um; die Adresse bleibt (sie ist der Schlüssel im Schlüsselbund).
    public static func ausAltem(_ alt: Postfach) -> Mailkonto {
        let host = alt.server.lowercased()
        let anbieter: Mailanbieter = host == "imap.gmail.com" ? .gmail : host == "imap.ionos.de" ? .ionos : .eigener
        var konto = neu(adresse: alt.adresse, anbieter: anbieter)
        if anbieter == .eigener {
            konto.imap = Mailserver(alt.server, alt.port)
            konto.smtp = Mailserver(smtpVorschlag(imap: alt.server, domain: domain(alt.adresse) ?? ""), 465)
        }
        return konto
    }

    public var istGmail: Bool { anbieter == .gmail || imap.host.lowercased() == "imap.gmail.com" }

    /// Google zeigt App-Passwörter in Vierergruppen; angemeldet wird ohne die Leerzeichen.
    public func passwort(_ eingabe: String) -> String {
        istGmail ? eingabe.filter { !$0.isWhitespace } : eingabe
    }

    /// Muss Mothership sich neu verbinden (Liste und Ordner neu holen)? Nur bei anderer Adresse oder anderen Servern;
    /// Name, Absendername, Signatur und die Gesendet-Ablage ändern an der Verbindung nichts.
    public static func brauchtNeueVerbindung(_ alt: Mailkonto, _ neu: Mailkonto) -> Bool {
        alt.adresse.lowercased() != neu.adresse.lowercased() || alt.imap != neu.imap || alt.smtp != neu.smtp
    }

    public enum Problem: Sendable, Equatable { case adresse, imap, smtp, doppelt }

    public static func pruefen(_ k: Mailkonto, andere: [Mailkonto] = []) -> Problem? {
        guard domain(k.adresse) != nil, !k.adresse.contains(where: \.isWhitespace) else { return .adresse }
        func gueltig(_ s: Mailserver) -> Bool {
            let erlaubt = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-")
            return !s.host.isEmpty && s.host.unicodeScalars.allSatisfy(erlaubt.contains) && s.host.contains(".") && (1...65_535).contains(s.port)
        }
        guard gueltig(k.imap) else { return .imap }
        guard gueltig(k.smtp) else { return .smtp }
        if andere.contains(where: { $0.id != k.id && $0.adresse.lowercased() == k.adresse.lowercased() }) { return .doppelt }
        return nil
    }
}

/// Die gespeicherte Liste der Postfächer.
public enum Mailkonten {
    /// Gibt es noch keine Liste, aber das alte eine Postfach, zieht es um (einmal: danach gibt es die Liste, auch leer).
    public static func laden(liste: [Mailkonto]?, alt: Postfach?) -> (konten: [Mailkonto], umgezogen: Bool) {
        if let liste { return (liste, false) }
        guard let alt, !alt.adresse.isEmpty else { return ([], false) }
        return ([Mailkonto.ausAltem(alt)], true)
    }

    /// Alle Server, an die der Zweck „E-Mail“ darf: IMAP und SMTP jedes Postfachs, klein geschrieben.
    public static func server(_ konten: [Mailkonto]) -> Set<String> {
        Set(konten.flatMap { [$0.imap.host.lowercased(), $0.smtp.host.lowercased()] }.filter { !$0.isEmpty })
    }
}
