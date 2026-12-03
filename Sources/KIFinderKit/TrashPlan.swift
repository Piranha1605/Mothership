import Foundation

/// What **In den Papierkorb legen** moves for one **Modell**, decided before anything moves.
/// Reads the file system (links, hardlink counts), never changes it.
///
/// The rule (docs/DECISIONS.md): a **Modelldatei** goes only when nothing else needs it:
/// no other model of the search uses the same data, no hardlink outside the plan names it,
/// and no other repo of a Hugging Face cache links to it in the shared `hub/blobs` store.
/// Links themselves always go; the real file only by that rule.
/// - A model that is a folder (a Hugging Face repo, an MLX folder) goes as that folder, with
///   its snapshot links and refs. When a file in it must stay, the folder stays too and
///   everything else in it goes.
/// - An Ollama model goes as its manifest and the blobs it alone uses.
/// - Loose model files go one by one.
public struct TrashPlan: Sendable {
    public let model: Model
    /// The paths that go to the Papierkorb, each once; a folder takes everything in it.
    public let items: [URL]
    /// The **Modelldateien** of the model that stay because something else still needs them.
    public let kept: [ModelFile]
    /// Every file in `kept` stays because another model of the search uses it (not only a
    /// hardlink or a link of a repo KIFinder does not list).
    public let keptForOtherModels: Bool
    /// Bytes that become free: every file that goes, each once.
    public let freedBytes: Int64

    /// Nil for a model of macOS itself (S-012): macOS does not allow Apple Intelligence to be removed;
    /// and for one its program removes only itself (S-013, `Model.removeCommand`).
    public init?(model: Model, in result: ScanResult) {
        guard Self.refusal(for: model) == nil else { return nil }
        self.model = model
        let ownPath = URL(fileURLWithPath: model.id)
        let root = Self.isFolder(ownPath) ? Self.canonical(ownPath).resolvingSymlinksInPath() : nil
        let neededElsewhere = Set(result.models.filter { $0.id != model.id }.flatMap(\.files).map(\.id))
        let rootFiles = root.map(Self.regularFiles(below:)) ?? []
        // The cache a repo lies in, as the search reached it, even when the repo folder is a link.
        var storeLinks = StoreLinks(root: root, hub: root == nil ? nil : Self.canonical(ownPath).deletingLastPathComponent())

        var goes: [ModelFile] = []
        var kept: [ModelFile] = []
        var keptForOtherModels = true
        for file in model.files {
            let real = file.url.resolvingSymlinksInPath()
            let insideRoot = root.map { Self.isInside(real, $0) } ?? false
            // The plan's own names for this data: in the folder that goes, or the one real path.
            let ownNames = insideRoot ? rootFiles.filter { $0.id == file.id }.count : 1
            let otherLinks = Self.linkCount(real) > max(ownNames, 1)
            if neededElsewhere.contains(file.id) {
                kept.append(file)
            } else if otherLinks || storeLinks.otherRepoLinks(to: file.id, at: real) {
                kept.append(file)
                keptForOtherModels = false
            } else {
                goes.append(file)
            }
        }

        var items: [URL] = []
        if let root {
            // A repo folder that is itself a link: the link goes too.
            if Self.isLink(Self.canonical(ownPath)) { items.append(Self.canonical(ownPath)) }
            let keptPaths = Set(rootFiles.filter { entry in kept.contains { $0.id == entry.id } }.map(\.url.path))
            items += Self.entries(of: root, leaving: keptPaths)
        } else if !model.files.contains(where: { Self.canonical($0.url) == Self.canonical(ownPath) }) {
            // The file that defines the model and holds no weights: the Ollama manifest.
            items.append(Self.canonical(ownPath))
        }
        for file in model.files {
            let path = Self.canonical(file.url)
            if root.map({ Self.isInside(path, $0) }) == true { continue }
            // A link goes with the model, whatever happens to the file it points to.
            if Self.isLink(path) { items.append(path) }
            let real = file.url.resolvingSymlinksInPath()
            if goes.contains(file), root.map({ Self.isInside(real, $0) }) != true { items.append(real) }
        }
        var seen = Set<String>()
        self.items = items.filter { seen.insert($0.path).inserted }
        self.kept = kept
        self.keptForOtherModels = keptForOtherModels
        freedBytes = goes.totalSize
    }

    /// S-012: why a model can never go to the Papierkorb, in the words of the tooltip; nil when it can.
    /// Apple Intelligence, and anything else in /System, however it was found (an own Suchordner there):
    /// the system volume is macOS's own. S-013: a model its program removes only itself (Docker Model Runner).
    public static func refusal(for model: Model) -> String? {
        let inSystem = ([model.location] + model.files.map(\.url)).contains { $0.resolvingSymlinksInPath().path.hasPrefix("/System/") }
        if model.isSystem || inSystem { return "macOS erlaubt nicht, \(model.name) in den Papierkorb zu legen" }
        return model.removeCommand.map { "\(model.program.name) verwaltet \(model.name) selbst; entferne es mit „\($0)“" }
    }

    // MARK: - Reading the file system

    /// The path with its folders resolved, its last part as it is (a link stays the link).
    static func canonical(_ url: URL) -> URL {
        url.deletingLastPathComponent().resolvingSymlinksInPath().appending(path: url.lastPathComponent)
    }

    static func isInside(_ url: URL, _ folder: URL) -> Bool {
        url.path.hasPrefix(folder.path + "/")
    }

    private static func lstatInfo(_ url: URL) -> stat? {
        var info = stat()
        return lstat(url.path, &info) == 0 ? info : nil
    }

    static func isLink(_ url: URL) -> Bool {
        lstatInfo(url).map { $0.st_mode & S_IFMT == S_IFLNK } ?? false
    }

    private static func isFolder(_ url: URL) -> Bool {
        var info = stat()
        return stat(url.path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }

    /// How many hardlinks name the data at `url`.
    private static func linkCount(_ url: URL) -> Int {
        var info = stat()
        return stat(url.path, &info) == 0 ? Int(info.st_nlink) : 1
    }

    /// Every regular file below `folder`, links not followed.
    static func regularFiles(below folder: URL) -> [(url: URL, id: FileID)] {
        guard let walk = FileManager.default.enumerator(atPath: folder.path) else { return [] }
        var found: [(url: URL, id: FileID)] = []
        while let relative = walk.nextObject() as? String {
            let url = folder.appending(path: relative)
            guard let info = lstatInfo(url), info.st_mode & S_IFMT == S_IFREG else { continue }
            found.append((url, FileID(device: UInt64(bitPattern: Int64(info.st_dev)), inode: info.st_ino)))
        }
        return found
    }

    /// `folder` itself when nothing in it stays; else its entries, going down only into
    /// the folders that hold a file that stays.
    private static func entries(of folder: URL, leaving kept: Set<String>) -> [URL] {
        guard kept.contains(where: { $0.hasPrefix(folder.path + "/") }) else { return [folder] }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.sorted().flatMap { name -> [URL] in
            let entry = folder.appending(path: name)
            if kept.contains(entry.path) { return [] }
            let isRealFolder = lstatInfo(entry).map { $0.st_mode & S_IFMT == S_IFDIR } ?? false
            return isRealFolder ? entries(of: entry, leaving: kept) : [entry]
        }
    }

    /// The links other entries of a Hugging Face cache (`models--`, `datasets--`, `spaces--`, …)
    /// have into the shared `hub/blobs` store. A repo that is no model (a dataset, a repo with
    /// only configuration) does not show up in the search, but its links still need the data.
    private struct StoreLinks {
        /// The cache folder, when the model is one of its repos.
        let hub: URL?
        let root: URL?
        /// Filled on first use: the cache is walked only when a file lies in its store.
        private var linked: Set<FileID>?

        /// `hub`: the folder the repo `root` was found in; used only when the repo is a `models--` folder.
        init(root: URL?, hub: URL?) {
            self.root = root
            let isRepo = root.map { $0.lastPathComponent.hasPrefix(HuggingFaceRepo.prefix) } ?? false
            self.hub = isRepo ? hub?.resolvingSymlinksInPath() : nil
        }

        /// Data in the cache, outside the repo, that another entry of the cache links to.
        mutating func otherRepoLinks(to id: FileID, at real: URL) -> Bool {
            guard let hub, TrashPlan.isInside(real, hub), root.map({ TrashPlan.isInside(real, $0) }) != true else { return false }
            if linked == nil { linked = Self.linkedData(in: hub, except: root) }
            return linked?.contains(id) ?? false
        }

        /// The data every link in the other entries of `hub` leads to.
        private static func linkedData(in hub: URL, except root: URL?) -> Set<FileID> {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: hub.path)) ?? []
            var ids = Set<FileID>()
            for name in names where name.contains("--") {
                let entry = hub.appending(path: name)
                guard entry.path != root?.path, let walk = FileManager.default.enumerator(atPath: entry.path) else { continue }
                while let relative = walk.nextObject() as? String {
                    let url = entry.appending(path: relative)
                    guard TrashPlan.isLink(url), let file = ModelFile(url: url) else { continue }
                    ids.insert(file.id)
                }
            }
            return ids
        }
    }
}
