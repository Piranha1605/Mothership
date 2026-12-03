import SwiftUI

/// Die Seiten der Seitenleiste. Der Bildermodus geht durch jeden Fall.
enum SidebarItem: String, CaseIterable, Identifiable {
    case startseite, kalender, aufgaben, notizen, wiki, dateien, agenten

    var id: String { rawValue }

    var title: String {
        switch self {
        case .startseite: String(localized: "Startseite")
        case .kalender: String(localized: "Kalender")
        case .aufgaben: String(localized: "Aufgaben")
        case .notizen: String(localized: "Notizen")
        case .wiki: String(localized: "Wiki")
        case .dateien: String(localized: "Dateien")
        case .agenten: String(localized: "Agenten")
        }
    }

    var symbol: String {
        switch self {
        case .startseite: "house"
        case .kalender: "calendar"
        case .aufgaben: "checklist"
        case .notizen: "note.text"
        case .wiki: "books.vertical"
        case .dateien: "folder"
        case .agenten: "person.2.wave.2"
        }
    }

    /// Das Kürzel im Menü Darstellung: ⌥⌘1 bis ⌥⌘5; Wiki ⌥⌘9 (6 bis 8 sind Modelle, Laden, E-Mail), Dateien ⌥⌘0.
    var taste: KeyEquivalent {
        switch self {
        case .startseite: "1"
        case .kalender: "2"
        case .aufgaben: "3"
        case .notizen: "4"
        case .wiki: "9"
        case .dateien: "0"
        case .agenten: "5"
        }
    }
}
