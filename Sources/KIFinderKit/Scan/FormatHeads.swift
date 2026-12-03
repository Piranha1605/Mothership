import Foundation

/// S-012: the heads of the formats beyond GGUF and safetensors, by their first bytes and, where the
/// format has no magic, their name (docs/research/dateiformate.md). Nothing here ever reads further
/// than a head, a zip directory or the first 64 KB; pickles (PyTorch) are never unpickled, only
/// recognised by their bytes and entry names.
enum FormatHeads {
    // MARK: GGML (old llama.cpp and whisper.cpp)

    /// „lmgg“, „fmgg“, „tjgg“: GGML, GGMF and GGJT, written as uint32 little endian.
    static func isGGML(prefix: [UInt8]) -> Bool {
        prefix.count >= 4 && ["lmgg", "fmgg", "tjgg"].contains { prefix.starts(with: Array($0.utf8)) }
    }

    /// The hyperparameters of a whisper.cpp model: `n_audio_ctx` 1500 and `n_mels` 80 or 128 make it one.
    struct Whisper: Equatable {
        let audioLayers: Int
        let textLayers: Int
        let ftype: Int

        /// The Modellgröße by `n_audio_layer` (tiny 4, base 6, small 12, medium 24, large 32), from the
        /// published sizes of the Whisper models; large-v3-turbo has the large encoder but only 4 text layers.
        var parameterLabel: String? {
            if audioLayers == 32 && textLayers == 4 { return "809M" }
            return [4: "39M", 6: "74M", 12: "244M", 24: "769M", 32: "1.55B"][audioLayers]
        }

        /// `ftype` modulo 1000 (whisper.cpp adds the quantization version times 1000), as ggml names it.
        var quantization: String? {
            [0: "F32", 1: "F16", 2: "Q4_0", 3: "Q4_1", 7: "Q8_0", 8: "Q5_0", 9: "Q5_1"][ftype % 1000]
        }
    }

    static func whisper(prefix: [UInt8]) -> Whisper? {
        guard prefix.starts(with: Array("lmgg".utf8)), prefix.count >= 48 else { return nil }
        let value = { (index: Int) -> Int in
            let start = 4 + index * 4
            return Int(Int32(bitPattern: prefix[start..<start + 4].reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }))
        }
        guard value(1) == 1_500, [80, 128].contains(value(9)) else { return nil }
        return Whisper(audioLayers: value(4), textLayers: value(8), ftype: value(10))
    }

    // MARK: PyTorch, Keras 3 (zip archives)

    /// Protocol 2 and the magic number PyTorch writes in front of a bare pickle (before 1.6).
    static let legacyPyTorch: [UInt8] = [0x80, 0x02, 0x8A, 0x0A, 0x6C, 0xFC, 0x9C, 0x46, 0xF9, 0x20, 0x6A, 0xA8, 0x50, 0x19]
    static let zipMagic: [UInt8] = [0x50, 0x4B, 0x03, 0x04]

    /// What a zip archive holds, by the names of its entries.
    /// The cheap way first: `torch.save` writes `<archive>/data.pkl` as the first entry, whose name stands at
    /// byte 30 of the file; else the central directory at the end.
    static func zipFormat(fileAt url: URL, prefix: [UInt8]) -> FileFormat? {
        if prefix.count >= 30 {
            let length = Int(prefix[26]) | Int(prefix[27]) << 8
            if length > 0, 30 + length <= prefix.count {
                let first = String(decoding: prefix[30..<30 + length], as: UTF8.self)
                if first == "data.pkl" || first.hasSuffix("/data.pkl") { return .pytorch }
            }
        }
        let names = ZipDirectory.names(fileAt: url)
        if names.contains(where: { $0 == "data.pkl" || $0.hasSuffix("/data.pkl") }) { return .pytorch }
        if names.contains("metadata.json"), names.contains("config.json"), names.contains(where: { $0.hasSuffix(".weights.h5") }) {
            return .keras
        }
        return nil
    }

    // MARK: Keras 2 (HDF5)

    static let hdf5Magic: [UInt8] = [0x89, 0x48, 0x44, 0x46, 0x0D, 0x0A, 0x1A, 0x0A]
    /// HDF5 may start after a user block of 512, 1024, 2048 … bytes.
    static let hdf5Offsets: [UInt64] = [0, 512, 1_024, 2_048]

    /// An HDF5 file is a Keras model only with Keras attributes in its first 64 KB; HDF5 alone is
    /// measurement data as often as not.
    static func isKerasHDF5(fileAt url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 65_536) else { return false }
        let bytes = Array(head)
        let isHDF5 = hdf5Offsets.contains { offset in
            Int(offset) + hdf5Magic.count <= bytes.count && Array(bytes[Int(offset)..<Int(offset) + hdf5Magic.count]) == hdf5Magic
        }
        return isHDF5 && ["keras_version", "model_config"].contains { bytes.firstRange(of: Array($0.utf8)) != nil }
    }

    // MARK: Protobuf without magic: ONNX, Core ML (.mlmodel)

    /// ONNX: field 1 `ir_version` 3…14, then field 2…8 (producer, graph …); only with the name `.onnx`.
    static func isONNX(prefix: [UInt8], name: String) -> Bool {
        guard name.lowercased().hasSuffix(".onnx"), prefix.count >= 3 else { return false }
        return prefix[0] == 0x08 && (3...14).contains(prefix[1]) && [0x12, 0x1A, 0x22, 0x28, 0x32, 0x3A, 0x42].contains(prefix[2])
    }

    /// Core ML: field 1 `specificationVersion`, then field 2 `description`; only with the name `.mlmodel`.
    static func isCoreMLModel(prefix: [UInt8], name: String) -> Bool {
        guard name.lowercased().hasSuffix(".mlmodel"), prefix.count >= 3 else { return false }
        return prefix[0] == 0x08 && (1...12).contains(prefix[1]) && prefix[2] == 0x12
    }

    /// TensorFlow Lite: the FlatBuffer identifier „TFL3“ at bytes 4 to 7.
    static func isTFLite(prefix: [UInt8]) -> Bool {
        prefix.count >= 8 && Array(prefix[4..<8]) == Array("TFL3".utf8)
    }
}

/// The names in a zip archive's central directory, read from its end: the end record in the last
/// 64 KB, ZIP64 when the archive is bigger than 4 GB (PyTorch checkpoints often are). At most
/// `maxDirectory` bytes of directory; a damaged archive gives what could be read.
enum ZipDirectory {
    static let maxDirectory = 16 << 20

    static func names(fileAt url: URL) -> [String] {
        guard let info = ModelFile.regularFile(at: url), let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        let size = UInt64(info.st_size)
        let tailLength = min(size, 65_557)
        try? handle.seek(toOffset: size - tailLength)
        guard let tailData = try? handle.read(upToCount: Int(tailLength)) else { return [] }
        let tail = Array(tailData)
        guard let end = lastIndex(of: [0x50, 0x4B, 0x05, 0x06], in: tail), end + 22 <= tail.count else { return [] }
        var count = UInt64(le(tail, end + 10, 2)), length = UInt64(le(tail, end + 12, 4)), offset = UInt64(le(tail, end + 16, 4))
        // ZIP64: the locator right before the end record points at the ZIP64 end record.
        if offset == 0xFFFF_FFFF || length == 0xFFFF_FFFF || count == 0xFFFF, end >= 20,
           Array(tail[end - 20..<end - 16]) == [0x50, 0x4B, 0x06, 0x07] {
            let record = le(tail, end - 12, 8)
            guard record < size else { return [] }
            try? handle.seek(toOffset: record)
            guard let zip64 = try? handle.read(upToCount: 56).map(Array.init), zip64.count == 56,
                  Array(zip64[0..<4]) == [0x50, 0x4B, 0x06, 0x06] else { return [] }
            count = le(zip64, 32, 8)
            length = le(zip64, 40, 8)
            offset = le(zip64, 48, 8)
        }
        // Numbers from the file: compared without adding, so nonsense near 2^64 cannot overflow.
        guard length <= UInt64(maxDirectory), offset <= size, length <= size - offset else { return [] }
        try? handle.seek(toOffset: offset)
        guard let directoryData = try? handle.read(upToCount: Int(length)) else { return [] }
        let directory = Array(directoryData)
        var names: [String] = []
        var position = 0
        while names.count < Int(min(count, 1_000_000)), position + 46 <= directory.count,
              Array(directory[position..<position + 4]) == [0x50, 0x4B, 0x01, 0x02] {
            let nameLength = Int(le(directory, position + 28, 2))
            let extra = Int(le(directory, position + 30, 2)), comment = Int(le(directory, position + 32, 2))
            guard position + 46 + nameLength <= directory.count else { break }
            names.append(String(decoding: directory[position + 46..<position + 46 + nameLength], as: UTF8.self))
            position += 46 + nameLength + extra + comment
        }
        return names
    }

    /// Little-endian unsigned number of `width` bytes at `index`.
    private static func le(_ bytes: [UInt8], _ index: Int, _ width: Int) -> UInt64 {
        bytes[index..<index + width].reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
    }

    private static func lastIndex(of pattern: [UInt8], in bytes: [UInt8]) -> Int? {
        guard bytes.count >= pattern.count else { return nil }
        return stride(from: bytes.count - pattern.count, through: 0, by: -1).first { Array(bytes[$0..<$0 + pattern.count]) == pattern }
    }
}

/// S-012: the parts of a model that is a folder of Core ML packages, by their names: WhisperKit
/// (AudioEncoder, TextDecoder, MelSpectrogram), Apple's Stable Diffusion (TextEncoder, Unet, VAEDecoder …).
enum CoreMLParts {
    static let audio: Set<String> = ["audioencoder", "textdecoder", "melspectrogram", "textdecodercontextprefill"]
    static let image: Set<String> = ["textencoder", "textencoder2", "unet", "unetchunk1", "unetchunk2", "vaedecoder",
                                     "vaeencoder", "safetychecker", "controlnet"]

    private static func names(_ packages: [URL]) -> [String] {
        packages.map { $0.deletingPathExtension().lastPathComponent.lowercased() }
    }

    /// Several packages are one model only when they are the parts of one: other packages side by
    /// side (two classifiers in one folder) stay models of their own.
    static func isPipeline(_ packages: [URL]) -> Bool {
        names(packages).contains { audio.contains($0) || image.contains($0) }
    }

    static func kind(of packages: [URL]) -> ModelKind? {
        let names = names(packages)
        if names.contains(where: audio.contains) { return .audio }
        if names.contains(where: image.contains) { return .image }
        return nil
    }
}
