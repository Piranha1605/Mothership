import Foundation

/// Die Widgets der Startseite, in der Reihenfolge für eine neue Startseite. Eine gespeicherte Reihenfolge
/// bekommt neue Widgets hinten dazu (`Widgetreihe.laden`).
public enum WidgetArt: String, CaseIterable, Sendable, Identifiable {
    case heute, dringend, wetter, monat, system, notizen
    /// Der Morgenüberblick (S-031).
    case morgen

    public var id: String { rawValue }
}

/// Wohin ein Widget rückt.
public enum Richtung: Int, Sendable {
    case nachVorne = -1, nachHinten = 1
}

/// Die Regel für die Reihenfolge der Widgets: verschieben, speichern, laden.
public enum Widgetreihe {
    /// Setzt `art` an die Stelle `index`; die anderen rücken nach.
    public static func verschieben(_ reihe: [WidgetArt], _ art: WidgetArt, an index: Int) -> [WidgetArt] {
        var neu = reihe.filter { $0 != art }
        neu.insert(art, at: min(Swift.max(index, 0), neu.count))
        return neu
    }

    /// Ob das Widget in diese Richtung noch Platz hat.
    public static func kann(_ reihe: [WidgetArt], _ art: WidgetArt, _ richtung: Richtung) -> Bool {
        guard let i = reihe.firstIndex(of: art) else { return false }
        return reihe.indices.contains(i + richtung.rawValue)
    }

    /// Zum Speichern: „monat,heute,dringend“.
    public static func text(_ reihe: [WidgetArt]) -> String { reihe.map(\.rawValue).joined(separator: ",") }

    /// Aus dem Gespeicherten: unbekannte Namen fallen weg, fehlende Widgets kommen hinten dazu.
    public static func laden(_ text: String?) -> [WidgetArt] {
        var reihe: [WidgetArt] = []
        for name in (text ?? "").split(separator: ",") {
            if let art = WidgetArt(rawValue: String(name)), !reihe.contains(art) { reihe.append(art) }
        }
        return reihe + WidgetArt.allCases.filter { !reihe.contains($0) }
    }
}
