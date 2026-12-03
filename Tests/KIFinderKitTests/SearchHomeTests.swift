import Foundation
import Testing
import KIFinderKit

private let personHome = URL(fileURLWithPath: "/Users/person", isDirectory: true)

@Test("S-001 Im Testmodus beginnt die Suche in einem Testordner unter /tmp, nie im Benutzerordner", arguments: [
    (["APP_STORE": "/tmp/KIFinder-self.store"], "/tmp/KIFinder-home"),
    (["APP_STORE": "/tmp/KIFinder-self.store", "APP_HOME": "/tmp/KIFinder-self-home"], "/tmp/KIFinder-self-home"),
    (["APP_HOME": "/private/tmp/fixture"], "/private/tmp/fixture"),
    (["APP_STORE": "/tmp/x.store", "APP_HOME": "/Users/person"], "/tmp/KIFinder-home"),
    (["APP_STORE": "/tmp/x.store", "APP_HOME": "/tmp/../Users/person"], "/tmp/KIFinder-home"),
    (["APP_STORE": "/tmp/x.store", "APP_HOME": "/tmpfiles"], "/tmp/KIFinder-home"),
])
func testRunsSearchUnderTmp(environment: [String: String], expected: String) {
    #expect(SearchHome.resolve(environment: environment, home: personHome).path == expected)
}

@Test("S-001 Ohne Testmodus beginnt die Suche im Benutzerordner")
func normalStartSearchesHome() {
    #expect(SearchHome.resolve(environment: ["PATH": "/usr/bin"], home: personHome).path == "/Users/person")
}

@Test("S-001 Ein Testordner, der per Verknüpfung aus /tmp hinausführt, zählt nicht als Testordner")
func symlinkOutOfTmpIsRefused() throws {
    let link = URL(fileURLWithPath: "/tmp/KIFinder-unit-link-\(getpid())")
    try? FileManager.default.removeItem(at: link)
    // Points outside /tmp, like a link to the person's home would.
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: URL(fileURLWithPath: "/usr"))
    defer { try? FileManager.default.removeItem(at: link) }
    let home = SearchHome.resolve(environment: ["APP_STORE": "/tmp/x.store", "APP_HOME": link.path], home: personHome)
    #expect(home.path == "/tmp/KIFinder-home")
}

@Test("S-001 APP_STORE oder APP_HOME machen einen Lauf zum Testlauf", arguments: [
    (["APP_STORE": "/tmp/x.store"], true),
    (["APP_HOME": "/tmp/fixture"], true),
    (["APP_STORE": "", "PATH": "/usr/bin"], false),
])
func testRunDetection(environment: [String: String], expected: Bool) {
    #expect(SearchHome.isTestRun(environment: environment) == expected)
}

@Test("S-002 Im Testlauf zählen Ordner-Variablen wie OLLAMA_MODELS nur, wenn sie in /tmp liegen")
func testRunsIgnoreFolderVariablesOutsideTmp() {
    let test = ["APP_STORE": "/tmp/x.store", "OLLAMA_MODELS": "/Users/person/.ollama/models", "HF_HOME": "/tmp/hf",
                "LLAMA_CACHE": "~/models"]
    #expect(SearchHome.searchEnvironment(test) == ["APP_STORE": "/tmp/x.store", "HF_HOME": "/tmp/hf"])
    let normal = ["OLLAMA_MODELS": "/Volumes/Platte/ollama"]
    #expect(SearchHome.searchEnvironment(normal) == normal)
}
