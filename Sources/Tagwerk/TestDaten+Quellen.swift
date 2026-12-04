import Foundation
import TagwerkKit

/// Agent „Quellen beobachten“: ein Agent mit der Vorlage und ein Ergebnis zum Abhaken, von Hand gebaut, wie es ein Lauf
/// liefert (für Selbsttest, Klickprobe und Bilder). Die Links zeigen nur auf GitHub; geholt wird davon nichts.
extension TestDaten {
    static func quellenAgent() -> Agent {
        AgentenModell.mitQuellen(Agent(name: e("HATS beobachten", "Watch HATS"), auftrag: ""))
    }

    static func wachergebnis(jetzt: Date = .now) -> Wachergebnis {
        func link(_ pfad: String) -> URL { URL(string: "https://github.com/\(pfad)")! }
        func neuigkeit(_ id: String, _ quelle: String, _ art: Neuigkeitsart, _ titel: String, _ pfad: String, vor tage: Double) -> Neuigkeit {
            Neuigkeit(id: id, quelle: quelle, art: art, titel: titel, link: link(pfad), datum: jetzt.addingTimeInterval(-tage * 86400))
        }
        let befunde = [
            Befund(id: "Lint-Free-Technology/uix@v9.2.0|0", neuigkeit: "Lint-Free-Technology/uix@v9.2.0",
                   link: link("Lint-Free-Technology/uix/releases/tag/v9.2.0"),
                   zusammenfassung: e("UIX 9.2.0 braucht Home Assistant 2026.12; hacs.json nennt noch 2026.10",
                                      "UIX 9.2.0 needs Home Assistant 2026.12; hacs.json still says 2026.10"),
                   fundstellen: [Befundstelle(pfad: "hacs.json", zeile: 3)], stufe: .brichtBald,
                   loesung: e("In hacs.json „homeassistant“ auf 2026.12.0 setzen und im README die Mindestversion nennen.",
                              "Set \"homeassistant\" in hacs.json to 2026.12.0 and name the minimum version in the README."),
                   belegt: true),
            Befund(id: "home-assistant/frontend#28001|0", neuigkeit: "home-assistant/frontend#28001",
                   link: link("home-assistant/frontend/pull/28001"),
                   zusammenfassung: e("Rollläden sind jetzt blau statt lila; die Hilfe sagt noch lila",
                                      "Covers are now blue instead of purple; the help still says purple"),
                   fundstellen: [Befundstelle(pfad: "custom_components/glaswerk/hilfe.md", zeile: 42)], stufe: .textVeraltet,
                   loesung: e("Den Satz in der Hilfe auf „blau“ ändern.", "Change the sentence in the help to \"blue\"."),
                   belegt: true),
            Befund(id: "home-assistant/frontend#28010|0", neuigkeit: "home-assistant/frontend#28010",
                   link: link("home-assistant/frontend/pull/28010"),
                   zusammenfassung: e("ha-card nutzt eine neue Variable für den Eckenradius",
                                      "ha-card uses a new variable for the corner radius"),
                   fundstellen: [], stufe: .hinweis,
                   loesung: e("Prüfen, ob die Karten den Radius selbst setzen.", "Check whether the cards set the radius themselves."),
                   belegt: false),
        ]
        let ohneBezug = [
            neuigkeit("home-assistant/core@2026.12.1", "home-assistant/core", .release, "2026.12.1", "home-assistant/core/releases/tag/2026.12.1", vor: 1),
            neuigkeit("home-assistant/frontend#28004", "home-assistant/frontend", .pullRequest, e("Kalender: Wochenansicht schneller", "Calendar: faster week view"),
                      "home-assistant/frontend/pull/28004", vor: 2),
            neuigkeit("Lint-Free-Technology/uix#412", "Lint-Free-Technology/uix", .pullRequest, e("Doku: Beispiele ergänzt", "Docs: more examples"),
                      "Lint-Free-Technology/uix/pull/412", vor: 3),
        ]
        let nichtGeschickt = [
            neuigkeit("home-assistant/frontend#28007", "home-assistant/frontend", .pullRequest, e("Testschlüssel ersetzt", "Replace test key"),
                      "home-assistant/frontend/pull/28007", vor: 2),
        ]
        return Wachergebnis(zeit: jetzt, befunde: befunde, ohneBezug: ohneBezug, nichtGeschickt: nichtGeschickt, hinweise: [])
    }
}
