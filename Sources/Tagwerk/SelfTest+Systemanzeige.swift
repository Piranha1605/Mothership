import Foundation
import TagwerkKit

/// Selbsttest für S-035: der Anteil der KI in der Systemanzeige.
extension SelfTest {
    static func kiInSystemanzeige(model: AppModel) async {
        let system = model.startseite.system
        let ki = model.ki
        await system.messen()
        check("S-035 mit der Apple-KI zeigt die Systemanzeige „teilt macOS selbst ein“", system.ki == .apple
              && KIAnteil.zeile(system.ki, speicherGesamt: 1).wert == "teilt macOS selbst ein")
        ki.einstellungen.an = false
        await system.messen()
        check("S-035 mit ausgeschalteter KI steht dort „aus“", system.ki == .aus)
        ki.einstellungen.an = true
        // Ein eigenes Programm (Attrappe): es sagt, welche Modelle geladen sind und wie viel Speicher sie brauchen.
        await ki.verbindungPruefen("localhost:11434")
        ki.zuordnen(.chat, "programm:llama3.2:latest")
        await system.messen()
        let zeile = KIAnteil.zeile(system.ki, speicherGesamt: 16 * 1_073_741_824)
        check("S-035 mit einem eigenen KI-Programm zeigt sie den belegten Arbeitsspeicher und das Modell",
              system.ki == .programm(bytes: 3_221_225_472, modelle: ["llama3.2:latest"]) && zeile.wert == "3,0 GB"
              && zeile.detail == "llama3.2", zeile.wert)
        // Hat der Chat wieder die Apple-KI, zeigt die Zeile die Apple-KI, auch wenn das Programm verbunden bleibt.
        ki.zuordnen(.chat, Modelleintrag.appleKI.id)
        await system.messen()
        check("S-035 entscheidend ist, wer den Chat übernimmt", system.ki == .apple)
        ki.zuordnen(.chat, "programm:llama3.2:latest")
        if let leitung = ki.leitung as? TestLeitung {
            leitung.laeuft = false
            await system.messen()
            check("S-035 antwortet das Programm nicht, steht dort „keine Angabe“", system.ki == .unbekannt)
            leitung.laeuft = true
        }
        ki.programmTrennen()
        ki.zuordnen(.chat, Modelleintrag.appleKI.id)
        ki.modellHinweis = nil
        await system.messen()
    }
}

/// Selbsttest für Feintuning 14: die Systemleiste unten im Hauptfenster.
extension SelfTest {
    static func systemleiste(model: AppModel) async {
        let leiste = SystemleisteModell()
        leiste.quelle = { (TestDaten.systemwerte, nil) }
        leiste.netzQuelle = TestDaten.netzzaehler
        leiste.kiQuelle = { .apple }
        leiste.taetigkeitQuelle = { Systemleiste.kiTaetigkeit(chatDenkt: true, agenten: 0, artikel: false) }
        // Steht der Zeiger still über dem Fenster, wartet die Messung (ein Tooltip könnte gerade kommen).
        await leiste.messen()
        let vorher = leiste.werte
        leiste.zeigenWennErlaubt(zeigerStehtStill: true)
        check("Feintuning 14 steht der Zeiger still, schreibt die Leiste nichts (Tooltips bleiben)", leiste.werte == vorher)
        leiste.zeigenWennErlaubt(zeigerStehtStill: false)
        check("Feintuning 14 bewegt er sich, kommen die neuen Werte",
              leiste.werte.map(\.art) == [.prozessor, .speicher, .platte, .netz] && leiste.werte[1].wert != "–",
              leiste.werte.map(\.wert).joined(separator: " | "))
        check("Feintuning 14 die KI zeigt, wer sie ist und was sie gerade tut",
              leiste.ki.detail == "Apple-KI" && leiste.kiTaetigkeit == "Chat antwortet")
        try? await Task.sleep(for: .milliseconds(300))
        await leiste.messen()
        leiste.zeigenWennErlaubt(zeigerStehtStill: false)
        check("Feintuning 14 nach der zweiten Messung zeigt das Netzwerk eine Rate", leiste.werte[3].wert.contains("MB/s"),
              leiste.werte[3].wert)
        // Gleiche Werte: nichts wird neu geschrieben (Beobachtung meldet keine Änderung).
        nonisolated final class Merker: @unchecked Sendable { var geaendert = false }
        let merker = Merker()
        withObservationTracking { _ = leiste.werte; _ = leiste.ki; _ = leiste.kiTaetigkeit } onChange: { merker.geaendert = true }
        leiste.taetigkeitQuelle = { Systemleiste.kiTaetigkeit(chatDenkt: true, agenten: 0, artikel: false) }
        let gleich = leiste.werte
        await leiste.messen()
        leiste.zeigenWennErlaubt(zeigerStehtStill: false)
        check("Feintuning 14 ändert sich nichts Sichtbares, schreibt die Leiste auch nichts",
              leiste.werte != gleich || !merker.geaendert)
        check("Feintuning 14 Darstellung > „Systemleiste zeigen“ mit ⌥⌘B ist in der Menüleiste",
              MenuBarProbe.item(titled: "Systemleiste zeigen").map { $0.keyEquivalent == "b" } == true)
        check("Feintuning 14 die Leiste ist standardmäßig an", model.darstellung.systemleiste)
    }
}
