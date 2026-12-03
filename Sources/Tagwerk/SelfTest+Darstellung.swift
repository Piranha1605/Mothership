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

        // Feintuning 19: Farben Clear aus neXt.
        check("Feintuning 19 im Prüflauf gelten die Systemfarben", darstellung.farben == .standard)
        check("Feintuning 19 Darstellung > „Farben“ bietet „Systemfarben“ und „Clear“",
              MenuBarProbe.item(titled: "Clear") != nil && MenuBarProbe.item(titled: "Systemfarben") != nil)
        func hex(_ c: Color) -> String {
            let r = c.resolve(in: EnvironmentValues())
            return String(format: "%02X%02X%02X", Int((r.red * 255).rounded()), Int((r.green * 255).rounded()), Int((r.blue * 255).rounded()))
        }
        check("Feintuning 19 Clear hell ist Eis, dunkel Schiefer, Akzent Petrol (Werte aus neXt)",
              hex(ClearFarbe.farbe(.grund, dunkel: false)) == "E9EFF4" && hex(ClearFarbe.farbe(.grund, dunkel: true)) == "0F1318"
                  && hex(ClearFarbe.petrol) == "0B5F80",
              "\(hex(ClearFarbe.farbe(.grund, dunkel: false))) \(hex(ClearFarbe.farbe(.grund, dunkel: true))) \(hex(ClearFarbe.petrol))")
        check("Feintuning 19 bei „Kontrast erhöhen“ wird der Zweittext kräftiger",
              hex(ClearFarbe.farbe(.text2, dunkel: false, mehrKontrast: true)) == "3A4452")
        darstellung.farben = .clear
        try? await Task.sleep(for: .milliseconds(200))
        check("Feintuning 19 Clear lässt sich wählen und gilt im Hauptfenster", darstellung.farben == .clear && Hauptfenster.fenster != nil)
        darstellung.farben = .standard

        // Feintuning 10: Einstellungen im Hauptfenster, die Seitenleiste wird ihr Menübaum.
        let seiteVorher = model.sidebar
        check("Feintuning 10 es gibt kein eigenes Einstellungsfenster mehr",
              !NSApp.windows.contains { $0.isVisible && $0.identifier?.rawValue.contains("Settings") == true })
        check("Feintuning 10 Mothership > „Einstellungen …“ mit ⌘, ist in der Menüleiste",
              MenuBarProbe.item(titled: "Einstellungen …").map { $0.keyEquivalent == "," } == true)
        model.einstellungenZeigen(.mail)
        check("Feintuning 10 „Postfach hinzufügen…“ und Co. öffnen die Einstellungen bei ihrem Bereich",
              model.einstellungenOffen && model.settingsTab == .mail)
        model.einstellungsSuche = "Passwort"
        model.einstellungenUmschalten()
        check("Feintuning 10 ⌘, schließt sie wieder, die Suche ist leer", !model.einstellungenOffen && model.einstellungsSuche.isEmpty)
        model.einstellungenUmschalten()
        check("Feintuning 10 ⌘, öffnet beim zuletzt gewählten Bereich", model.einstellungenOffen && model.settingsTab == .mail)
        model.sidebar = seiteVorher ?? .startseite
        check("Feintuning 10 eine Seite öffnen (auch dieselbe, etwa mit ⌥⌘9) verlässt die Einstellungen", !model.einstellungenOffen)
        model.einstellungenZeigen()
        model.modelle.seite = .laden
        try? await Task.sleep(for: .milliseconds(300))
        check("Feintuning 10 auch eine Seite unter Modelle (⌥⌘7) verlässt die Einstellungen", !model.einstellungenOffen)
        model.modelle.seite = nil
        model.einstellungenOffen = false
        model.sidebar = seiteVorher

        darstellung.stil = vorher.0
        darstellung.erscheinung = vorher.1
        NSApp.appearance = vorher.2
    }
}
