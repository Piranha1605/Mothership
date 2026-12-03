import Foundation
import Testing
import KIFinderKit

private let personHome = URL(fileURLWithPath: "/Users/person", isDirectory: true)
private let drawThings = DiskAccess.ProtectedPlace(name: "Draw Things", path: "Library/Containers/com.liuliu.draw-things")
private let macWhisper = DiskAccess.ProtectedPlace(name: "MacWhisper aus dem App Store", path: "Library/Containers/com.goodsnooze.MacWhisper")

@Test("S-010 Ein nicht lesbarer geschützter Ordner ergibt „Zugriff fehlt“; ein lesbarer, oder gar keiner auf dem Mac, ergibt keinen Hinweis", arguments: [
    ([DiskAccess.Look.denied], true),
    ([.absent, .denied], true),
    ([.readable], false),
    // One readable probe shows the access works; the other may be locked for its own reasons.
    ([.denied, .readable], false),
    ([.absent, .absent], false),
    ([], false),
])
func missingAccessFollowsFromTheProbes(probes: [DiskAccess.Look], missing: Bool) {
    #expect((DiskAccess.hint(probes: probes, present: []) != nil) == missing)
}

@Test("S-010 Die Probe sieht einen gesperrten, einen offenen und einen fehlenden Ordner auf der Platte")
func probeLooksAtRealFolders() throws {
    let home = try makeTempFolder("access-look")
    let locked = home.appending(path: "Library/Safari"), open = home.appending(path: "Library/Containers/com.apple.stocks")
    try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: open, withIntermediateDirectories: true)
    chmod(locked.path, 0)
    defer {
        chmod(locked.path, 0o755)
        try? FileManager.default.removeItem(at: home)
    }
    #expect(DiskAccess.look(at: locked) == .denied)
    #expect(DiskAccess.look(at: open) == .readable)
    #expect(DiskAccess.look(at: home.appending(path: "Library/Mail")) == .absent)
    // A home with one locked probe and no other lacks the access; once it opens, the hint goes.
    #expect(DiskAccess.check(home: home, probes: ["Library/Safari"], places: []) != nil)
    chmod(locked.path, 0o755)
    #expect(DiskAccess.check(home: home, probes: ["Library/Safari"], places: []) == nil)
}

@Test("S-010 Der Hinweis nennt die bekannten geschützten Orte, die auf dem Mac liegen, sonst geschützte Ordner allgemein")
func hintNamesThePlacesOnThisMac() throws {
    let home = try makeTempFolder("access-places")
    let probe = home.appending(path: "Library/Containers/com.apple.stocks")
    try FileManager.default.createDirectory(at: probe, withIntermediateDirectories: true)
    chmod(probe.path, 0)
    defer {
        chmod(probe.path, 0o755)
        try? FileManager.default.removeItem(at: home)
    }
    let general = DiskAccess.check(home: home, probes: ["Library/Containers/com.apple.stocks"], places: [drawThings, macWhisper])
    #expect(general?.hiddenPlaces == [])
    #expect(general?.message == "KIFinder kann geschützte Ordner nicht durchsuchen, etwa die von Apps aus dem App Store.")
    #expect(general?.detail == "Erlaube den Festplattenvollzugriff, dann sind sie beim nächsten Durchsuchen dabei.")

    try FileManager.default.createDirectory(at: home.appending(path: drawThings.path), withIntermediateDirectories: true)
    let one = DiskAccess.check(home: home, probes: ["Library/Containers/com.apple.stocks"], places: [drawThings, macWhisper])
    #expect(one?.message == "KIFinder sieht die Modelle von Draw Things nicht.")
    #expect(one?.detail == "Erlaube den Festplattenvollzugriff, dann erscheinen sie beim nächsten Durchsuchen.")

    try FileManager.default.createDirectory(at: home.appending(path: macWhisper.path), withIntermediateDirectories: true)
    let two = DiskAccess.check(home: home, probes: ["Library/Containers/com.apple.stocks"], places: [drawThings, macWhisper])
    #expect(two?.hiddenPlaces == ["Draw Things", "MacWhisper aus dem App Store"])
    #expect(two?.message == "KIFinder sieht die Modelle von Draw Things und MacWhisper aus dem App Store nicht.")

    let three = DiskAccess.hint(probes: [.denied], present: [drawThings, macWhisper, .init(name: "Sogni", path: "x")])
    #expect(three?.message == "KIFinder sieht die Modelle von Draw Things, MacWhisper aus dem App Store und Sogni nicht.")
}

@Test("S-010 Die bekannten Orte stehen in einer Liste, die spätere Stories ergänzen: Draw Things und MacWhisper aus dem App Store")
func knownPlacesAreData() {
    #expect(DiskAccess.protectedPlaces.contains(drawThings))
    #expect(DiskAccess.protectedPlaces.contains(macWhisper))
    #expect(!DiskAccess.probes.isEmpty && DiskAccess.probes.allSatisfy { !$0.hasPrefix("/") })
    // Another app's container can be opened by the App-Data question instead of Full Disk Access.
    #expect(!DiskAccess.probes.contains { $0.hasPrefix("Library/Containers/") || $0.hasPrefix("Library/Group Containers/") })
}

@Test("S-010 Im Testlauf liegen alle Proben in /tmp neben dem Testordner, sonst im Benutzerordner", arguments: [
    (["APP_STORE": "/tmp/KIFinder-self.store", "APP_HOME": "/tmp/KIFinder-self-home"], "/tmp/KIFinder-self-home-Zugriff"),
    (["APP_STORE": "/tmp/x.store", "APP_HOME": "/Users/person"], "/tmp/KIFinder-home-Zugriff"),
    (["PATH": "/usr/bin"], "/Users/person"),
])
func accessHomeStaysInTmpInTestRuns(environment: [String: String], expected: String) {
    #expect(SearchHome.accessHome(environment: environment, home: personHome).path == expected)
}
