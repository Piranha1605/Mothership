import Foundation

/// Wie viel Arbeitsspeicher die KI gerade braucht (S-035).
public enum KIAnteil: Sendable, Equatable {
    /// Die KI ist aus.
    case aus
    /// Die KI ist an, aber der Chat hat kein Modell.
    case keinModell
    /// Die Apple-KI: der Mac teilt ihren Speicher selbst ein und sagt keine Zahl.
    case apple
    /// Ein eigenes KI-Programm mit den geladenen Modellen.
    case programm(bytes: Int64, modelle: [String])
    /// Das Programm sagt es nicht (LM Studio) oder antwortet nicht.
    case unbekannt

    private struct PS: Decodable { struct M: Decodable { let name: String; let size: Int64? }; let models: [M] }

    /// Aus Ollamas `/api/ps`.
    public static func programm(aus data: Data) throws -> KIAnteil {
        let ps = try JSONDecoder().decode(PS.self, from: data)
        return .programm(bytes: ps.models.reduce(0) { $0 + ($1.size ?? 0) }, modelle: ps.models.map(\.name))
    }

    public struct Zeile: Sendable, Equatable {
        public let wert: String
        /// Anteil am ganzen Arbeitsspeicher; nil ohne Zahl.
        public let anteil: Double?
        public let detail: String?
        public let vorlesen: String
    }

    public static func zeile(_ a: KIAnteil, speicherGesamt: Int64) -> Zeile {
        switch a {
        case .aus: return Zeile(wert: String(localized: "aus"), anteil: nil, detail: nil, vorlesen: String(localized: "KI: aus"))
        case .keinModell: return Zeile(wert: String(localized: "kein Modell gewählt"), anteil: nil, detail: nil, vorlesen: String(localized: "KI: kein Modell gewählt"))
        case .apple:
            return Zeile(wert: String(localized: "teilt macOS selbst ein"), anteil: nil, detail: String(localized: "Apple-KI"),
                         vorlesen: String(localized: "KI: Apple-KI, den Arbeitsspeicher teilt macOS selbst ein"))
        case .unbekannt:
            return Zeile(wert: String(localized: "keine Angabe"), anteil: nil, detail: nil,
                         vorlesen: String(localized: "KI: dein KI-Programm sagt nicht, wie viel Speicher es braucht"))
        case .programm(let bytes, let roh):
            let modelle = roh.map { $0.hasSuffix(":latest") ? String($0.dropLast(7)) : $0 }
            guard !modelle.isEmpty, bytes > 0 else {
                return Zeile(wert: String(localized: "kein Modell geladen"), anteil: nil, detail: nil, vorlesen: String(localized: "KI: kein Modell geladen"))
            }
            let gb = Systemanzeige.groesse(bytes, .binaer)
            let anteil = speicherGesamt > 0 ? Double(bytes) / Double(speicherGesamt) : nil
            let liste = modelle.joined(separator: ", ")
            // Je Fall ein ganzer Satz, damit jede Sprache ihn richtig bauen kann.
            let vorlesen: String = switch anteil {
            case .some(let x) where abs(x - 0.25) < 0.005: String(localized: "KI: \(gb) Arbeitsspeicher, ein Viertel, für \(liste)")
            case .some(let x) where abs(x - 0.5) < 0.005: String(localized: "KI: \(gb) Arbeitsspeicher, die Hälfte, für \(liste)")
            case .some(let x): String(localized: "KI: \(gb) Arbeitsspeicher, \(Int((x * 100).rounded())) Prozent, für \(liste)")
            case .none: String(localized: "KI: \(gb) Arbeitsspeicher, für \(liste)")
            }
            return Zeile(wert: gb, anteil: anteil, detail: liste, vorlesen: vorlesen)
        }
    }
}
