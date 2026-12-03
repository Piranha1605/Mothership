import Foundation

/// The search: finds every **Modell** of every known **Programm** under a home folder.
/// Runs synchronously and only reads; call it off the main thread.
///
/// Each program is one `ProgramLocator`: it names its **Suchordner** and turns one
/// folder into models. A new program is a new locator in `locators`.
public enum ModelSearch {
    /// Search order; the sidebar lists the programs in this order.
    static let locators: [any ProgramLocator] = [
        OllamaLocator(),
        FolderLocator(program: .lmStudio, defaultFolders: [".lmstudio/models", ".cache/lm-studio/models"]),
        // Before llama.cpp: llama.cpp -hf downloads into this cache too, and a folder two
        // programs name is searched for the first; the models stay under Hugging Face.
        FolderLocator(program: .huggingFace, defaultFolders: [".cache/huggingface/hub"], variables: [
            FolderVariable("HF_HUB_CACHE"), FolderVariable("HUGGINGFACE_HUB_CACHE"),
            FolderVariable("HF_HOME", subpath: "hub"), FolderVariable("XDG_CACHE_HOME", subpath: "huggingface/hub"),
        ]),
        FolderLocator(program: .llamaCpp, defaultFolders: ["Library/Caches/llama.cpp"],
                      variables: [FolderVariable("LLAMA_CACHE")]),
        FolderLocator(program: .gpt4All, defaultFolders: ["Library/Application Support/nomic.ai/GPT4All"]),
        FolderLocator(program: .jan, defaultFolders: ["Library/Application Support/Jan/data/llamacpp/models",
                                                      "Library/Application Support/Jan/data/mlx/models", "jan/models"]),
        FolderLocator(program: .anythingLLM, defaultFolders: ["Library/Application Support/anythingllm-desktop/storage/models"]),
        FolderLocator(program: .localAI, defaultFolders: [".localai/models"],
                      variables: [FolderVariable("LOCALAI_MODELS_PATH")]),
        FolderLocator(program: .osaurus, defaultFolders: ["MLXModels"], variables: [FolderVariable("OSU_MODELS_DIR")]),
        // S-013: further tools (docs/research/anbieter-und-speicherorte.md, 1a; ToolLocators.swift).
        MstyLocator(),
        DockerModelRunnerLocator(),
        FolderLocator(program: .ramaLama, defaultFolders: [".local/share/ramalama"],
                      variables: [FolderVariable("RAMALAMA_STORE"), FolderVariable("XDG_DATA_HOME", subpath: "ramalama")],
                      naming: ramaLamaNaming),
        FolderLocator(program: .textGenerationWebUI, defaultFolders: [
            "text-generation-webui/user_data/models", "text-generation-webui/user_data/loras",
            "text-generation-webui/models", "textgen/user_data/models",
        ]),
        FoundryLocalLocator(),
        PrivateLLMLocator(),
        FolderLocator(program: .modelScope, defaultFolders: [".cache/modelscope"], variables: [FolderVariable("MODELSCOPE_CACHE")],
                      naming: modelScopeNaming),
        FolderLocator(program: .pyTorchHub, defaultFolders: [".cache/torch/hub/checkpoints"], variables: [
            FolderVariable("TORCH_HOME", subpath: "hub/checkpoints"), FolderVariable("XDG_CACHE_HOME", subpath: "torch/hub/checkpoints"),
        ]),
        PinokioLocator(),
        // S-011: the Bild-Programme (docs/research/anbieter-und-speicherorte.md, 1c).
        DrawThingsLocator(),
        ComfyUILocator(),
        FolderLocator(program: .automatic1111, defaultFolders: ["stable-diffusion-webui/models"], layout: .images),
        FolderLocator(program: .forge, defaultFolders: ["stable-diffusion-webui-forge/models"], layout: .images),
        FolderLocator(program: .diffusionBee, defaultFolders: [".diffusionbee"], layout: .images),
        FolderLocator(program: .invokeAI, defaultFolders: ["invokeai/models"],
                      variables: [FolderVariable("INVOKEAI_ROOT", subpath: "models")], layout: .images),
        FolderLocator(program: .mochiDiffusion, defaultFolders: ["MochiDiffusion/models"], layout: .images),
        SogniLocator(),
        // S-012: speech models (docs/research/anbieter-und-speicherorte.md, 1b). MacWhisper from the App Store
        // („Whisper Transcription“) keeps them in its container; KIFinder looks there only with the access.
        FolderLocator(program: .whisperCpp, defaultFolders: ["whisper.cpp/models"], layout: .audio),
        FolderLocator(program: .openAIWhisper, defaultFolders: [".cache/whisper"],
                      variables: [FolderVariable("XDG_CACHE_HOME", subpath: "whisper")], layout: .audio),
        FolderLocator(program: .macWhisper, defaultFolders: [
            "Library/Application Support/MacWhisper/Models",
            "Library/Containers/com.goodsnooze.MacWhisper/Data/Library/Application Support/MacWhisper/Models",
        ], layout: .audio),
        FolderLocator(program: .superwhisper, defaultFolders: ["Library/Application Support/superwhisper"], layout: .audio),
    ]

    /// `environment` holds the variables that move folders (OLLAMA_MODELS, …);
    /// test runs pass only variables that point into /tmp (`SearchHome.searchEnvironment`).
    /// A folder two programs share is searched once, for the first of them; a model found
    /// again through a folder that contains another one (LLAMA_CACHE=HF_HOME) is kept once.
    /// `settings` are the person's changes in Settings › Ordner: own folders, moved and switched-off ones.
    /// `searchProtected` false (the **Festplattenvollzugriff** is missing): folders in other apps' containers
    /// are left alone, because looking into them could make macOS ask the person (`DiskAccess.isProtected`).
    /// `system` is the root below which Apple Intelligence lies (S-012): „/“ in a normal start, a folder in
    /// /tmp in a test run (`SearchHome.systemRoot`); nil leaves it out (unit tests never look into /System).
    public static func run(home: URL, environment: [String: String], settings: FolderSettings = FolderSettings(),
                           searchProtected: Bool = true, system: URL? = nil) -> ScanResult {
        let avoided = searchProtected ? [] : DiskAccess.containerFolders.map { home.appending(path: $0).resolvingSymlinksInPath().path }
        return ModelFolder.$avoided.withValue(avoided) {
            var models: [Model] = []
            var searched = Set<String>()
            var found = Set<Model.ID>()
            var sameData = Set<String>()
            for (folder, locator) in plan(home: home, environment: environment, settings: settings, system: system)
            where folder.isOn && (searchProtected || !DiskAccess.isProtected(folder.url, home: home))
                && searched.insert(folder.url.resolvingSymlinksInPath().path).inserted {
                // S-011: a folder linked into another one (ComfyUI and Automatic1111 share theirs) brings
                // the same model again under another path: once per program.
                models += locator.models(in: folder.url).filter { found.insert($0.id).inserted && sameData.insert(dataKey($0)).inserted }
            }
            return ScanResult(models: models)
        }
    }

    /// The same model of the same program: its program, the data of its weights (or the real folder
    /// of a folder model) and its name. Two repos with the same weights under two names stay two.
    private static func dataKey(_ model: Model) -> String {
        let data = ModelFile(url: model.location).map { "\($0.id.device):\($0.id.inode)" } ?? model.location.resolvingSymlinksInPath().path
        return "\(model.program.id)|\(data)|\(model.name)"
    }

    /// Every **Suchordner**, in search order: each program's standard folders (or the folder its
    /// variable names), with the person's changes, then the own folders. Switched-off ones too.
    public static func searchFolders(home: URL, environment: [String: String],
                                     settings: FolderSettings = FolderSettings(), system: URL? = nil) -> [SearchFolder] {
        plan(home: home, environment: environment, settings: settings, system: system).map(\.folder)
    }

    /// Each Suchordner with the locator that reads it. Apple Intelligence only with a `system` root (S-012).
    private static func plan(home: URL, environment: [String: String],
                             settings: FolderSettings, system: URL?) -> [(folder: SearchFolder, locator: any ProgramLocator)] {
        var list: [(folder: SearchFolder, locator: any ProgramLocator)] = []
        for locator in locators + (system.map { [AppleIntelligenceLocator(system: $0)] } ?? []) {
            for (url, source) in locator.sourcedFolders(home: home, environment: environment) {
                let key = url.path
                let chosen = settings.moved[key].map { URL(fileURLWithPath: $0, isDirectory: true) } ?? url
                list.append((SearchFolder(program: locator.program, url: chosen, key: key, source: source,
                                          isOn: !settings.off.contains(key), exists: exists(chosen, home: home)), locator))
            }
        }
        for added in settings.added {
            let url = URL(fileURLWithPath: added.path, isDirectory: true)
            let locator = ownFolderLocator(url)
            list.append((SearchFolder(program: locator.program, url: url, key: added.path, source: .added(added.origin),
                                      isOn: !settings.off.contains(added.path), exists: isFolder(url)), locator))
        }
        return list
    }

    /// An own folder belongs to the program whose layout it has: an Ollama store
    /// (`manifests/` and `blobs/`), a Hugging Face cache (`models--…`); else to **Sonstige**
    /// (S-013: its llamafiles to llamafile, `OwnFolderLocator`).
    static func ownFolderLocator(_ folder: URL) -> any ProgramLocator {
        if isFolder(folder.appending(path: "manifests")) && isFolder(folder.appending(path: "blobs")) {
            return OllamaLocator(defaultFolders: [], variables: [])
        }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        if names.contains(where: { $0.hasPrefix(HuggingFaceRepo.prefix) }) { return FolderLocator(program: .huggingFace, defaultFolders: []) }
        return OwnFolderLocator()
    }

    /// „Vorhanden“ in Settings › Ordner. For a folder in another app's container only the container is
    /// looked at, as for the hint (`DiskAccess`): a look further in could make macOS ask the person.
    static func exists(_ folder: URL, home: URL) -> Bool {
        isFolder(DiskAccess.container(of: folder, home: home) ?? folder)
    }

    /// A folder, links followed.
    static func isFolder(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}

/// A **Suchordner**: a folder KIFinder searches, and the **Programm** it belongs to.
public struct SearchFolder: Hashable, Sendable, Identifiable {
    /// Where the folder comes from.
    public enum Source: Hashable, Sendable {
        /// A program's standard folder.
        case standard
        /// A program's folder set with an environment variable (OLLAMA_MODELS, …).
        case variable(String)
        /// An own folder (`FolderSettings.added`).
        case added(AddedFolder.Origin)
        /// S-011: a folder a program's own settings file names (ComfyUI `extra_models_config.yaml`).
        case configured(String)
    }

    public let program: Program
    /// The folder that is searched: the program's, or the path the person chose instead.
    public let url: URL
    /// Stays the same when the person moves the folder: the program's own path, or the own folder's path.
    public let key: String
    public let source: Source
    /// „Durchsuchen“ is ticked.
    public let isOn: Bool
    /// The folder is there (as a folder, links followed).
    public let exists: Bool

    /// Unique per row: two programs may name the same folder (LLAMA_CACHE set to the Hugging Face cache).
    public var id: String { "\(program.id):\(key)" }
}

/// An environment variable that moves a program's folder; `subpath` is appended to its value
/// (HF_HOME names the folder above `hub`).
struct FolderVariable: Sendable {
    let name: String
    let subpath: String

    init(_ name: String, subpath: String = "") {
        self.name = name
        self.subpath = subpath
    }
}

/// Knows where one **Programm** keeps its models and how to read them.
protocol ProgramLocator: Sendable {
    var program: Program { get }
    /// Where the program keeps its models, relative to the home folder.
    var defaultFolders: [String] { get }
    /// Variables that replace all default folders; the first one set wins.
    var variables: [FolderVariable] { get }
    /// The models in one folder; an unreadable or missing folder gives none.
    func models(in folder: URL) -> [Model]
    /// The **Suchordner** under `home`, each with where it comes from. The default: the folder of the
    /// first variable set, else `defaultFolders`; a program with its own settings file adds those it names.
    func sourcedFolders(home: URL, environment: [String: String]) -> [(url: URL, source: SearchFolder.Source)]
}

extension ProgramLocator {
    /// The **Suchordner** under `home`: the folder of the first variable set, else the defaults.
    func folders(home: URL, environment: [String: String]) -> [URL] {
        sourcedFolders(home: home, environment: environment).map(\.url)
    }

    /// The same, each with where it comes from.
    func sourcedFolders(home: URL, environment: [String: String]) -> [(url: URL, source: SearchFolder.Source)] {
        for variable in variables {
            if let folder = folder(fromVariable: variable.name, in: environment, home: home) {
                return [(variable.subpath.isEmpty ? folder : folder.appending(path: variable.subpath, directoryHint: .isDirectory),
                         .variable(variable.name))]
            }
        }
        return defaultFolders.map { (home.appending(path: $0, directoryHint: .isDirectory), .standard) }
    }

    /// The folder an environment variable names, with "~/" read against `home`. A relative
    /// path (LocalAI's "./models") means the folder a tool was started in, which KIFinder
    /// cannot know, so it counts as not set.
    private func folder(fromVariable name: String, in environment: [String: String], home: URL) -> URL? {
        guard let value = environment[name]?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
        if value == "~" { return home }
        if value.hasPrefix("~/") { return home.appending(path: String(value.dropFirst(2)), directoryHint: .isDirectory) }
        return value.hasPrefix("/") ? URL(fileURLWithPath: value, isDirectory: true) : nil
    }
}

/// A program that keeps model files in folders (LM Studio, Hugging Face, llama.cpp, GPT4All, Jan, …):
/// `ModelFolder` finds them by their first bytes and by the layout of the folder.
struct FolderLocator: ProgramLocator {
    let program: Program
    let defaultFolders: [String]
    var variables: [FolderVariable] = []
    /// S-011: `.images` for the Bild-Programme, whose typed folders say what a file is.
    var layout: ModelFolder.Layout = .plain
    /// S-013: how folder models are named (RamaLama, ModelScope); else by their path.
    var naming: ModelFolder.Naming = ModelFolder.pathName

    func models(in folder: URL) -> [Model] {
        ModelFolder.models(in: folder, program: program, layout: layout, naming: naming)
    }
}
