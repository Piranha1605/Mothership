import Foundation
import Testing
@testable import KIFinderKit

@Suite("S-098 Ordnergröße")
struct FolderSizeTests {
    @Test func `S-098 Ordnergröße ohne Doppelzählung von Verknüpfungen`() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appending(path: "FolderSize-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: folder) }
        try fm.createDirectory(at: folder.appending(path: "Unter"), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 100).write(to: folder.appending(path: "a.bin"))
        try Data(repeating: 2, count: 50).write(to: folder.appending(path: "Unter/b.bin"))
        try fm.linkItem(at: folder.appending(path: "a.bin"), to: folder.appending(path: "harter Link"))
        try fm.createSymbolicLink(at: folder.appending(path: "Verknüpfung"), withDestinationURL: folder.appending(path: "a.bin"))
        try fm.createSymbolicLink(at: folder.appending(path: "Schleife"), withDestinationURL: folder)
        let result = try #require(FolderSize.measure(folder))
        #expect(result.bytes == 150)
        #expect(result.items == 6)
        #expect(FolderSize.measure(folder.appending(path: "gibt es nicht")) == nil)
        // Ohne Leserecht gibt es keine Größe (Info zeigt dann „--“, nicht „Null KB“).
        let gesperrt = folder.appending(path: "Gesperrt")
        try fm.createDirectory(at: gesperrt, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: gesperrt.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gesperrt.path) }
        #expect(FolderSize.measure(gesperrt) == nil)
    }
}
