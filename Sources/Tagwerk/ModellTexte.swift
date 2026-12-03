import Foundation
import KIFinderKit

/// Die Sätze der Seite Modelle, übersetzbar (S-037). KIFinderKit schreibt seine Sätze fest auf Deutsch und mit „KIFinder“;
/// wo ein Satz aus Teilen besteht, die das Kit offenlegt (Anzahl, Name, Zustand), baut Mothership ihn hier neu.
/// Größen („42,5 GB“), Daten und „131.072 Token“ formt das Kit weiter auf Deutsch (siehe Notes in S-044).
enum ModellTexte {
    static func art(_ art: ModelKind) -> String {
        switch art {
        case .text: String(localized: "Text")
        case .image: String(localized: "Bild")
        case .audio: String(localized: "Audio")
        case .embedding: String(localized: "Einbettung")
        case .addon: String(localized: "Zusatz")
        case .unknown: String(localized: "Unbekannt")
        }
    }

    /// Die Rolle eines Zusatzes in Info.
    static func rolle(_ rolle: AddonRole) -> String {
        switch rolle {
        case .projector: String(localized: "Bild-Projektor")
        case .lora: "LoRA"
        case .adapter: String(localized: "Adapter")
        case .vae: "VAE"
        case .textEncoder: String(localized: "Text-Encoder")
        case .controlNet: "ControlNet"
        case .upscaler: String(localized: "Hochskalierer")
        }
    }

    /// Programmnamen sind Eigennamen; nur „Sonstige“ wird übersetzt.
    static func programm(_ programm: Program) -> String {
        programm == .other ? String(localized: "Sonstige") : programm.name
    }

    static var unbekannt: String { String(localized: "unbekannt") }

    /// Die Spalte „Größe“: „unbekannt“, wenn nicht alle Dateien lesbar waren (Apple Intelligence).
    static func groesse(_ modell: Model) -> String {
        modell.isSizeKnown ? SizeText.format(modell.size) : unbekannt
    }

    static func belegt(_ bytes: Int64) -> String {
        String(localized: "Belegt: \(SizeText.format(bytes))")
    }

    /// Die Beschriftung einer Zeile in Info.
    static func beschriftung(_ zeile: ModelDetails.Row) -> String {
        switch zeile.label {
        case "Programm": String(localized: "Programm")
        case "Art": String(localized: "Art")
        case "Rolle": String(localized: "Rolle")
        case "Modellgröße": String(localized: "Modellgröße")
        case "Komprimierungsstufe": String(localized: "Komprimierungsstufe")
        case "Format": String(localized: "Format")
        case "Kontextlänge": String(localized: "Kontextlänge")
        case "Größe": String(localized: "Größe")
        case "Geändert": String(localized: "Geändert")
        case "Ort": String(localized: "Ort")
        default: zeile.label
        }
    }

    /// Der Wert einer Zeile in Info.
    static func wert(_ zeile: ModelDetails.Row, modell: Model) -> String {
        guard zeile.isKnown else { return unbekannt }
        switch zeile.label {
        case "Art": return art(modell.kind)
        case "Programm": return programm(modell.program)
        case "Rolle": return modell.addonRole.map(rolle) ?? zeile.value
        case "Format" where zeile.value == "GGML (alt)": return String(localized: "GGML (alt)")
        default: return zeile.value
        }
    }

    /// „Wird auch von 2 anderen Modellen benutzt“
    static func geteilt(_ anzahl: Int) -> String? {
        switch anzahl {
        case 0: nil
        case 1: String(localized: "Wird auch von 1 anderen Modell benutzt")
        default: String(localized: "Wird auch von \(anzahl) anderen Modellen benutzt")
        }
    }

    /// Warum ein Modell nicht in den Papierkorb darf (Tooltip, Hinweis); nil, wenn es darf.
    static func verweigert(_ modell: Model) -> String? {
        guard TrashPlan.refusal(for: modell) != nil else { return nil }
        if let befehl = modell.removeCommand, !modell.isSystem {
            return String(localized: "\(modell.program.name) verwaltet \(modell.name) selbst; entferne es mit „\(befehl)“")
        }
        return String(localized: "macOS erlaubt nicht, \(modell.name) in den Papierkorb zu legen")
    }

    /// Der Satz unter den Angaben in Info für ein Modell, das nie in den Papierkorb geht.
    static func papierkorbHinweis(_ modell: Model) -> String? {
        if modell.isSystem { return String(localized: "Gehört zu macOS. macOS erlaubt nicht, es in den Papierkorb zu legen.") }
        return modell.removeCommand.map { String(localized: "Wird von \(modell.program.name) verwaltet. Entferne es dort mit „\($0)“.") }
    }

    /// Die Rückfrage vor dem Papierkorb.
    static func frage(_ plan: TrashPlan) -> String {
        String(localized: "„\(plan.model.name)“ in den Papierkorb legen?")
    }

    static func nachricht(_ plan: TrashPlan) -> String {
        let frei = plan.freedBytes > 0 ? String(localized: "\(SizeText.format(plan.freedBytes)) werden frei.")
            : String(localized: "Es wird kein Platz frei.")
        let bleibt: String? = switch (plan.kept.count, plan.keptForOtherModels) {
        case (0, _): nil
        case (1, true): String(localized: "1 Datei bleibt, weil ein anderes Modell sie braucht.")
        case (1, false): String(localized: "1 Datei bleibt, weil sie noch woanders gebraucht wird.")
        case (let n, true): String(localized: "\(n) Dateien bleiben, weil andere Modelle sie brauchen.")
        case (let n, false): String(localized: "\(n) Dateien bleiben, weil sie noch woanders gebraucht werden.")
        }
        return [frei, bleibt].compactMap(\.self).joined(separator: " ")
    }

    /// Was beim Papierkorb schiefging; das Kit nennt KIFinder, Mothership sagt es selbst.
    static func problem(_ ergebnis: TrashOutcome) -> String? {
        guard let problem = ergebnis.problem else { return nil }
        if problem.contains("keine Berechtigung") {
            return String(localized: "Konnte nicht in den Papierkorb legen: keine Berechtigung. Erlaube Mothership den Festplattenvollzugriff.")
        }
        let grund = problem.replacingOccurrences(of: "Konnte nicht in den Papierkorb legen: ", with: "")
        return String(localized: "Konnte nicht in den Papierkorb legen: \(grund)")
    }

    static func imPapierkorb(_ name: String) -> String {
        String(localized: "„\(name)“ liegt im Papierkorb.")
    }

    /// „3 neue Modelle gefunden“; nach „Stopp“ mit „Gestoppt: “ davor.
    static func meldung(_ ende: WholeMacSummary) -> String {
        switch (ende.newModels, ende.stopped) {
        case (0, false): String(localized: "Keine neuen Modelle gefunden")
        case (1, false): String(localized: "1 neues Modell gefunden")
        case (let n, false): String(localized: "\(n) neue Modelle gefunden")
        case (0, true): String(localized: "Gestoppt: keine neuen Modelle gefunden")
        case (1, true): String(localized: "Gestoppt: 1 neues Modell gefunden")
        case (let n, true): String(localized: "Gestoppt: \(n) neue Modelle gefunden")
        }
    }

    /// „4 Ordner ohne Zugriff übersprungen“
    static func detail(_ ende: WholeMacSummary) -> String? {
        ende.unreadableFolders == 0 ? nil : String(localized: "\(ende.unreadableFolders) Ordner ohne Zugriff übersprungen")
    }

    /// „Durchsuche ~/Projekte/alt … (12 Funde)“
    static func fortschritt(_ stand: WholeMacSearch.Progress?, heim: URL) -> String {
        guard let stand else { return String(localized: "Durchsuche …") }
        let ort = HomePath.short(stand.folder.path, home: heim)
        return stand.finds == 1 ? String(localized: "Durchsuche \(ort) … (1 Fund)") : String(localized: "Durchsuche \(ort) … (\(stand.finds) Funde)")
    }

    /// Der Hinweis zum Festplattenvollzugriff: was Mothership nicht sieht.
    static func zugriff(_ hinweis: DiskAccessHint) -> String {
        guard !hinweis.hiddenPlaces.isEmpty else {
            return String(localized: "Mothership kann geschützte Ordner nicht durchsuchen, etwa die von Apps aus dem App Store.")
        }
        let namen = hinweis.hiddenPlaces.formatted(.list(type: .and).locale(.tagwerk))
        return String(localized: "Mothership sieht die Modelle von \(namen) nicht.")
    }

    static func zugriffDetail(_ hinweis: DiskAccessHint) -> String {
        hinweis.hiddenPlaces.isEmpty
            ? String(localized: "Erlaube den Festplattenvollzugriff, dann sind sie beim nächsten Durchsuchen dabei.")
            : String(localized: "Erlaube den Festplattenvollzugriff, dann erscheinen sie beim nächsten Durchsuchen.")
    }

    /// Die kleine Zeile unter einem Pfad in Einstellungen > Modelle.
    static func herkunft(_ ordner: SearchFolder, heim: URL) -> String? {
        switch ordner.source {
        case .added(.wholeMacSearch): String(localized: "Gefunden bei „Ganzen Mac durchsuchen“")
        case .added(.person): String(localized: "Eigener Ordner")
        case .variable(let name) where !ordner.isMoved: String(localized: "Aus \(name)")
        case .configured(let datei) where !ordner.isMoved: String(localized: "Aus \(datei)")
        case .standard, .variable, .configured:
            ordner.isMoved ? String(localized: "Geändert, sonst \(HomePath.short(ordner.key, home: heim))") : nil
        }
    }
}
