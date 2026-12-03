import SwiftUI

/// Die Seiten der Seitenleiste. Der Bildermodus geht durch jeden Fall.
enum SidebarItem: String, CaseIterable, Identifiable {
    case startseite, kalender, aufgaben, notizen, wiki, dateien, agenten
    /// Feintuning 20: der Abschnitt „KI“ der Seitenleiste.
    case ki, testcenter

    var id: String { rawValue }

    /// Die Seiten oben in der Seitenleiste (ohne Überschrift).
    static let hauptseiten: [SidebarItem] = [.startseite, .kalender, .aufgaben, .notizen, .wiki, .dateien, .agenten]
    /// Feintuning 20: die Seiten im Abschnitt „KI“, zwischen E-Mail und Modellen.
    static let kiSeiten: [SidebarItem] = [.ki, .testcenter]

    var title: String {
        switch self {
        case .startseite: String(localized: "Startseite")
        case .kalender: String(localized: "Kalender")
        case .aufgaben: String(localized: "Aufgaben")
        case .notizen: String(localized: "Notizen")
        case .wiki: String(localized: "Wiki")
        case .dateien: String(localized: "Dateien")
        case .agenten: String(localized: "Agenten")
        case .ki: String(localized: "KI-Übersicht")
        case .testcenter: String(localized: "Testcenter")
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
        case .ki: "sparkles"
        case .testcenter: "testtube.2"
        }
    }

    /// Das Kürzel im Menü Darstellung: ⌥⌘1 bis ⌥⌘5; Wiki ⌥⌘9 (6 bis 8 sind Modelle, Laden, E-Mail), Dateien ⌥⌘0;
    /// die Seiten der KI ⌃⌘8 und ⌃⌘9 (Feintuning 20, die Ziffern mit ⌥⌘ sind alle vergeben, ⌃⌘0 bis ⌃⌘3 gehören den Absatzstilen).
    var taste: KeyEquivalent {
        switch self {
        case .startseite: "1"
        case .kalender: "2"
        case .aufgaben: "3"
        case .notizen: "4"
        case .wiki: "9"
        case .dateien: "0"
        case .agenten: "5"
        case .ki: "8"
        case .testcenter: "9"
        }
    }

    var tasten: EventModifiers {
        SidebarItem.kiSeiten.contains(self) ? [.command, .control] : [.command, .option]
    }
}
