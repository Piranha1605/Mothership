import Foundation

/// Dates as the app shows them, in German: "30.11.2026, 14:03".
public enum DateText {
    private static let german = Locale(identifier: "de_DE")

    /// The **Geändert** date of a model, like the Finder's list: day, month, year and time.
    public static func format(_ date: Date) -> String {
        date.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
            .locale(german))
    }

    /// The day alone, for the column „Geändert“ in the list: "30.11.2026".
    public static func day(_ date: Date) -> String {
        date.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(german))
    }
}

/// Counts as the app shows them, with German thousands points: "131.072".
public enum NumberText {
    public static func format(_ value: Int) -> String {
        value.formatted(.number.locale(Locale(identifier: "de_DE")))
    }
}
