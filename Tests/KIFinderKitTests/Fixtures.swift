import Foundation

/// Test folders under /tmp, one per test, removed by the caller.
func makeTempFolder(_ name: String) throws -> URL {
    let url = URL(fileURLWithPath: "/tmp/KIFinder-unit-\(name)-\(getpid())", isDirectory: true)
    try? FileManager.default.removeItem(at: url)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// A GGUF value for the test writer.
enum GGUFValue {
    case string(String)
    case uint32(UInt32)
    case strings([String])
}

/// Writes GGUF bytes by hand, little endian, independent of the reader under test:
/// "GGUF", version, tensor count, key-value count, then the pairs.
func ggufBytes(version: UInt32 = 3, pairs: [(String, GGUFValue)], kvCount: UInt64? = nil) -> [UInt8] {
    var bytes: [UInt8] = Array("GGUF".utf8)
    func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { bytes += $0 } }
    func u64(_ v: UInt64) { withUnsafeBytes(of: v.littleEndian) { bytes += $0 } }
    func string(_ s: String) { u64(UInt64(s.utf8.count)); bytes += Array(s.utf8) }
    u32(version)
    if version == 1 {
        u32(0); u32(UInt32(kvCount ?? UInt64(pairs.count)))
    } else {
        u64(0); u64(kvCount ?? UInt64(pairs.count))
    }
    for (key, value) in pairs {
        string(key)
        switch value {
        case .string(let s): u32(8); string(s)
        case .uint32(let v): u32(4); u32(v)
        case .strings(let list): u32(9); u32(8); u64(UInt64(list.count)); list.forEach(string)
        }
    }
    return bytes
}

/// Writes `bytes` and pads the file with zeros to `size` bytes (sparse on APFS).
@discardableResult
func writeFile(_ url: URL, bytes: [UInt8], size: Int? = nil) throws -> URL {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(bytes).write(to: url)
    if let size, size > bytes.count {
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(size))
        try handle.close()
    }
    return url
}

/// The usual head of a llama.cpp text model.
func textModelPairs(arch: String, name: String, sizeLabel: String, fileType: UInt32) -> [(String, GGUFValue)] {
    [("general.architecture", .string(arch)),
     ("general.name", .string(name)),
     ("tokenizer.ggml.tokens", .strings(["<s>", "</s>", "hallo"])),
     ("general.size_label", .string(sizeLabel)),
     ("general.file_type", .uint32(fileType))]
}

/// One layer of a fake Ollama manifest; `hex` names the blob `sha256-<hex>`.
struct OllamaLayer {
    var mediaType: String
    var hex: String
    var size: Int

    static func model(_ hex: String, _ size: Int) -> OllamaLayer {
        OllamaLayer(mediaType: "application/vnd.ollama.image.model", hex: hex, size: size)
    }
    static func license(_ hex: String, _ size: Int) -> OllamaLayer {
        OllamaLayer(mediaType: "application/vnd.ollama.image.license", hex: hex, size: size)
    }
    static func config(_ hex: String, _ size: Int) -> OllamaLayer {
        OllamaLayer(mediaType: "application/vnd.docker.container.image.v1+json", hex: hex, size: size)
    }
}

/// A 64-character fake digest made from a short tag, like "a1" -> "a1a1a1…".
func digest(_ tag: String) -> String { String(String(repeating: tag, count: 64).prefix(64)) }

/// Writes an Ollama store the way Ollama lays it out:
/// `<store>/manifests/<registry path>/<tag>` (JSON) and `<store>/blobs/sha256-<hex>`.
/// Model layers get a GGUF head; every blob gets its stated size.
func writeOllamaModel(store: URL, path: String, config: OllamaLayer, layers: [OllamaLayer],
                      gguf: [(String, GGUFValue)] = textModelPairs(arch: "llama", name: "Test", sizeLabel: "3B", fileType: 15)) throws {
    func entry(_ layer: OllamaLayer) -> [String: Any] {
        ["mediaType": layer.mediaType, "digest": "sha256:\(layer.hex)", "size": layer.size]
    }
    let manifest: [String: Any] = [
        "schemaVersion": 2,
        "mediaType": "application/vnd.docker.distribution.manifest.v2+json",
        "config": entry(config),
        "layers": layers.map(entry),
    ]
    let url = store.appending(path: "manifests/\(path)")
    try writeFile(url, bytes: Array(try JSONSerialization.data(withJSONObject: manifest)))
    for layer in [config] + layers {
        let blob = store.appending(path: "blobs/sha256-\(layer.hex)")
        if FileManager.default.fileExists(atPath: blob.path) { continue }
        let head = layer.mediaType.hasSuffix(".model") ? ggufBytes(pairs: gguf) : Array("{}".utf8)
        try writeFile(blob, bytes: head, size: layer.size)
    }
}

/// One tensor for the safetensors test writer.
struct TensorSpec {
    var name: String
    var dtype: String
    var shape: [Int]

    init(_ name: String, _ dtype: String, _ shape: [Int]) {
        self.name = name
        self.dtype = dtype
        self.shape = shape
    }

    /// Bytes per element by dtype, from the safetensors format.
    var byteCount: Int {
        let width = ["BOOL": 1, "U8": 1, "I8": 1, "F16": 2, "BF16": 2, "I16": 2, "U16": 2,
                     "F32": 4, "I32": 4, "U32": 4, "F64": 8, "I64": 8, "U64": 8][dtype] ?? 1
        return shape.reduce(1, *) * width
    }
}

/// Writes a safetensors file by hand: 8-byte little-endian head length, the JSON head,
/// then the tensor data (sparse zeros). Tensors are laid out one after the other.
@discardableResult
func writeSafetensors(_ url: URL, tensors: [TensorSpec], metadata: [String: String]? = nil) throws -> URL {
    var head: [String: Any] = [:]
    var offset = 0
    for tensor in tensors {
        head[tensor.name] = ["dtype": tensor.dtype, "shape": tensor.shape, "data_offsets": [offset, offset + tensor.byteCount]]
        offset += tensor.byteCount
    }
    if let metadata { head["__metadata__"] = metadata }
    let json = Array(try JSONSerialization.data(withJSONObject: head, options: [.sortedKeys]))
    let bytes = UInt64(json.count).littleEndianBytesForTests + json
    return try writeFile(url, bytes: bytes, size: bytes.count + offset)
}

extension FixedWidthInteger {
    var littleEndianBytesForTests: [UInt8] { withUnsafeBytes(of: littleEndian) { Array($0) } }
}

/// A file of a Hugging Face repo: its path in the snapshot and how to write its blob.
struct HFFile {
    var path: String
    /// Name of the blob in `blobs/`, the same for the same content.
    var blob: String
    var write: (URL) throws -> Void

    static func json(_ path: String, _ object: [String: Any]) -> HFFile {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
        return HFFile(path: path, blob: "j\(UInt(bitPattern: data.hashValue))") { try data.write(to: $0) }
    }

    static func safetensors(_ path: String, blob: String, _ tensors: [TensorSpec], metadata: [String: String]? = nil) -> HFFile {
        HFFile(path: path, blob: blob) { try writeSafetensors($0, tensors: tensors, metadata: metadata) }
    }

    static func gguf(_ path: String, blob: String, pairs: [(String, GGUFValue)], size: Int) -> HFFile {
        HFFile(path: path, blob: blob) { try writeFile($0, bytes: ggufBytes(pairs: pairs), size: size) }
    }
}

/// Writes `models--org--name` the way huggingface_hub does: `blobs/<hash>` holds the data,
/// `snapshots/<commit>/<path>` is a relative link to it, `refs/main` names the commit.
@discardableResult
func writeHFRepo(hub: URL, repo: String, commit: String = "c0ffee", files: [HFFile]) throws -> URL {
    let folder = hub.appending(path: "models--" + repo.replacingOccurrences(of: "/", with: "--"))
    let blobs = folder.appending(path: "blobs")
    try FileManager.default.createDirectory(at: blobs, withIntermediateDirectories: true)
    for file in files {
        let blob = blobs.appending(path: file.blob)
        if !FileManager.default.fileExists(atPath: blob.path) { try file.write(blob) }
        let link = folder.appending(path: "snapshots/\(commit)/\(file.path)")
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        let depth = file.path.split(separator: "/").count + 1
        let target = String(repeating: "../", count: depth) + "blobs/\(file.blob)"
        try? FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: target)
    }
    try writeFile(folder.appending(path: "refs/main"), bytes: Array(commit.utf8))
    return folder
}
