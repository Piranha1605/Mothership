import Foundation

/// What the head of a GGUF file says about its model.
public struct GGUFMetadata: Sendable, Equatable {
    public var version: UInt32 = 0
    /// `general.architecture`, e.g. "llama", "qwen3", "bert".
    public var architecture: String?
    /// `general.name`, e.g. "Llama 3.3 70B Instruct".
    public var name: String?
    /// `general.size_label`: the **Modellgröße**, e.g. "70B".
    public var sizeLabel: String?
    /// `general.file_type`: the raw number of the **Komprimierungsstufe**.
    public var fileType: UInt32?
    /// `general.type`: "model", "adapter", "mmproj", … (missing means "model").
    public var type: String?
    /// `<architecture>.pooling_type` is set: the model turns text into vectors.
    public var hasPooling = false
    /// Every `<prefix>.context_length` in the head; the architecture may come after it.
    var contextLengths: [String: UInt64] = [:]
    /// `adapter.type`: "lora" for a LoRA adapter.
    public var adapterType: String?

    public init() {}

    /// The **Komprimierungsstufe** as people know it, e.g. "Q4_K_M"; "Nr. 99" for numbers
    /// llama.cpp added after this table (docs/research/dateiformate.md).
    public var quantization: String? {
        fileType.map { GGUF.fileTypeNames[$0] ?? "Nr. \($0)" }
    }

    /// The **Kontextlänge** in tokens: `<architecture>.context_length`.
    public var contextLength: Int? {
        guard let architecture, let length = contextLengths["\(architecture).context_length"],
              length > 0, length <= UInt64(Int32.max) else { return nil }
        return Int(length)
    }

    /// What this file does as a **Zusatz**; nil for a model of its own.
    public var addonRole: AddonRole? {
        if type == "mmproj" || architecture == "clip" { return .projector }
        if type == "adapter" { return adapterType == "lora" ? .lora : .adapter }
        return nil
    }

    /// The **Art** this file stands for.
    public var kind: ModelKind {
        if addonRole != nil { return .addon }
        if hasPooling || GGUF.embeddingArchitectures.contains(architecture ?? "") { return .embedding }
        if architecture == "whisper" { return .audio }
        // S-011: diffusion models as GGUF (ComfyUI-GGUF, stable-diffusion.cpp).
        if GGUF.imageArchitectures.contains(architecture ?? "") { return .image }
        return architecture == nil ? .unknown : .text
    }
}

/// Reads the key-value head of a GGUF file. Never touches tensor data.
///
/// Layout (little endian, or big endian since version 3): "GGUF", uint32 version,
/// uint64 tensor count, uint64 key-value count, then the pairs. A tokenizer list can
/// hold 150 000 strings, so values are skipped by their lengths, and the reader stops
/// at `readLimit` bytes or at the first value that makes no sense, keeping what it read.
public enum GGUF {
    /// No real head comes near this: a 256 000-token vocabulary with its merges and
    /// scores takes about 10 MB. A corrupt file costs at most this much reading.
    static let readLimit: UInt64 = 64 << 20
    /// S-011: `general.architecture` of image models (docs/research/dateiformate.md, ComfyUI-GGUF).
    static let imageArchitectures: Set<String> = ["flux", "sd1", "sdxl", "sd3", "aura", "hidream", "cosmos", "ltxv",
                                                  "hyvid", "wan", "lumina2", "qwen_image"]
    static let maxKeyValues: UInt64 = 100_000
    static let maxTensors: UInt64 = 10_000_000
    static let maxStringLength: UInt64 = 64 << 20
    static let maxArrayCount: UInt64 = 100_000_000
    static let maxContextKeys = 32

    /// The GGUF version of a file that starts with `prefix`, or nil. Version 1 (2023)
    /// counted with 32-bit numbers and no program reads it any more.
    static func version(prefix: [UInt8]) -> (version: UInt32, bigEndian: Bool)? {
        guard prefix.count >= 8, prefix[0..<4].elementsEqual("GGUF".utf8) else { return nil }
        let little = prefix[4..<8].reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        if little == 2 || little == 3 { return (little, false) }
        if little.byteSwapped == 3 { return (3, true) }
        return nil
    }

    /// The metadata of a GGUF file, or nil when it is no GGUF file of version 2 or 3.
    /// `offset` is where the GGUF data starts: 0, or later inside a llamafile.
    public static func read(fileAt url: URL, offset: UInt64 = 0) -> GGUFMetadata? {
        guard ModelFile.regularFile(at: url) != nil,
              var reader = try? HeadReader(url: url, limit: readLimit, start: offset) else { return nil }
        defer { reader.close() }
        guard let head = try? Array(reader.bytes(8)), let (version, bigEndian) = Self.version(prefix: head)
        else { return nil }
        reader.bigEndian = bigEndian
        guard let tensors = try? reader.integer(UInt64.self), tensors <= maxTensors,
              let pairs = try? reader.integer(UInt64.self), pairs <= maxKeyValues else { return nil }
        var meta = GGUFMetadata()
        meta.version = version
        // A broken pair ends the walk; everything before it stays.
        for _ in 0..<pairs {
            guard (try? readPair(&reader, into: &meta)) != nil else { break }
        }
        return meta
    }

    private static func readPair(_ reader: inout HeadReader, into meta: inout GGUFMetadata) throws {
        let key = try string(&reader)
        let type = try reader.integer(UInt32.self)
        switch (key, type) {
        case ("general.architecture", ValueType.string): meta.architecture = try string(&reader)
        case ("general.name", ValueType.string): meta.name = try string(&reader)
        case ("general.size_label", ValueType.string): meta.sizeLabel = try string(&reader)
        case ("general.type", ValueType.string): meta.type = try string(&reader)
        case ("general.file_type", ValueType.uint32): meta.fileType = try reader.integer(UInt32.self)
        case ("adapter.type", ValueType.string): meta.adapterType = try string(&reader)
        // Real heads have one or two; a few dozen keep a strange file from growing the map.
        case (_, ValueType.uint32) where key.hasSuffix(".context_length") && meta.contextLengths.count < maxContextKeys:
            meta.contextLengths[key] = UInt64(try reader.integer(UInt32.self))
        case (_, ValueType.uint64) where key.hasSuffix(".context_length") && meta.contextLengths.count < maxContextKeys:
            meta.contextLengths[key] = try reader.integer(UInt64.self)
        default:
            if key.hasSuffix(".pooling_type") { meta.hasPooling = true }
            try skipValue(type: type, &reader)
        }
    }

    private static func string(_ reader: inout HeadReader) throws -> String {
        let length = try reader.integer(UInt64.self)
        guard length <= maxStringLength else { throw HeadReader.Failure.limitReached }
        return String(decoding: try reader.bytes(Int(length)), as: UTF8.self)
    }

    private struct UnknownType: Error {}

    /// GGUF value type numbers that need their own handling.
    private enum ValueType {
        static let uint32: UInt32 = 4
        static let uint64: UInt32 = 10
        static let string: UInt32 = 8
        static let array: UInt32 = 9
    }

    /// Byte size of the fixed-size value types by GGUF type number: 0 UINT8, 1 INT8,
    /// 2 UINT16, 3 INT16, 4 UINT32, 5 INT32, 6 FLOAT32, 7 BOOL, 10 UINT64, 11 INT64, 12 FLOAT64.
    private static let fixedSizes: [UInt32: UInt64] = [0: 1, 1: 1, 2: 2, 3: 2, 4: 4, 5: 4, 6: 4, 7: 1, 10: 8, 11: 8, 12: 8]

    private static func skipValue(type: UInt32, _ reader: inout HeadReader) throws {
        if let size = fixedSizes[type] { return try reader.skip(size) }
        switch type {
        case ValueType.string:
            let length = try reader.integer(UInt64.self)
            guard length <= maxStringLength else { throw HeadReader.Failure.limitReached }
            try reader.skip(length)
        case ValueType.array:
            let element = try reader.integer(UInt32.self)
            let count = try reader.integer(UInt64.self)
            guard count <= maxArrayCount else { throw HeadReader.Failure.limitReached }
            if let size = fixedSizes[element] {
                try reader.skip(size * count)
            } else if element == ValueType.string {
                for _ in 0..<count { try skipValue(type: ValueType.string, &reader) }
            } else {
                // Nested arrays do not occur in real files.
                throw UnknownType()
            }
        default:
            throw UnknownType()
        }
    }

    /// Architectures that only turn text into vectors (llama.cpp names).
    static let embeddingArchitectures: Set<String> = ["bert", "nomic-bert", "nomic-bert-moe", "jina-bert-v2", "t5encoder"]

    /// `general.file_type` → the name llama.cpp uses (docs/research/dateiformate.md).
    static let fileTypeNames: [UInt32: String] = [
        0: "F32", 1: "F16", 2: "Q4_0", 3: "Q4_1", 7: "Q8_0", 8: "Q5_0", 9: "Q5_1", 10: "Q2_K",
        11: "Q3_K_S", 12: "Q3_K_M", 13: "Q3_K_L", 14: "Q4_K_S", 15: "Q4_K_M", 16: "Q5_K_S", 17: "Q5_K_M",
        18: "Q6_K", 19: "IQ2_XXS", 20: "IQ2_XS", 21: "Q2_K_S", 22: "IQ3_XS", 23: "IQ3_XXS", 24: "IQ1_S",
        25: "IQ4_NL", 26: "IQ3_S", 27: "IQ3_M", 28: "IQ2_S", 29: "IQ2_M", 30: "IQ4_XS", 31: "IQ1_M",
        32: "BF16", 36: "TQ1_0", 37: "TQ2_0", 38: "MXFP4_MOE", 39: "NVFP4", 40: "Q1_0", 41: "Q2_0", 42: "F8_E4M3",
    ]
}
