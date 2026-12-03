import AppKit
import SwiftUI
import TagwerkKit

/// Zeigt den Inhalt erst, wenn Mothership an die Datenquelle darf. Vorher eine Erklärung mit „Weiter“,
/// nach einem Nein die Seite „Zugriff fehlt“ mit dem Weg in die Systemeinstellungen.
struct ZugriffsTor<Inhalt: View>: View {
    @Environment(AppModel.self) private var model
    let quelle: Datenquelle
    @ViewBuilder var inhalt: () -> Inhalt

    var body: some View {
        switch model.zugriff[quelle] ?? .nieGefragt {
        case .erlaubt:
            inhalt()
        case .nieGefragt:
            ContentUnavailableView {
                Label(quelle.frageTitel, systemImage: quelle.symbol)
            } description: {
                Text(quelle.erklaerung)
            } actions: {
                Button("Weiter") { Task { await model.zugriffErbitten(quelle) } }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        case .abgelehnt, .nurSchreiben:
            ContentUnavailableView {
                Label(quelle.fehltTitel, systemImage: "lock")
            } description: {
                Text(quelle.fehltText)
                if model.zugriff[quelle] == .nurSchreiben {
                    Text("Bisher darf Mothership nur Neues hinzufügen. Wähle dort „Voller Zugriff“.")
                }
            } actions: {
                Button("Systemeinstellungen öffnen") { NSWorkspace.shared.open(quelle.einstellungen) }
            }
        case .eingeschraenkt:
            ContentUnavailableView {
                Label(quelle.fehltTitel, systemImage: "lock")
            } description: {
                Text("Auf diesem Mac ist der Zugriff gesperrt, zum Beispiel durch eine Verwaltung. Frag die Person, die den Mac betreut.")
            }
        }
    }
}

extension Datenquelle {
    var symbol: String { self == .kalender ? "calendar" : "checklist" }

    var frageTitel: String {
        self == .kalender ? String(localized: "Zugriff auf deinen Kalender") : String(localized: "Zugriff auf deine Erinnerungen")
    }

    var erklaerung: String {
        switch self {
        case .kalender: String(localized: "Damit Mothership deine Termine zeigen und verschieben kann, braucht es Zugriff auf deinen Kalender.")
        case .erinnerungen: String(localized: "Damit Mothership deine Aufgaben zeigen und abhaken kann, braucht es Zugriff auf deine Erinnerungen.")
        }
    }

    var fehltTitel: String {
        self == .kalender ? String(localized: "Kein Zugriff auf deinen Kalender") : String(localized: "Kein Zugriff auf deine Erinnerungen")
    }

    var fehltText: String {
        switch self {
        case .kalender: String(localized: "Mothership kann deine Termine erst zeigen, wenn du es in den Systemeinstellungen erlaubst.")
        case .erinnerungen: String(localized: "Mothership kann deine Aufgaben erst zeigen, wenn du es in den Systemeinstellungen erlaubst.")
        }
    }

    var einstellungen: URL {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?\(self == .kalender ? "Privacy_Calendars" : "Privacy_Reminders")")!
    }
}
