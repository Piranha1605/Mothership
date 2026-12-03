import Foundation
import Security
import TagwerkKit

/// Geheimnisse im Schlüsselbund des Mac: der Schlüssel für Claude Code (S-039), die Passwörter der Postfächer (S-032).
/// Feintuning 7: alle in einem Eintrag, höchstens einmal je Start gelesen (Regel in `Tresor`); nach einem Update fragt
/// macOS so genau einmal. Im Prüfmodus nur im Arbeitsspeicher.
enum Schluesselbund {
    static let dienst = "com.mothership.mac.connector"
    static let maildienst = "com.mothership.mac.mail"

    typealias Stand = Tresor.Stand

    /// Im Prüfmodus der Arbeitsspeicher, sonst der Schlüsselbund.
    static let tresor = Tresor(ablage: Store.isOverridden ? SpeicherAblage() : SchluesselbundAblage())

    static func lesen(dienst: String = dienst, konto: String = "claude-code") -> Stand {
        tresor.lesen(dienst: dienst, konto: konto)
    }

    @discardableResult
    static func sichern(_ wert: String, dienst: String = dienst, konto: String = "claude-code") -> Bool {
        tresor.sichern(wert, dienst: dienst, konto: konto)
    }

    static func loeschen(dienst: String, konto: String) {
        tresor.loeschen(dienst: dienst, konto: konto)
    }
}

/// Der echte Schlüsselbund: ein Eintrag „Mothership“ für alles, dazu die alten Einträge je Geheimnis (nur zum Umzug).
struct SchluesselbundAblage: TresorAblage {
    static let tresorDienst = "com.mothership.mac.tresor"
    static let tresorKonto = "Mothership"

    private func eintrag(_ dienst: String, _ konto: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: dienst, kSecAttrAccount as String: konto]
    }

    private func daten(_ dienst: String, _ konto: String) throws -> Data? {
        var frage = eintrag(dienst, konto)
        frage[kSecReturnData as String] = true
        var ergebnis: CFTypeRef?
        switch SecItemCopyMatching(frage as CFDictionary, &ergebnis) {
        case errSecSuccess: return ergebnis as? Data
        case errSecItemNotFound: return nil
        default: throw TresorGesperrt()
        }
    }

    func tresorLesen() throws -> Data? {
        try daten(Self.tresorDienst, Self.tresorKonto)
    }

    func tresorSchreiben(_ neu: Data) -> Bool {
        let ziel = eintrag(Self.tresorDienst, Self.tresorKonto)
        let stand = SecItemUpdate(ziel as CFDictionary, [kSecValueData as String: neu] as CFDictionary)
        guard stand == errSecItemNotFound else { return stand == errSecSuccess }
        var anlegen = ziel
        anlegen[kSecValueData as String] = neu
        anlegen[kSecAttrLabel as String] = "Mothership"
        anlegen[kSecAttrDescription as String] = String(localized: "Passwörter und Schlüssel von Mothership")
        anlegen[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(anlegen as CFDictionary, nil) == errSecSuccess
    }

    /// Nur die Namen (Attribute): dafür fragt macOS nicht.
    func alteEintraege() -> [(dienst: String, konto: String)] {
        [Schluesselbund.dienst, Schluesselbund.maildienst].flatMap { dienst -> [(dienst: String, konto: String)] in
            var frage: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: dienst,
                                        kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitAll]
            frage[kSecReturnData as String] = false
            var ergebnis: CFTypeRef?
            guard SecItemCopyMatching(frage as CFDictionary, &ergebnis) == errSecSuccess,
                  let liste = ergebnis as? [[String: Any]] else { return [] }
            return liste.compactMap { ($0[kSecAttrAccount as String] as? String).map { (dienst, $0) } }
        }
    }

    func altLesen(dienst: String, konto: String) throws -> String? {
        try daten(dienst, konto).flatMap { String(data: $0, encoding: .utf8) }
    }

    func altLoeschen(dienst: String, konto: String) {
        SecItemDelete(eintrag(dienst, konto) as CFDictionary)
    }
}
