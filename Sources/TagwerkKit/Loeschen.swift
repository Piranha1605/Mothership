import Foundation

/// Die Regeln für das Löschen von Terminen und das Zurückholen mit Rückgängig.
public enum Loeschen {
    /// Löscht den Termin; die Rückgabe ist alles, was Rückgängig zum Zurückholen braucht.
    @MainActor
    public static func ausfuehren(_ termin: Termin, wiederholung: Wiederholung,
                                  in speicher: KalenderSpeicher) throws -> Termin {
        guard Verschieben.sperrgrund(termin) == nil else { throw SpeicherFehler.nichtAenderbar }
        try speicher.loeschen(termin, wiederholung: wiederholung)
        return termin
    }

    /// Legt einen gelöschten Termin mit allen Angaben wieder an; der Kalender gibt ihm eine neue Kennung.
    @MainActor
    public static func wiederherstellen(_ termin: Termin, in speicher: KalenderSpeicher) throws -> Termin {
        // Ein zurückgeholtes Vorkommen steht danach für sich; die Serie kennt es nicht mehr.
        var neu = termin
        neu.id = UUID().uuidString
        neu.wiederkehrend = false
        // Sonst entstünde eine zweite Serie neben der alten (S-036).
        neu.rhythmus = .nie
        neu.regel = nil
        return try speicher.sichern(neu, wiederholung: .nurDieser, bisherBeginn: nil)
    }
}
