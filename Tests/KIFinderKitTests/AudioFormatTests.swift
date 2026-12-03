import Foundation
import Testing
import KIFinderKit

/// The Suchordner of one program, as paths relative to `home` where they lie below it.
private func folders(of program: Program, home: URL, _ environment: [String: String] = [:]) -> [String] {
    ModelSearch.searchFolders(home: home, environment: environment)
        .filter { $0.program == program }
        .map { $0.url.path.replacingOccurrences(of: home.path + "/", with: "~/") }
}

/// The models of one program, as „name (Art, Format)“, sorted.
private func listed(_ result: ScanResult, _ program: Program) -> [String] {
    result.models.filter { $0.program == program }.map { "\($0.name) (\($0.kind.title), \($0.format?.title ?? "-"))" }.sorted()
}

private func u32(_ values: [UInt32]) -> [UInt8] {
    values.flatMap { $0.littleEndianBytesForTests }
}

/// A whisper.cpp model file: magic „lmgg“ (0x67676d6c little endian), then eleven int32 hyperparameters
/// n_vocab, n_audio_ctx, n_audio_state, n_audio_head, n_audio_layer, n_text_ctx, n_text_state, n_text_head,
/// n_text_layer, n_mels, ftype (docs/research/dateiformate.md, whisper.cpp models/README.md).
private func whisperGGML(layers: UInt32, mels: UInt32 = 80, ftype: UInt32 = 1) -> [UInt8] {
    Array("lmgg".utf8) + u32([51_865, 1_500, 512, 8, layers, 448, 512, 8, layers, mels, ftype])
}

/// A zip archive written by hand: one stored entry per name (local header + data), the central
/// directory and its end record, as `torch.save` and Keras 3 lay them out.
private func zipBytes(_ entries: [(String, [UInt8])]) -> [UInt8] {
    func u16(_ v: Int) -> [UInt8] { UInt16(v).littleEndianBytesForTests }
    func u32(_ v: Int) -> [UInt8] { UInt32(v).littleEndianBytesForTests }
    var body: [UInt8] = []
    var central: [UInt8] = []
    for (name, data) in entries {
        let offset = body.count
        let name = Array(name.utf8)
        body += u32(0x0403_4b50) + u16(20) + u16(0) + u16(0) + u16(0) + u16(0) + u32(0) + u32(data.count) + u32(data.count)
            + u16(name.count) + u16(0) + name + data
        central += u32(0x0201_4b50) + u16(20) + u16(20) + u16(0) + u16(0) + u16(0) + u16(0) + u32(0) + u32(data.count)
            + u32(data.count) + u16(name.count) + u16(0) + u16(0) + u16(0) + u16(0) + u32(0) + u32(offset) + name
    }
    let end = u32(0x0605_4b50) + u16(0) + u16(0) + u16(entries.count) + u16(entries.count) + u32(central.count) + u32(body.count) + u16(0)
    return body + central + end
}

/// A pickle that would run `touch <marker>` if anyone unpickled it.
private func evilPickle(marker: URL) -> [UInt8] {
    Array("cos\nsystem\n(S'touch \(marker.path)'\ntR.".utf8)
}

@Test("S-012 Altes ggml-Format und PyTorch-ZIP werden am Dateianfang erkannt; Pickle wird nie ausgeführt")
func ggmlAndPyTorchAreRecognisedWithoutUnpickling() throws {
    let home = try makeTempFolder("audio-formats")
    let marker = home.appending(path: "UNPICKLED")
    defer { try? FileManager.default.removeItem(at: home) }
    // MacWhisper and whisper.cpp keep ggml-*.bin files.
    try writeFile(home.appending(path: "Library/Application Support/MacWhisper/Models/ggml-base.bin"), bytes: whisperGGML(layers: 6), size: 147_000)
    try writeFile(home.appending(path: "whisper.cpp/models/ggml-large-v3-q5_0.bin"),
                  bytes: whisperGGML(layers: 32, mels: 128, ftype: 1_008), size: 108_000)
    // openai-whisper: torch.save zip files; and an old one as a bare pickle.
    try writeFile(home.appending(path: ".cache/whisper/large-v3-turbo.pt"),
                  bytes: zipBytes([("large-v3-turbo/data.pkl", evilPickle(marker: marker)), ("large-v3-turbo/version", Array("3\n".utf8)),
                                   ("large-v3-turbo/data/0", [UInt8](repeating: 0, count: 64))]))
    try writeFile(home.appending(path: ".cache/whisper/tiny.pt"),
                  bytes: [0x80, 0x02, 0x8A, 0x0A, 0x6C, 0xFC, 0x9C, 0x46, 0xF9, 0x20, 0x6A, 0xA8, 0x50, 0x19] + evilPickle(marker: marker), size: 75_000)
    // A zip that is no PyTorch file, and a .bin that is no model, are nothing.
    try writeFile(home.appending(path: ".cache/whisper/notizen.pt"), bytes: zipBytes([("notizen/text.txt", Array("hallo".utf8))]))
    try writeFile(home.appending(path: "whisper.cpp/models/firmware.bin"), bytes: [UInt8](repeating: 7, count: 64), size: 50_000)

    let result = ModelSearch.run(home: home, environment: [:])

    #expect(listed(result, .macWhisper) == ["ggml-base (Audio, GGML (alt))"])
    #expect(listed(result, .whisperCpp) == ["ggml-large-v3-q5_0 (Audio, GGML (alt))"])
    #expect(listed(result, .openAIWhisper) == ["large-v3-turbo (Audio, PyTorch)", "tiny (Audio, PyTorch)"])
    let base = result.models.first { $0.name == "ggml-base" }
    #expect(base?.parameterLabel == "74M" && base?.quantization == "F16")
    #expect(result.models.first { $0.name == "ggml-large-v3-q5_0" }?.quantization == "Q5_0")
    #expect(!FileManager.default.fileExists(atPath: marker.path), "the pickle must never run")
}

@Test("S-012 ONNX, TensorFlow Lite, Keras und Core ML werden am Kopf erkannt, nicht am Namen")
func formatsAreRecognisedByTheirHead() throws {
    let folder = try makeTempFolder("formats")
    defer { try? FileManager.default.removeItem(at: folder) }
    let onnx: [UInt8] = [0x08, 0x08, 0x12, 0x07] + Array("pytorch".utf8)
    let file = { (name: String, bytes: [UInt8]) in try writeFile(folder.appending(path: name), bytes: bytes, size: 4_096) }
    #expect(FileFormat.detect(fileAt: try file("yolo.onnx", onnx)) == .onnx)
    // Protobuf has no magic: without .onnx or .mlmodel the same bytes are nothing.
    #expect(FileFormat.detect(fileAt: try file("yolo.bin", onnx)) == nil)
    #expect(FileFormat.detect(fileAt: try file("Classifier.mlmodel", [0x08, 0x04, 0x12, 0x10])) == .coreML)
    #expect(FileFormat.detect(fileAt: try file("detect", [0x1C, 0, 0, 0] + Array("TFL3".utf8))) == .tflite)
    let hdf5: [UInt8] = [0x89, 0x48, 0x44, 0x46, 0x0D, 0x0A, 0x1A, 0x0A]
    #expect(FileFormat.detect(fileAt: try file("model.h5", hdf5 + [UInt8](repeating: 0, count: 200) + Array("keras_version".utf8))) == .keras)
    // HDF5 without Keras attributes is measurement data.
    #expect(FileFormat.detect(fileAt: try file("messung.h5", hdf5 + [UInt8](repeating: 0, count: 200))) == nil)
    #expect(FileFormat.detect(fileAt: try file("model.keras", zipBytes([("metadata.json", Array("{}".utf8)), ("config.json", Array("{}".utf8)),
                                                                         ("model.weights.h5", hdf5)]))) == .keras)
}

@Test("S-012 Whisper-Programme liefern ihre Suchordner")
func whisperProgramsHaveTheirFolders() throws {
    let home = URL(fileURLWithPath: "/tmp/KIFinder-unit-whisper-folders", isDirectory: true)
    #expect(folders(of: .whisperCpp, home: home) == ["~/whisper.cpp/models"])
    #expect(folders(of: .openAIWhisper, home: home) == ["~/.cache/whisper"])
    #expect(folders(of: .openAIWhisper, home: home, ["XDG_CACHE_HOME": "/tmp/cache"]) == ["/tmp/cache/whisper"])
    #expect(folders(of: .macWhisper, home: home) == [
        "~/Library/Application Support/MacWhisper/Models",
        "~/Library/Containers/com.goodsnooze.MacWhisper/Data/Library/Application Support/MacWhisper/Models",
    ])
    #expect(folders(of: .superwhisper, home: home) == ["~/Library/Application Support/superwhisper"])
}

@Test("S-012 Ein WhisperKit-Ordner aus Core-ML-Paketen ist ein Audio-Modell; der Core-ML-Encoder neben ggml bleibt ein eigenes")
func coreMLPackagesAreModels() throws {
    let home = try makeTempFolder("coreml-audio")
    defer { try? FileManager.default.removeItem(at: home) }
    let kit = home.appending(path: "Library/Application Support/MacWhisper/Models/whisperkit/openai_whisper-large-v3-turbo")
    for (part, size) in [("AudioEncoder", 6_000), ("TextDecoder", 3_000), ("MelSpectrogram", 100)] {
        try writeFile(kit.appending(path: "\(part).mlmodelc/weights/weight.bin"), bytes: [0], size: size)
    }
    let models = home.appending(path: "whisper.cpp/models")
    try writeFile(models.appending(path: "ggml-base.en.bin"), bytes: whisperGGML(layers: 6), size: 1_000)
    try writeFile(models.appending(path: "ggml-base.en-encoder.mlmodelc/weights/weight.bin"), bytes: [0], size: 2_000)

    let result = ModelSearch.run(home: home, environment: [:])

    #expect(listed(result, .macWhisper) == ["openai_whisper-large-v3-turbo (Audio, Core ML)"])
    #expect(result.models.first { $0.program == .macWhisper }?.size == 9_100)
    #expect(listed(result, .whisperCpp) == ["ggml-base.en (Audio, GGML (alt))", "ggml-base.en-encoder (Audio, Core ML)"])
}

/// Apple Intelligence below a stand-in system root in /tmp, as macOS keeps it in /System/Library/AssetsV2.
private func writeAppleIntelligence(_ system: URL) throws -> URL {
    let assets = system.appending(path: "System/Library/AssetsV2")
    try writeFile(assets.appending(path: "com_apple_MobileAsset_UAF_FM_GenerativeModels/purpose_auto/1a2b.asset/AssetData/model.bin"),
                  bytes: [0], size: 30_000)
    try writeFile(assets.appending(path: "com_apple_MobileAsset_UAF_FM_Visual/purpose_auto/3c4d.asset/AssetData/vision.bin"),
                  bytes: [0], size: 5_000)
    // Other system assets are no part of it.
    try writeFile(assets.appending(path: "com_apple_MobileAsset_Font8/x.asset/AssetData/font.ttf"), bytes: [0], size: 9_000)
    return assets
}

@Test("S-012 Apple Intelligence steht mit seiner Größe da; ohne lesbaren Ordner „Größe unbekannt“; ohne Ordner kein Eintrag")
func appleIntelligenceIsListedForInformation() throws {
    let home = try makeTempFolder("ai-home"), system = try makeTempFolder("ai-system")
    defer {
        chmod(system.appending(path: "System/Library/AssetsV2/com_apple_MobileAsset_UAF_FM_Visual").path, 0o755)
        try? FileManager.default.removeItem(at: home)
        try? FileManager.default.removeItem(at: system)
    }
    #expect(ModelSearch.run(home: home, environment: [:], system: system).models.isEmpty)
    let assets = try writeAppleIntelligence(system)

    let ai = try #require(ModelSearch.run(home: home, environment: [:], system: system).models.first)
    #expect(ai.name == "Apple Intelligence" && ai.program == .appleIntelligence && ai.isSystem)
    #expect(ai.isSizeKnown && ai.size == 35_000)
    #expect(ModelDetails(model: ai, in: ScanResult(models: [ai])).value("Größe") == "35 kB")

    chmod(assets.appending(path: "com_apple_MobileAsset_UAF_FM_Visual").path, 0)
    let locked = try #require(ModelSearch.run(home: home, environment: [:], system: system).models.first)
    #expect(!locked.isSizeKnown)
    #expect(ModelDetails(model: locked, in: ScanResult(models: [locked])).value("Größe") == "unbekannt")
    #expect(ModelList.sizeText(locked) == "unbekannt")
}

@Test("S-012 Apple Intelligence ist nie für den Papierkorb planbar")
func appleIntelligenceIsNeverTrashable() throws {
    let home = try makeTempFolder("ai-trash-home"), system = try makeTempFolder("ai-trash-system")
    defer {
        try? FileManager.default.removeItem(at: home)
        try? FileManager.default.removeItem(at: system)
    }
    _ = try writeAppleIntelligence(system)
    try writeFile(home.appending(path: ".cache/whisper/base.pt"), bytes: zipBytes([("base/data.pkl", [0x80, 0x02, 0x2E])]))
    let result = ModelSearch.run(home: home, environment: [:], system: system)
    let ai = try #require(result.models.first { $0.program == .appleIntelligence })
    let whisper = try #require(result.models.first { $0.program == .openAIWhisper })

    #expect(TrashPlan(model: ai, in: result) == nil)
    #expect(TrashPlan.refusal(for: ai) == "macOS erlaubt nicht, Apple Intelligence in den Papierkorb zu legen")
    #expect(TrashPlan(model: whisper, in: result) != nil && TrashPlan.refusal(for: whisper) == nil)
    #expect(ModelDetails(model: ai, in: result).trashNote == "Gehört zu macOS. macOS erlaubt nicht, es in den Papierkorb zu legen.")
}

@Test("S-012 Ganzen Mac durchsuchen findet Core ML, ONNX und PyTorch am Kopf, aber nicht in App-Paketen und nicht zu kleine")
func wholeMacFindsTheNewFormats() throws {
    let root = try makeTempFolder("wholemac-formats")
    defer { try? FileManager.default.removeItem(at: root) }
    let tenMB = 10_500_000
    try writeFile(root.appending(path: "Projekte/yolo/yolov8n.onnx"), bytes: [0x08, 0x08, 0x12, 0x07] + Array("pytorch".utf8), size: tenMB)
    try writeFile(root.appending(path: "Projekte/klein/tiny.onnx"), bytes: [0x08, 0x08, 0x12, 0x07] + Array("pytorch".utf8), size: 2_000_000)
    try writeFile(root.appending(path: "Projekte/torch/model.pth"), bytes: zipBytes([("model/data.pkl", [0x80, 0x02, 0x2E])]), size: 6_000_000)
    try writeFile(root.appending(path: "Projekte/coreml/Resnet50.mlpackage/Data/com.apple.CoreML/weights/weight.bin"), bytes: [0], size: tenMB)
    try writeFile(root.appending(path: "Projekte/coreml/Resnet50.mlpackage/Manifest.json"), bytes: Array("{}".utf8))
    // Core ML inside an app belongs to the app.
    try writeFile(root.appending(path: "Programme/Fotos.app/Contents/Resources/Faces.mlmodelc/weights/weight.bin"), bytes: [0], size: tenMB)

    let finds = Set(WholeMacSearch.walk(roots: [root]).finds.map(\.lastPathComponent))

    #expect(finds == ["yolov8n.onnx", "model.pth", "Resnet50.mlpackage"])
}

@Test("S-012 Im Inspektor heißen die Dateien eines Ordner-Modells nach ihrem Weg darin, nicht nur „weight.bin“")
func folderModelFilesShowTheirPath() throws {
    let home = try makeTempFolder("coreml-files")
    defer { try? FileManager.default.removeItem(at: home) }
    let kit = home.appending(path: "Library/Application Support/MacWhisper/Models/openai_whisper-base")
    try writeFile(kit.appending(path: "AudioEncoder.mlmodelc/weights/weight.bin"), bytes: [0], size: 2_000)
    try writeFile(kit.appending(path: "TextDecoder.mlmodelc/weights/weight.bin"), bytes: [0], size: 1_000)
    let result = ModelSearch.run(home: home, environment: [:])
    let model = try #require(result.models.first)
    #expect(ModelDetails(model: model, in: result).files.map(\.name)
            == ["AudioEncoder.mlmodelc/weights/weight.bin", "TextDecoder.mlmodelc/weights/weight.bin"])
}

@Test("S-012 Ein ZIP64-Verzeichnis mit unsinnigem Versatz bricht nichts ab, es ist einfach kein Modell")
func hostileZip64IsNoModel() throws {
    let folder = try makeTempFolder("zip64")
    defer { try? FileManager.default.removeItem(at: folder) }
    func u16(_ v: Int) -> [UInt8] { UInt16(v).littleEndianBytesForTests }
    func u32(_ v: UInt32) -> [UInt8] { v.littleEndianBytesForTests }
    func u64(_ v: UInt64) -> [UInt8] { v.littleEndianBytesForTests }
    // A first entry that is no pickle, then a ZIP64 end record whose directory offset is near 2^64.
    let local = u32(0x0403_4b50) + [UInt8](repeating: 0, count: 22) + u16(4) + u16(0) + Array("a.tx".utf8)
    let zip64End = u32(0x0606_4b50) + u64(44) + u16(45) + u16(45) + u32(0) + u32(0) + u64(1) + u64(1) + u64(46) + u64(UInt64.max - 10)
    let locator = u32(0x0706_4b50) + u32(0) + u64(UInt64(local.count)) + u32(1)
    let end = u32(0x0605_4b50) + u16(0) + u16(0) + u16(0xFFFF) + u16(0xFFFF) + u32(0xFFFF_FFFF) + u32(0xFFFF_FFFF) + u16(0)
    let file = try writeFile(folder.appending(path: "kaputt.pt"), bytes: local + zip64End + locator + end)
    #expect(FileFormat.detect(fileAt: file) == nil)
}

@Test("S-012 large-v3-turbo hat 32 Audio-, aber nur 4 Text-Schichten: Modellgröße 809M, nicht 1.55B")
func whisperTurboIsSmallerThanLarge() throws {
    let home = try makeTempFolder("whisper-turbo")
    defer { try? FileManager.default.removeItem(at: home) }
    var head = Array("lmgg".utf8)
    head += u32([51_866, 1_500, 1_280, 20, 32, 448, 1_280, 20, 4, 128, 1])
    try writeFile(home.appending(path: "whisper.cpp/models/ggml-large-v3-turbo.bin"), bytes: head, size: 9_000)
    try writeFile(home.appending(path: "whisper.cpp/models/ggml-large-v3.bin"), bytes: whisperGGML(layers: 32, mels: 128), size: 9_000)
    let models = ModelSearch.run(home: home, environment: [:]).models
    #expect(models.first { $0.name == "ggml-large-v3-turbo" }?.parameterLabel == "809M")
    #expect(models.first { $0.name == "ggml-large-v3" }?.parameterLabel == "1.55B")
}

@Test("S-012 Was unter /System liegt, ist nie für den Papierkorb planbar, auch über einen eigenen Ordner")
func systemFilesAreNeverTrashable() {
    let url = URL(fileURLWithPath: "/System/Library/AssetsV2/com_apple_MobileAsset_UAF_FM_Visual/x/vision.bin")
    let file = ModelFile(url: url, size: 1_000, id: FileID(device: 1, inode: 2))
    let model = Model(id: url.path, name: "vision", program: .other, files: [file], location: url, info: ModelFileInfo(format: .gguf))
    #expect(TrashPlan(model: model, in: ScanResult(models: [model])) == nil)
    #expect(TrashPlan.refusal(for: model) == "macOS erlaubt nicht, vision in den Papierkorb zu legen")
}
