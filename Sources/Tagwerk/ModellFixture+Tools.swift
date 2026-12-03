import Foundation
import KIFinderKit

/// S-013: the further tools for test runs, laid out as each keeps its models
/// (docs/research/anbieter-und-speicherorte.md, 1a). Large files are sparse.
extension ModellFixture {
    /// What the self-test expects per program, written by hand: „Name (Art, Format)“, sorted.
    static let toolModels: [(program: Program, models: [String])] = [
        (.msty, ["gemma3:4b (Text, GGUF)"]),
        (.dockerModelRunner, ["ai/llama3.2:1B-Q8_0 (Text, GGUF)", "ai/smollm2:360M-Q4_K_M (Text, GGUF)"]),
        (.ramaLama, ["ibm-granite/granite-3.3-2b-instruct-GGUF (Text, GGUF)", "tinyllama (Text, GGUF)"]),
        (.textGenerationWebUI, ["Qwen3 8B (Text, GGUF)", "alpaca-lora-7b (Zusatz, safetensors)"]),
        (.foundryLocal, ["Phi-4-mini-instruct-generic-cpu-4 (Text, ONNX)"]),
        (.privateLLM, ["Llama-3.1-8B-Instruct-OmniQuant-4bit (Text, -)"]),
        (.modelScope, ["Qwen/Qwen2.5-1.5B-Instruct (Text, safetensors)"]),
        (.pyTorchHub, ["resnet50-0676ba61 (Unbekannt, PyTorch)"]),
        (.pinokio, ["Qwen/Qwen2.5-1.5B-Instruct-GGUF (Text, GGUF)", "sd_xl_base_1.0 (Bild, safetensors)"]),
    ]
    /// RamaLama's two models: the blob alone each time, though the snapshot names it a second time (a hardlink).
    static let ramaLamaSizes: [String: Int64] = ["ibm-granite/granite-3.3-2b-instruct-GGUF": 1_545_000_000, "tinyllama": 637_700_000]
    /// The llamafile Ganzen Mac durchsuchen finds; it goes under „llamafile“, not „Sonstige“.
    static let llamafileFolder = "Werkzeuge/llamafile"
    static let llamafileModel = "Llama 3.2 1B Instruct"

    static func seedTools(home: URL) {
        guard ModelleTestModus.isOn, SearchHome.isInTmp(home) else { return }
        // Msty 1.x: its Local AI service is an Ollama store of its own.
        write(store: home.appending(path: "Library/Application Support/Msty/models"), name: "gemma3/4b", layers: [
            blob("4a", 3_338_788_864, model: .text("gemma3", "Gemma 3 4B It", "4B", context: 131_072)),
            blob("4b", 358, type: "template"), blob("4c", 491, type: "config"),
        ])
        seedDocker(home.appending(path: ".docker/models"))
        seedRamaLama(home.appending(path: ".local/share/ramalama/store"))

        let textgen = home.appending(path: "text-generation-webui/user_data")
        file(textgen.appending(path: "models/Qwen3-8B-Q4_K_M.gguf"), .text("qwen3", "Qwen3 8B", "8B", context: 40_960), 5_027_783_488)
        let lora = textgen.appending(path: "loras/alpaca-lora-7b")
        save(lora.appending(path: "adapter_config.json"), jsonData(["peft_type": "LORA", "r": 16, "base_model_name_or_path": "huggyllama/llama-7b"]), size: nil)
        let adapter = weights("adapter_model.safetensors", [("base_model.model.layers.0.self_attn.q_proj.lora_A.weight", "F16", [8_400_000])])
        save(lora.appending(path: adapter.path), adapter.head, size: adapter.size)

        let phi = home.appending(path: ".foundry/cache/models/Microsoft/Phi-4-mini-instruct-generic-cpu-4")
        save(home.appending(path: ".foundry/cache/models/foundry.modelinfo.json"), jsonData([:]), size: nil)
        save(phi.appending(path: "model.onnx"), Data([0x08, 0x08, 0x12, 0x07] + Array("pytorch".utf8)), size: 52_000_000)
        save(phi.appending(path: "model.onnx.data"), Data([0]), size: 4_860_000_000)
        save(phi.appending(path: "genai_config.json"), jsonData(["model": ["type": "phi3", "context_length": 131_072]]), size: nil)

        let privateLLM = home.appending(path: "Library/Containers/ie.numen.personalgpt/Data/Library/Application Support/ie.numen.personalgpt/models/Llama-3.1-8B-Instruct-OmniQuant-4bit")
        for part in 0..<2 { save(privateLLM.appending(path: "params_shard_\(part).bin"), Data([0x5A]), size: 2_300_000_000) }
        save(privateLLM.appending(path: "mlc-chat-config.json"), jsonData(["model_type": "llama"]), size: nil)

        // ModelScope's older SDK writes every dot of the name as „___“.
        let qwen = home.appending(path: ".cache/modelscope/hub/models/Qwen/Qwen2___5-1___5B-Instruct")
        save(qwen.appending(path: "config.json"), jsonData(["model_type": "qwen2", "architectures": ["Qwen2ForCausalLM"]]), size: nil)
        let qwenWeights = weights("model.safetensors", [("model.embed_tokens.weight", "BF16", [154_400, 10_000])])
        save(qwen.appending(path: qwenWeights.path), qwenWeights.head, size: qwenWeights.size)

        torch(home.appending(path: ".cache/torch/hub/checkpoints/resnet50-0676ba61.pth"), archive: "resnet50-0676ba61", size: 102_530_333)
        seedPinokio(home.appending(path: "pinokio"))
    }

    /// S-013: a llamafile outside every Suchordner, for Ganzen Mac durchsuchen.
    static func seedLlamafile(home: URL) {
        guard ModelleTestModus.isOn, SearchHome.isInTmp(home) else { return }
        llamafile(home.appending(path: "\(llamafileFolder)/Llama-3.2-1B-Instruct.Q6_K.llamafile"),
                  gguf: gguf(.text("llama", llamafileModel, "1B", fileType: 18)), size: 1_120_000_000)
    }

    /// Docker Model Runner's store: `models.json`, `blobs/sha256/<hex>`, `manifests/sha256/<hex>`.
    private static func seedDocker(_ store: URL) {
        var entries: [[String: Any]] = []
        for (tag, letter, size, head) in [("docker.io/ai/llama3.2:1B-Q8_0", "d1", 1_321_082_528, Head.text("llama", "Llama 3.2 1B Instruct", "1B", fileType: 7)),
                                          ("docker.io/ai/smollm2:360M-Q4_K_M", "d2", 270_600_000, Head.text("llama", "SmolLM2 360M Instruct", "360M"))] {
            let hex = { (tag: String) in String(repeating: tag, count: 32) }
            let (weights, config, id) = (hex(letter), hex(letter + "c"), hex(letter + "f"))
            save(store.appending(path: "blobs/sha256/\(weights)"), gguf(head), size: size)
            save(store.appending(path: "blobs/sha256/\(config)"), jsonData(["config": ["format": "gguf"]]), size: nil)
            save(store.appending(path: "manifests/sha256/\(id)"),
                 jsonData(["config": ["digest": "sha256:\(config)"], "layers": [["digest": "sha256:\(weights)"]]]), size: nil)
            entries.append(["id": "sha256:\(id)", "tags": [tag], "files": ["sha256:\(weights)", "sha256:\(config)"]])
        }
        save(store.appending(path: "models.json"), jsonData(["models": entries]), size: nil)
        save(store.appending(path: "layout.json"), jsonData(["version": "1.0.0"]), size: nil)
    }

    /// RamaLama's store: `<transport>/<org>/<name>/{blobs,refs,snapshots}`, the snapshot file a hardlink of its blob.
    private static func seedRamaLama(_ store: URL) {
        for (path, file, head, size) in [
            ("huggingface/ibm-granite/granite-3.3-2b-instruct-GGUF", "granite-3.3-2b-instruct-Q4_K_M.gguf",
             Head.text("granite", "Granite 3.3 2b Instruct", "2B"), 1_545_000_000),
            ("ollama/library/tinyllama", "tinyllama", Head.text("llama", "TinyLlama 1.1B Chat", "1.1B", fileType: 2), 637_700_000),
        ] {
            let model = store.appending(path: path)
            let blob = model.appending(path: "blobs/sha256-\(String(repeating: "7e", count: 32))")
            save(blob, gguf(head), size: size)
            let snapshot = model.appending(path: "snapshots/sha256-\(String(repeating: "5a", count: 32))/\(file)")
            try? FileManager.default.createDirectory(at: snapshot.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: snapshot)
            try? FileManager.default.linkItem(at: blob, to: snapshot)
            save(model.appending(path: "refs/latest.json"), jsonData(["hash": "sha256-5a5a"]), size: nil)
        }
    }

    /// Pinokio: its own Hugging Face cache, the shared drive and an app that links its models folder to it,
    /// with a Python environment that holds a model-looking file (never searched).
    private static func seedPinokio(_ pinokio: URL) {
        repo(pinokio.appending(path: "cache/HF_HOME/hub"), "Qwen/Qwen2.5-1.5B-Instruct-GGUF", "9a8b7c6d5e4f9a8b7c6d5e4f9a8b7c6d5e4f9a8b", [
            File(path: "qwen2.5-1.5b-instruct-q4_k_m.gguf", head: gguf(.text("qwen2", "Qwen2.5 1.5B Instruct", "1.5B")), size: 1_117_320_736),
        ])
        let checkpoints = pinokio.appending(path: "drive/drives/peers/d1732900000000/checkpoints")
        let sdxl = weights("sd_xl_base_1.0.safetensors", [("model.diffusion_model.input_blocks.0.0.weight", "F16", [3_470_000_000])])
        save(checkpoints.appending(path: sdxl.path), sdxl.head, size: sdxl.size)
        let app = pinokio.appending(path: "api/forge.git/app")
        link(app.appending(path: "models/Stable-diffusion"), to: checkpoints)
        file(app.appending(path: "env/lib/python3.10/site-packages/llama_cpp/tests/tiny.gguf"), .text("llama", "Test", "1M"), 3_000_000)
    }

    /// A llamafile as llamafile 0.8 builds it: the APE start, one stored `.gguf` entry with the weights (sparse),
    /// then the zip directory and its end (docs/research/dateiformate.md).
    private static func llamafile(_ url: URL, gguf: Data, size: Int) {
        func u16(_ v: Int) -> [UInt8] { withUnsafeBytes(of: UInt16(v).littleEndian) { Array($0) } }
        func u32(_ v: Int) -> [UInt8] { withUnsafeBytes(of: UInt32(v).littleEndian) { Array($0) } }
        let name = Array("Llama-3.2-1B-Instruct.Q6_K.gguf".utf8)
        var head = Data("MZqFpD='\n".utf8) + Data(count: 4_087)
        let local = head.count
        let directoryLength = 46 + name.count
        let weights = size - local - 30 - name.count - directoryLength - 22
        head.append(contentsOf: u32(0x0403_4b50) + u16(20) + u16(0) + u16(0) + u16(0) + u16(0) + u32(0) + u32(weights) + u32(weights)
                    + u16(name.count) + u16(0) + name)
        head.append(gguf)
        let directory = local + 30 + name.count + weights
        save(url, head, size: directory)
        var tail = u32(0x0201_4b50) + u16(20) + u16(20) + u16(0) + u16(0) + u16(0) + u16(0) + u32(0) + u32(weights) + u32(weights)
        tail += u16(name.count) + u16(0) + u16(0) + u16(0) + u16(0) + u32(0) + u32(local) + name
        tail += u32(0x0605_4b50) + u16(0) + u16(0) + u16(1) + u16(1) + u32(directoryLength) + u32(directory) + u16(0)
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(tail))
        try? handle.close()
    }
}
