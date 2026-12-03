import AppKit
import SwiftUI

/// Feintuning 3: Stil und Erscheinungsbild wie in neXt, Apple-treu. Teil „darstellung“ (APP_SELFTEST_NUR=darstellung).
extension SelfTest {
    static func darstellung(model: AppModel) async {
        let darstellung = model.darstellung
        let vorher = (darstellung.stil, darstellung.erscheinung, NSApp.appearance)
        check("Feintuning 3 Einstellungen haben den Reiter „Darstellung“ gleich nach „Allgemein“",
              SettingsTab.allCases.firstIndex(of: .darstellung) == 1 && SettingsTab.darstellung.title == "Darstellung")
        check("Feintuning 3 im Prüflauf gelten Standard und Wie System",
              darstellung.stil == .standard && darstellung.erscheinung == .system)

        func fensterDunkel() -> Bool? {
            Hauptfenster.fenster?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]).map { $0 == .darkAqua }
        }
        darstellung.erscheinung = .dunkel
        try? await Task.sleep(for: .milliseconds(200))
        check("Feintuning 3 „Dunkel“ macht das Hauptfenster dunkel", fensterDunkel() == true)
        darstellung.erscheinung = .hell
        try? await Task.sleep(for: .milliseconds(200))
        check("Feintuning 3 „Hell“ macht das Hauptfenster hell", fensterDunkel() == false)
        darstellung.erscheinung = .system
        check("Feintuning 3 „Wie System“ überlässt es wieder macOS", NSApp.appearance == nil)

        check("Feintuning 3 „Flach“ macht die Seitenleiste deckend, „Standard“ nicht",
              DarstellungsModell.deckend(.flach, wenigerTransparenz: false)
                  && !DarstellungsModell.deckend(.standard, wenigerTransparenz: false))
        check("Feintuning 3 mit „Transparenz reduzieren“ in macOS ist sie immer deckend",
              DarstellungsModell.deckend(.standard, wenigerTransparenz: true))

        // Im Menü Darstellung: dieselbe Wahl.
        let menue = MenuBarProbe.item(in: "Darstellung") { $0.title == "Erscheinungsbild und Stil" }
        check("Feintuning 3 Darstellung > „Erscheinungsbild und Stil“ ist in der Menüleiste", menue != nil)
        check("Feintuning 3 darin stehen „Wie System“, „Hell“, „Dunkel“, „Standard“ und „Flach“",
              ["Wie System", "Hell", "Dunkel", "Standard", "Flach"].allSatisfy { MenuBarProbe.item(titled: $0) != nil })

        // Feintuning 6: Einstellungen wie in iOS, Seitenleiste mit Gruppen und Suche, Kopfzeile je Bereich.
        let gruppiert = SettingsTab.gruppen.flatMap { $0 }
        check("Feintuning 6 jede Seite der Einstellungen steht genau einmal in der Seitenleiste",
              gruppiert.count == SettingsTab.allCases.count && Set(gruppiert) == Set(SettingsTab.allCases))
        check("Feintuning 6 jede Seite hat eine Kopfzeile mit einem Satz", SettingsTab.allCases.allSatisfy { !$0.beschreibung.isEmpty })
        func treffer(_ suche: String) -> [SettingsTab] { SettingsTab.allCases.filter { $0.passt(suche) } }
        check("Feintuning 6 die Suche „Passwort“ findet E-Mail", treffer("Passwort") == [.mail], "\(treffer("Passwort"))")
        check("Feintuning 6 die Suche „flach“ findet Darstellung, auch klein geschrieben", treffer("flach") == [.darstellung])
        check("Feintuning 6 die Suche „Kurzel“ findet Allgemein, auch ohne Umlaut", treffer("Tastenkurzel") == [.general])
        check("Feintuning 6 leere Suche zeigt alles, Unsinn nichts",
              treffer("  ").count == SettingsTab.allCases.count && treffer("xyzqq").isEmpty)

        darstellung.stil = vorher.0
        darstellung.erscheinung = vorher.1
        NSApp.appearance = vorher.2
    }
}
