import AppKit
import TagwerkKit

/// Feintuning 20: das Testcenter, einmal mitten im Lauf, einmal mit dem Ergebnis der Apple-KI (Schein-KI).
extension Snapshot {
    static func testcenterBilder(model: AppModel, dir: String, mode: String) async {
        let tc = model.testcenter
        let ki = model.agentenTestKI
        let alteDauer = ki.dauer
        defer { ki.antwortGeber = nil; ki.dauer = alteDauer }
        ki.antwortGeber = { frage in
            if frage.contains("17 mal 23") { return "391" }
            if frage.contains("genau einem Wort") { return "Blau." }
            if frage.contains("Fasse") { return "Herr Meier will das Angebot für das Lager bis Freitag." }
            if frage.contains("Zahnarzt") { return #"{"titel": "Zahnarzt", "monat": 3, "tag": 12, "uhrzeit": "09:30"}"# }
            if frage.contains("Werkzeuge") { return "Ich nehme das Wetter-Werkzeug." }
            return "The dog is sleeping in the garden."
        }
        model.sidebar = .testcenter
        tc.auswahl = Set(TestcenterModell.pruefbar(model.ki.verwaltung).filter { $0.herkunft != .claude }.map(\.id))
        ki.dauer = .seconds(2)
        model.testlaufStarten()
        try? await Task.sleep(for: .seconds(1))
        capture(to: "\(dir)/testcenter-laeuft-\(mode).png")
        tc.abbrechen()
        ki.dauer = .milliseconds(2)
        model.testlaufStarten()
        for _ in 0..<100 where tc.laeuftGerade { try? await Task.sleep(for: .milliseconds(50)) }
        try? await Task.sleep(for: .seconds(0.8))
        capture(to: "\(dir)/testcenter-ergebnisse-\(mode).png")
        for e in tc.ergebnisse { tc.vergessen(e.modellID) }
    }
}
