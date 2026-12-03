import Foundation

/// What the JSON files next to safetensors weights say about the model: `config.json`
/// (`model_type`, `architectures`, MLX `quantization.bits`, diffusers `_class_name`),
/// `model_index.json` (a diffusers pipeline), `adapter_config.json` (a PEFT adapter) and
/// `modules.json` (sentence-transformers). Rules from docs/research/dateiformate.md.
struct ModelConfig {
    var modelType: String?
    var architectures: [String] = []
    var className: String?
    var quantizationBits: Int?
    /// `max_position_embeddings`, for models that also read images in `text_config`.
    var contextLength: Int?
    var isPipeline = false
    var isAdapter = false
    /// `peft_type` of a PEFT adapter, e.g. "LORA".
    var peftType: String?
    var isSentenceTransformer = false

    /// Real config files are a few kB; anything bigger is not read.
    static let maxFileSize = 1 << 20

    static func read(folder: URL) -> ModelConfig {
        var config = ModelConfig()
        let json = readJSON(folder.appending(path: "config.json"))
        config.modelType = json?["model_type"] as? String
        config.architectures = json?["architectures"] as? [String] ?? []
        config.className = json?["_class_name"] as? String
        let quantization = (json?["quantization"] ?? json?["quantization_config"]) as? [String: Any]
        config.quantizationBits = quantization?["bits"] as? Int
        let textConfig = json?["text_config"] as? [String: Any]
        config.contextLength = [json?["max_position_embeddings"], textConfig?["max_position_embeddings"]]
            .lazy.compactMap { ($0 as? NSNumber)?.intValue }.first { $0 > 0 && $0 <= Int(Int32.max) }
        let exists = { (name: String) in FileManager.default.fileExists(atPath: folder.appending(path: name).path) }
        config.isPipeline = exists("model_index.json")
        config.isAdapter = exists("adapter_config.json")
        if config.isAdapter {
            config.peftType = (readJSON(folder.appending(path: "adapter_config.json"))?["peft_type"] as? String)?.uppercased()
        }
        config.isSentenceTransformer = exists("modules.json") || exists("config_sentence_transformers.json")
        return config
    }

    /// A JSON object from a regular file of at most `maxSize` bytes; nil for anything else.
    static func readJSON(_ url: URL, maxSize: Int = maxFileSize) -> [String: Any]? {
        readData(url, maxSize: maxSize).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    /// The bytes of a small regular file (never a pipe), nil when it is missing or bigger than `maxSize`.
    static func readData(_ url: URL, maxSize: Int = maxFileSize) -> Data? {
        guard let info = ModelFile.regularFile(at: url), info.st_size <= maxSize else { return nil }
        return try? Data(contentsOf: url)
    }

    /// The **Art** these files name, or nil when they say nothing about it.
    /// First match wins: adapter, image, audio, embedding, text.
    var kind: ModelKind? {
        if isAdapter { return .addon }
        if isPipeline || Self.imageClasses.contains(className ?? "") || (className ?? "").hasSuffix("Pipeline") { return .image }
        if Self.audioTypes.contains(modelType ?? "")
            || architectures.contains(where: { arch in Self.audioHeads.contains(where: arch.hasSuffix) }) { return .audio }
        if isSentenceTransformer || architectures.contains(where: Self.embeddingArchitectures.contains)
            || (!architectures.isEmpty && architectures.allSatisfy { $0.hasSuffix("Model") && !$0.contains("For") }) {
            return .embedding
        }
        if architectures.contains(where: { arch in Self.textHeads.contains(where: arch.hasSuffix) }) { return .text }
        return nil
    }

    static let imageClasses: Set<String> = ["UNet2DConditionModel", "AutoencoderKL", "FluxTransformer2DModel", "SD3Transformer2DModel"]
    static let audioTypes: Set<String> = ["whisper", "wav2vec2", "wav2vec2-bert", "hubert", "parakeet", "qwen3_asr", "moonshine"]
    static let audioHeads = ["ForSpeechSeq2Seq", "ForCTC", "WhisperForConditionalGeneration"]
    static let embeddingArchitectures: Set<String> = ["CLIPModel", "SiglipModel"]
    /// `…ForConditionalGeneration` without an audio head is a model that also reads images (VLM): text out.
    static let textHeads = ["ForCausalLM", "ForConditionalGeneration", "LMHeadModel"]
}
