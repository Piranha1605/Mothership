import Foundation

/// What KIFinder reads from the head of a **Modelldatei**: its format and, where the format
/// says so, **Art**, **Modellgröße** and **Komprimierungsstufe**. Locators call this and
/// never a format reader directly; a new format adds one case here and in `FileFormat`.
public struct ModelFileInfo: Sendable, Equatable {
    /// Nil when the file is in no format KIFinder knows.
    public var format: FileFormat?
    public var kind: ModelKind = .unknown
    /// The model's own name, where the file says it (GGUF `general.name`).
    public var name: String?
    /// The **Modellgröße**, e.g. "70B" (GGUF `general.size_label`, else counted).
    public var parameterLabel: String?
    /// The **Komprimierungsstufe**, e.g. "Q4_K_M", "4 Bit" or "BF16".
    public var quantization: String?
    /// The **Kontextlänge** in tokens (GGUF `<architecture>.context_length`, config.json
    /// `max_position_embeddings`).
    public var contextLength: Int?
    /// What a **Zusatz** is for, where the head says it (GGUF `general.type`, PEFT config).
    public var addonRole: AddonRole?

    public init(format: FileFormat?, kind: ModelKind = .unknown, parameterLabel: String? = nil, quantization: String? = nil) {
        self.format = format
        self.kind = kind
        self.parameterLabel = parameterLabel
        self.quantization = quantization
    }

    /// Reads only the head of the file, never its weights.
    public static func read(fileAt url: URL) -> ModelFileInfo {
        let format = FileFormat.detect(fileAt: url)
        switch format {
        case .gguf:
            return read(gguf: url, offset: 0, format: .gguf)
        case .llamafile:
            return read(gguf: url, offset: Llamafile.ggufOffset(fileAt: url) ?? 0, format: .llamafile)
        case .safetensors:
            return read(folder: url.deletingLastPathComponent(), weights: [url], config: ModelConfig())
        case .drawThings:
            // S-011: a Draw Things file outside its folder (the external model folder): the name says the rest.
            return DrawThings.info(fileName: url.lastPathComponent, role: DrawThings.role(fileName: url.lastPathComponent))
        case .ggml:
            // S-012: a whisper.cpp model says so in its hyperparameters; an old LLaMA file (GGJT) says nothing.
            let head = (try? FileHandle(forReadingFrom: url)).flatMap { handle in
                defer { try? handle.close() }
                return try? handle.read(upToCount: FileFormat.prefixLength)
            }
            guard let whisper = head.flatMap({ FormatHeads.whisper(prefix: Array($0)) }) else { return ModelFileInfo(format: .ggml) }
            return ModelFileInfo(format: .ggml, kind: .audio, parameterLabel: whisper.parameterLabel, quantization: whisper.quantization)
        case .coreML, .pytorch, .onnx, .tflite, .keras:
            // S-012: no metadata KIFinder reads without running code (pickle) or parsing a whole model.
            return ModelFileInfo(format: format)
        case nil:
            return ModelFileInfo(format: nil)
        }
    }

    /// The GGUF head at `offset` (0, or inside a llamafile).
    private static func read(gguf url: URL, offset: UInt64, format: FileFormat) -> ModelFileInfo {
        let meta = GGUF.read(fileAt: url, offset: offset)
        var info = ModelFileInfo(format: format, kind: meta?.kind ?? .unknown,
                                 parameterLabel: meta?.sizeLabel, quantization: meta?.quantization)
        info.name = meta?.name.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        info.contextLength = meta?.contextLength
        info.addonRole = meta?.addonRole
        return info
    }

    /// A model that is a whole folder (a Hugging Face snapshot, an MLX folder, a diffusers
    /// pipeline): `weights` are its model files, the JSON files in `folder` add the **Art**
    /// and the MLX **Komprimierungsstufe**. Reads only heads.
    static func read(folder: URL, weights: [URL]) -> ModelFileInfo {
        read(folder: folder, weights: weights, config: .read(folder: folder))
    }

    private static func read(folder: URL, weights: [URL], config: ModelConfig) -> ModelFileInfo {
        // The biggest file is the model; a projector (mmproj) next to it is smaller.
        let bySize = weights.map { (url: $0, size: ModelFile(url: $0)?.size ?? 0) }.sorted { $0.size > $1.size }
        if let gguf = bySize.first(where: { FileFormat.detect(fileAt: $0.url) == .gguf }) { return read(fileAt: gguf.url) }
        let heads = bySize.compactMap { file in Safetensors.read(fileAt: file.url) }
        // S-012: weights in another format (PyTorch, ONNX): its format, the Art from config.json.
        guard let biggest = heads.first else {
            return ModelFileInfo(format: bySize.lazy.compactMap { FileFormat.detect(fileAt: $0.url) }.first, kind: config.kind ?? .unknown)
        }
        let bits = config.quantizationBits
        let counted = heads.reduce(Int64(0)) { sum, head in
            let (total, overflow) = sum.addingReportingOverflow(head.parameterCount(quantizationBits: bits))
            return overflow ? .max : total
        }
        let parameters = totalParameters(in: folder) ?? counted
        // Order from docs/research/dateiformate.md: adapter, image, then what config.json says.
        // S-011: then the parts of image models the tensor names give away (ControlNet, VAE, text encoder).
        let part = heads.lazy.compactMap(\.imagePart).first
        let kind: ModelKind = config.isAdapter || heads.contains(where: \.isAdapter) ? .addon
            : heads.contains(where: \.isImageModel) ? .image : config.kind ?? (part == nil ? .unknown : .addon)
        // The data type of the biggest weights file stands for the model.
        var info = ModelFileInfo(format: .safetensors, kind: kind,
                                 parameterLabel: parameters > 0 ? ParameterLabel.text(parameters) : nil,
                                 quantization: bits.map { "\($0) Bit" } ?? biggest.dtype)
        info.contextLength = config.contextLength
        if kind == .addon {
            if config.isAdapter { info.addonRole = config.peftType == "LORA" ? .lora : .adapter }
            else if heads.contains(where: \.isAdapter) { info.addonRole = .lora }
            else { info.addonRole = part }
        }
        return info
    }

    /// `metadata.total_parameters` from `model.safetensors.index.json`, which transformers
    /// and mlx-lm write for split weights; it knows the true count of packed weights too.
    private static func totalParameters(in folder: URL) -> Int64? {
        // An index lists every tensor: a few MB for the biggest models.
        guard let json = ModelConfig.readJSON(folder.appending(path: "model.safetensors.index.json"), maxSize: 16 << 20),
              let meta = json["metadata"] as? [String: Any],
              let total = (meta["total_parameters"] as? NSNumber)?.int64Value, total > 0 else { return nil }
        return total
    }
}

/// A **Modellgröße** from a parameter count, written the way llama.cpp writes
/// `general.size_label` (gguf-py `model_weight_count_rounded_notation`): at least two
/// digits, "7.2B", "15B", "494M". A point, not a comma, like the labels in GGUF files.
public enum ParameterLabel {
    public static func text(_ count: Int64) -> String {
        let value = Double(count)
        let (scaled, suffix): (Double, String) = value > 1e12 ? (value / 1e12, "T")
            : value > 1e9 ? (value / 1e9, "B") : value > 1e6 ? (value / 1e6, "M") : (value / 1e3, "K")
        let digits = String(Int(scaled.rounded())).drop { $0 == "0" }.count
        let decimals = max(2 - digits, 0)
        return String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), scaled) + suffix
    }
}
