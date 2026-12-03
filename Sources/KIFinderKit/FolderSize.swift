import Foundation

/// S-098 (Mothership, Seite Dateien): the size of a folder as Info shows it, with KIFinder's rule for **Modelldateien**:
/// every piece of data counts once (`FileID`), so a hardlink or a symbolic link to a file in the folder adds nothing.
/// Links to folders are not followed (no loops, nothing outside the folder twice).
public enum FolderSize {
    public struct Result: Equatable, Sendable {
        /// Bytes, each piece of data once (logical size, what Finder shows as „Größe“).
        public let bytes: Int64
        /// Objects below the folder: files, folders and links.
        public let items: Int
    }

    /// Walks `folder`; nil when it cannot be read or `isCancelled` says stop (checked every 256 objects).
    public static func measure(_ folder: URL, isCancelled: () -> Bool = { false }) -> Result? {
        // The enumerator hides a folder it cannot open; ask the folder itself first.
        guard (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) != nil,
              let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                                                        options: [], errorHandler: { _, _ in true }) else { return nil }
        var files: [ModelFile] = []
        var items = 0
        for case let url as URL in walk {
            items += 1
            if items % 256 == 0, isCancelled() { return nil }
            if let file = ModelFile(url: url) { files.append(file) }
        }
        return Result(bytes: files.totalSize, items: items)
    }
}
