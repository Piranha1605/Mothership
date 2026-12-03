import Foundation

/// S-107: wann die KI eine Datei lesen darf. Der private Ordner (aus dem Wiki und aus den Einstellungen) und
/// Schlüsseldateien gehen an keine KI, auch nicht an die auf dem Mac. Text, der wie ein Schlüssel aussieht, geht nicht zu
/// Claude. Claude bekommt Dateien nur, wenn die Person „KI fragen“ wählt, nie von selbst („Immer“ gilt nur auf dem Mac).
public enum Dateifrage {
    public enum Sperre: Equatable, Sendable {
        case privat
        case geheimnis
        case claudeNurGefragt

        public func satz(_ name: String) -> String {
            switch self {
            case .privat: String(localized: "„\(name)“ liegt in einem privaten Ordner; keine KI liest es.")
            case .geheimnis: String(localized: "„\(name)“ enthält etwas wie einen Schlüssel oder ein Passwort; die KI liest es nicht.")
            case .claudeNurGefragt: String(localized: "„\(name)“ geht nur zu Claude, wenn du „KI fragen“ wählst.")
            }
        }
    }

    /// Ordner und Namen, die Schlüssel enthalten.
    static let geheimeOrdner: Set<String> = [".ssh", ".gnupg", "secrets", "secret", "keychains", ".aws", ".kube"]
    static let geheimeNamen: Set<String> = [".netrc", ".npmrc", ".pypirc", "id_rsa", "id_dsa", "id_ecdsa", "id_ed25519", "credentials"]
    static let geheimeEndungen: Set<String> = ["pem", "key", "p12", "pfx", "keychain", "keychain-db", "kdbx", "asc"]

    /// Darf eine KI die Datei an `pfad` lesen? `privat`: die privaten Ordner (volle Pfade).
    /// `automatisch`: die Datei käme ohne „KI fragen“ mit (Einstellung „Immer“).
    public static func sperre(pfad: String, privat: [String], claude: Bool, automatisch: Bool) -> Sperre? {
        let klein = pfad.lowercased()
        for ordner in privat.map({ $0.lowercased().trimmingSuffix("/") }) where !ordner.isEmpty {
            if klein == ordner || klein.hasPrefix(ordner + "/") { return .privat }
        }
        let teile = klein.split(separator: "/").map(String.init)
        if teile.dropLast().contains(where: geheimeOrdner.contains) { return .geheimnis }
        if let name = teile.last {
            let endung = (name as NSString).pathExtension
            if geheimeNamen.contains(name) || name == ".env" || name.hasPrefix(".env.") || geheimeOrdner.contains(name)
                || geheimeEndungen.contains(endung) || name.hasSuffix(".keychain-db") {
                return .geheimnis
            }
        }
        if claude && automatisch { return .claudeNurGefragt }
        return nil
    }

    /// Der Text einer Datei: sieht etwas wie ein Schlüssel aus, geht er nicht zu Claude.
    public static func textSperre(_ text: String, claude: Bool) -> Sperre? {
        claude && Cloudsperre.geheimnis(text) ? .geheimnis : nil
    }

    /// Eine Datei, wie die KI sie bekommt.
    public struct Anhang: Equatable, Sendable {
        public let name: String
        public let text: String
        public init(name: String, text: String) {
            self.name = name
            self.text = text
        }
    }

    public static let gekuerztHinweis = "[…gekürzt]"

    /// Die Anweisungen an die KI: antworte aus diesen Dateien. Zusammen höchstens `grenze` Zeichen Dateitext (kleine
    /// Modelle auf dem Mac haben wenig Platz); jede Datei bekommt ihren Teil.
    public static func anweisungen(_ anhaenge: [Anhang], grenze: Int = 8_000) -> String {
        let jeDatei = anhaenge.isEmpty ? grenze : max(grenze / anhaenge.count, 200)
        let teile = anhaenge.map { anhang in
            let text = anhang.text.count > jeDatei ? String(anhang.text.prefix(jeDatei)) + "\n" + gekuerztHinweis : anhang.text
            return "### \(anhang.name)\n\(text)"
        }
        return """
        Die Person hat diese Dateien gewählt und fragt dazu. Antworte aus ihrem Inhalt, kurz und genau. Steht die Antwort \
        nicht darin, sag das. Nenne die Datei, aus der etwas stammt.
        \(Textsprache.antwortSprache)

        \(teile.joined(separator: "\n\n"))
        """
    }
}

/// S-107: Ausgewählte Dateien der KI zeigen: nur nach „KI fragen“ (Vorgabe) oder bei jeder Frage, aber nur der KI auf dem Mac.
public enum DateienZeigen: String, Codable, Sendable, CaseIterable {
    case nurGefragt, immer
}

private extension String {
    func trimmingSuffix(_ ende: String) -> String {
        var s = self
        while s.count > 1 && s.hasSuffix(ende) { s.removeLast(ende.count) }
        return s
    }
}
