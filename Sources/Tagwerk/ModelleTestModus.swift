import AppKit
import KIFinderKit

/// Die Seite Modelle in Prüfläufen (S-044 bis S-047; KIFinders `TestMode`). Ein Prüflauf setzt APP_STORE in /tmp;
/// Suchheim, Papierkorb-Ersatz, Zugriffs- und Systemordner folgen daraus („<APP_STORE>-modelle-home“, Regeln in
/// `SearchHome`), die Suchordner liegen in „<APP_STORE>-suchordner.json“. Nie die Ordner der Person.
enum ModelleTestModus {
    /// Die Umgebung, aus der alle Regeln lesen: mit APP_HOME aus APP_STORE in einem Prüflauf.
    nonisolated static let umgebung = SearchHome.mothershipEnvironment(ProcessInfo.processInfo.environment)
    nonisolated private static let heimDerPerson = FileManager.default.homeDirectoryForCurrentUser

    static var isOn: Bool { SearchHome.isTestRun(environment: umgebung) }

    /// Der Ordner, unter dem die Suche die Ordner der Programme findet: der Benutzerordner, im Prüflauf ein Ordner in /tmp.
    static let searchHome = SearchHome.resolve(environment: umgebung, home: heimDerPerson)

    /// OLLAMA_MODELS und Co.; im Prüflauf nur solche, die nach /tmp zeigen.
    static let searchEnvironment = SearchHome.searchEnvironment(umgebung)

    /// ~/Library/Application Support/Mothership/Suchordner.json, im Prüflauf eine Datei in /tmp.
    static let settingsFile = SearchHome.mothershipSettingsFile(environment: umgebung, home: heimDerPerson)

    /// KIFinders Suchordner, die der erste Start übernimmt; im Prüflauf eine Schein-Datei in /tmp.
    static let kiFinderFile = SearchHome.kiFinderSettingsFile(environment: umgebung, home: heimDerPerson)

    /// Wo die Proben für den Festplattenvollzugriff schauen.
    static let accessHome = SearchHome.accessHome(environment: umgebung, home: heimDerPerson)

    /// Wo Apple Intelligence liegt: „/“, im Prüflauf ein Ordner in /tmp.
    static let systemRoot = SearchHome.systemRoot(environment: umgebung, home: heimDerPerson)

    /// Wo „Ganzen Mac durchsuchen“ anfängt: jedes lokale Laufwerk, im Prüflauf nur das Suchheim in /tmp.
    nonisolated static func wholeMacRoots() -> [URL] {
        SearchHome.wholeMacRoots(environment: umgebung, home: heimDerPerson, volumes: WholeMacSearch.localVolumes)
    }

    /// Nur im Prüflauf: APP_WALK_PAUSE_MS bremst „Ganzen Mac durchsuchen“ je Ordner, damit Bilder und Klickprobe es laufen sehen.
    static let walkPause: TimeInterval? = {
        guard isOn, let wert = ProcessInfo.processInfo.environment["APP_WALK_PAUSE_MS"].flatMap(Int.init), wert > 0 else { return nil }
        return Double(wert) / 1000
    }()

    /// Der echte Papierkorb, im Prüflauf ein Ordner in /tmp neben dem Suchheim.
    static let trash: any TrashCan = {
        guard isOn else { return SystemTrash() }
        let ordner = SearchHome.trashFolder(environment: umgebung, home: heimDerPerson)
        return ordner.flatMap(FolderTrash.init(folder:)) ?? KeinPapierkorb()
    }()
}

/// Ein Prüflauf, dessen Papierkorb-Ersatz nicht in /tmp liegt, legt nichts weg.
struct KeinPapierkorb: TrashCan {
    func moveToTrash(_ url: URL) throws {
        throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: String(localized: "Dieser Prüflauf hat keinen Papierkorb-Ersatz in /tmp.")])
    }
}

/// „Im Finder zeigen“: der Finder mit der Datei ausgewählt. Prüfläufe öffnen den Finder nie; sie merken sich den Aufruf.
enum FinderZeigen {
    private(set) static var imPruefLauf: [URL] = []

    static func zeigen(_ url: URL) {
        if ModelleTestModus.isOn { imPruefLauf.append(url) } else { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
}

/// „Systemeinstellungen öffnen“: Datenschutz & Sicherheit > Festplattenvollzugriff. Prüfläufe merken sich nur den Aufruf.
enum VollzugriffEinstellungen {
    private(set) static var imPruefLauf: [URL] = []

    static func oeffnen() {
        if ModelleTestModus.isOn { imPruefLauf.append(DiskAccessHint.settingsURL) } else { NSWorkspace.shared.open(DiskAccessHint.settingsURL) }
    }
}

/// Die Ordnerwahl für Einstellungen > Modelle. Prüfläufe zeigen nie das Fenster (es listet die Ordner der Person):
/// sie zählen die Anfrage und bekommen APP_PICK_FOLDER, wenn es in /tmp liegt, sonst nichts (wie Escape).
enum SuchordnerWahl {
    private(set) static var anfragenImPruefLauf = 0

    static func waehlen(knopf: String, nachricht: String) async -> URL? {
        if ModelleTestModus.isOn {
            anfragenImPruefLauf += 1
            guard let pfad = ProcessInfo.processInfo.environment["APP_PICK_FOLDER"], !pfad.isEmpty else { return nil }
            let ordner = URL(fileURLWithPath: pfad, isDirectory: true)
            return SearchHome.isInTmp(ordner) ? ordner : nil
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = knopf
        panel.message = nachricht
        if let fenster = NSApp.keyWindow {
            return await panel.beginSheetModal(for: fenster) == .OK ? panel.url : nil
        }
        return panel.runModal() == .OK ? panel.url : nil
    }
}
