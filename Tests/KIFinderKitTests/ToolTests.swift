import Foundation
import Testing
@testable import KIFinderKit

/// S-013: the further tools (docs/research/anbieter-und-speicherorte.md, 1a), each on a fake store in /tmp.

private let person = URL(fileURLWithPath: "/tmp/KIFinder-unit-person", isDirectory: true)

/// The Suchordner of one program, as paths relative to `home` where they lie below it.
private func folders(of program: Program, home: URL = person, _ environment: [String: String] = [:]) -> [String] {
    ModelSearch.searchFolders(home: home, environment: environment)
        .filter { $0.program == program }
        .map { $0.url.path.replacingOccurrences(of: home.path + "/", with: "~/") }
}

/// The models of one program: „name (size)“, sorted.
private func listed(_ result: ScanResult, _ program: Program) -> [String] {
    result.models.filter { $0.program == program }.map { "\($0.name) (\($0.size))" }.sorted()
}

private let llamaHead = textModelPairs(arch: "llama", name: "Llama 3.2 1B Instruct", sizeLabel: "1B", fileType: 15)

@Test("S-013 Jedes Werkzeug liefert seine Suchordner (Standardordner aus docs/research)")
func everyToolHasItsDefaultFolders() {
    #expect(folders(of: .msty) == ["~/Library/Application Support/Msty", "~/Library/Application Support/MstyStudio"])
    #expect(folders(of: .dockerModelRunner) == ["~/.docker/models"])
    #expect(folders(of: .ramaLama) == ["~/.local/share/ramalama"])
    #expect(folders(of: .textGenerationWebUI) == ["~/text-generation-webui/user_data/models", "~/text-generation-webui/user_data/loras",
                                                  "~/text-generation-webui/models", "~/textgen/user_data/models"])
    #expect(folders(of: .foundryLocal) == ["~/.foundry/cache/models"])
    #expect(folders(of: .privateLLM) == ["~/Library/Containers/ie.numen.personalgpt/Data/Library/Application Support/ie.numen.personalgpt/models"])
    #expect(folders(of: .modelScope) == ["~/.cache/modelscope"])
    #expect(folders(of: .pyTorchHub) == ["~/.cache/torch/hub/checkpoints"])
    #expect(folders(of: .pinokio) == ["~/pinokio/drive/drives/peers", "~/pinokio/api", "~/pinokio/cache/HF_HOME/hub",
                                      "~/pinokio/cache/TORCH_HOME/hub/checkpoints"])
    // llamafile has no folder of its own: its files are found where the person keeps them.
    #expect(folders(of: .llamafile).isEmpty)
}

@Test("S-013 Umgebungsvariablen der Werkzeuge haben Vorrang vor den Standardordnern")
func toolVariablesReplaceDefaults() {
    #expect(folders(of: .dockerModelRunner, ["MODELS_PATH": "/tmp/dmr"]) == ["/tmp/dmr"])
    #expect(folders(of: .ramaLama, ["RAMALAMA_STORE": "/tmp/rl"]) == ["/tmp/rl"])
    #expect(folders(of: .ramaLama, ["XDG_DATA_HOME": "/tmp/data"]) == ["/tmp/data/ramalama"])
    #expect(folders(of: .modelScope, ["MODELSCOPE_CACHE": "/tmp/ms"]) == ["/tmp/ms"])
    #expect(folders(of: .pyTorchHub, ["TORCH_HOME": "/tmp/torch"]) == ["/tmp/torch/hub/checkpoints"])
    #expect(folders(of: .pyTorchHub, ["XDG_CACHE_HOME": "/tmp/xdg"]) == ["/tmp/xdg/torch/hub/checkpoints"])
}

@Test("S-013 RamaLama-Hardlinks werden einmal gezählt")
func ramaLamaHardlinksCountOnce() throws {
    let home = try makeTempFolder("ramalama")
    defer { try? FileManager.default.removeItem(at: home) }
    // store/<transport>/<org>/<name>/{blobs,refs,snapshots}; the snapshot file is a hardlink of the blob (ramalama path_utils).
    let repo = home.appending(path: ".local/share/ramalama/store/huggingface/bartowski/Llama-3.2-1B-Instruct-GGUF")
    let blob = try writeFile(repo.appending(path: "blobs/sha256-\(digest("ab"))"), bytes: ggufBytes(pairs: llamaHead), size: 800_000)
    let snapshot = repo.appending(path: "snapshots/sha256-\(digest("cd"))/Llama-3.2-1B-Instruct-Q4_K_M.gguf")
    try FileManager.default.createDirectory(at: snapshot.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.linkItem(at: blob, to: snapshot)
    try writeFile(repo.appending(path: "refs/latest.json"), bytes: Array(#"{"hash": "sha256-cdcd"}"#.utf8))
    // The older layout: models/<transport>/<name> next to it.
    try writeFile(home.appending(path: ".local/share/ramalama/models/ollama/smollm:135m"),
                  bytes: ggufBytes(pairs: textModelPairs(arch: "llama", name: "SmolLM 135M", sizeLabel: "135M", fileType: 7)), size: 90_000)

    let result = ModelSearch.run(home: home, environment: [:])
    #expect(listed(result, .ramaLama) == ["SmolLM 135M (90000)", "bartowski/Llama-3.2-1B-Instruct-GGUF (800000)"])
    #expect(result.occupiedBytes == 890_000)
    let llama = result.models.first { $0.name == "bartowski/Llama-3.2-1B-Instruct-GGUF" }
    #expect(llama?.format == .gguf && llama?.kind == .text && llama?.parameterLabel == "1B")
}

@Test("S-013 Docker Model Runner: Namen aus models.json, Dateien aus blobs, nie in den Papierkorb")
func dockerModelRunnerReadsItsIndex() throws {
    let home = try makeTempFolder("docker")
    defer { try? FileManager.default.removeItem(at: home) }
    let store = home.appending(path: ".docker/models")
    let weights = digest("e1"), config = digest("e2"), id = digest("e3")
    try writeFile(store.appending(path: "blobs/sha256/\(weights)"), bytes: ggufBytes(pairs: llamaHead), size: 700_000)
    try writeFile(store.appending(path: "blobs/sha256/\(config)"), bytes: Array("{}".utf8), size: 600)
    try writeFile(store.appending(path: "manifests/sha256/\(id)"), bytes: Array("{}".utf8))
    try writeFile(store.appending(path: "layout.json"), bytes: Array(#"{"version":"1.0.0"}"#.utf8))
    let index: [String: Any] = ["models": [["id": "sha256:\(id)", "tags": ["docker.io/ai/llama3.2:1B-Q4_K_M"],
                                            "files": ["sha256:\(weights)", "sha256:\(config)"]]]]
    try writeFile(store.appending(path: "models.json"), bytes: Array(try JSONSerialization.data(withJSONObject: index)))

    let result = ModelSearch.run(home: home, environment: [:])
    #expect(listed(result, .dockerModelRunner) == ["ai/llama3.2:1B-Q4_K_M (700600)"])
    let model = try #require(result.models.first { $0.program == .dockerModelRunner })
    #expect(model.format == .gguf && model.location.lastPathComponent == weights)
    #expect(TrashPlan(model: model, in: result) == nil)
    #expect(TrashPlan.refusal(for: model) == "Docker Model Runner verwaltet ai/llama3.2:1B-Q4_K_M selbst; entferne es mit „docker model rm“")
    #expect(ModelDetails(model: model, in: result).trashNote
            == "Wird von Docker Model Runner verwaltet. Entferne es dort mit „docker model rm“.")
}

@Test("S-013 Docker Model Runner ohne lesbare models.json: die Gewichte heißen nach ihrer Datei")
func dockerWithoutIndexStillShowsWeights() throws {
    let home = try makeTempFolder("docker-noindex")
    defer { try? FileManager.default.removeItem(at: home) }
    try writeFile(home.appending(path: ".docker/models/blobs/sha256/\(digest("f1"))"), bytes: ggufBytes(pairs: llamaHead), size: 500_000)
    try writeFile(home.appending(path: ".docker/models/models.json"), bytes: Array("kein json".utf8))

    let result = ModelSearch.run(home: home, environment: [:])
    #expect(listed(result, .dockerModelRunner) == ["Llama 3.2 1B Instruct (500000)"])
}

@Test("S-013 Pinokio: eigener Hugging-Face-Speicher, geteilte Ordner einmal, keine Python-Umgebungen")
func pinokioHasItsOwnStores() throws {
    let home = try makeTempFolder("pinokio")
    defer { try? FileManager.default.removeItem(at: home) }
    let pinokio = home.appending(path: "pinokio")
    try writeHFRepo(hub: pinokio.appending(path: "cache/HF_HOME/hub"), repo: "Qwen/Qwen2.5-0.5B-Instruct-GGUF", files: [
        .gguf("qwen2.5-0.5b-instruct-q4_k_m.gguf", blob: "b1", pairs: textModelPairs(arch: "qwen2", name: "Qwen2.5 0.5B Instruct", sizeLabel: "0.5B", fileType: 15), size: 400_000),
    ])
    // The shared drive (fs.link) and an app that links its checkpoints folder to it.
    let peers = pinokio.appending(path: "drive/drives/peers/d1732900000000")
    try writeSafetensors(peers.appending(path: "checkpoints/sd_xl_base_1.0.safetensors"),
                         tensors: [TensorSpec("model.diffusion_model.input_blocks.0.0.weight", "F16", [320, 4, 3, 3])])
    let app = pinokio.appending(path: "api/forge.git/app/models")
    try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: app.appending(path: "Stable-diffusion"), withDestinationURL: peers.appending(path: "checkpoints"))
    // A Python environment of an app: never searched, even with model-looking files in it.
    try writeFile(pinokio.appending(path: "api/forge.git/app/env/lib/python3.10/site-packages/torch/test.gguf"),
                  bytes: ggufBytes(pairs: llamaHead), size: 300_000)

    let result = ModelSearch.run(home: home, environment: [:])
    let names = result.models.filter { $0.program == .pinokio }.map(\.name).sorted()
    #expect(names == ["Qwen/Qwen2.5-0.5B-Instruct-GGUF", "sd_xl_base_1.0"])
    #expect(result.models.first { $0.name == "sd_xl_base_1.0" }?.kind == .image)
}

@Test("S-013 Pinokio: ein anderer Ordner aus ~/.pinokio/config.json zählt im Testlauf nur in /tmp")
func pinokioHomeFromItsSettings() throws {
    let home = try makeTempFolder("pinokio-config")
    defer { try? FileManager.default.removeItem(at: home) }
    try writeFile(home.appending(path: ".pinokio/config.json"), bytes: Array(#"{"home": "\#(home.path)/KI/pinokio"}"#.utf8))
    let found = ModelSearch.searchFolders(home: home, environment: [:]).filter { $0.program == .pinokio }
    #expect(found.filter { $0.source == .configured("config.json") }.map { $0.url.path.replacingOccurrences(of: home.path + "/", with: "~/") }
            == ["~/KI/pinokio/drive/drives/peers", "~/KI/pinokio/api", "~/KI/pinokio/cache/HF_HOME/hub",
                "~/KI/pinokio/cache/TORCH_HOME/hub/checkpoints"])

    try writeFile(home.appending(path: ".pinokio/config.json"), bytes: Array(#"{"home": "/Users/person/pinokio"}"#.utf8))
    #expect(!ModelSearch.searchFolders(home: home, environment: [:]).contains { $0.source == .configured("config.json") })
}

@Test("S-013 ModelScope: Namen aus allen drei Ablagen, „___“ wird wieder ein Punkt")
func modelScopeNames() throws {
    let home = try makeTempFolder("modelscope")
    defer { try? FileManager.default.removeItem(at: home) }
    let cache = home.appending(path: ".cache/modelscope")
    let config = #"{"model_type": "qwen2", "architectures": ["Qwen2ForCausalLM"]}"#
    // Older SDK: hub/models/<owner>/<name with . as ___>.
    let legacy = cache.appending(path: "hub/models/Qwen/Qwen2___5-0___5B-Instruct")
    try writeFile(legacy.appending(path: "config.json"), bytes: Array(config.utf8))
    try writeSafetensors(legacy.appending(path: "model.safetensors"), tensors: [TensorSpec("model.embed_tokens.weight", "BF16", [1000, 500])])
    // modelscope-hub 1.38: models/<owner>--<name>/snapshots/<rev>/.
    let repo = cache.appending(path: "models/iic--SenseVoiceSmall")
    try writeFile(repo.appending(path: "snapshots/master/config.json"), bytes: Array(config.utf8))
    try writeSafetensors(repo.appending(path: "snapshots/master/model.safetensors"), tensors: [TensorSpec("encoder.weight", "F32", [100, 100])])
    try FileManager.default.createDirectory(at: repo.appending(path: "blobs"), withIntermediateDirectories: true)

    let result = ModelSearch.run(home: home, environment: [:])
    #expect(result.models.filter { $0.program == .modelScope }.map(\.name).sorted() == ["Qwen/Qwen2.5-0.5B-Instruct", "iic/SenseVoiceSmall"])
}

@Test("S-013 Foundry Local: ein Ordner je Modell mit ONNX und seinen Begleitdateien")
func foundryLocalFolderModels() throws {
    let home = try makeTempFolder("foundry")
    defer { try? FileManager.default.removeItem(at: home) }
    let models = home.appending(path: ".foundry/cache/models")
    try writeFile(models.appending(path: "foundry.modelinfo.json"), bytes: Array("{}".utf8))
    let phi = models.appending(path: "Microsoft/Phi-4-mini-instruct-generic-cpu-4")
    try writeFile(phi.appending(path: "model.onnx"), bytes: [0x08, 0x08, 0x12, 0x07] + Array("pytorch".utf8), size: 50_000)
    try writeFile(phi.appending(path: "model.onnx.data"), bytes: [0], size: 2_000_000)
    try writeFile(phi.appending(path: "genai_config.json"), bytes: Array(#"{"model": {"type": "phi3"}}"#.utf8))
    let whisper = models.appending(path: "Microsoft/whisper-tiny-generic-cpu-1")
    try writeFile(whisper.appending(path: "whisper-tiny_encoder.onnx"), bytes: [0x08, 0x08, 0x12, 0x07] + Array("pytorch".utf8), size: 30_000)
    try writeFile(whisper.appending(path: "genai_config.json"), bytes: Array(#"{"model": {"type": "whisper"}}"#.utf8))

    let result = ModelSearch.run(home: home, environment: [:])
    let found = result.models.filter { $0.program == .foundryLocal }
        .map { "\($0.name) (\($0.kind.title), \($0.format?.title ?? "-"), \($0.size))" }.sorted()
    #expect(found.count == 2)
    #expect(found.first?.hasPrefix("Phi-4-mini-instruct-generic-cpu-4 (Text, ONNX, 20") == true)
    #expect(found.last?.hasPrefix("whisper-tiny-generic-cpu-1 (Audio, ONNX, 30") == true)
}

@Test("S-013 Msty: der Ollama-Speicher darin und lose GGUF-Dateien")
func mstyReadsItsOllamaStore() throws {
    let home = try makeTempFolder("msty")
    defer { try? FileManager.default.removeItem(at: home) }
    let msty = home.appending(path: "Library/Application Support/Msty")
    try writeOllamaModel(store: msty.appending(path: "models"), path: "registry.ollama.ai/library/gemma3/4b",
                         config: .config(digest("c1"), 300), layers: [.model(digest("c2"), 600_000)])
    try writeFile(home.appending(path: "Library/Application Support/MstyStudio/models-llama/gemma-3-1b-it-Q4_K_M.gguf"),
                  bytes: ggufBytes(pairs: textModelPairs(arch: "gemma3", name: "Gemma 3 1B It", sizeLabel: "1B", fileType: 15)), size: 200_000)

    let result = ModelSearch.run(home: home, environment: [:])
    #expect(listed(result, .msty) == ["Gemma 3 1B It (200000)", "gemma3:4b (600300)"])
}

@Test("S-013 Private LLM: ein Ordner je Modell im Container, nur mit Festplattenvollzugriff")
func privateLLMFolders() throws {
    let home = try makeTempFolder("privatellm")
    defer { try? FileManager.default.removeItem(at: home) }
    let models = home.appending(path: "Library/Containers/ie.numen.personalgpt/Data/Library/Application Support/ie.numen.personalgpt/models")
    try writeFile(models.appending(path: "Llama-3.1-8B-Instruct-OmniQuant/params_shard_0.bin"), bytes: [1, 2, 3], size: 900_000)
    try writeFile(models.appending(path: "Llama-3.1-8B-Instruct-OmniQuant/mlc-chat-config.json"), bytes: Array("{}".utf8))

    let result = ModelSearch.run(home: home, environment: [:])
    #expect(result.models.filter { $0.program == .privateLLM }.map { "\($0.name) (\($0.kind.title), \($0.size))" }
            == ["Llama-3.1-8B-Instruct-OmniQuant (Text, 900002)"])
    #expect(!ModelSearch.run(home: home, environment: [:], searchProtected: false).models.contains { $0.program == .privateLLM })
    #expect(DiskAccess.protectedPlaces.contains(.init(name: "Private LLM", path: "Library/Containers/ie.numen.personalgpt")))
}

@Test("S-013 Ein llamafile in einem eigenen Ordner steht unter llamafile, nicht unter Sonstige")
func llamafileInOwnFolder() throws {
    let home = try makeTempFolder("llamafile")
    defer { try? FileManager.default.removeItem(at: home) }
    let own = home.appending(path: "Programme KI")
    try writeFile(own.appending(path: "Llama-3.2-1B-Instruct.Q6_K.llamafile"), bytes: llamafileBytes(entry: "model.gguf", gguf: ggufBytes(pairs: llamaHead), programSize: 4_096))
    try writeFile(own.appending(path: "anderes.gguf"), bytes: ggufBytes(pairs: textModelPairs(arch: "llama", name: "Anderes", sizeLabel: "1B", fileType: 15)), size: 4_000)
    var settings = FolderSettings()
    settings.added = [AddedFolder(path: own.path, origin: .person)]

    let result = ModelSearch.run(home: home, environment: [:], settings: settings)
    #expect(result.models.filter { $0.program == .llamafile }.map(\.name) == ["Llama 3.2 1B Instruct"])
    #expect(result.models.filter { $0.program == .other }.map(\.name) == ["Anderes"])
}

@Test("S-013 text-generation-webui und PyTorch Hub zeigen ihre Modelle")
func textGenerationWebUIAndTorchHub() throws {
    let home = try makeTempFolder("textgen")
    defer { try? FileManager.default.removeItem(at: home) }
    let models = home.appending(path: "text-generation-webui/user_data/models")
    try writeFile(models.appending(path: "Qwen3-4B-Q4_K_M.gguf"),
                  bytes: ggufBytes(pairs: textModelPairs(arch: "qwen3", name: "Qwen3 4B", sizeLabel: "4B", fileType: 15)), size: 30_000)
    let folder = models.appending(path: "microsoft_Phi-3-mini-4k-instruct")
    try writeFile(folder.appending(path: "config.json"), bytes: Array(#"{"model_type": "phi3", "architectures": ["Phi3ForCausalLM"]}"#.utf8))
    try writeSafetensors(folder.appending(path: "model.safetensors"), tensors: [TensorSpec("model.embed_tokens.weight", "BF16", [100, 100])])
    try writeFile(home.appending(path: ".cache/torch/hub/checkpoints/resnet50-0676ba61.pth"), bytes: torchZipHead(), size: 2_000_000)

    let result = ModelSearch.run(home: home, environment: [:])
    #expect(result.models.filter { $0.program == .textGenerationWebUI }.map(\.name).sorted() == ["Qwen3 4B", "microsoft_Phi-3-mini-4k-instruct"])
    #expect(result.models.filter { $0.program == .pyTorchHub }.map { "\($0.name) (\($0.format?.title ?? "-"))" } == ["resnet50-0676ba61 (PyTorch)"])
}

/// The start of a `torch.save` zip: a local entry `archive/data.pkl` (docs/research/dateiformate.md).
func torchZipHead() -> [UInt8] {
    func u16(_ v: Int) -> [UInt8] { UInt16(v).littleEndianBytesForTests }
    func u32(_ v: Int) -> [UInt8] { UInt32(v).littleEndianBytesForTests }
    let name = Array("archive/data.pkl".utf8)
    return u32(0x0403_4b50) + u16(20) + u16(0) + u16(0) + u16(0) + u16(0) + u32(0) + u32(6) + u32(6) + u16(name.count) + u16(0) + name
        + [0x80, 0x02, 0x7D, 0x71, 0x00, 0x2E]
}

@Test("S-013 Ein Ordner mit leeren snapshots/ und blobs/ verdeckt die Modelle daneben nicht (Review)")
func emptyRepoLayoutHidesNothing() throws {
    let home = try makeTempFolder("empty-repo")
    defer { try? FileManager.default.removeItem(at: home) }
    let own = home.appending(path: "Projekt")
    try FileManager.default.createDirectory(at: own.appending(path: "snapshots"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: own.appending(path: "blobs"), withIntermediateDirectories: true)
    try writeFile(own.appending(path: "mein.gguf"), bytes: ggufBytes(pairs: llamaHead), size: 5_000)
    var settings = FolderSettings()
    settings.added = [AddedFolder(path: own.path, origin: .person)]
    #expect(ModelSearch.run(home: home, environment: [:], settings: settings).models.map(\.name) == ["Llama 3.2 1B Instruct"])
}

@Test("S-013 llamafile steht in der Seitenleiste nach Sonstige, auch wenn es zuerst gefunden wird (Review)")
func llamafileComesAfterOther() throws {
    let home = try makeTempFolder("llamafile-order")
    defer { try? FileManager.default.removeItem(at: home) }
    let first = home.appending(path: "A"), second = home.appending(path: "B")
    try writeFile(first.appending(path: "a.llamafile"), bytes: llamafileBytes(entry: "a.gguf", gguf: ggufBytes(pairs: llamaHead), programSize: 4_096))
    try writeFile(second.appending(path: "b.gguf"), bytes: ggufBytes(pairs: llamaHead), size: 4_000)
    var settings = FolderSettings()
    settings.added = [AddedFolder(path: first.path, origin: .person), AddedFolder(path: second.path, origin: .person)]
    #expect(ModelSearch.run(home: home, environment: [:], settings: settings).programs == [.other, .llamafile])
}

@Test("S-013 ModelScope 1.38 ohne blobs/: der Name lässt snapshots/<rev> weg (Review)")
func modelScopeSnapshotWithoutBlobs() throws {
    let home = try makeTempFolder("modelscope-noblobs")
    defer { try? FileManager.default.removeItem(at: home) }
    let snapshot = home.appending(path: ".cache/modelscope/models/iic--SenseVoiceSmall/snapshots/master")
    try writeFile(snapshot.appending(path: "config.json"), bytes: Array(#"{"model_type": "qwen2"}"#.utf8))
    try writeSafetensors(snapshot.appending(path: "model.safetensors"), tensors: [TensorSpec("encoder.weight", "F32", [100, 100])])
    #expect(ModelSearch.run(home: home, environment: [:]).models.filter { $0.program == .modelScope }.map(\.name) == ["iic/SenseVoiceSmall"])
}

@Test("S-013 Pinokio und Msty betreten keine Ausgabe-, Cache- und Code-Ordner (Review: jede Suche)")
func toolsSkipBulkyFolders() throws {
    let home = try makeTempFolder("skip-bulky")
    defer { try? FileManager.default.removeItem(at: home) }
    try writeFile(home.appending(path: "pinokio/api/forge.git/app/outputs/txt2img/bild.gguf"), bytes: ggufBytes(pairs: llamaHead), size: 3_000)
    try writeFile(home.appending(path: "pinokio/api/forge.git/app/repositories/clone/x.gguf"), bytes: ggufBytes(pairs: llamaHead), size: 3_000)
    try writeFile(home.appending(path: "Library/Application Support/Msty/Cache/Cache_Data/y.gguf"), bytes: ggufBytes(pairs: llamaHead), size: 3_000)
    try writeFile(home.appending(path: "Library/Application Support/Msty/IndexedDB/z.gguf"), bytes: ggufBytes(pairs: llamaHead), size: 3_000)
    #expect(ModelSearch.run(home: home, environment: [:]).models.isEmpty)
}

@Test("S-013 Ein Ordner aus einer Konfigurationsdatei: „~/“ und absolute Pfade, im Testlauf nur /tmp (eine Regel)")
func configuredFolderRule() {
    let home = URL(fileURLWithPath: "/tmp/KIFinder-unit-conf", isDirectory: true)
    #expect(SearchHome.configuredFolder("~/KI/pinokio", home: home)?.path == "/tmp/KIFinder-unit-conf/KI/pinokio")
    #expect(SearchHome.configuredFolder("/tmp/anders", home: home)?.path == "/tmp/anders")
    #expect(SearchHome.configuredFolder("/Users/person/pinokio", home: home) == nil)
    #expect(SearchHome.configuredFolder("relativ/pfad", home: home) == nil)
    let person = URL(fileURLWithPath: "/Users/person", isDirectory: true)
    #expect(SearchHome.configuredFolder("/Volumes/Platte/pinokio", home: person)?.path == "/Volumes/Platte/pinokio")
}
