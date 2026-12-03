import Foundation
import TagwerkKit

/// Feintuning 20: das Testcenter. Es stellt gewählten Modellen dieselben sechs Prüfaufgaben und bewertet die Antworten
/// ohne KI. Die Ergebnisse bleiben (je Modell der letzte Lauf). Claude prüft es nur, wenn die Person es auswählt; dann
/// gehen die Fragen über ihr Abo ins Internet.
@MainActor
@Observable
final class TestcenterModell {
    /// Die gewählten Modelle (ihre IDs).
    var auswahl: Set<String> = []
    private(set) var ergebnisse: [Testergebnis] = Preferences.json(.testcenter) ?? [] {
        didSet { Preferences.saveJSON(ergebnisse, for: .testcenter) }
    }
    /// Was gerade läuft: welches Modell, welche Aufgabe, wie weit (0…1).
    private(set) var laeuft: (modell: String, aufgabe: String, anteil: Double)? {
        didSet { if MenuState.shared.testlaufLaeuft != (laeuft != nil) { MenuState.shared.testlaufLaeuft = laeuft != nil } }
    }
    /// Die gewählte Zeile der Ergebnisse (für die Antworten darunter).
    var gewaehlt: String?
    /// Feintuning 22: die programmierte Seite im Blatt.
    var vorschau: Programmvorschau?
    @ObservationIgnored private var lauf: Task<Void, Never>?

    func ergebnis(_ id: String) -> Testergebnis? { ergebnisse.first { $0.modellID == id } }

    /// Was getestet werden kann: jedes Modell, das Chat kann (nicht die Spracherkennung).
    static func pruefbar(_ verwaltung: Modellverwaltung) -> [Modelleintrag] {
        verwaltung.modelle.filter { $0.kann.contains(.chat) }
    }

    /// „Testlauf starten“: die gewählten Modelle nacheinander, je Modell alle Aufgaben in einer frischen Sitzung.
    func starten(_ modelle: [Modelleintrag], anbieter: @escaping (Modelleintrag) throws -> KIAnbieter) {
        guard laeuft == nil, !modelle.isEmpty else { return }
        let aufgaben = Pruefaufgabe.alle
        let gesamt = Double(modelle.count * aufgaben.count)
        // Sofort sichtbar, nicht erst im nächsten Takt: Knopf und Menü wechseln mit dem Klick.
        laeuft = (modelle[0].name, aufgaben[0].faehigkeit.titel, 0)
        lauf = Task {
            var schritt = 0.0
            for modell in modelle {
                var ergebnis = Testergebnis(modellID: modell.id, name: modell.name, datum: .now)
                for aufgabe in aufgaben {
                    guard !Task.isCancelled else { break }
                    laeuft = (modell.name, aufgabe.faehigkeit.titel, schritt / gesamt)
                    ergebnis.einzeln[aufgabe.id] = await Self.pruefen(aufgabe, modell: modell, anbieter: anbieter)
                    schritt += 1
                }
                guard !Task.isCancelled else { break }
                ablegen(ergebnis)
                gewaehlt = modell.id
            }
            // Abgebrochen: `abbrechen` hat schon aufgeräumt, und ein neuer Lauf darf schon laufen.
            guard !Task.isCancelled else { return }
            laeuft = nil
            lauf = nil
        }
    }

    func abbrechen() {
        lauf?.cancel()
        lauf = nil
        laeuft = nil
    }

    var laeuftGerade: Bool { laeuft != nil }

    /// Ergebnisse eines Modells löschen.
    func vergessen(_ id: String) {
        ergebnisse.removeAll { $0.modellID == id }
        if gewaehlt == id { gewaehlt = nil }
    }

    private func ablegen(_ neu: Testergebnis) {
        ergebnisse.removeAll { $0.modellID == neu.modellID }
        ergebnisse.append(neu)
        ergebnisse.sort { ($0.bestanden, $1.name) > ($1.bestanden, $0.name) }
    }

    /// Eine Aufgabe: die Antwort ganz abwarten (höchstens 90 Sekunden, Programmieren 5 Minuten), dann bewerten.
    private static func pruefen(_ aufgabe: Pruefaufgabe, modell: Modelleintrag,
                                anbieter: (Modelleintrag) throws -> KIAnbieter) async -> Einzelergebnis {
        let anfang = ContinuousClock.now
        func sekunden() -> Double {
            let d = ContinuousClock.now - anfang
            return Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
        }
        let ki: KIAnbieter
        do { ki = try anbieter(modell) } catch {
            return Einzelergebnis(bestanden: false, sekunden: 0, antwort: "", fehler: (error as? LocalizedError)?.errorDescription ?? String(localized: "Dieses Modell antwortet gerade nicht."))
        }
        let leser = Task { @MainActor () -> String? in
            var letzte = ""
            do {
                // Die Stücke wachsen: das letzte ist die ganze Antwort.
                for try await stueck in ki.antworten(frage: aufgabe.frage, anweisungen: aufgabe.anweisungen, neuerChat: true) {
                    letzte = stueck
                }
            } catch {
                return nil
            }
            return letzte
        }
        let wecker = Task {
            try? await Task.sleep(for: .seconds(aufgabe.hoechstens))
            leser.cancel()
        }
        let antwort = await withTaskCancellationHandler { await leser.value } onCancel: { leser.cancel() }
        wecker.cancel()
        guard let antwort else {
            return Einzelergebnis(bestanden: false, sekunden: sekunden(), antwort: "",
                                  fehler: sekunden() >= Double(aufgabe.hoechstens - 1)
                                      ? (aufgabe.hoechstens >= 120 ? String(localized: "Keine Antwort nach \(aufgabe.hoechstens / 60) Minuten.")
                                                                    : String(localized: "Keine Antwort nach \(aufgabe.hoechstens) Sekunden."))
                                      : String(localized: "Keine Antwort."))
        }
        return Einzelergebnis(bestanden: aufgabe.bestanden(antwort), sekunden: sekunden(), antwort: antwort)
    }
}
