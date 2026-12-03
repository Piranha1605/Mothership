import Foundation

// S-013: the further tools (docs/research/anbieter-und-speicherorte.md, 1a). Programs whose folders hold
// plain model files are `FolderLocator`s in `ModelSearch.locators`; these keep theirs in a way of their own.

/// Names of RamaLama's folder models: `store/<transport>/<org>/<name>` (or the older `models/…`) becomes
/// „org/name“, or „name“ when the org repeats it or is Ollama's „library“.
let ramaLamaNaming: ModelFolder.Naming = { parts in
    var rest = parts
    if let first = rest.first, ["store", "models"].contains(first) { rest.removeFirst() }
    if rest.count > 2 { rest.removeFirst() }
    if rest.count == 2, rest[0] == rest[1] || rest[0] == "library" { rest.removeFirst() }
    return rest.joined(separator: "/")
}

/// Names of ModelScope's folder models: below `hub/models/`, `models/` or `hub/` an „owner/name“, written
/// „owner--name“ by modelscope-hub 1.38 (without `snapshots/<rev>`) and with „___“ for every dot by the older SDK.
let modelScopeNaming: ModelFolder.Naming = { parts in
    var rest = Array(parts.drop { $0 == "hub" || $0 == "models" })
    // A snapshot folder without `blobs/` next to it is a folder model of its own (rule 2 of `ModelFolder`).
    if let snapshots = rest.firstIndex(of: "snapshots"), snapshots > 0 { rest = Array(rest[..<snapshots]) }
    return rest.joined(separator: "/").replacingOccurrences(of: "--", with: "/").replacingOccurrences(of: "___", with: ".")
}

/// Docker Model Runner: a content store (`pkg/distribution/internal/store`) with `models.json`, whose
/// `models[]` name each model's `id`, `tags` and `files` (digests), the data in `blobs/<alg>/<hex>`, the
/// manifests in `manifests/<alg>/<hex>` and unpacked copies in `bundles/<alg>/<hex>`. A model is its first
/// tag; its files are its blobs and its bundle. Docker keeps the list, so only Docker removes a model
/// (`Model.removeCommand`). Without a readable list the weights in `blobs/` are found by their heads.
struct DockerModelRunnerLocator: ProgramLocator {
    let program = Program.dockerModelRunner
    let defaultFolders = [".docker/models"]
    let variables = [FolderVariable("MODELS_PATH")]
    static let removeCommand = "docker model rm"

    private struct Index: Decodable {
        struct Entry: Decodable {
            let id: String
            let tags: [String]?
            let files: [String]?
        }
        let models: [Entry]
    }

    private struct Manifest: Decodable {
        struct Layer: Decodable { let digest: String }
        let config: Layer?
        let layers: [Layer]?
    }

    func models(in folder: URL) -> [Model] {
        let index = folder.appending(path: "models.json")
        guard let data = ModelConfig.readData(index, maxSize: 16 << 20),
              let entries = try? JSONDecoder().decode(Index.self, from: data).models else {
            return ModelFolder.models(in: folder.appending(path: "blobs"), program: program).map(managed)
        }
        return entries.compactMap { model($0, in: folder) }
    }

    private func model(_ entry: Index.Entry, in store: URL) -> Model? {
        guard let id = Self.path(of: entry.id) else { return nil }
        let manifest = store.appending(path: "manifests/\(id)")
        let layers = ModelConfig.readData(manifest, maxSize: 1 << 20).flatMap { try? JSONDecoder().decode(Manifest.self, from: $0) }
        let digests = (entry.files ?? []) + (layers?.layers ?? []).map(\.digest) + (layers?.config.map { [$0.digest] } ?? [])
        let blobs = digests.compactMap(Self.path(of:)).map { store.appending(path: "blobs/\($0)") }
        let files = (blobs + ModelFolder.files(below: store.appending(path: "bundles/\(id)"))).compactMap(ModelFile.init(url:))
        let weights = files.filter { FileFormat.detect(fileAt: $0.url) != nil }
        guard let location = (weights.isEmpty ? files : weights).max(by: { $0.size < $1.size })?.url else { return nil }
        let tag = entry.tags?.first.map(Self.shortTag) ?? String(entry.id.prefix(19))
        return managed(Model(id: manifest.path, name: tag, program: program, files: files, location: location,
                             info: .read(fileAt: location)))
    }

    private func managed(_ model: Model) -> Model {
        var model = model
        model.removeCommand = Self.removeCommand
        return model
    }

    /// „sha256/<hex>“ for a digest „sha256:<hex>“; nil for anything else, so no digest leads out of the store.
    static func path(of digest: String) -> String? {
        let parts = digest.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[0].allSatisfy({ $0.isLetter || $0.isNumber }),
              parts[1].count >= 32, parts[1].allSatisfy(\.isHexDigit) else { return nil }
        return "\(parts[0])/\(parts[1])"
    }

    /// „ai/llama3.2:1B-Q4_K_M“ as `docker model ls` shows it, without the registry of Docker Hub.
    static func shortTag(_ tag: String) -> String {
        for registry in ["index.docker.io/", "docker.io/"] where tag.hasPrefix(registry) { return String(tag.dropFirst(registry.count)) }
        return tag
    }
}

/// Msty: Msty 1.x (`Application Support/Msty`) and Msty Studio (`Application Support/MstyStudio`, from the
/// Homebrew casks). Its „Local AI“ service is Ollama, so a folder with `manifests/` and `blobs/` in them is
/// read as an Ollama store; where Msty keeps it is not documented (docs/research), so up to three levels deep.
/// Every other file is found by its head (GGUF and MLX models of Msty Studio).
struct MstyLocator: ProgramLocator {
    let program = Program.msty
    let defaultFolders = ["Library/Application Support/Msty", "Library/Application Support/MstyStudio"]
    let variables: [FolderVariable] = []

    func models(in folder: URL) -> [Model] {
        let stores = Self.ollamaStores(below: folder, depth: 3)
        let fromStores = stores.flatMap { OllamaLocator(program: program, defaultFolders: [], variables: []).models(in: $0) }
        let avoided = ModelFolder.avoided + stores.map { $0.resolvingSymlinksInPath().path }
        return fromStores + ModelFolder.$avoided.withValue(avoided) {
            ModelFolder.models(in: folder, program: program, skipping: Self.electronFolders)
        }
    }

    /// The folders every Electron app keeps next to its data: caches, browser storage and logs, never a model.
    static let electronFolders: Set<String> = ["Cache", "Code Cache", "GPUCache", "DawnCache", "DawnGraphiteCache", "DawnWebGPUCache",
                                               "IndexedDB", "Local Storage", "Session Storage", "blob_storage", "Crashpad",
                                               "Service Worker", "Shared Dictionary", "WebStorage", "logs"]

    /// Folders with `manifests/` and `blobs/`, at most `depth` levels below `folder`.
    static func ollamaStores(below folder: URL, depth: Int) -> [URL] {
        if ModelSearch.isFolder(folder.appending(path: "manifests")) && ModelSearch.isFolder(folder.appending(path: "blobs")) { return [folder] }
        guard depth > 0 else { return [] }
        return ModelFolder.entries(of: folder).folders.flatMap { ollamaStores(below: $0, depth: depth - 1) }
    }
}

/// Pinokio: its home `~/pinokio` (or the `home` in `~/.pinokio/config.json`) holds the shared drive of its
/// apps (`drive/drives/peers/d<time>/`, linked into the apps with `fs.link`), the apps (`api/<app>/`), and
/// its own Hugging Face and PyTorch caches (`cache/HF_HOME`, `cache/TORCH_HOME`, pinokiod environment.js).
/// The drive comes first, so a model linked into an app is listed at its real place. The apps' Python
/// environments are never entered.
struct PinokioLocator: ProgramLocator {
    let program = Program.pinokio
    let variables: [FolderVariable] = []
    static let homeFolder = "pinokio"
    static let parts = ["drive/drives/peers", "api", "cache/HF_HOME/hub", "cache/TORCH_HOME/hub/checkpoints"]
    static let configFile = ".pinokio/config.json"
    /// Folder names in the apps that hold thousands of files and no model of the person's: Python and Node
    /// environments, the pictures the apps made, and the code they cloned (Forge's `repositories/`).
    static let skipped: Set<String> = ["env", "venv", "node_modules", "site-packages", "__pycache__", "outputs", "output", "repositories"]

    var defaultFolders: [String] { Self.parts.map { "\(Self.homeFolder)/\($0)" } }

    func models(in folder: URL) -> [Model] {
        ModelFolder.models(in: folder, program: program, layout: .images, skipping: Self.skipped)
    }

    func sourcedFolders(home: URL, environment: [String: String]) -> [(url: URL, source: SearchFolder.Source)] {
        var folders = defaultFolders.map { (url: home.appending(path: $0, directoryHint: .isDirectory), source: SearchFolder.Source.standard) }
        guard let json = ModelConfig.readJSON(home.appending(path: Self.configFile), maxSize: ModelConfig.maxFileSize),
              let value = (json["home"] as? String)?.trimmingCharacters(in: .whitespaces),
              let other = SearchHome.configuredFolder(value, home: home) else { return folders }
        for part in Self.parts {
            let url = other.appending(path: part, directoryHint: .isDirectory)
            if !folders.contains(where: { $0.url.standardized.path == url.standardized.path }) {
                folders.append((url, .configured("config.json")))
            }
        }
        return folders
    }
}

/// Foundry Local (Microsoft): `~/.foundry/cache/models/<publisher>/<model-id>/` with ONNX files, their
/// external data and `genai_config.json`. Each such folder is one model; a Whisper model there is Audio.
struct FoundryLocalLocator: ProgramLocator {
    let program = Program.foundryLocal
    let defaultFolders = [".foundry/cache/models"]
    let variables: [FolderVariable] = []

    func models(in folder: URL) -> [Model] {
        ModelFolder.entries(of: folder).folders.flatMap { publisher in
            ModelFolder.entries(of: publisher).folders.compactMap { model in
                let config = ModelConfig.readJSON(model.appending(path: "genai_config.json"), maxSize: ModelConfig.maxFileSize)
                let type = ((config?["model"] as? [String: Any])?["type"] as? String)?.lowercased() ?? ""
                return wholeFolderModel(model, program: program, kind: type.contains("whisper") ? .audio : .text)
            }
        }
    }
}

/// Private LLM, an App Store app (bundle ID `ie.numen.personalgpt`): one folder per model in its container,
/// in a format of its own (OmniQuant, MLC) that has no known head. Each folder is one text model. Looking
/// into the container needs the **Festplattenvollzugriff** (`DiskAccess.protectedPlaces`).
struct PrivateLLMLocator: ProgramLocator {
    let program = Program.privateLLM
    let defaultFolders = ["Library/Containers/ie.numen.personalgpt/Data/Library/Application Support/ie.numen.personalgpt/models"]
    let variables: [FolderVariable] = []

    func models(in folder: URL) -> [Model] {
        ModelFolder.entries(of: folder).folders.compactMap { wholeFolderModel($0, program: program, kind: .text) }
    }
}

/// A folder that is one model with every file below it, named by the folder: the biggest file whose head
/// KIFinder knows is its place, else the biggest file. Nil for an empty folder.
func wholeFolderModel(_ folder: URL, program: Program, kind: ModelKind) -> Model? {
    let files = ModelFolder.files(below: folder).compactMap(ModelFile.init(url:))
    let known = files.compactMap { file in FileFormat.detect(fileAt: file.url).map { (file, $0) } }
    guard let biggest = files.max(by: { $0.size < $1.size }) else { return nil }
    let weights = known.max { $0.0.size < $1.0.size }
    return Model(id: folder.path, name: folder.lastPathComponent, program: program, files: files,
                 location: weights?.0.url ?? biggest.url, info: ModelFileInfo(format: weights?.1, kind: kind))
}

/// An own **Suchordner** (or one Ganzen Mac durchsuchen found) that belongs to no program: its models are
/// **Sonstige**, except llamafiles, which are their own program (llamafile has no folder of its own).
struct OwnFolderLocator: ProgramLocator {
    let program = Program.other
    let defaultFolders: [String] = []
    let variables: [FolderVariable] = []

    func models(in folder: URL) -> [Model] {
        ModelFolder.models(in: folder, program: program).map { model in
            var model = model
            if model.format == .llamafile { model.program = .llamafile }
            return model
        }
    }
}
