import Foundation

/// A **Modelldatei**: one file on disk that belongs to a **Modell**.
/// Two paths to the same data (a hardlink, a symbolic link) share one `FileID`.
public struct ModelFile: Hashable, Sendable {
    public let url: URL
    /// Logical file size in bytes, what Finder shows as "Größe" (also for sparse files).
    public let size: Int64
    public let id: FileID
    /// When the data was last written (`st_mtime`): for a download, when it finished.
    public let modified: Date

    public init(url: URL, size: Int64, id: FileID, modified: Date = .distantPast) {
        self.url = url
        self.size = size
        self.id = id
        self.modified = modified
    }

    /// The file at `url`, following symbolic links; nil when it is missing or no regular file.
    public init?(url: URL) {
        guard let info = Self.regularFile(at: url) else { return nil }
        let time = info.st_mtimespec
        self.init(url: url, size: Int64(info.st_size),
                  id: FileID(device: UInt64(bitPattern: Int64(info.st_dev)), inode: info.st_ino),
                  modified: Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1e9))
    }

    /// `stat` of the file behind `url` (links followed) when it is a regular file.
    /// Opening a named pipe or a device instead would block or touch hardware.
    static func regularFile(at url: URL) -> stat? {
        var info = stat()
        guard stat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        return info
    }
}

/// Which data on which volume a file holds: device and inode.
public struct FileID: Hashable, Sendable {
    public let device: UInt64
    public let inode: UInt64

    public init(device: UInt64, inode: UInt64) {
        self.device = device
        self.inode = inode
    }
}

extension Sequence<ModelFile> {
    /// Each piece of data once: the first path wins when several name the same file.
    func uniqued() -> [ModelFile] {
        var seen = Set<FileID>()
        return filter { seen.insert($0.id).inserted }
    }

    /// The bytes these files take, each piece of data once.
    var totalSize: Int64 { uniqued().reduce(0) { $0 + $1.size } }
}
