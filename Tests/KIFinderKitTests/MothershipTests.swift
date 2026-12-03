import Foundation
import Testing
@testable import KIFinderKit

private let personHome = URL(fileURLWithPath: "/Users/person", isDirectory: true)

@Test("S-044 Ein Prüflauf von Mothership sucht unter „<APP_STORE>-modelle-home“ in /tmp, nie im Benutzerordner")
func mothershipTestHome() {
    let env = SearchHome.mothershipEnvironment(["APP_STORE": "/tmp/Tagwerk-self.store"])
    #expect(SearchHome.resolve(environment: env, home: personHome).path == "/tmp/Tagwerk-self.store-modelle-home")
    #expect(SearchHome.trashFolder(environment: env, home: personHome)?.path == "/tmp/Tagwerk-self.store-modelle-home-Papierkorb")
    #expect(SearchHome.accessHome(environment: env, home: personHome).path == "/tmp/Tagwerk-self.store-modelle-home-Zugriff")
    #expect(SearchHome.systemRoot(environment: env, home: personHome).path == "/tmp/Tagwerk-self.store-modelle-home-System")
    #expect(SearchHome.wholeMacRoots(environment: env, home: personHome, volumes: { [URL(fileURLWithPath: "/")] })
        .map(\.path) == ["/tmp/Tagwerk-self.store-modelle-home"])
}

@Test("S-044 Ohne Prüflauf bleibt die Umgebung, wie sie ist, und die Suche im Benutzerordner")
func mothershipNormalStart() {
    let env = ["PATH": "/usr/bin"]
    #expect(SearchHome.mothershipEnvironment(env) == env)
    #expect(SearchHome.resolve(environment: SearchHome.mothershipEnvironment(env), home: personHome) == personHome)
}

@Test("S-044 Ein APP_STORE außerhalb von /tmp führt nie in den Benutzerordner", arguments: [
    "/Users/person/x.store", "/tmp/../Users/person/x.store",
])
func mothershipStoreOutsideTmp(store: String) {
    let env = SearchHome.mothershipEnvironment(["APP_STORE": store])
    #expect(env["APP_HOME"] == nil)
    #expect(SearchHome.resolve(environment: env, home: personHome).path == SearchHome.fallback.path)
    #expect(SearchHome.isInTmp(SearchHome.mothershipSettingsFile(environment: env, home: personHome)))
}

@Test("S-046 Mothership sichert die Suchordner in seinem eigenen Ordner, im Prüflauf neben APP_STORE")
func mothershipSettingsFile() {
    #expect(SearchHome.mothershipSettingsFile(environment: [:], home: personHome).path
        == "/Users/person/Library/Application Support/Mothership/Suchordner.json")
    #expect(SearchHome.kiFinderSettingsFile(environment: [:], home: personHome).path
        == "/Users/person/Library/Application Support/KIFinder/Suchordner.json")
    let test = ["APP_STORE": "/tmp/Tagwerk-self.store"]
    #expect(SearchHome.mothershipSettingsFile(environment: test, home: personHome).path == "/tmp/Tagwerk-self.store-suchordner.json")
    #expect(SearchHome.kiFinderSettingsFile(environment: test, home: personHome).path == "/tmp/Tagwerk-self.store-kifinder-suchordner.json")
}

private func tempFolder() throws -> URL {
    let folder = URL(fileURLWithPath: "/private/tmp/Mothership-unit-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

@Test("S-046 Übernahme der KIFinder-Suchordner: nichts doppelt, eigene bleiben eigene")
func uebernahmeOhneDoppelte() throws {
    var kifinder = FolderSettings()
    kifinder.added = [AddedFolder(path: "/Volumes/KI/Modelle", origin: .wholeMacSearch),
                      AddedFolder(path: "/Users/person/Eigene", origin: .person),
                      AddedFolder(path: "/Volumes/KI/Modelle/", origin: .person),
                      AddedFolder(path: "/Users/person/./Eigene", origin: .wholeMacSearch)]
    kifinder.off = ["/Users/person/.ollama/models"]
    kifinder.moved = ["/Users/person/.lmstudio/models": "/Volumes/KI/LM Studio"]
    kifinder.dismissed = ["/Volumes/Alt", "/Users/person/Eigene"]
    let sauber = SuchordnerUebernahme.bereinigt(kifinder)
    #expect(sauber.added == [AddedFolder(path: "/Volumes/KI/Modelle", origin: .person), AddedFolder(path: "/Users/person/Eigene", origin: .person)])
    #expect(sauber.off == kifinder.off && sauber.moved == kifinder.moved)
    #expect(sauber.dismissed == ["/Volumes/Alt"])
}

@Test("S-046 Beim ersten Start kopiert Mothership KIFinders Datei, KIFinders Datei bleibt")
func uebernahmeKopiert() throws {
    let folder = try tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let quelle = folder.appending(path: "KIFinder/Suchordner.json"), ziel = folder.appending(path: "Mothership/Suchordner.json")
    var kifinder = FolderSettings()
    kifinder.added = [AddedFolder(path: "/Volumes/KI", origin: .wholeMacSearch)]
    try kifinder.save(to: quelle)
    let vorher = try Data(contentsOf: quelle)
    #expect(SuchordnerUebernahme.uebernehmen(von: quelle, nach: ziel) == .uebernommen(eigeneOrdner: 1))
    #expect(FolderSettings.load(from: ziel) == kifinder)
    #expect(try Data(contentsOf: quelle) == vorher)
}

@Test("S-046 Hat Mothership schon eigene Suchordner, ändert die Übernahme nichts")
func uebernahmeNurEinmal() throws {
    let folder = try tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let quelle = folder.appending(path: "k.json"), ziel = folder.appending(path: "m.json")
    var kifinder = FolderSettings()
    kifinder.off = ["/a"]
    try kifinder.save(to: quelle)
    var eigene = FolderSettings()
    eigene.off = ["/b"]
    try eigene.save(to: ziel)
    #expect(SuchordnerUebernahme.uebernehmen(von: quelle, nach: ziel) == .schonEigene)
    #expect(FolderSettings.load(from: ziel) == eigene)
}

@Test("S-046 Ohne KIFinder oder mit unlesbarer Datei übernimmt Mothership nichts und lässt die Datei liegen")
func uebernahmeOhneQuelle() throws {
    let folder = try tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let ziel = folder.appending(path: "m.json")
    #expect(SuchordnerUebernahme.uebernehmen(von: folder.appending(path: "fehlt.json"), nach: ziel) == .keineQuelle)
    let kaputt = folder.appending(path: "kaputt.json")
    try Data("kein json".utf8).write(to: kaputt)
    #expect(SuchordnerUebernahme.uebernehmen(von: kaputt, nach: ziel) == .keineQuelle)
    #expect(FileManager.default.fileExists(atPath: kaputt.path))
    #expect(!FileManager.default.fileExists(atPath: kaputt.path + ".unlesbar"))
    #expect(!FileManager.default.fileExists(atPath: ziel.path))
}
