import Foundation
import Synchronization

/// S-012: **Apple Intelligence**, the model of macOS itself. macOS keeps it in
/// `/System/Library/AssetsV2/com_apple_MobileAsset_UAF_FM_*` (GenerativeModels, Visual, Overrides …;
/// docs/research/anbieter-und-speicherorte.md, 1d). KIFinder lists it for information with the size of
/// those folders: it reads only names and sizes, never the files, and it can never go to the Papierkorb
/// (`TrashPlan`). `system` is „/“ in a normal start and a folder in /tmp in every test run
/// (`SearchHome.systemRoot`), so no test ever looks into /System.
struct AppleIntelligenceLocator: ProgramLocator {
    let program = Program.appleIntelligence
    let defaultFolders: [String] = []
    let variables: [FolderVariable] = []
    let system: URL

    static let assets = "System/Library/AssetsV2"
    static let prefix = "com_apple_MobileAsset_UAF_FM_"
    static let name = "Apple Intelligence"

    func sourcedFolders(home: URL, environment: [String: String]) -> [(url: URL, source: SearchFolder.Source)] {
        [(system.appending(path: Self.assets, directoryHint: .isDirectory), .standard)]
    }

    /// One model when Apple Intelligence's folders are there; none when they are not, or when the
    /// folder above them cannot be listed (then nothing can be told). Its size is unknown when any
    /// part of them could not be read.
    func models(in folder: URL) -> [Model] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        let parts = names.filter { $0.hasPrefix(Self.prefix) }.sorted().map { folder.appending(path: $0, directoryHint: .isDirectory) }
        guard let location = parts.first(where: { $0.lastPathComponent.hasSuffix("GenerativeModels") }) ?? parts.first else { return [] }
        var files: [ModelFile] = []
        var complete = true
        for part in parts {
            let sizes = Self.files(below: part)
            files += sizes.files
            complete = complete && sizes.complete
        }
        var info = ModelFileInfo(format: nil, kind: .text)
        info.name = Self.name
        var model = Model(id: location.path, name: Self.name, program: program, files: files, location: location, info: info)
        model.isSystem = true
        model.isSizeKnown = complete
        return [model]
    }

    /// Every regular file below `folder`, links not followed, and whether every folder could be listed.
    private static func files(below folder: URL) -> (files: [ModelFile], complete: Bool) {
        let failed = FailureFlag()
        guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                                                        options: [], errorHandler: { _, _ in failed.set(); return true })
        else { return ([], false) }
        var files: [ModelFile] = []
        for case let url as URL in walk {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values?.isRegularFile == true, values?.isSymbolicLink != true, let file = ModelFile(url: url) else { continue }
            files.append(file)
        }
        // The enumerator does not report a top folder it cannot open: that one is listed by hand.
        let listable = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) != nil
        return (files, listable && !failed.value)
    }
}

/// Set by the enumerator's error handler, which must be Sendable.
private final class FailureFlag: Sendable {
    private let flag = Mutex(false)
    var value: Bool { flag.withLock { $0 } }
    func set() { flag.withLock { $0 = true } }
}
