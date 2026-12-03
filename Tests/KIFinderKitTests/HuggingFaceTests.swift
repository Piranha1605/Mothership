import Foundation
import Testing
import KIFinderKit

@Test("S-004 safetensors wird an Kopflänge + „{“ erkannt; Parameterzahl ist die Summe der Formen")
func safetensorsIsRecognisedAndCounted() throws {
    let folder = try makeTempFolder("safetensors")
    defer { try? FileManager.default.removeItem(at: folder) }
    // 4096·4096 + 4096 + 32000·4096 + 1 (a scalar has shape []) = 147 853 313 parameters.
    let file = try writeSafetensors(folder.appending(path: "model.safetensors"), tensors: [
        TensorSpec("model.layers.0.self_attn.q_proj.weight", "BF16", [4096, 4096]),
        TensorSpec("model.norm.weight", "F32", [4096]),
        TensorSpec("lm_head.weight", "BF16", [32000, 4096]),
        TensorSpec("scale", "F32", []),
    ], metadata: ["format": "pt"])

    #expect(FileFormat.detect(fileAt: file) == .safetensors)
    let head = try #require(Safetensors.read(fileAt: file))
    #expect(head.parameterCount == 147_853_313)
    #expect(head.dtype == "BF16")
}

@Test("S-004 Kein safetensors: falscher Kopf, Kopflänge über der Grenze oder größer als die Datei")
func otherFilesAreNoSafetensors() throws {
    let folder = try makeTempFolder("not-safetensors")
    defer { try? FileManager.default.removeItem(at: folder) }
    let json = try writeFile(folder.appending(path: "config.json"), bytes: Array("{\"model_type\": \"llama\"}".utf8))
    // Claims a 2^40-byte head: over the format's limit of 100 000 000 bytes.
    let huge = try writeFile(folder.appending(path: "huge.safetensors"),
                             bytes: UInt64(1 << 40).littleEndianBytesForTests + Array("{}".utf8), size: 4_096)
    // A plausible length, but the file ends before the head does.
    let cut = try writeFile(folder.appending(path: "cut.safetensors"),
                            bytes: UInt64(50_000).littleEndianBytesForTests + Array("{\"a\":".utf8))
    #expect(FileFormat.detect(fileAt: json) == nil)
    #expect(FileFormat.detect(fileAt: huge) == nil)
    #expect(FileFormat.detect(fileAt: cut) == nil)
    #expect(Safetensors.read(fileAt: huge) == nil)
}

private var qwenConfig: [String: Any] { ["model_type": "qwen3", "architectures": ["Qwen3ForCausalLM"]] }
private func weights(_ blob: String, _ path: String = "model.safetensors") -> HFFile {
    .safetensors(path, blob: blob, [TensorSpec("model.embed_tokens.weight", "BF16", [1000, 64])])
}

@Test("S-004 Ein Repo mit zwei Snapshots, die auf dieselben Blobs zeigen, zählt jede Datei einmal")
func twoSnapshotsCountEachFileOnce() throws {
    let home = try makeTempFolder("hf-snapshots")
    defer { try? FileManager.default.removeItem(at: home) }
    let hub = home.appending(path: ".cache/huggingface/hub")
    let files = [HFFile.json("config.json", qwenConfig), weights("w1")]
    try writeHFRepo(hub: hub, repo: "Qwen/Qwen3-0.6B", commit: "aaa111", files: files)
    try writeHFRepo(hub: hub, repo: "Qwen/Qwen3-0.6B", commit: "bbb222", files: files)

    let result = ModelSearch.run(home: home, environment: [:])

    let model = try #require(result.models.first)
    #expect(result.models.count == 1)
    #expect(model.name == "Qwen/Qwen3-0.6B" && model.program == .huggingFace)
    // 128 000 bytes of weights + 8-byte length + head, and the config, each once.
    let weightsSize = try #require(ModelFile(url: hub.appending(path: "models--Qwen--Qwen3-0.6B/blobs/w1"))).size
    let configSize = try #require(model.files.first { $0.url.lastPathComponent != "w1" }).size
    #expect(model.files.count == 2)
    #expect(model.size == weightsSize + configSize && result.occupiedBytes == model.size)
}

@Test("S-004 config.json mit model_type whisper ergibt Art Audio, mit Text-Architektur Art Text")
func configGivesTheKind() throws {
    let home = try makeTempFolder("hf-kind")
    defer { try? FileManager.default.removeItem(at: home) }
    let hub = home.appending(path: ".cache/huggingface/hub")
    try writeHFRepo(hub: hub, repo: "openai/whisper-large-v3-turbo", files: [
        .json("config.json", ["model_type": "whisper", "architectures": ["WhisperForConditionalGeneration"]]), weights("w1")])
    try writeHFRepo(hub: hub, repo: "Qwen/Qwen3-0.6B", files: [.json("config.json", qwenConfig), weights("w2")])

    let kinds = Dictionary(uniqueKeysWithValues: ModelSearch.run(home: home, environment: [:]).models.map { ($0.name, $0.kind) })
    #expect(kinds == ["openai/whisper-large-v3-turbo": .audio, "Qwen/Qwen3-0.6B": .text])
}

@Test("S-004 Suchordner des Hugging-Face-Speichers: HF_HUB_CACHE vor HF_HOME/hub vor ~/.cache/huggingface/hub")
func huggingFaceFolders() {
    let home = URL(fileURLWithPath: "/tmp/KIFinder-unit-person", isDirectory: true)
    func folder(_ environment: [String: String]) -> [String] {
        ModelSearch.searchFolders(home: home, environment: environment).filter { $0.program == .huggingFace }.map(\.url.path)
    }
    #expect(folder([:]) == ["/tmp/KIFinder-unit-person/.cache/huggingface/hub"])
    #expect(folder(["HF_HOME": "/tmp/hf"]) == ["/tmp/hf/hub"])
    #expect(folder(["HF_HOME": "/tmp/hf", "HF_HUB_CACHE": "/tmp/cache"]) == ["/tmp/cache"])
    #expect(folder(["XDG_CACHE_HOME": "/tmp/xdg"]) == ["/tmp/xdg/huggingface/hub"])
}

@Test("S-004 Modellgröße wie llama.cpp sie schreibt", arguments: [
    (Int64(6_738_415_616), "6.7B"), (70_553_706_496, "71B"), (494_032_768, "494M"),
    (1_543_714_304, "1.5B"), (22_713_216, "23M"), (4_022_468_096, "4.0B"),
])
func parameterLabels(count: Int64, label: String) {
    #expect(ParameterLabel.text(count) == label)
}

@Test("S-004 Ein MLX-Repo zeigt die entpackte Modellgröße und „4 Bit“; ein Repo nur mit Konfiguration erscheint nicht")
func mlxRepoAndConfigOnlyRepo() throws {
    let home = try makeTempFolder("hf-mlx")
    defer { try? FileManager.default.removeItem(at: home) }
    let hub = home.appending(path: ".cache/huggingface/hub")
    // 4-bit: one U32 holds eight weights; scales and biases are no parameters.
    // 1 000 · 500 · 8 + 64 000 (the unquantized norm) = 4 064 000 parameters.
    try writeHFRepo(hub: hub, repo: "mlx-community/Qwen3-4B-4bit", files: [
        .json("config.json", ["model_type": "qwen3", "architectures": ["Qwen3ForCausalLM"],
                              "quantization": ["group_size": 64, "bits": 4]]),
        .safetensors("model.safetensors", blob: "mlx", [
            TensorSpec("model.layers.0.mlp.weight", "U32", [1000, 500]),
            TensorSpec("model.layers.0.mlp.scales", "BF16", [1000, 62]),
            TensorSpec("model.layers.0.mlp.biases", "BF16", [1000, 62]),
            TensorSpec("model.norm.weight", "BF16", [64000]),
        ], metadata: ["format": "mlx"]),
    ])
    try writeHFRepo(hub: hub, repo: "google-bert/bert-base-uncased", files: [.json("config.json", ["model_type": "bert"])])
    // Neither a dataset nor the shared store is a model.
    try writeFile(hub.appending(path: "datasets--squad--squad/blobs/x"), bytes: Array("{}".utf8))
    try writeSafetensors(hub.appending(path: "blobs/ab/abcdef"), tensors: [TensorSpec("w", "F16", [10])])

    let models = ModelSearch.run(home: home, environment: [:]).models
    #expect(models.map(\.name) == ["mlx-community/Qwen3-4B-4bit"])
    #expect(models.first?.parameterLabel == "4.1M")
    #expect(models.first?.quantization == "4 Bit")
    #expect(models.first?.kind == .text && models.first?.format == .safetensors)
}

@Test("S-004 Eine Datei im gemeinsamen hub/blobs-Speicher zählt einmal, auch wenn zwei Repos sie nutzen")
func sharedStoreCountsOnce() throws {
    let home = try makeTempFolder("hf-shared")
    defer { try? FileManager.default.removeItem(at: home) }
    let hub = home.appending(path: ".cache/huggingface/hub")
    let shared = try writeSafetensors(hub.appending(path: "blobs/7f/7f00aa"), tensors: [TensorSpec("w", "BF16", [2000, 50])])
    for repo in ["org/base", "org/fork"] {
        let folder = try writeHFRepo(hub: hub, repo: repo, files: [.json("config.json", ["architectures": ["LlamaForCausalLM"]]),
                                                                   weights("w-\(repo.count)")])
        // huggingface_hub 2: the repo blob is itself a link into the shared store.
        let blob = folder.appending(path: "blobs/w-\(repo.count)")
        try FileManager.default.removeItem(at: blob)
        try FileManager.default.createSymbolicLink(at: blob, withDestinationURL: shared)
    }
    let result = ModelSearch.run(home: home, environment: [:])
    let weightsSize = try #require(ModelFile(url: shared)).size
    let configSize = try #require(result.models.first?.files.first { $0.size != weightsSize }).size
    #expect(result.models.count == 2)
    #expect(result.models.allSatisfy { $0.size == weightsSize + configSize })
    // Each repo has its own config.json; the weights lie once in the shared store.
    #expect(result.occupiedBytes == weightsSize + 2 * configSize)
}

@Test("S-004 Ein GGUF-Repo von llama.cpp im Hugging-Face-Speicher erscheint einmal, unter Hugging Face")
func llamaCppRepoAppearsOnce() throws {
    let home = try makeTempFolder("hf-llamacpp")
    defer { try? FileManager.default.removeItem(at: home) }
    let hfHome = home.appending(path: ".cache/huggingface")
    try writeHFRepo(hub: hfHome.appending(path: "hub"), repo: "ggml-org/gemma-3-1b-it-GGUF", files: [
        .gguf("gemma-3-1b-it-Q4_K_M.gguf", blob: "g1",
              pairs: textModelPairs(arch: "gemma3", name: "Gemma 3 1b It", sizeLabel: "1B", fileType: 15), size: 8_000),
    ])
    for cache in [hfHome.appending(path: "hub").path, hfHome.path] {
        let models = ModelSearch.run(home: home, environment: ["LLAMA_CACHE": cache]).models
        #expect(models.map(\.name) == ["ggml-org/gemma-3-1b-it-GGUF"], "LLAMA_CACHE=\(cache)")
        #expect(models.map(\.program) == [.huggingFace])
        #expect(models.first?.quantization == "Q4_K_M" && models.first?.format == .gguf)
    }
}

@Test("S-004 Ein MLX-Ordner bei Osaurus ist ein Modell, benannt nach seinem Ordner; ein diffusers-Repo hat Art Bild")
func mlxFolderAndDiffusersPipeline() throws {
    let home = try makeTempFolder("mlx-folder")
    defer { try? FileManager.default.removeItem(at: home) }
    let folder = home.appending(path: "MLXModels/mlx-community/gemma-3-4b-it-4bit")
    try JSONSerialization.data(withJSONObject: ["model_type": "gemma3", "architectures": ["Gemma3ForConditionalGeneration"],
                                                "quantization": ["bits": 4, "group_size": 64]])
        .write(to: try writeFile(folder.appending(path: "config.json"), bytes: []))
    for part in 1...2 {
        try writeSafetensors(folder.appending(path: "model-0000\(part)-of-00002.safetensors"),
                             tensors: [TensorSpec("l\(part).weight", "U32", [100, 10]), TensorSpec("l\(part).scales", "BF16", [100, 1])])
    }
    let hub = home.appending(path: ".cache/huggingface/hub")
    try writeHFRepo(hub: hub, repo: "stabilityai/sdxl-turbo", files: [
        .json("model_index.json", ["_class_name": "StableDiffusionXLPipeline"]),
        .json("unet/config.json", ["_class_name": "UNet2DConditionModel"]),
        .safetensors("unet/diffusion_pytorch_model.fp16.safetensors", blob: "u", [TensorSpec("conv_in.weight", "F16", [320, 4, 3, 3])]),
        .safetensors("vae/diffusion_pytorch_model.fp16.safetensors", blob: "v", [TensorSpec("encoder.conv_in.weight", "F16", [128, 3, 3, 3])]),
    ])

    let models = ModelSearch.run(home: home, environment: [:]).models
    let mlx = try #require(models.first { $0.program == .osaurus })
    #expect(mlx.name == "mlx-community/gemma-3-4b-it-4bit" && mlx.kind == .text && mlx.quantization == "4 Bit")
    #expect(mlx.files.count == 3)
    let sdxl = try #require(models.first { $0.program == .huggingFace })
    #expect(sdxl.name == "stabilityai/sdxl-turbo" && sdxl.kind == .image && sdxl.quantization == "F16")
}

@Test("S-004 Liegt ein Bild-Projektor im GGUF-Repo, kommen Art und Angaben von der Modelldatei")
func ggufRepoInfoComesFromTheModelFile() throws {
    let home = try makeTempFolder("hf-mmproj")
    defer { try? FileManager.default.removeItem(at: home) }
    try writeHFRepo(hub: home.appending(path: ".cache/huggingface/hub"), repo: "ggml-org/pixtral-12b-GGUF", files: [
        // "mmproj-…" sorts before "pixtral-…", but the model file is the big one.
        .gguf("mmproj-pixtral-12b-f16.gguf", blob: "p1",
              pairs: [("general.architecture", .string("clip")), ("general.type", .string("mmproj")), ("general.file_type", .uint32(1))],
              size: 4_000),
        .gguf("pixtral-12b-Q4_K_M.gguf", blob: "m1",
              pairs: textModelPairs(arch: "llama", name: "Pixtral 12B", sizeLabel: "12B", fileType: 15), size: 70_000),
    ])
    let model = try #require(ModelSearch.run(home: home, environment: [:]).models.first)
    #expect(model.kind == .text && model.parameterLabel == "12B" && model.quantization == "Q4_K_M")
}

@Test("S-004 Ein unsinniger safetensors-Kopf mit riesigen Formen bricht nichts ab")
func hugeShapesDoNotCrash() throws {
    let folder = try makeTempFolder("safetensors-overflow")
    defer { try? FileManager.default.removeItem(at: folder) }
    let json = Array(#"{"a":{"dtype":"F16","shape":[4611686018427387904],"data_offsets":[0,2]},"b":{"dtype":"F16","shape":[4611686018427387904,8],"data_offsets":[0,2]},"c":{"dtype":"F16","shape":[3],"data_offsets":[0,6]}}"#.utf8)
    let file = try writeFile(folder.appending(path: "x.safetensors"), bytes: UInt64(json.count).littleEndianBytesForTests + json,
                             size: 8 + json.count + 6)
    let head = try #require(Safetensors.read(fileAt: file))
    #expect(head.parameterCount == 3)
}
