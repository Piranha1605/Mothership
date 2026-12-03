import Foundation

/// Was beim Anlegen eines Termins fehlt oder nicht stimmt.
public enum EntwurfFehler: Sendable, Equatable {
    case titelFehlt, endeVorBeginn
}

/// Die Regeln für einen neuen Termin.
public enum NeuerTermin {
    /// So lange dauert ein neuer Termin, wenn die Person nichts anderes wählt.
    public static let standardDauer: TimeInterval = 3600

    /// Ein Vorschlag für die Klickstelle: der Tag, und in Woche und Tag die angeklickte Viertelstunde.
    /// Ohne Uhrzeit (Monat, ⌘N): 9:00.
    public static func vorschlag(tag: Date, minuten: Double?, kalender: Calendar = Monatsraster.kalender()) -> Termin {
        // Die angeklickte Viertelstunde (abgerundet), nach der Uhr.
        let viertel = minuten.map { Int(($0 / 15).rounded(.down)) * 15 } ?? 9 * 60
        let start = kalender.startOfDay(for: tag)
        let beginn = Verschieben.uhrzeit(min(max(viertel, 0), 23 * 60 + 45), am: start, kalender) ?? start
        // Eine Dauer ist verstrichene Zeit (eine Stunde bleibt eine Stunde); Positionen rechnen nach der Uhr.
        return Termin(id: UUID().uuidString, titel: "", beginn: beginn, ende: beginn.addingTimeInterval(standardDauer))
    }

    /// Prüft einen Entwurf vor dem Anlegen.
    public static func pruefen(_ termin: Termin) -> EntwurfFehler? {
        if termin.titel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .titelFehlt }
        if termin.ende < termin.beginn { return .endeVorBeginn }
        return nil
    }
}
