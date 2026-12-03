import Foundation
import KIFinderKit

/// S-004: a Hugging Face cache and an Osaurus MLX folder for test runs, laid out as
/// huggingface_hub, mlx-lm, diffusers and llama.cpp (-hf) leave them
/// (docs/research/anbieter-und-speicherorte.md, docs/research/dateiformate.md).
extension ModellFixture {
    /// What the self-test expects per repo: name, Art, Modellgröße, Komprimierungsstufe.
    /// Written by hand from the tensor shapes below, not computed by the search.
    static let huggingFaceModels: [(name: String, kind: ModelKind, parameters: String?, quantization: String?)] = [
        ("ggml-org/gemma-3-1b-it-GGUF", .text, "1B", "Q4_K_M"),
        ("mlx-community/Qwen3-4B-Instruct-2507-4bit", .text, "4.0B", "4 Bit"),
        ("openai/whisper-large-v3-turbo", .audio, "809M", "F16"),
        ("sentence-transformers/all-MiniLM-L6-v2", .embedding, "23M", "F32"),
        ("stabilityai/stable-diffusion-xl-base-1.0", .image, "2.8B", "F16"),
    ]
    /// The Osaurus MLX folder: 10 000 · 54 000 packed 4-bit weights = 4,32 billion parameters.
    static let osaurusModel = (name: "mlx-community/gemma-3-4b-it-4bit", parameters: "4.3B")

    static func seedHuggingFace(home: URL) {
        guard ModelleTestModus.isOn, SearchHome.isInTmp(home) else { return }
        let hub = home.appending(path: ".cache/huggingface/hub")
        let commit = "a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4e5f6a1b2"

        repo(hub, "mlx-community/Qwen3-4B-Instruct-2507-4bit", commit, [
            json("config.json", ["model_type": "qwen3", "architectures": ["Qwen3ForCausalLM"],
                                 "max_position_embeddings": 262_144, "quantization": ["group_size": 64, "bits": 4]]),
            json("tokenizer_config.json", ["model_max_length": 262_144]),
            weights("model.safetensors", [("model.layers.mlp.weight", "U32", [25_125, 20_000]),
                                          ("model.layers.mlp.scales", "BF16", [25_125, 2_500]),
                                          ("model.layers.mlp.biases", "BF16", [25_125, 2_500])], format: "mlx"),
        ])
        repo(hub, "stabilityai/stable-diffusion-xl-base-1.0", commit, [
            json("model_index.json", ["_class_name": "StableDiffusionXLPipeline"]),
            json("unet/config.json", ["_class_name": "UNet2DConditionModel"]),
            weights("unet/diffusion_pytorch_model.fp16.safetensors", [("conv_in.weight", "F16", [50_000, 51_349])]),
            weights("vae/diffusion_pytorch_model.fp16.safetensors", [("encoder.conv_in.weight", "F16", [8_365, 10_000])]),
            weights("text_encoder/model.fp16.safetensors", [("text_model.embeddings.weight", "F16", [12_306, 10_000])]),
        ])
        // huggingface_hub 2 keeps the data in the shared `hub/blobs` store and links to it.
        repo(hub, "openai/whisper-large-v3-turbo", commit, [
            json("config.json", ["model_type": "whisper", "architectures": ["WhisperForConditionalGeneration"]]),
            weights("model.safetensors", [("model.encoder.conv1.weight", "F16", [80_900, 10_000])], shared: true),
        ])
        repo(hub, "sentence-transformers/all-MiniLM-L6-v2", commit, [
            json("config.json", ["model_type": "bert", "architectures": ["BertModel"]]),
            json("modules.json", ["0": "Transformer", "1": "Pooling"]),
            weights("model.safetensors", [("embeddings.word_embeddings.weight", "F32", [22_713, 1_000])]),
        ])
        // llama.cpp -hf downloads into this cache: the model belongs under Hugging Face, once.
        repo(hub, "ggml-org/gemma-3-1b-it-GGUF", commit, [
            File(path: "gemma-3-1b-it-Q4_K_M.gguf", head: gguf(.text("gemma3", "Gemma 3 1b It", "1B")), size: 806_058_048),
        ])
        // Only configuration: no model.
        repo(hub, "google-bert/bert-base-uncased", commit, [json("config.json", ["model_type": "bert"])])
        save(hub.appending(path: "datasets--rajpurkar--squad/refs/main"), Data(commit.utf8), size: nil)

        let osaurus = home.appending(path: "MLXModels/\(osaurusModel.name)")
        save(osaurus.appending(path: "config.json"), jsonData(["model_type": "gemma3", "architectures": ["Gemma3ForConditionalGeneration"],
                                                              "quantization": ["group_size": 64, "bits": 4]]), size: nil)
        let model = weights("model.safetensors", [("language_model.mlp.weight", "U32", [10_000, 54_000]),
                                                  ("language_model.mlp.scales", "BF16", [10_000, 6_750]),
                                                  ("language_model.mlp.biases", "BF16", [10_000, 6_750])], format: "mlx")
        save(osaurus.appending(path: model.path), model.head, size: model.size)
    }

    /// A file of a repo: its path in the snapshot, its first bytes and its full size.
    struct File {
        var path: String
        var head: Data
        var size: Int?
        /// Lies in the shared `hub/blobs` store; the repo's blob links to it.
        var shared = false
    }

    static func jsonData(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }

    static func json(_ path: String, _ object: [String: Any]) -> File {
        File(path: path, head: jsonData(object), size: nil)
    }

    /// A safetensors file: 8-byte length, JSON head, then the tensors one after the other.
    static func weights(_ path: String, _ tensors: [(String, String, [Int])], format: String = "pt",
                                shared: Bool = false) -> File {
        let width = ["U32": 4, "F32": 4, "F16": 2, "BF16": 2]
        var head: [String: Any] = ["__metadata__": ["format": format]]
        var offset = 0
        for (name, dtype, shape) in tensors {
            let bytes = shape.reduce(1, *) * (width[dtype] ?? 1)
            head[name] = ["dtype": dtype, "shape": shape, "data_offsets": [offset, offset + bytes]]
            offset += bytes
        }
        let json = jsonData(head)
        var data = Data()
        withUnsafeBytes(of: UInt64(json.count).littleEndian) { data.append(contentsOf: $0) }
        data.append(json)
        return File(path: path, head: data, size: data.count + offset, shared: shared)
    }

    /// `models--org--name` with `refs/main`, `blobs/<hash>` and relative links in `snapshots/<commit>/`.
    static func repo(_ hub: URL, _ name: String, _ commit: String, _ files: [File]) {
        let folder = hub.appending(path: "models--" + name.replacingOccurrences(of: "/", with: "--"))
        let fm = FileManager.default
        save(folder.appending(path: "refs/main"), Data(commit.utf8), size: nil)
        for (index, file) in files.enumerated() {
            let hash = String(format: "%02x", index) + String(repeating: "0", count: 38)
            let blob = folder.appending(path: "blobs/\(hash)")
            try? fm.createDirectory(at: blob.deletingLastPathComponent(), withIntermediateDirectories: true)
            if file.shared {
                let store = hub.appending(path: "blobs/\(hash.prefix(2))/\(hash)")
                save(store, file.head, size: file.size)
                try? fm.removeItem(at: blob)
                try? fm.createSymbolicLink(at: blob, withDestinationURL: store)
            } else {
                save(blob, file.head, size: file.size)
            }
            let link = folder.appending(path: "snapshots/\(commit)/\(file.path)")
            try? fm.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
            let up = String(repeating: "../", count: file.path.split(separator: "/").count + 1)
            try? fm.removeItem(at: link)
            try? fm.createSymbolicLink(atPath: link.path, withDestinationPath: "\(up)blobs/\(hash)")
        }
    }
}
