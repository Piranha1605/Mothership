import Foundation
import Testing
import KIFinderKit

/// The search folders as „Programm: path“, paths below `home` written with „~/“, „(aus)“ when off.
private func rows(_ folders: [SearchFolder], home: URL) -> [String] {
    folders.map { "\($0.program.name): \($0.url.path.replacingOccurrences(of: home.path + "/", with: "~/"))\($0.isOn ? "" : " (aus)")" }
}

@Test("S-008 Die Liste der Suchordner entsteht aus Standardorten, Umgebungsvariablen und gespeicherten Änderungen; ein abgeschalteter Ordner wird nicht durchsucht")
func searchFoldersComeFromDefaultsVariablesAndSettings() throws {
    let home = try makeTempFolder("folders")
    defer { try? FileManager.default.removeItem(at: home) }
    let pairs = { (name: String) in textModelPairs(arch: "llama", name: name, sizeLabel: "3B", fileType: 15) }
    try writeFile(home.appending(path: ".lmstudio/models/a/lm.gguf"), bytes: ggufBytes(pairs: pairs("LM")), size: 1_000)
    try writeFile(home.appending(path: ".cache/lm-studio/models/b/old.gguf"), bytes: ggufBytes(pairs: pairs("Alt")), size: 1_000)
    try writeFile(home.appending(path: "Platte/llama/moved.gguf"), bytes: ggufBytes(pairs: pairs("Verschoben")), size: 1_000)
    try writeFile(home.appending(path: "Variable/var.gguf"), bytes: ggufBytes(pairs: pairs("Variable")), size: 1_000)
    try writeFile(home.appending(path: "Eigene Modelle/own.gguf"), bytes: ggufBytes(pairs: pairs("Eigenes")), size: 1_000)
    let environment = ["LOCALAI_MODELS_PATH": home.appending(path: "Variable").path]
    var settings = FolderSettings()
    settings.off = [home.appending(path: ".cache/lm-studio/models").path]
    settings.moved = [home.appending(path: "Library/Caches/llama.cpp").path: home.appending(path: "Platte/llama").path]
    settings.added = [AddedFolder(path: home.appending(path: "Eigene Modelle").path, origin: .person)]

    let folders = ModelSearch.searchFolders(home: home, environment: environment, settings: settings)
    let found = ModelSearch.run(home: home, environment: environment, settings: settings)

    let listed = rows(folders, home: home)
    #expect(listed.contains("LM Studio: ~/.lmstudio/models") && listed.contains("LM Studio: ~/.cache/lm-studio/models (aus)"))
    #expect(listed.contains("llama.cpp: ~/Platte/llama") && listed.contains("LocalAI: ~/Variable"))
    #expect(listed.last == "Sonstige: ~/Eigene Modelle")
    #expect(Set(found.models.map { "\($0.program.name): \($0.name)" })
            == ["LM Studio: LM", "llama.cpp: Verschoben", "LocalAI: Variable", "Sonstige: Eigenes"])
}

@Test("S-008 Eigene Ordner kommen nur einmal in die Liste; Ändern, Abschalten und Entfernen bleiben nach dem Speichern erhalten")
func folderSettingsChangeAndSurviveSaving() throws {
    let home = try makeTempFolder("folders-save")
    defer { try? FileManager.default.removeItem(at: home) }
    let folders = ModelSearch.searchFolders(home: home, environment: [:])
    var settings = FolderSettings()
    let ollama = home.appending(path: ".ollama/models").path

    let first = settings.add(home.appending(path: "Eigene"), origin: .person, besides: folders)
    let again = settings.add(home.appending(path: "Eigene/"), origin: .person, besides: folders)
    let program = settings.add(home.appending(path: ".lmstudio/models"), origin: .person, besides: folders)
    #expect(first && !again && !program)
    settings.add(home.appending(path: "Gefunden"), origin: .wholeMacSearch, besides: folders)
    settings.move(key: ollama, to: home.appending(path: "Platte/ollama"))
    settings.setOn(false, key: home.appending(path: "MLXModels").path)
    settings.remove(key: home.appending(path: "Eigene").path)
    let file = home.appending(path: "Einstellungen/Suchordner.json")
    try settings.save(to: file)
    let loaded = FolderSettings.load(from: file)
    let listed = ModelSearch.searchFolders(home: home, environment: [:], settings: loaded)

    #expect(loaded == settings)
    #expect(loaded.added == [AddedFolder(path: home.appending(path: "Gefunden").path, origin: .wholeMacSearch)])
    #expect(listed.last?.note(home: home) == "Gefunden bei „Ganzen Mac durchsuchen“" && listed.last?.program == .other)
    #expect(listed.first?.path(home: home) == "~/Platte/ollama" && listed.first?.note(home: home) == "Geändert, sonst ~/.ollama/models")
    #expect(listed.first { $0.program == .osaurus }?.isOn == false)
    // An older or broken file still loads.
    try Data("{\"added\": []}".utf8).write(to: file)
    #expect(FolderSettings.load(from: file) == FolderSettings())
}

@Test("S-008 Im Testlauf liegen die Ordner-Einstellungen in /tmp, sonst in Application Support")
func folderSettingsFileOfTestRunsIsInTmp() {
    let person = URL(fileURLWithPath: "/Users/person", isDirectory: true)
    #expect(SearchHome.settingsFile(environment: ["APP_STORE": "/tmp/KIFinder-self.store"], home: person).path == "/tmp/KIFinder-self.store")
    #expect(SearchHome.settingsFile(environment: ["APP_STORE": "/Users/person/x.store"], home: person).path == "/tmp/KIFinder-Suchordner.json")
    #expect(SearchHome.settingsFile(environment: ["APP_HOME": "/tmp/h"], home: person).path == "/tmp/KIFinder-Suchordner.json")
    #expect(SearchHome.settingsFile(environment: [:], home: person).path == "/Users/person/Library/Application Support/KIFinder/Suchordner.json")
}

@Test("S-008 Ein eigener Ordner mit Ollama-Aufbau gehört zu Ollama, sonst zu „Sonstige“")
func ownFoldersBelongToTheirProgram() throws {
    let home = try makeTempFolder("folders-own")
    defer { try? FileManager.default.removeItem(at: home) }
    try writeOllamaModel(store: home.appending(path: "Platte/ollama"), path: "registry.ollama.ai/library/a/latest",
                         config: .config(digest("c1"), 10), layers: [.model(digest("a1"), 5_000)])
    try writeFile(home.appending(path: "Sammlung/x.gguf"),
                  bytes: ggufBytes(pairs: textModelPairs(arch: "llama", name: "X", sizeLabel: "1B", fileType: 15)), size: 1_000)
    var settings = FolderSettings()
    for name in ["Platte/ollama", "Sammlung"] { settings.add(home.appending(path: name), origin: .person, besides: []) }

    let found = ModelSearch.run(home: home, environment: [:], settings: settings)

    #expect(found.models.map { "\($0.program.name): \($0.name)" } == ["Ollama: a:latest", "Sonstige: X"])
}

@Test("S-008 Im Testlauf zählen eigene und geänderte Ordner nur in /tmp; eine kaputte Datei wird beiseitegelegt")
func testRunsKeepOnlyTmpFoldersAndBrokenFilesStay() throws {
    var settings = FolderSettings()
    settings.added = [AddedFolder(path: "/Users/person/Modelle", origin: .person), AddedFolder(path: "/tmp/eigene", origin: .person)]
    settings.moved = ["/x/.ollama/models": "/Users/person/ollama", "/x/MLXModels": "/tmp/mlx"]

    let limited = SearchHome.searchSettings(settings, environment: ["APP_STORE": "/tmp/x.store"])

    #expect(limited.added.map(\.path) == ["/tmp/eigene"] && limited.moved == ["/x/MLXModels": "/tmp/mlx"])
    #expect(SearchHome.searchSettings(settings, environment: [:]) == settings)
    let folder = try makeTempFolder("folders-broken")
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: "Suchordner.json")
    try Data("kein JSON".utf8).write(to: file)
    #expect(FolderSettings.load(from: file) == FolderSettings())
    #expect(FileManager.default.fileExists(atPath: file.path + ".unlesbar") && !FileManager.default.fileExists(atPath: file.path))
}

@Test("1.0.1 Beim Laden fallen Fundordner von „Ganzen Mac durchsuchen“ in temporären Ordnern weg; eigene Ordner bleiben; ein zweites Mal ändert nichts")
func loadingDropsFoundFoldersInTemporaryLocations() throws {
    let home = URL(fileURLWithPath: "/Users/p")
    var settings = FolderSettings()
    settings.added = [
        AddedFolder(path: "/private/tmp/Eigene", origin: .person),
        AddedFolder(path: "/private/tmp/KIFinder-click-home/Externe Platte/KI", origin: .wholeMacSearch),
        AddedFolder(path: "/private/var/folders/ab/xyz/T/x", origin: .wholeMacSearch),
        AddedFolder(path: "/Users/p/Externe Platte/KI", origin: .wholeMacSearch),
        AddedFolder(path: "/Volumes/Platte/private/tmp/y", origin: .wholeMacSearch),
    ]
    settings.dismissed = ["/private/tmp/KIFinder-self-home/Projekte", "/Users/p/alt"]
    settings.off = ["/private/var/folders/ab/xyz/T/x", "/Users/p/.ollama/models"]

    let cleaned = settings.withoutTemporaryFinds(keepingBelow: home)

    #expect(cleaned.added == [AddedFolder(path: "/private/tmp/Eigene", origin: .person),
                              AddedFolder(path: "/Users/p/Externe Platte/KI", origin: .wholeMacSearch)]
            && cleaned.dismissed == ["/Users/p/alt"] && cleaned.off == ["/Users/p/.ollama/models"])
    #expect(cleaned.withoutTemporaryFinds(keepingBelow: home) == cleaned)
}

@Test("1.0.1 Im Testlauf bleiben die Fundordner im Testordner in /tmp; die bereinigte Datei wird gespeichert")
func loadingKeepsFoundFoldersBelowTheTestHome() throws {
    let folder = try makeTempFolder("settings-temp")
    defer { try? FileManager.default.removeItem(at: folder) }
    let testHome = folder.appending(path: "KIFinder-self-home")
    let inTestHome = AddedFolder(path: testHome.appending(path: "Projekte/alt/.versteckt").path, origin: .wholeMacSearch)
    var settings = FolderSettings()
    settings.added = [inTestHome, AddedFolder(path: "/private/tmp/KIFinder-click-home/Externe Platte/KI", origin: .wholeMacSearch)]
    let file = folder.appending(path: "Suchordner.json")
    try settings.save(to: file)

    let loaded = FolderSettings.loadCleaned(from: file, home: testHome)

    #expect(loaded.added == [inTestHome] && FolderSettings.load(from: file) == loaded)
}
