import Foundation

/// What the person changed in Settings › **Ordner**: own **Suchordner**, program folders moved
/// to another path, folders switched off. Stored as JSON (`FolderSettings.load`, `save`);
/// every field has a default, so a file from an older version still loads.
public struct FolderSettings: Codable, Equatable, Sendable {
    /// Own folders, in the order they were added.
    public var added: [AddedFolder] = []
    /// A program folder the person moved: its own path (`SearchFolder.key`) → the path chosen.
    public var moved: [String: String] = [:]
    /// The keys (`SearchFolder.key`) of folders the person switched off.
    public var off: Set<String> = []
    /// Own folders the person removed: **Ganzen Mac durchsuchen** never adds them again.
    public var dismissed: Set<String> = []

    public init() {}
}

/// An own **Suchordner**: added by the person, or found by **Ganzen Mac durchsuchen** (S-009).
public struct AddedFolder: Codable, Hashable, Sendable {
    public enum Origin: String, Codable, Sendable {
        /// „Ordner hinzufügen…“ in Settings › Ordner.
        case person
        /// A folder with finds of **Ganzen Mac durchsuchen**.
        case wholeMacSearch
    }

    public var path: String
    public var origin: Origin

    public init(path: String, origin: Origin) {
        self.path = path
        self.origin = origin
    }
}

extension FolderSettings {
    private enum Keys: String, CodingKey { case added, moved, off, dismissed }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        added = try values.decodeIfPresent([AddedFolder].self, forKey: .added) ?? []
        moved = try values.decodeIfPresent([String: String].self, forKey: .moved) ?? [:]
        off = try values.decodeIfPresent(Set<String>.self, forKey: .off) ?? []
        dismissed = try values.decodeIfPresent(Set<String>.self, forKey: .dismissed) ?? []
    }

    /// Adds an own folder. False when it is a Suchordner already (the same folder, links resolved),
    /// so a folder is never searched twice, and for **Ganzen Mac durchsuchen** when the person removed
    /// it before. The person adding it by hand takes it back.
    @discardableResult
    public mutating func add(_ url: URL, origin: AddedFolder.Origin, besides folders: [SearchFolder]) -> Bool {
        let path = url.standardized.path
        let real = url.resolvingSymlinksInPath().standardized.path
        let known = folders.flatMap { [$0.url, URL(fileURLWithPath: $0.key)] }.map { $0.resolvingSymlinksInPath().standardized.path }
        guard !known.contains(real), !added.contains(where: { $0.path == path }),
              origin == .person || !dismissed.contains(path) else { return false }
        added.append(AddedFolder(path: path, origin: origin))
        dismissed.remove(path)
        return true
    }

    /// Takes an own folder out of the list and remembers it, so **Ganzen Mac durchsuchen** does not
    /// bring it back; program folders can only be switched off.
    public mutating func remove(key: String) {
        if added.contains(where: { $0.path == key }) { dismissed.insert(key) }
        added.removeAll { $0.path == key }
        off.remove(key)
    }

    /// „Durchsuchen“ ticked or not.
    public mutating func setOn(_ isOn: Bool, key: String) {
        if isOn { off.remove(key) } else { off.insert(key) }
    }

    /// Searches `url` instead of the program folder `key`; the program's own path again when they match.
    public mutating func move(key: String, to url: URL) {
        moved[key] = url.standardized.path == key ? nil : url.standardized.path
    }

    /// The program's own folder again.
    public mutating func reset(key: String) {
        moved[key] = nil
    }

    /// The settings in `file`; none when it is missing or unreadable, so the app always starts.
    /// An unreadable file is kept as „<name>.unlesbar“, so the next change does not overwrite it unseen.
    public static func load(from file: URL) -> FolderSettings {
        guard let info = ModelFile.regularFile(at: file) else { return FolderSettings() }
        if info.st_size <= 1 << 20, let data = try? Data(contentsOf: file),
           let settings = try? JSONDecoder().decode(FolderSettings.self, from: data) {
            return settings
        }
        let aside = file.appendingPathExtension("unlesbar")
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: file, to: aside)
        return FolderSettings()
    }

    /// Without the folders **Ganzen Mac durchsuchen** found in temporary folders
    /// (`WholeMacSearch.isTemporary`; version 1.0 walked /private/tmp and added the test homes of
    /// KIFinder's own checks), and without the removed or switched-off entries for such places.
    /// Folders the person added stay, and so does everything below `home`: in a test run the test
    /// home lies in /tmp. Changes nothing a second time.
    public func withoutTemporaryFinds(keepingBelow home: URL) -> FolderSettings {
        let realHome = WholeMacSearch.realPath(home)
        func isTemporary(_ path: String) -> Bool {
            WholeMacSearch.isTemporary(path) && !WholeMacSearch.isInside(WholeMacSearch.realPath(URL(fileURLWithPath: path)), realHome)
        }
        var cleaned = self
        let dropped = Set(added.filter { $0.origin == .wholeMacSearch && isTemporary($0.path) }.map(\.path))
        cleaned.added = added.filter { $0.origin != .wholeMacSearch || !dropped.contains($0.path) }
        cleaned.dismissed = dismissed.filter { !isTemporary($0) }
        cleaned.off = off.subtracting(dropped)
        return cleaned
    }

    /// The settings in `file` as a start of the app uses them: `withoutTemporaryFinds`, saved
    /// back when that changed something, so the file is clean too. Runs at every start.
    public static func loadCleaned(from file: URL, home: URL) -> FolderSettings {
        let loaded = load(from: file)
        let cleaned = loaded.withoutTemporaryFinds(keepingBelow: home)
        if cleaned != loaded { try? cleaned.save(to: file) }
        return cleaned
    }

    public func save(to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: file, options: .atomic)
    }
}

extension SearchFolder {
    /// An own folder (added by the person or found by Ganzen Mac durchsuchen): it can be removed.
    public var isAdded: Bool {
        if case .added = source { return true }
        return false
    }

    /// A program folder the person moved to another path.
    public var isMoved: Bool { !isAdded && url.path != key }

    /// The path for the table, „~/…“ below `home`.
    public func path(home: URL) -> String {
        HomePath.short(url.path, home: home)
    }

    /// The small line under the path: where the folder comes from, when that is not plain.
    public func note(home: URL) -> String? {
        switch source {
        case .added(.wholeMacSearch): "Gefunden bei „Ganzen Mac durchsuchen“"
        case .added(.person): "Eigener Ordner"
        case .variable(let name) where !isMoved: "Aus \(name)"
        case .configured(let file) where !isMoved: "Aus \(file)"
        case .standard, .variable, .configured: isMoved ? "Geändert, sonst \(HomePath.short(key, home: home))" : nil
        }
    }
}

/// A path as the app shows it: „~/…“ below the home folder (the person's, or the test home).
public enum HomePath {
    public static func short(_ path: String, home: URL) -> String {
        path == home.path ? "~" : path.hasPrefix(home.path + "/") ? "~/" + path.dropFirst(home.path.count + 1) : path
    }
}
