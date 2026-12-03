import Foundation

/// The format of a **Modelldatei**, recognised from its first bytes, never from its name.
/// Later stories add formats (PyTorch, Core ML, ONNX, …) as new cases.
public enum FileFormat: String, CaseIterable, Sendable {
    case gguf, safetensors, llamafile
    /// S-011: Draw Things keeps its weights in SQLite files named `.ckpt` (s4nnc).
    case drawThings
    /// S-011: a Core ML model, a folder (`.mlmodelc`, `.mlpackage`), as Mochi Diffusion keeps them.
    case coreML
    /// S-012: formats recognised by their head (docs/research/dateiformate.md).
    case ggml, pytorch, onnx, tflite, keras

    /// The word the app shows.
    public var title: String {
        switch self {
        case .gguf: "GGUF"
        case .safetensors: "safetensors"
        case .llamafile: "llamafile"
        case .drawThings: "Draw Things"
        case .coreML: "Core ML"
        case .ggml: "GGML (alt)"
        case .pytorch: "PyTorch"
        case .onnx: "ONNX"
        case .tflite: "TensorFlow Lite"
        case .keras: "Keras"
        }
    }

    /// How many bytes from the start of a file `detect(prefix:)` needs.
    public static let prefixLength = 64

    /// The format of a file that starts with `prefix`, or nil for anything else.
    public static func detect(prefix: [UInt8]) -> FileFormat? {
        if GGUF.version(prefix: prefix) != nil { return .gguf }
        if Safetensors.headerLength(prefix: prefix) != nil { return .safetensors }
        // S-012: magic numbers that need nothing but the first bytes.
        if FormatHeads.isGGML(prefix: prefix) { return .ggml }
        if FormatHeads.isTFLite(prefix: prefix) { return .tflite }
        if prefix.starts(with: FormatHeads.legacyPyTorch) { return .pytorch }
        return nil
    }

    /// S-012: the smallest file „Ganzen Mac durchsuchen“ takes of this format: 1 MB for strong magic numbers,
    /// 5 MB for PyTorch and GGML, 10 MB for formats with a weak signature, where small files are often
    /// something else (docs/research/dateiformate.md, „Mindestgrößen“).
    public var wholeMacMinimum: Int64 {
        switch self {
        case .gguf, .safetensors, .llamafile, .drawThings, .tflite: 1_000_000
        case .ggml, .pytorch: 5_000_000
        case .onnx, .keras, .coreML: 10_000_000
        }
    }

    /// Reads only the first `prefixLength` bytes of the file; follows symbolic links,
    /// never opens anything but a regular file.
    /// A safetensors head must also fit in the file; an APE program is a llamafile only with
    /// GGUF weights in its zip (then the end of the file and the zip directory are read too).
    public static func detect(fileAt url: URL) -> FileFormat? {
        guard let info = ModelFile.regularFile(at: url),
              let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: prefixLength) else { return nil }
        let prefix = Array(data)
        if Llamafile.isProgram(prefix: prefix) { return Llamafile.ggufOffset(fileAt: url) != nil ? .llamafile : nil }
        // S-011: SQLite alone is any database; only one with the tensor table of Draw Things is a model.
        if DrawThings.isSQLite(prefix: prefix) { return DrawThings.isTensorStore(fileAt: url) ? .drawThings : nil }
        // S-012: archives by their entries, HDF5 by its Keras attributes, protobuf only with its name.
        if prefix.starts(with: FormatHeads.zipMagic) { return FormatHeads.zipFormat(fileAt: url, prefix: prefix) }
        // HDF5 after a user block only for the names Keras uses, so other files cost no extra read.
        let hdf5Name = ["h5", "hdf5", "keras"].contains(url.pathExtension.lowercased())
        if prefix.starts(with: FormatHeads.hdf5Magic) || hdf5Name {
            if FormatHeads.isKerasHDF5(fileAt: url) { return .keras }
            if prefix.starts(with: FormatHeads.hdf5Magic) { return nil }
        }
        if FormatHeads.isONNX(prefix: prefix, name: url.lastPathComponent) { return .onnx }
        if FormatHeads.isCoreMLModel(prefix: prefix, name: url.lastPathComponent) { return .coreML }
        let format = detect(prefix: prefix)
        if format == .safetensors, let length = Safetensors.headerLength(prefix: prefix),
           8 + length > UInt64(info.st_size) { return nil }
        return format
    }
}
