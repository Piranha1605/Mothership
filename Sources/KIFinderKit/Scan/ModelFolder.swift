import Foundation

/// Finds the models in a folder tree, the way LM Studio, llama.cpp, GPT4All, Jan, Osaurus and
/// the Hugging Face cache keep them. Per folder, the first rule that fits:
/// 1. It holds `models--org--name` folders: a Hugging Face cache, one **Modell** per repo
///    (`HuggingFaceRepo`); everything else in it (the shared `blobs/`, `xet/`, datasets) is skipped.
///    S-013: a folder with `snapshots/` and `blobs/` is such a repo under another name (RamaLama's
///    store, ModelScope 1.38), named by `naming`.
/// 2. It holds `config.json` or `adapter_config.json` and safetensors weights, or a diffusers
///    `model_index.json` with weights in its subfolders: the folder is one model (MLX,
///    transformers, PEFT, diffusers), named by its path, with every file below it.
/// 3. Otherwise every file whose first bytes are a known format is a **Modelldatei**;
///    parts of one model (`name-00001-of-00003.gguf`) become one model.
/// The same data under two names (a link, as `lms import` makes) becomes one model.
/// Follows links to folders (a model folder moved to another disk) but visits every real
/// folder once and never enters packages, so it cannot loop.
enum ModelFolder {
    /// Program folders are shallow (`publisher/repo/file`); deeper trees are no model store.
    static let maxDepth = 8

    /// How a program sorts its folders.
    enum Layout: Sendable {
        /// LLM programs: the head of each file says what it is.
        case plain
        /// S-011: the Bild-Programme. Typed folders (`loras/`, `vae/` …) say what a file is when its
        /// head does not (`ImageFolders`), and a folder of Core ML packages is one image model (Mochi Diffusion).
        case images
        /// S-012: the speech programs (whisper.cpp, OpenAI Whisper, MacWhisper, Superwhisper): a model whose
        /// head says nothing about its Art (a PyTorch checkpoint, a Core ML encoder) is Audio.
        case audio
    }

    /// S-011: real paths of folders no walk enters: other apps' containers while the **Festplattenvollzugriff**
    /// is missing (`ModelSearch.run(searchProtected:)`), so an own folder above them (~/Library) does not either.
    @TaskLocal static var avoided: [String] = []

    /// Folder names of Core ML models, which are folders themselves (packages).
    static let coreMLExtensions: Set<String> = ["mlmodelc", "mlpackage"]

    /// S-013: how a model that is a folder is named, from its path below the search folder.
    typealias Naming = @Sendable (_ parts: [String]) -> String

    /// "mlx-community/gemma-3-4b-it-4bit": the path below the search folder.
    static let pathName: Naming = { $0.joined(separator: "/") }

    /// `naming` names folder models; `skipping` are folder names the walk never enters (S-013: the
    /// Python environments of Pinokio's apps, thousands of files and no model of the person's).
    static func models(in folder: URL, program: Program, layout: Layout = .plain, naming: @escaping Naming = pathName,
                       skipping: Set<String> = []) -> [Model] {
        var walk = Walk(root: folder, program: program, layout: layout, naming: naming, skipping: skipping)
        walk.visit(folder, depth: 0)
        return walk.found
    }

    /// One walk through a search folder: the models found and the real folders seen.
    private struct Walk {
        let root: URL
        let program: Program
        let layout: Layout
        let naming: Naming
        let skipping: Set<String>
        var found: [Model] = []
        /// Loose model files already found: a second name for the same data is no new model.
        /// Repos and model folders stay models of their own even when they share data.
        var seenFiles = Set<FileID>()
        var visited = Set<String>()

        mutating func visit(_ directory: URL, depth: Int) {
            guard depth <= maxDepth, visited.insert(directory.resolvingSymlinksInPath().path).inserted else { return }
            let (files, entryFolders) = ModelFolder.entries(of: directory)
            if entryFolders.contains(where: { $0.lastPathComponent.hasPrefix(HuggingFaceRepo.prefix) }) {
                for repo in entryFolders where repo.lastPathComponent.hasPrefix(HuggingFaceRepo.prefix) {
                    if let model = HuggingFaceRepo.model(at: repo, program: program) { found.append(model) }
                }
                return
            }
            // S-013: the same layout without the `models--` names (RamaLama, ModelScope).
            let names = Set(entryFolders.map(\.lastPathComponent))
            // Without weights in its snapshots the folder is no such repo: the walk goes on as for any folder.
            if names.contains("snapshots"), names.contains("blobs"),
               let model = HuggingFaceRepo.model(at: directory, program: program, name: name(of: directory)) {
                found.append(model)
                return
            }
            // Core ML models are folders (packages). S-011: Mochi Diffusion and Sogni keep a model as a folder of
            // them (TextEncoder.mlmodelc, Unet.mlmodelc …), S-012: WhisperKit too (AudioEncoder.mlmodelc …).
            // Such a folder is one model; any other package is a model of its own (whisper.cpp's encoder).
            let packages = entryFolders.filter { ModelFolder.coreMLExtensions.contains($0.pathExtension.lowercased()) }
            if !packages.isEmpty, layout == .images || CoreMLParts.isPipeline(packages) {
                if let model = coreMLModel(directory, packages: packages) { found.append(model) }
                return
            }
            for package in packages {
                if let model = coreMLModel(package, packages: [package]) { found.append(model) }
            }
            let folders = entryFolders.filter { !packages.contains($0) }
            if files.contains(where: { ModelFolder.markers.contains($0.lastPathComponent) }) {
                // Weights right here; only a diffusers pipeline keeps them in subfolders (unet/, vae/).
                let pipeline = files.contains { $0.lastPathComponent == "model_index.json" }
                let all = ModelFolder.files(below: directory)
                // S-012: transformers folders also keep their weights as PyTorch (pytorch_model.bin).
                let weights = (pipeline ? all : files).filter { [.safetensors, .pytorch].contains(FileFormat.detect(fileAt: $0)) }
                if !weights.isEmpty {
                    if let model = ModelFolder.folderModel(directory, name: name(of: directory), files: all,
                                                           weights: weights, program: program) {
                        found.append(model)
                    }
                    return
                }
            }
            let adjust = { (info: ModelFileInfo, file: URL) -> ModelFileInfo in
                switch layout {
                case .plain: return info
                case .images: return ImageFolders.adjust(info, file: file, root: root)
                case .audio:
                    var audio = info
                    if info.kind == .unknown { audio.kind = .audio }
                    return audio
                }
            }
            for model in ModelFolder.models(from: files.filter { FileFormat.detect(fileAt: $0) != nil }, program: program, adjust: adjust)
            where ModelFile(url: model.location).map({ seenFiles.insert($0.id).inserted }) ?? false {
                found.append(model)
            }
            for folder in folders where !skipping.contains(folder.lastPathComponent) { visit(folder, depth: depth + 1) }
        }

        /// A Core ML model: a package, or a folder of packages, named by its folder without the extension
        /// (as the programs show it, docs/research). The parts say the Art; else the program's layout.
        func coreMLModel(_ folder: URL, packages: [URL]) -> Model? {
            let files = ModelFolder.files(below: folder).compactMap(ModelFile.init(url:))
            guard !files.isEmpty else { return nil }
            let kind = layout == .images ? .image : CoreMLParts.kind(of: packages) ?? (layout == .audio ? .audio : .unknown)
            let name = ModelFolder.coreMLExtensions.contains(folder.pathExtension.lowercased())
                ? folder.deletingPathExtension().lastPathComponent : folder.lastPathComponent
            return Model(id: folder.path, name: name, program: program, files: files, location: folder,
                         info: ModelFileInfo(format: .coreML, kind: kind))
        }

        /// The name of a folder model from its path below the search folder (`naming`).
        func name(of directory: URL) -> String {
            let parts = directory.pathComponents.dropFirst(root.pathComponents.count)
            return parts.isEmpty ? directory.lastPathComponent : naming(Array(parts))
        }
    }

    /// S-015: a download still running or cancelled („….gguf.part“, KIFinder's own Laden): no model yet.
    static func isPartial(_ name: String) -> Bool {
        name.lowercased().hasSuffix(".part")
    }

    /// Files that make a folder one model when weights lie next to (or below) them.
    static let markers: Set<String> = ["config.json", "model_index.json", "adapter_config.json"]

    /// The visible entries of a folder, sorted by name, split into files and folders.
    /// A link counts as what it points to. Listing a link to a folder gives nothing, so the
    /// target is listed and the paths stay under the link.
    static func entries(of directory: URL) -> (files: [URL], folders: [URL]) {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.resolvingSymlinksInPath().path)
        else { return ([], []) }
        var files: [URL] = []
        var folders: [URL] = []
        for name in names.sorted() where !name.hasPrefix(".") && !isPartial(name) {
            let entry = directory.appending(path: name)
            if !avoided.isEmpty, avoided.contains(where: { entry.resolvingSymlinksInPath().path.hasPrefix($0 + "/") }) { continue }
            let values = try? entry.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if values?.isDirectory == true {
                // A Core ML model is a package, but its files are the model: KIFinder goes in (S-011).
                if values?.isPackage != true || coreMLExtensions.contains(entry.pathExtension.lowercased()) { folders.append(entry) }
            } else {
                files.append(entry)
            }
        }
        return (files, folders)
    }

    /// Every regular file below `directory` (links followed, each real folder once), by path.
    static func files(below directory: URL) -> [URL] {
        var visited = Set<String>()
        var found: [URL] = []
        func visit(_ folder: URL, depth: Int) {
            guard depth <= maxDepth, visited.insert(folder.resolvingSymlinksInPath().path).inserted else { return }
            let (files, folders) = entries(of: folder)
            found += files.filter { ModelFile.regularFile(at: $0) != nil }
            for sub in folders { visit(sub, depth: depth + 1) }
        }
        visit(directory, depth: 0)
        return found
    }

    /// A folder that is one model: all its files count, the biggest weights file is its place.
    /// `infoFolder` holds the JSON files when they are not in `folder` itself (a snapshot of a repo).
    static func folderModel(_ folder: URL, name: String, files: [URL], weights: [URL], program: Program,
                            infoFolder: URL? = nil) -> Model? {
        let sized = weights.compactMap { url in ModelFile(url: url).map { (url, $0.size) } }
        guard let location = sized.max(by: { $0.1 < $1.1 || ($0.1 == $1.1 && $0.0.path > $1.0.path) })?.0 else { return nil }
        return Model(id: folder.path, name: name, program: program, files: files.compactMap(ModelFile.init(url:)),
                     location: location, info: .read(folder: infoFolder ?? folder, weights: weights))
    }

    /// One model per file, or per set of parts of one file.
    /// `adjust` lets the folder correct what the head says (`ImageFolders`).
    private static func models(from files: [URL], program: Program,
                               adjust: (ModelFileInfo, URL) -> ModelFileInfo = { info, _ in info }) -> [Model] {
        var parts: [String: [URL]] = [:]
        var order: [String] = []
        for file in files {
            let key = Shard(file.lastPathComponent).map { "\($0.base)/\($0.count)/\($0.fileExtension)" } ?? file.lastPathComponent
            if parts[key] == nil { order.append(key) }
            parts[key, default: []].append(file)
        }
        return order.compactMap { key in
            guard let urls = parts[key], let location = urls.first else { return nil }
            let files = urls.compactMap(ModelFile.init(url:))
            guard !files.isEmpty else { return nil }
            let info = adjust(ModelFileInfo.read(fileAt: location), location)
            return Model(id: location.path, name: info.name ?? displayName(of: location),
                         program: program, files: files, location: location, info: info)
        }
    }

    /// The file name without ".gguf" or ".safetensors" and without the part number.
    /// The folder names the model only where the folder is the model (rule 2).
    static func displayName(of file: URL) -> String {
        if let shard = Shard(file.lastPathComponent) { return shard.base }
        let name = file.lastPathComponent
        for suffix in [".gguf", ".safetensors", ".llamafile", ".ckpt", ".bin", ".pt", ".pth", ".onnx", ".tflite", ".h5", ".keras", ".mlmodel"] where name.lowercased().hasSuffix(suffix) {
            return String(name.dropLast(suffix.count))
        }
        return name
    }
}

/// One part of a model split into several files: `<base>-00001-of-00003.gguf` or
/// `.safetensors` (five digits each, the pattern llama.cpp and huggingface_hub write).
struct Shard {
    let base: String
    let count: Int
    let fileExtension: String

    init?(_ fileName: String) {
        guard let match = fileName.wholeMatch(of: /(.+)-(\d{5})-of-(\d{5})\.((?i:gguf|safetensors))/),
              let number = Int(match.2), let count = Int(match.3), number >= 1, number <= count else { return nil }
        base = String(match.1)
        self.count = count
        fileExtension = match.4.lowercased()
    }
}
