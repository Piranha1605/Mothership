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
