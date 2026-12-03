import Foundation

/// Feintuning 7: alle Geheimnisse von Mothership (Postfach-Passwörter, Schlüssel für Claude Code) in einem einzigen
/// Eintrag des Schlüsselbunds, höchstens einmal je Start gelesen.
///
/// Warum: macOS merkt sich die Erlaubnis für eine selbst signierte App je Build (Partitionsliste mit dem Fingerabdruck
/// des Builds). Nach jedem Update fragt es darum neu, bisher je Eintrag und je Lesen. Mit einem Eintrag und dem
/// Zwischenspeicher fragt es nach einem Update genau einmal.
///
/// Die Ablage (echter Schlüsselbund oder Arbeitsspeicher) kommt von außen; hier steht nur die Regel.
public protocol TresorAblage {
    /// Der Tresor als Daten; nil, wenn es keinen gibt. Wirft, wenn macOS den Zugriff nicht gibt (gesperrt, abgelehnt).
    func tresorLesen() throws -> Data?
    func tresorSchreiben(_ daten: Data) -> Bool
    /// Die Einträge von früher (einer je Geheimnis), nur die Namen: das fragt nie nach.
    func alteEintraege() -> [(dienst: String, konto: String)]
    func altLesen(dienst: String, konto: String) throws -> String?
    func altLoeschen(dienst: String, konto: String)
}

public struct TresorGesperrt: Error {
    public init() {}
}

public final class Tresor {
    public enum Stand: Equatable {
        case gefunden(String), keiner, gesperrt
    }

    /// Nach einer Ablehnung oder einem gesperrten Schlüsselbund erst nach dieser Zeit wieder fragen.
    public static let wartenNachSperre: TimeInterval = 300

    private let ablage: TresorAblage
    private let jetzt: () -> Date
    private var werte: [String: String]?
    private var gesperrtSeit: Date?
    /// Wie oft wirklich im Schlüsselbund gelesen wurde (Tresor oder alte Einträge).
    public private(set) var lesungen = 0

    public init(ablage: TresorAblage, jetzt: @escaping () -> Date = Date.init) {
        self.ablage = ablage
        self.jetzt = jetzt
    }

    static func schluessel(_ dienst: String, _ konto: String) -> String { dienst + "/" + konto }

    public func lesen(dienst: String, konto: String) -> Stand {
        guard let werte = laden() else { return .gesperrt }
        return werte[Self.schluessel(dienst, konto)].map { .gefunden($0) } ?? .keiner
    }

    @discardableResult
    public func sichern(_ wert: String, dienst: String, konto: String) -> Bool {
        guard var neu = laden() else { return false }
        neu[Self.schluessel(dienst, konto)] = wert
        guard schreiben(neu) else { return false }
        werte = neu
        return true
    }

    public func loeschen(dienst: String, konto: String) {
        ablage.altLoeschen(dienst: dienst, konto: konto)
        guard var neu = laden(), neu[Self.schluessel(dienst, konto)] != nil else { return }
        neu[Self.schluessel(dienst, konto)] = nil
        if schreiben(neu) { werte = neu }
    }

    /// Einmal je Start: den Tresor lesen; gibt es keinen, die alten Einträge einmal übernehmen. Die alten bleiben liegen
    /// (für eine ältere Mothership); gelesen werden sie danach nie mehr.
    private func laden() -> [String: String]? {
        if let werte { return werte }
        if let seit = gesperrtSeit, jetzt().timeIntervalSince(seit) < Self.wartenNachSperre { return nil }
        do {
            lesungen += 1
            if let daten = try ablage.tresorLesen() {
                // Unlesbar: lieber gesperrt als einen leeren Tresor über die Geheimnisse schreiben.
                guard let gelesen = try? JSONDecoder().decode([String: String].self, from: daten) else { throw TresorGesperrt() }
                werte = gelesen
            } else {
                var neu: [String: String] = [:]
                for alt in ablage.alteEintraege() {
                    lesungen += 1
                    if let wert = try ablage.altLesen(dienst: alt.dienst, konto: alt.konto), !wert.isEmpty {
                        neu[Self.schluessel(alt.dienst, alt.konto)] = wert
                    }
                }
                if !neu.isEmpty, !schreiben(neu) { throw TresorGesperrt() }
                werte = neu
            }
            gesperrtSeit = nil
            return werte
        } catch {
            gesperrtSeit = jetzt()
            return nil
        }
    }

    private func schreiben(_ neu: [String: String]) -> Bool {
        guard let daten = try? JSONEncoder().encode(neu) else { return false }
        return ablage.tresorSchreiben(daten)
    }
}

/// Eine Ablage im Arbeitsspeicher: für den Prüfmodus der App und die Tests. Zählt, wie oft gelesen wurde.
public final class SpeicherAblage: TresorAblage {
    public var tresor: Data?
    public var alte: [String: String] = [:]
    public var gesperrt = false
    public private(set) var tresorGelesen = 0

    public init() {}

    public func tresorLesen() throws -> Data? {
        if gesperrt { throw TresorGesperrt() }
        tresorGelesen += 1
        return tresor
    }

    public func tresorSchreiben(_ daten: Data) -> Bool {
        if gesperrt { return false }
        tresor = daten
        return true
    }

    public func alteEintraege() -> [(dienst: String, konto: String)] {
        alte.keys.sorted().compactMap { schluessel in
            guard let trenner = schluessel.firstIndex(of: "/") else { return nil }
            return (String(schluessel[..<trenner]), String(schluessel[schluessel.index(after: trenner)...]))
        }
    }

    public func altLesen(dienst: String, konto: String) throws -> String? {
        if gesperrt { throw TresorGesperrt() }
        return alte[Tresor.schluessel(dienst, konto)]
    }

    public func altLoeschen(dienst: String, konto: String) {
        alte[Tresor.schluessel(dienst, konto)] = nil
    }
}
