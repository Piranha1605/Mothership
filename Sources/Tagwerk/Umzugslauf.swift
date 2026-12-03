import AppKit
import SwiftUI
import TagwerkKit

/// S-042: Beim ersten Start zieht um, was Tagwerk gespeichert hat: Notizen (aus dem Sandbox-Ordner von Tagwerk
/// und aus noch älteren Fassungen) und die Einstellungen (Agenten, Erlaubnisse, Startseite, Postfach, Fenster).
/// Passwörter im Schlüsselbund ziehen nicht mit: der Mac würde für jedes eigens fragen. Das Mail-Passwort gibt
/// die Person einmal neu ein, für Claude Code kopiert sie den Befehl neu.
enum Umzugslauf {
    /// Der echte Benutzerordner.
    static var heim: URL {
        URL(fileURLWithPath: getpwuid(getuid()).flatMap { String(validatingCString: $0.pointee.pw_dir) } ?? NSHomeDirectory())
    }
    static var altContainer: URL { heim.appendingPathComponent("Library/Containers/com.tagwerk.mac/Data") }
    static var quellen: [URL] {
        [altContainer.appendingPathComponent("Library/Application Support/Tagwerk"),
         heim.appendingPathComponent("Library/Application Support/Tagwerk")]
    }
    static var altEinstellungen: URL { altContainer.appendingPathComponent("Library/Preferences/com.tagwerk.mac.plist") }
    static var ziel: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Mothership")
    }

    /// Nach dem Umzug einmal sagen, was die Person selbst tun muss (Passwörter, Claude Code).
    static let hinweisSchluessel = "umzug.tagwerk.hinweis"

    /// Vor dem ersten Laden der Daten, einmal. Nie im Prüfmodus: dort gehört nichts der Person.
    static func vorDemStart() {
        guard !Store.isOverridden, !UserDefaults.standard.bool(forKey: Umzug.fertigSchluessel) else { return }
        if jetzt(), FileManager.default.fileExists(atPath: altContainer.path) {
            UserDefaults.standard.set(true, forKey: hinweisSchluessel)
        }
    }

    /// Lässt sich der Ordner lesen? Nein, wenn der Mac den Blick hinein verweigert (er kann ihn dann auch verbergen:
    /// darum zählt ein fehlender Ordner in einem vorhandenen Container von Tagwerk als nicht lesbar).
    static func lesbar(_ url: URL, container: URL) -> Bool? {
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) { return (try? fm.contentsOfDirectory(atPath: url.path)) != nil || !istOrdner(url) }
        guard url.path.hasPrefix(container.path), fm.fileExists(atPath: container.path) else { return nil }
        return (try? fm.contentsOfDirectory(atPath: container.path)) == nil ? false : nil
    }

    private static func istOrdner(_ url: URL) -> Bool {
        var ordner: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &ordner) && ordner.boolValue
    }

    /// Zieht um; true, wenn alles da ist (oder es nichts gab). Ging etwas nicht (der Mac hat den Zugriff auf die
    /// Daten von Tagwerk verweigert), bleibt der Umzug offen und die Einstellungen bieten ihn wieder an.
    /// `nachholen`: aus den Einstellungen; dann gewinnen die Einstellungen von Tagwerk über die Anfangswerte.
    @discardableResult
    static func jetzt(quellen: [URL] = quellen, einstellungen: URL = altEinstellungen, ziel: URL = ziel,
                      container: URL = altContainer, defaults: any Einstellungsziel = UserDefaults.standard, nachholen: Bool = false) -> Bool {
        var gelungen = true
        for quelle in quellen {
            if lesbar(quelle, container: container) == false { gelungen = false; continue }
            do { try Umzug.ordnerUebernehmen(von: quelle, nach: ziel) } catch { gelungen = false }
        }
        if FileManager.default.fileExists(atPath: einstellungen.path) {
            if let alt = NSDictionary(contentsOf: einstellungen) as? [String: Any] {
                Umzug.einstellungenUebernehmen(alt, nach: defaults, ersetzen: nachholen)
            } else {
                gelungen = false
            }
        } else if lesbar(einstellungen.deletingLastPathComponent(), container: container) == false {
            gelungen = false
        }
        if gelungen { defaults.set(true, forKey: Umzug.fertigSchluessel) }
        return gelungen
    }

    /// Gibt es Daten von Tagwerk, die noch nicht übernommen sind?
    static var offen: Bool {
        !Store.isOverridden && !UserDefaults.standard.bool(forKey: Umzug.fertigSchluessel)
            && FileManager.default.fileExists(atPath: altContainer.deletingLastPathComponent().path)
    }

    /// Nach einem Umzug aus den Einstellungen: Mothership beenden und gleich wieder öffnen, damit alles frisch geladen
    /// wird; nie zwei auf einmal (sonst stritten sie um den Anschluss für Claude Code und das Sichern).
    static func neuStarten() {
        let pfad = Bundle.main.bundleURL.path
        let warten = Process()
        warten.executableURL = URL(fileURLWithPath: "/bin/sh")
        warten.arguments = ["-c", "while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"", pfad]
        try? warten.run()
        NSApp.terminate(nil)
    }
}

/// Einstellungen > Allgemein: der Umzug aus Tagwerk, solange er offen ist.
struct UmzugAbschnitt: View {
    @State private var fehlgeschlagen = false
    @State private var offen = Umzugslauf.offen

    var body: some View {
        if offen {
            Section {
                Text("Mothership konnte deine Notizen, Agenten und Einstellungen aus Tagwerk noch nicht übernehmen: Der Mac hat den Zugriff auf die Daten von Tagwerk nicht erlaubt. Erlaube Mothership den Festplattenvollzugriff, öffne Mothership danach neu und klicke dann auf „Daten aus Tagwerk übernehmen“.")
                    .fixedSize(horizontal: false, vertical: true)
                if fehlgeschlagen {
                    Text("Der Zugriff fehlt noch. Nach dem Erlauben muss Mothership einmal neu geöffnet werden.")
                        .font(.callout).foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Button("Festplattenvollzugriff öffnen") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    Button("Daten aus Tagwerk übernehmen") {
                        if Umzugslauf.jetzt(nachholen: true) {
                            offen = false
                            UserDefaults.standard.set(true, forKey: Umzugslauf.hinweisSchluessel)
                            Umzugslauf.neuStarten()
                        } else {
                            fehlgeschlagen = true
                        }
                    }
                }
            } header: {
                Text("Umzug aus Tagwerk")
            }
        }
    }
}

extension View {
    /// Einmal nach dem Umzug: was nicht mitziehen konnte und was die Person dafür tut.
    func umzugHinweis() -> some View { modifier(UmzugHinweis()) }
}

private struct UmzugHinweis: ViewModifier {
    @State private var zeigen = !Store.isOverridden && UserDefaults.standard.bool(forKey: Umzugslauf.hinweisSchluessel)

    func body(content: Content) -> some View {
        content.alert("Willkommen bei Mothership", isPresented: $zeigen) {
            Button("OK") { UserDefaults.standard.set(false, forKey: Umzugslauf.hinweisSchluessel) }
        } message: {
            Text("Deine Notizen, Agenten und Einstellungen aus Tagwerk sind umgezogen. Zwei Dinge konnten nicht mitkommen: Gib dein E-Mail-App-Passwort unter Einstellungen > E-Mail einmal neu ein. Wenn du Claude Code nutzt, kopiere unter Einstellungen > Claude Code den Befehl neu und füge ihn im Terminal ein. Kalender und Erinnerungen fragt der Mac einmal neu.")
        }
    }
}
