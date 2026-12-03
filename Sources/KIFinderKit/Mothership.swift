import Foundation

/// S-044 bis S-047: wo die Seite **Modelle** in Mothership ihre Daten hat, nach denselben Regeln wie KIFinder.
///
/// Ein Prüflauf von Mothership setzt nur APP_STORE (etwa /tmp/Tagwerk-self.store). Das Suchheim folgt daraus:
/// „<APP_STORE>-modelle-home“, und mit ihm Papierkorb-Ersatz, Zugriffs- und Systemordner (`trashFolder`,
/// `accessHome`, `systemRoot`). Nie der Ordner der Person.
extension SearchHome {
    /// Die Umgebung, aus der Mothership alle Regeln von `SearchHome` liest: unverändert in einem normalen Start
    /// und wenn APP_HOME gesetzt ist; sonst in einem Prüflauf mit APP_STORE in /tmp zusätzlich
    /// APP_HOME = „<APP_STORE>-modelle-home“.
    public static func mothershipEnvironment(_ environment: [String: String]) -> [String: String] {
        guard isTestRun(environment: environment), (environment["APP_HOME"] ?? "").isEmpty,
              let store = environment["APP_STORE"], !store.isEmpty, isInTmp(URL(fileURLWithPath: store)) else { return environment }
        var changed = environment
        changed["APP_HOME"] = store + "-modelle-home"
        return changed
    }

    /// Wo Mothership die Suchordner (Einstellungen > Modelle) sichert: ~/Library/Application Support/Mothership/Suchordner.json,
    /// in einem Prüflauf „<APP_STORE>-suchordner.json“ in /tmp (sonst /tmp/Mothership-Suchordner.json).
    public static func mothershipSettingsFile(environment: [String: String], home: URL) -> URL {
        testFile(environment: environment, suffix: "-suchordner.json", fallback: "/tmp/Mothership-Suchordner.json")
            ?? home.appending(path: "Library/Application Support/Mothership/Suchordner.json")
    }

    /// Wo KIFinder seine Suchordner hat, die Mothership beim ersten Start übernimmt. In einem Prüflauf eine Schein-Datei
    /// „<APP_STORE>-kifinder-suchordner.json“ in /tmp, nie die Datei der Person.
    public static func kiFinderSettingsFile(environment: [String: String], home: URL) -> URL {
        testFile(environment: environment, suffix: "-kifinder-suchordner.json", fallback: "/tmp/Mothership-KIFinder-Suchordner.json")
            ?? home.appending(path: "Library/Application Support/KIFinder/Suchordner.json")
    }

    /// Nil in einem normalen Start.
    private static func testFile(environment: [String: String], suffix: String, fallback: String) -> URL? {
        guard isTestRun(environment: environment) else { return nil }
        let store = environment["APP_STORE"] ?? ""
        return !store.isEmpty && isInTmp(URL(fileURLWithPath: store)) ? URL(fileURLWithPath: store + suffix) : URL(fileURLWithPath: fallback)
    }
}

/// S-046: Beim ersten Start übernimmt Mothership die Suchordner aus KIFinder: nur wenn Mothership noch keine eigene Datei hat,
/// als Kopie (KIFinders Datei bleibt, wie sie ist, auch wenn sie unlesbar ist). Kein Ordner kommt doppelt; eigene bleiben eigene.
public enum SuchordnerUebernahme {
    public enum Ergebnis: Equatable, Sendable {
        /// Übernommen, mit so vielen eigenen Ordnern.
        case uebernommen(eigeneOrdner: Int)
        /// Mothership hat schon eigene Suchordner: nichts geändert.
        case schonEigene
        /// KIFinder hat keine (lesbaren) Suchordner: nichts geändert.
        case keineQuelle
        /// Die Kopie ließ sich nicht sichern.
        case nichtGesichert(String)
    }

    public static func uebernehmen(von quelle: URL, nach ziel: URL) -> Ergebnis {
        guard !FileManager.default.fileExists(atPath: ziel.path) else { return .schonEigene }
        guard let info = ModelFile.regularFile(at: quelle), info.st_size <= 1 << 20,
              let daten = try? Data(contentsOf: quelle),
              let gelesen = try? JSONDecoder().decode(FolderSettings.self, from: daten) else { return .keineQuelle }
        let sauber = bereinigt(gelesen)
        do {
            try sauber.save(to: ziel)
        } catch {
            return .nichtGesichert(error.localizedDescription)
        }
        return .uebernommen(eigeneOrdner: sauber.added.count)
    }

    /// Jeder eigene Ordner einmal (derselbe Pfad, auch mit „/./“ oder „/“ am Ende), in seiner Reihenfolge. Hat ihn die Person
    /// selbst hinzugefügt, bleibt er ihrer, auch wenn „Ganzen Mac durchsuchen“ ihn ebenfalls fand. Ein Ordner, der
    /// in der Liste steht, gilt nicht zugleich als entfernt.
    public static func bereinigt(_ settings: FolderSettings) -> FolderSettings {
        var sauber = settings
        var reihenfolge: [String] = []
        var herkunft: [String: AddedFolder.Origin] = [:]
        for ordner in settings.added {
            let pfad = URL(fileURLWithPath: ordner.path).standardized.path
            if let bisher = herkunft[pfad] {
                if bisher != .person && ordner.origin == .person { herkunft[pfad] = .person }
            } else {
                reihenfolge.append(pfad)
                herkunft[pfad] = ordner.origin
            }
        }
        sauber.added = reihenfolge.map { AddedFolder(path: $0, origin: herkunft[$0] ?? .person) }
        sauber.dismissed = settings.dismissed.subtracting(reihenfolge)
        return sauber
    }
}
