import Foundation

/// What the head of a safetensors file says about its weights.
public struct SafetensorsMetadata: Sendable, Equatable {
    /// Elements of every tensor: the **Modellgröße** of unquantized weights.
    public var parameterCount: Int64 = 0
    /// The data type that takes the most bytes, e.g. "BF16".
    public var dtype: String?
    /// The free `__metadata__` map, e.g. ["format": "mlx"].
    public var metadata: [String: String] = [:]
    /// Elements of packed weights (MLX stores 4-bit weights as U32) and of their
    /// `.scales` and `.biases`, which are no parameters of their own.
    public var packedCount: Int64 = 0
    public var quantizationAuxCount: Int64 = 0
    /// Tensor names of a LoRA adapter (`lora_…`, `.lora_A.`): the file is a **Zusatz**.
    public var isAdapter = false
    /// Tensor names or ModelSpec of an image generator (`model.diffusion_model.`, …).
    public var isImageModel = false
    /// S-011: a part of an image model the tensor names give away: ControlNet, VAE or text encoder.
    public var imagePart: AddonRole?

    public init() {}

    /// Parameters with packed weights unpacked: a U32 holds 32 / `bits` weights
    /// (multiplied first, so 3-, 5- and 6-bit models count right).
    public func parameterCount(quantizationBits bits: Int?) -> Int64 {
        guard let bits, (1...32).contains(bits), packedCount > 0 else { return parameterCount }
        return parameterCount - packedCount - quantizationAuxCount + packedCount * 32 / Int64(bits)
    }
}

/// Reads the JSON head of a safetensors file, never its tensor data.
///
/// Layout: an 8-byte little-endian length N, N bytes of JSON (one entry per tensor with
/// `dtype`, `shape`, `data_offsets`, plus an optional `__metadata__`), then the data.
/// The format allows N up to 100 000 000; KIFinder reads at most `readLimit` of it.
public enum Safetensors {
    /// The format's own limit (safetensors `MAX_HEADER_SIZE`).
    static let maxHeaderLength: UInt64 = 100_000_000
    /// A 70B model in one file has a head of a few hundred kB; nothing real comes near this.
    static let readLimit: UInt64 = 16 << 20

    /// The head length of a file that starts with `prefix`, or nil when it is no safetensors file.
    static func headerLength(prefix: [UInt8]) -> UInt64? {
        guard prefix.count >= 9, prefix[8] == UInt8(ascii: "{") else { return nil }
        let length = prefix[0..<8].reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        return (2...maxHeaderLength).contains(length) ? length : nil
    }

    /// The head of a safetensors file, or nil when it is none or its head cannot be read.
    public static func read(fileAt url: URL) -> SafetensorsMetadata? {
        guard let info = ModelFile.regularFile(at: url), let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let prefix = try? handle.read(upToCount: 9), let length = headerLength(prefix: Array(prefix)),
              length <= readLimit, 8 + length <= UInt64(info.st_size) else { return nil }
        try? handle.seek(toOffset: 8)
        guard let json = try? handle.read(upToCount: Int(length)), json.count == Int(length),
              let head = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else { return nil }
        return metadata(from: head, dataSize: UInt64(info.st_size) - 8 - length)
    }

    private static func metadata(from head: [String: Any], dataSize: UInt64) -> SafetensorsMetadata {
        var meta = SafetensorsMetadata()
        meta.metadata = (head["__metadata__"] as? [String: Any] ?? [:]).compactMapValues { $0 as? String }
        var bytesByType: [String: UInt64] = [:]
        let names = Set(head.keys)
        for (name, value) in head where name != "__metadata__" {
            // A tensor of more than `maxElements` is nonsense: skipped, so no sum can overflow.
            guard let tensor = value as? [String: Any], let dtype = tensor["dtype"] as? String,
                  let shape = tensor["shape"] as? [Int], let elements = elementCount(shape) else { continue }
            meta.parameterCount += elements
            if let offsets = tensor["data_offsets"] as? [Int], offsets.count == 2, offsets[0] >= 0,
               offsets[0] <= offsets[1], UInt64(offsets[1]) <= dataSize {
                bytesByType[dtype, default: 0] += UInt64(offsets[1] - offsets[0])
            }
            // MLX: "x.weight" as U32 next to "x.scales" is a packed quantized weight.
            if dtype == "U32", name.hasSuffix(".weight"), names.contains(String(name.dropLast(7)) + ".scales") {
                meta.packedCount += elements
            } else if name.hasSuffix(".scales") || name.hasSuffix(".biases"),
                      names.contains(name.replacingOccurrences(of: #"\.(scales|biases)$"#, with: ".weight", options: .regularExpression)) {
                meta.quantizationAuxCount += elements
            }
            if name.hasPrefix("lora_") || name.contains(".lora_A.") || name.contains(".lora_down.") { meta.isAdapter = true }
            if imagePrefixes.contains(where: name.hasPrefix) { meta.isImageModel = true }
        }
        if !meta.isImageModel, !meta.isAdapter { meta.imagePart = imagePart(names: names) }
        let spec = meta.metadata["modelspec.architecture"] ?? ""
        if spec.hasSuffix("/lora") { meta.isAdapter = true }
        else if spec.hasPrefix("stable-diffusion") || spec.hasPrefix("flux") { meta.isImageModel = true }
        meta.dtype = bytesByType.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key
        return meta
    }

    /// No real tensor comes near 2^40 elements; with at most a few million tensors in a
    /// 16 MB head, sums of such counts stay far below Int64.max.
    static let maxElements: Int64 = 1 << 40

    /// Product of the dimensions, or nil when a dimension is negative or the product too big.
    static func elementCount(_ shape: [Int]) -> Int64? {
        var product: Int64 = 1
        for dimension in shape {
            guard dimension >= 0 else { return nil }
            let (next, overflow) = product.multipliedReportingOverflow(by: Int64(dimension))
            guard !overflow, next <= maxElements else { return nil }
            product = next
        }
        return product
    }

    /// S-011: ControlNet (`control_model.`, `input_hint_block`), VAE (`decoder.up.…`) or text encoder
    /// (CLIP `text_model.`, T5 `encoder.block.`), from the tensor names (docs/research/dateiformate.md).
    static func imagePart(names: Set<String>) -> AddonRole? {
        if names.contains(where: { $0.hasPrefix("control_model.") || $0.hasPrefix("controlnet_") || $0.contains("input_hint_block") }) {
            return .controlNet
        }
        if names.contains(where: { $0.hasPrefix("decoder.up.") || $0.hasPrefix("decoder.up_blocks.") || $0.hasPrefix("decoder.conv_in.") }),
           names.contains(where: { $0.hasPrefix("encoder.down") || $0.hasPrefix("encoder.conv_in.") }) {
            return .vae
        }
        if names.contains(where: { $0.hasPrefix("text_model.encoder.") || $0.hasPrefix("encoder.block.") || $0.hasPrefix("text_encoders.") }) {
            return .textEncoder
        }
        return nil
    }

    /// Tensor names of image generators in one file (as ComfyUI tells them apart).
    static let imagePrefixes = ["model.diffusion_model.", "double_blocks.", "joint_blocks.", "first_stage_model."]
}
