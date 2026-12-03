import Foundation
import Synchronization

/// **Ganzen Mac durchsuchen**: walks whole folder trees (every local volume, or in a test run
/// a folder in /tmp, `SearchHome.wholeMacRoots`) and finds **Modelldateien** by their first bytes,
/// never by their names (docs/research/dateiformate.md). Runs synchronously and only reads;
/// call it off the main thread.
///
/// Fast on a whole disk: one directory enumeration with size and type prefetched, files below
/// `minimumSize` are never opened, of the rest only the first 64 bytes are read. Never enters
/// packages (apps, libraries), the Papierkorb, Time Machine backups, system folders, temporary
/// folders (`temporaryFolders`), the folders in `skipping` (the known **Suchordner**, searched
/// anyway) and links.
public enum WholeMacSearch {
    /// Smaller files are skipped before they are opened: the research's minimum for formats with a
    /// strong signature (GGUF, safetensors); smaller ones are vocabularies or test files.
    public static let minimumSize: Int64 = FileFormat.allCases.map(\.wholeMacMinimum).min() ?? 1_000_000

    /// Folders never entered, wherever they are: the Papierkorb, Time Machine, Spotlight and
    /// other system bookkeeping on every volume.
    static let skippedNames: Set<String> = [
        ".Trash", ".Trashes", "Backups.backupdb", ".timemachine", ".MobileBackups", ".Spotlight-V100",
        ".fseventsd", ".DocumentRevisions-V100", ".TemporaryItems", ".PKInstallSandboxManager",
    ]

    /// Folders of the start volume never entered: macOS itself, its swap files, device and network
    /// mounts, and /Volumes (each local volume is a root of its own; network volumes are left out).
    static let skippedPaths: Set<String> = [
        "/System", "/private/var/vm", "/Library/Apple", "/dev", "/Volumes", "/net", "/home", "/cores",
    ]

    /// The temporary folders of a volume, below its root: /tmp and /var are links to them, and
    /// /private/var/folders holds every user's temporary folder (FileManager's `temporaryDirectory`).
    /// Their files are not the person's models: other apps, and KIFinder's own checks, leave test
    /// and download files there (docs/FIXLOG.md). ~/Library/Caches is no such folder (llama.cpp).
    static let temporaryBelowVolume = ["private/tmp", "private/var"]

    /// The temporary folders a walk from `root` never enters: those of the volume `root` stands for
    /// (`temporaryBelowVolume`), those of the start volume and FileManager's `temporaryDirectory`,
    /// real paths as the walk sees them. None that holds `root` itself, so a test home in /tmp is
    /// walked as before.
    public static func temporaryFolders(of root: URL) -> Set<String> {
        let realRoot = realPath(root)
        let base = realRoot == "/" ? "" : realRoot
        let folders = temporaryBelowVolume.flatMap { ["\(base)/\($0)", "/\($0)"] } + [realPath(FileManager.default.temporaryDirectory)]
        return Set(folders.filter { !isInside(realRoot, $0) })
    }

    /// Whether `path` (links resolved) lies in a temporary folder of the start volume or of a volume
    /// in /Volumes (`temporaryBelowVolume`), or in FileManager's `temporaryDirectory`.
    public static func isTemporary(_ path: String) -> Bool {
        let real = realPath(URL(fileURLWithPath: path))
        let parts = real.split(separator: "/").map(String.init)
        let belowVolume = parts.first == "Volumes" && parts.count > 2 ? Array(parts.dropFirst(2)) : parts
        return isInside(real, realPath(FileManager.default.temporaryDirectory))
            || temporaryBelowVolume.contains { belowVolume.starts(with: $0.split(separator: "/").map(String.init)) }
    }

    /// `path` is `folder` or lies below it.
    static func isInside(_ path: String, _ folder: String) -> Bool {
        path == folder || path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/")
    }

    /// Where the walk is and how many model files it found so far.
    public struct Progress: Sendable, Equatable {
        public let folder: URL
        public let finds: Int

        public init(folder: URL, finds: Int) {
            self.folder = folder
            self.finds = finds
        }

        /// „Durchsuche ~/Projekte/alt … (12 Funde)“.
        public func text(home: URL) -> String {
            "Durchsuche \(HomePath.short(folder.path, home: home)) … (\(finds) \(finds == 1 ? "Fund" : "Funde"))"
        }
    }

    /// What one walk found.
    public struct Outcome: Sendable, Equatable {
        /// The model files, each piece of data once.
        public let finds: [URL]
        /// Folders the walk could not open (no permission): skipped and counted.
        public let unreadableFolders: Int
        /// `shouldStop` said yes before the walk was through.
        public let stopped: Bool
    }

    /// Walks every root. `report` hears about every folder entered (the caller decides how often
    /// to show it); `shouldStop` is asked for every entry, so a stop takes effect at once.
    public static func walk(roots: [URL], skipping: [URL] = [], shouldStop: @Sendable () -> Bool = { false },
                            report: @Sendable (Progress) -> Void = { _ in }) -> Outcome {
        // Both spellings: the enumerator writes real paths (/private/tmp for /tmp).
        let skipped = Set(skipping.flatMap { [$0.standardized.path, realPath($0)] })
        var finds: [URL] = []
        var seen = Set<FileID>()
        var unreadable = 0
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        for root in roots {
            // The enumerator resolves links in the root (/tmp → /private/tmp); paths keep the root's spelling.
            let rootPath = root.standardized.path, realRoot = realPath(root)
            func asBelowRoot(_ url: URL) -> URL {
                url.path.hasPrefix(realRoot + "/") ? URL(fileURLWithPath: rootPath + url.path.dropFirst(realRoot.count)) : url
            }
            let temporary = temporaryFolders(of: root)
            let errors = UnreadableCounter()
            guard let walk = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                            options: [.skipsPackageDescendants],
                                                            errorHandler: { _, error in errors.record(error); return true })
            else { continue }
            for case let url as URL in walk {
                if shouldStop() {
                    return Outcome(finds: finds, unreadableFolders: unreadable + errors.value, stopped: true)
                }
                guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isSymbolicLink != true else { continue }
                if values.isDirectory == true {
                    if skippedNames.contains(url.lastPathComponent) || skippedPaths.contains(url.path) || skipped.contains(url.path)
                        || temporary.contains(url.path) {
                        walk.skipDescendants()
                    } else if ModelFolder.coreMLExtensions.contains(url.pathExtension.lowercased()) {
                        // S-012: a Core ML model is a folder; it counts by the size of its files. Those in apps
                        // and in /System are never reached (packages and /System are skipped).
                        walk.skipDescendants()
                        if let package = coreMLPackage(at: url), seen.insert(package).inserted {
                            finds.append(asBelowRoot(url))
                            report(Progress(folder: asBelowRoot(url.deletingLastPathComponent()), finds: finds.count))
                        }
                    } else {
                        report(Progress(folder: asBelowRoot(url), finds: finds.count))
                    }
                } else if values.isRegularFile == true, Int64(values.fileSize ?? 0) >= minimumSize,
                          let file = modelFile(at: url), seen.insert(file).inserted {
                    finds.append(asBelowRoot(url))
                    report(Progress(folder: asBelowRoot(url.deletingLastPathComponent()), finds: finds.count))
                }
            }
            unreadable += errors.value
        }
        return Outcome(finds: finds, unreadableFolders: unreadable, stopped: false)
    }

    /// Every mounted local volume, the start volume („/“) first; network volumes, hidden system
    /// volumes and volumes the Finder does not show (Time Machine mounts its backups that way)
    /// are left out. Only for a normal start (`SearchHome.wholeMacRoots`).
    public static func localVolumes() -> [URL] {
        let keys: Set<URLResourceKey> = [.volumeIsLocalKey, .volumeIsBrowsableKey]
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys),
                                                            options: [.skipHiddenVolumes]) ?? []
        let local = volumes.filter {
            let values = try? $0.resourceValues(forKeys: keys)
            return values?.volumeIsLocal == true && values?.volumeIsBrowsable == true
        }
        return local.sorted { ($0.path == "/" ? "" : $0.path) < ($1.path == "/" ? "" : $1.path) }
    }

    /// The path with every link resolved, /private kept (`resolvingSymlinksInPath` drops it from
    /// /private/tmp, the enumerator does not).
    /// A folder that is not there yet keeps its name below the real path of the nearest one that is.
    static func realPath(_ url: URL) -> String {
        let path = url.standardized.path
        if let real = realpath(path, nil) {
            defer { free(real) }
            return String(cString: real)
        }
        let parent = url.standardized.deletingLastPathComponent()
        guard parent.path != path else { return path }
        return URL(fileURLWithPath: realPath(parent)).appending(path: url.lastPathComponent).path
    }

    /// The file's data when its first bytes are a known model format. Never opens a file that is
    /// not on the disk right now (an iCloud file would be downloaded by reading it).
    /// S-012: each format has its own minimum size (`FileFormat.wholeMacMinimum`): small ONNX or Core ML
    /// files are often parts of something else.
    private static func modelFile(at url: URL) -> FileID? {
        var info = stat()
        guard !ModelFolder.isPartial(url.lastPathComponent), lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_flags & UInt32(SF_DATALESS) == 0,
              let format = FileFormat.detect(fileAt: url), Int64(info.st_size) >= format.wholeMacMinimum else { return nil }
        return FileID(device: UInt64(bitPattern: Int64(info.st_dev)), inode: info.st_ino)
    }

    /// S-012: a Core ML package (`.mlmodelc`, `.mlpackage`) whose files together reach the Core ML minimum.
    /// Files that are not on the disk right now (iCloud) are never opened; only sizes are read.
    private static func coreMLPackage(at url: URL) -> FileID? {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              let walk = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return nil }
        var total: Int64 = 0
        for case let file as URL in walk {
            let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if values?.isRegularFile == true { total += Int64(values?.fileSize ?? 0) }
            if total >= FileFormat.coreML.wholeMacMinimum {
                return FileID(device: UInt64(bitPattern: Int64(info.st_dev)), inode: info.st_ino)
            }
        }
        return nil
    }

    /// The folders that become **Suchordner** with the origin „Gefunden bei „Ganzen Mac durchsuchen““:
    /// for each find the folder that holds its model (`place(of:)`), but none in or below a known
    /// Suchordner or a folder the person removed (`dismissed`), and none below another new one,
    /// because the search goes into subfolders. Sorted by path.
    public static func newFolders(for finds: [URL], known: [SearchFolder], dismissed: Set<String> = []) -> [URL] {
        let taken = known.flatMap { [realPath($0.url), realPath(URL(fileURLWithPath: $0.key))] }
            + dismissed.map { realPath(URL(fileURLWithPath: $0)) }
        var places: [String: URL] = [:]
        for find in finds {
            let place = place(of: find)
            let real = realPath(place)
            if !taken.contains(where: { isInside(real, $0) }) { places[real] = place }
        }
        let paths = places.keys.sorted()
        return paths.filter { path in !paths.contains { $0 != path && isInside(path, $0) } }.compactMap { places[$0] }
    }

    /// The folder that holds the model of a model file, laid out as its program leaves it:
    /// the cache above a Hugging Face repo (`models--org--name`), the Ollama store above `blobs/`,
    /// the diffusers pipeline above a part (`model_index.json`), else the file's own folder.
    static func place(of file: URL) -> URL {
        let folder = file.deletingLastPathComponent()
        var above = folder
        while above.pathComponents.count > 1 {
            if above.lastPathComponent.hasPrefix(HuggingFaceRepo.prefix) { return above.deletingLastPathComponent() }
            above = above.deletingLastPathComponent()
        }
        let store = folder.deletingLastPathComponent()
        if folder.lastPathComponent == "blobs" && ModelSearch.isFolder(store.appending(path: "manifests")) { return store }
        if ModelFile.regularFile(at: store.appending(path: "model_index.json")) != nil { return store }
        return folder
    }
}

/// Counts the folders the enumerator could not open (its error handler must be Sendable).
private final class UnreadableCounter: Sendable {
    private let folders = Mutex(0)

    var value: Int { folders.withLock { $0 } }

    func record(_ error: Error) {
        let error = error as NSError
        let denied = error.domain == NSCocoaErrorDomain ? error.code == NSFileReadNoPermissionError
            : error.domain == NSPOSIXErrorDomain && (error.code == Int(EACCES) || error.code == Int(EPERM))
        guard denied else { return }
        folders.withLock { $0 += 1 }
    }
}

/// How a run of **Ganzen Mac durchsuchen** ended, in the words the window shows.
public struct WholeMacSummary: Sendable, Equatable {
    public let newModels: Int
    public let unreadableFolders: Int
    public let stopped: Bool

    public init(newModels: Int, unreadableFolders: Int, stopped: Bool) {
        self.newModels = newModels
        self.unreadableFolders = unreadableFolders
        self.stopped = stopped
    }

    /// „3 neue Modelle gefunden“, „Keine neuen Modelle gefunden“; after „Stopp“ with „Gestoppt: “ before it.
    public var message: String {
        let found = switch newModels {
        case 0: "keine neuen Modelle gefunden"
        case 1: "1 neues Modell gefunden"
        default: "\(newModels) neue Modelle gefunden"
        }
        return stopped ? "Gestoppt: \(found)" : found.prefix(1).uppercased() + found.dropFirst()
    }

    /// „4 Ordner ohne Zugriff übersprungen“, nil when every folder could be read.
    public var detail: String? {
        unreadableFolders == 0 ? nil : "\(unreadableFolders) Ordner ohne Zugriff übersprungen"
    }
}
