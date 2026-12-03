import Foundation

/// A **Modell**: an AI model as the person sees it, with name, **Programm**, **Art** and size.
/// Found fresh on every search; nothing is stored.
public struct Model: Identifiable, Hashable, Sendable {
    /// Stays the same for the same model across searches: the path that defines it
    /// (for Ollama the manifest).
    public let id: String
    public let name: String
    /// S-013: set again for a llamafile in an own folder (`OwnFolderLocator`).
    public internal(set) var program: Program
    public let kind: ModelKind
    /// The **Modelldateien**, each once.
    public let files: [ModelFile]
    /// The file that holds the weights, shown by "Im Finder zeigen".
    public let location: URL
    /// Nil when the weights are in no format KIFinder knows.
    public let format: FileFormat?
    /// The **Modellgröße**, e.g. "70B".
    public let parameterLabel: String?
    /// The **Komprimierungsstufe**, e.g. "Q4_K_M".
    public let quantization: String?
    /// The **Kontextlänge** in tokens, when the files say it.
    public let contextLength: Int?
    /// What a **Zusatz** does („VAE“), when the files or its folder say it; nil for other models.
    public let addonRole: AddonRole?
    /// S-012: part of macOS (Apple Intelligence): shown for information, never planned for the Papierkorb.
    public var isSystem = false
    /// S-012: false when the files could not all be read: the size is then „unbekannt“.
    public var isSizeKnown = true
    /// S-013: the program keeps a list of its models (Docker Model Runner's models.json) and removes them only
    /// with this command; KIFinder never puts them in the Papierkorb, which would leave the list broken.
    public var removeCommand: String?

    /// `info` is what the head of the weights file (`location`) says.
    public init(id: String, name: String, program: Program, files: [ModelFile], location: URL, info: ModelFileInfo) {
        self.id = id
        // The readers know the role; every locator passes its plain name, so the rule sits here once.
        self.name = AddonRole.name(name, role: info.kind == .addon ? info.addonRole : nil)
        self.program = program
        self.kind = info.kind
        self.files = files.uniqued()
        self.location = location
        self.format = info.format
        self.parameterLabel = info.parameterLabel
        self.quantization = info.quantization
        self.contextLength = info.contextLength
        addonRole = info.kind == .addon ? info.addonRole : nil
    }

    /// Size on disk in bytes: every **Modelldatei** of this model once.
    public var size: Int64 { files.totalSize }

    /// **Geändert**: when the newest of its files was last written.
    public var modified: Date { files.map(\.modified).max() ?? .distantPast }
}

/// A **Programm**: an AI tool that stores models, such as Ollama or LM Studio.
public struct Program: Hashable, Sendable, Identifiable {
    /// Short, stable, ASCII: used in snapshot file names and test output.
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    public static let ollama = Program(id: "ollama", name: "Ollama")
    public static let lmStudio = Program(id: "lmstudio", name: "LM Studio")
    public static let huggingFace = Program(id: "huggingface", name: "Hugging Face")
    public static let llamaCpp = Program(id: "llamacpp", name: "llama.cpp")
    public static let gpt4All = Program(id: "gpt4all", name: "GPT4All")
    public static let jan = Program(id: "jan", name: "Jan")
    public static let anythingLLM = Program(id: "anythingllm", name: "AnythingLLM")
    public static let localAI = Program(id: "localai", name: "LocalAI")
    public static let osaurus = Program(id: "osaurus", name: "Osaurus")
    // S-011: the Bild-Programme.
    public static let drawThings = Program(id: "drawthings", name: "Draw Things")
    public static let comfyUI = Program(id: "comfyui", name: "ComfyUI")
    public static let automatic1111 = Program(id: "automatic1111", name: "Automatic1111")
    public static let forge = Program(id: "forge", name: "Forge")
    public static let diffusionBee = Program(id: "diffusionbee", name: "DiffusionBee")
    public static let invokeAI = Program(id: "invokeai", name: "InvokeAI")
    public static let mochiDiffusion = Program(id: "mochidiffusion", name: "Mochi Diffusion")
    public static let sogni = Program(id: "sogni", name: "Sogni")
    // S-012: speech models and the model of macOS itself.
    public static let whisperCpp = Program(id: "whispercpp", name: "whisper.cpp")
    public static let openAIWhisper = Program(id: "openaiwhisper", name: "OpenAI Whisper")
    public static let macWhisper = Program(id: "macwhisper", name: "MacWhisper")
    public static let superwhisper = Program(id: "superwhisper", name: "Superwhisper")
    public static let appleIntelligence = Program(id: "appleintelligence", name: "Apple Intelligence")
    // S-013: further tools (docs/research/anbieter-und-speicherorte.md, 1a).
    public static let msty = Program(id: "msty", name: "Msty")
    public static let dockerModelRunner = Program(id: "dockermodelrunner", name: "Docker Model Runner")
    public static let ramaLama = Program(id: "ramalama", name: "RamaLama")
    public static let textGenerationWebUI = Program(id: "textgenerationwebui", name: "text-generation-webui")
    public static let foundryLocal = Program(id: "foundrylocal", name: "Foundry Local")
    public static let privateLLM = Program(id: "privatellm", name: "Private LLM")
    public static let modelScope = Program(id: "modelscope", name: "ModelScope")
    public static let pyTorchHub = Program(id: "pytorchhub", name: "PyTorch Hub")
    public static let pinokio = Program(id: "pinokio", name: "Pinokio")
    public static let llamafile = Program(id: "llamafile", name: "llamafile")
    /// **Sonstige**: models in an own Suchordner that belong to no known program.
    public static let other = Program(id: "other", name: "Sonstige")
}

/// The **Art** of a model: what it is for.
public enum ModelKind: String, CaseIterable, Sendable {
    case text, image, audio, embedding, addon, unknown

    /// The word the app shows.
    public var title: String {
        switch self {
        case .text: "Text"
        case .image: "Bild"
        case .audio: "Audio"
        case .embedding: "Einbettung"
        case .addon: "Zusatz"
        case .unknown: "Unbekannt"
        }
    }
}

/// What a **Zusatz** does for the model it belongs to. Its title follows the model's name
/// in the list, so a projector next to its model does not look like a second copy of it.
public enum AddonRole: String, Sendable {
    case projector, lora, adapter
    /// S-011: the parts of the Bild-Programme.
    case vae, textEncoder, controlNet, upscaler

    /// The word the app shows after the name: „Gemma 3 12B It – Bild-Projektor“.
    public var title: String {
        switch self {
        case .projector: "Bild-Projektor"
        case .lora: "LoRA"
        case .adapter: "Adapter"
        case .vae: "VAE"
        case .textEncoder: "Text-Encoder"
        case .controlNet: "ControlNet"
        case .upscaler: "Hochskalierer"
        }
    }

    /// „<name> – <role>“, unless the name already says the role („my-style-lora“).
    static func name(_ name: String, role: AddonRole?) -> String {
        guard let role, !name.localizedCaseInsensitiveContains(role.title) else { return name }
        return "\(name) – \(role.title)"
    }
}

/// What one search found: the **Modelle** and the space they take together (**Belegt**).
/// (Not a **Fund**: that word is one model file Ganzen Mac durchsuchen found, docs/DECISIONS.md S-009.)
public struct ScanResult: Sendable {
    public let models: [Model]

    public init(models: [Model]) {
        self.models = models
    }

    public static let empty = ScanResult(models: [])

    /// **Belegt**: bytes all found models take on disk. A **Modelldatei** that several
    /// models share, or that has several names, counts once.
    public var occupiedBytes: Int64 { models.flatMap(\.files).totalSize }

    /// The other models that use at least one of the files of `model` (Ollama blobs,
    /// the shared Hugging Face store, one file in two programs).
    public func modelsSharingFiles(with model: Model) -> [Model] {
        let ids = Set(model.files.map(\.id))
        return models.filter { $0.id != model.id && $0.files.contains { ids.contains($0.id) } }
    }

    /// The programs with at least one model, in the order of the search; „Sonstige“ and then llamafile
    /// (S-013, from the same own folders) last.
    public var programs: [Program] {
        var seen = Set<Program>()
        let found = models.map(\.program).filter { seen.insert($0).inserted }
        let last: [Program] = [.other, .llamafile]
        return found.filter { !last.contains($0) } + last.filter(found.contains)
    }
}
