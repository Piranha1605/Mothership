import Foundation

/// S-037: In welcher Sprache Mothership schreibt und Daten zeigt: Deutsch oder Englisch, wie der Mac.
/// Die App setzt sie beim Start nach ihrer gewählten Übersetzung; Tests bleiben auf Deutsch.
public enum Textsprache {
    nonisolated(unsafe) public static var locale = Locale(identifier: "de_DE")

    public static var englisch: Bool { locale.language.languageCode == .english }

    /// Die Sprache für den Start der App: die Übersetzung, die macOS für Mothership gewählt hat,
    /// mit der Region des Mac (für Uhrzeit-Schreibweise und Wochenbeginn bleibt Mothership bei Montag).
    public static func ausDemSystem(uebersetzung: String?, region: Locale.Region? = Locale.current.region) -> Locale {
        let sprache = uebersetzung?.hasPrefix("en") == true ? "en" : "de"
        let land = region?.identifier ?? (sprache == "en" ? "US" : "DE")
        return Locale(identifier: "\(sprache)_\(land)")
    }

    /// Ein Datumsformat für Text, den die Person liest, aus einer Vorlage („EEEEdMMMM“, „jmm“) in der Sprache von
    /// Mothership: auf Deutsch „Samstag, 28. November“ und „10:00“, auf Englisch „Saturday, November 28“ und „10:00 AM“.
    public static func format(_ vorlage: String, kalender: Calendar) -> DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        f.calendar = kalender
        f.timeZone = kalender.timeZone
        f.setLocalizedDateFormatFromTemplate(vorlage)
        return f
    }

    /// Ein Satz für die KI: in welcher Sprache sie antworten soll.
    public static var antwortSprache: String {
        englisch ? "Antworte immer auf Englisch (the person uses Mothership in English)." : "Antworte immer auf Deutsch."
    }
}
