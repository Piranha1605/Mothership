import Foundation
import TagwerkKit

/// Feintuning 20: der Abschnitt KI. Das Testcenter stellt die sechs Aufgaben, bewertet ohne KI, merkt sich das Ergebnis
/// und lässt sich abbrechen; ohne KI oder ohne Auswahl läuft nichts.
extension SelfTest {
    static func testcenter(model: AppModel) async {
        let tc = model.testcenter
        let ki = model.agentenTestKI
        let alteDauer = ki.dauer, alteAntwort = ki.antwort
        defer { ki.antwortGeber = nil; ki.dauer = alteDauer; ki.antwort = alteAntwort }
        for e in tc.ergebnisse { tc.vergessen(e.modellID) }

        model.sidebar = .ki
        check("Feintuning 20 die KI-Übersicht ist eine Seite", model.sidebar == .ki)
        model.sidebar = .testcenter
        guard let modell = TestcenterModell.pruefbar(model.ki.verwaltung).first else {
            return check("Feintuning 20 es gibt ein Modell zum Prüfen", false)
        }
        check("Feintuning 20 die Spracherkennung ist kein Prüfling",
              !TestcenterModell.pruefbar(model.ki.verwaltung).contains { $0.id == Modelleintrag.appleSprache.id })

        // Ohne Auswahl und ohne KI läuft nichts.
        tc.auswahl = []
        model.testlaufStarten()
        check("Feintuning 20 ohne Auswahl startet kein Testlauf", !tc.laeuftGerade && model.hinweis == "Wähle zuerst die Modelle.")
        tc.auswahl = [modell.id]
        model.ki.einstellungen.an = false
        model.testlaufStarten()
        check("Feintuning 20 mit ausgeschalteter KI startet kein Testlauf", !tc.laeuftGerade && model.hinweis?.contains("ausgeschaltet") == true)
        model.ki.einstellungen.an = true
        model.hinweis = nil

        // Ein Modell, das alles richtig beantwortet (bis aufs Übersetzen).
        ki.dauer = .milliseconds(2)
        ki.antwortGeber = { frage in
            if frage.contains("17 mal 23") { return "391" }
            if frage.contains("genau einem Wort") { return "Blau." }
            if frage.contains("Fasse") { return "Herr Meier will das Angebot für das Lager bis Freitag, unter 40 000 Euro." }
            if frage.contains("Zahnarzt") { return #"{"titel": "Zahnarzt", "monat": 3, "tag": 12, "uhrzeit": "09:30"}"# }
            if frage.contains("Werkzeuge") { return #"{"werkzeug": "wetter", "argumente": {"ort": "Hamburg"}}"# }
            return "Le chien dort."
        }
        model.testlaufStarten()
        check("Feintuning 20 der Testlauf läuft und steht im Menü", tc.laeuftGerade && MenuState.shared.testlaufLaeuft, "\(model.hinweis ?? "-") an=\(model.ki.einstellungen.an) \(tc.auswahl)")
        await lange { !tc.laeuftGerade }
        let e = tc.ergebnis(modell.id)
        check("Feintuning 20 fünf von sechs bestanden, ohne KI bewertet",
              e?.bestanden == 5 && e?.schwaechen == [.uebersetzen] && e?.einzeln.count == Pruefaufgabe.alle.count,
              "\(e?.einzeln.mapValues(\.bestanden) ?? [:])")
        check("Feintuning 20 jede Aufgabe in einer frischen Sitzung mit ihrer Anweisung",
              ki.rahmen == Pruefaufgabe.alle.last?.anweisungen)
        check("Feintuning 20 das Urteil nennt die Stärken", e?.urteil.hasPrefix("Gut für Rechnen") == true, e?.urteil ?? "")
        check("Feintuning 20 nach dem Lauf ist das Modell gewählt und das Menü frei",
              tc.gewaehlt == modell.id && !MenuState.shared.testlaufLaeuft)

        // Abbrechen: nichts Halbes bleibt stehen.
        tc.vergessen(modell.id)
        ki.dauer = .milliseconds(200)
        model.testlaufStarten()
        try? await Task.sleep(for: .milliseconds(100))
        tc.abbrechen()
        try? await Task.sleep(for: .milliseconds(400))
        check("Feintuning 20 Abbrechen hält den Lauf an, ohne halbes Ergebnis",
              !tc.laeuftGerade && tc.ergebnis(modell.id) == nil && !MenuState.shared.testlaufLaeuft)
        tc.vergessen(modell.id)
        check("Feintuning 20 Vergessen löscht das Ergebnis", tc.ergebnisse.isEmpty && tc.gewaehlt == nil)
        model.sidebar = .startseite
    }
}
