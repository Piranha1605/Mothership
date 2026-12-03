import Foundation

/// Die Regeln für eine neue Aufgabe.
public enum NeueAufgabe {
    /// Ein Vorschlag: im Kalender mit dem angeklickten Tag als Datum (ohne Uhrzeit), sonst ohne Datum.
    public static func vorschlag(tag: Date?, kalender: Calendar = Monatsraster.kalender()) -> Aufgabe {
        Aufgabe(id: UUID().uuidString, titel: "", faellig: tag.map { kalender.startOfDay(for: $0) })
    }

    /// Ohne Titel wird nicht angelegt.
    public static func pruefen(_ aufgabe: Aufgabe) -> EntwurfFehler? {
        aufgabe.titel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .titelFehlt : nil
    }
}
