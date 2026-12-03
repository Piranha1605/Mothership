import Darwin
import Foundation

/// S-086: ob ein Rechnername auf diesem Mac oder im eigenen Netz landet. Der Name allein sagt das nicht immer
/// („intranet.firma.de“ oder ein fremder Name mit der Adresse des Routers): darum zählt die Adresse, die der Name ergibt.
public enum Netzadresse {
    /// Eine Adresse auf diesem Mac, im eigenen Netz oder sonst nicht im Internet (Loopback, privat, Link-Local, CGNAT, ULA).
    public static func privat(_ ip: String) -> Bool {
        var v4 = in_addr()
        if inet_pton(AF_INET, ip, &v4) == 1 { return privat4(UInt32(bigEndian: v4.s_addr)) }
        var v6 = in6_addr()
        guard inet_pton(AF_INET6, ip, &v6) == 1 else { return true }
        let b = withUnsafeBytes(of: v6) { Array($0) }
        if b.allSatisfy({ $0 == 0 }) || (b[0..<15].allSatisfy { $0 == 0 } && b[15] == 1) { return true }
        // IPv4 in IPv6 (::ffff:a.b.c.d)
        if b[0..<10].allSatisfy({ $0 == 0 }) && b[10] == 0xff && b[11] == 0xff {
            return privat4(UInt32(b[12]) << 24 | UInt32(b[13]) << 16 | UInt32(b[14]) << 8 | UInt32(b[15]))
        }
        if b[0] & 0xfe == 0xfc { return true }                 // fc00::/7
        if b[0] == 0xfe && b[1] & 0xc0 == 0x80 { return true } // fe80::/10
        return false
    }

    private static func privat4(_ a: UInt32) -> Bool {
        func in_(_ netz: UInt32, _ bits: UInt32) -> Bool { a >> (32 - bits) == netz >> (32 - bits) }
        return in_(0x0000_0000, 8) || in_(0x0A00_0000, 8) || in_(0x7F00_0000, 8) || in_(0xA9FE_0000, 16)
            || in_(0xAC10_0000, 12) || in_(0xC0A8_0000, 16) || in_(0x6440_0000, 10) || a >= 0xE000_0000
    }

    /// Die Adressen, die ein Name ergibt (leer, wenn er keine ergibt).
    public static func aufloesen(_ rechner: String) -> [String] {
        var hinweise = addrinfo()
        hinweise.ai_socktype = SOCK_STREAM
        var ergebnis: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(rechner, "443", &hinweise, &ergebnis) == 0, let erstes = ergebnis else { return [] }
        defer { freeaddrinfo(erstes) }
        var adressen: [String] = []
        var zeiger: UnsafeMutablePointer<addrinfo>? = erstes
        while let eintrag = zeiger?.pointee {
            var puffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if let adresse = eintrag.ai_addr,
               getnameinfo(adresse, eintrag.ai_addrlen, &puffer, socklen_t(puffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                adressen.append(String(decoding: puffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
            }
            zeiger = eintrag.ai_next
        }
        return adressen
    }

    /// Ergibt der Name eine Adresse im eigenen Netz? Ein Name ohne Adresse zählt nicht (die Anfrage scheitert dann ohnehin).
    public static func zeigtInsEigeneNetz(_ rechner: String) -> Bool {
        aufloesen(rechner).contains(where: privat)
    }
}
