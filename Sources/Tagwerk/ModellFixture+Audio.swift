import Foundation
import KIFinderKit

/// S-012: the speech programs, Apple Intelligence and loose files in the other formats, for test runs
/// (docs/research/anbieter-und-speicherorte.md, 1b and 1d; heads from docs/research/dateiformate.md).
/// Large files are sparse.
extension ModellFixture {
    /// What the self-test expects per program, written by hand: „Name (Art, Format)“, sorted.
    static let audioModels: [(program: Program, models: [String])] = [
        (.whisperCpp, ["ggml-base.en (Audio, GGML (alt))", "ggml-base.en-encoder (Audio, Core ML)",
                       "ggml-large-v3-turbo-q5_0 (Audio, GGML (alt))"]),
        (.openAIWhisper, ["base (Audio, PyTorch)", "large-v3-turbo (Audio, PyTorch)"]),
        (.macWhisper, ["ggml-medium (Audio, GGML (alt))", "ggml-small (Audio, GGML (alt))",
                       "openai_whisper-large-v3-v20240930_turbo (Audio, Core ML)"]),
        (.superwhisper, ["ggml-small.en (Audio, GGML (alt))"]),
        (.appleIntelligence, ["Apple Intelligence (Text, -)"]),
    ]
    /// Apple Intelligence: the sizes below added up by hand („4,3 GB“).
    static let appleIntelligenceSize: Int64 = 4_304_000_000
    /// The model of MacWhisper from the App Store, in its container.
    static let macWhisperStoreModel = "ggml-small"
    /// S-012 Ganzen Mac durchsuchen: one new folder with five models in five formats; the Core ML model inside an app stays out.
    static let formatsFolder = "Projekte/Formate"
    static let formatModels = ["Resnet50 (Unbekannt, Core ML)", "detector (Unbekannt, PyTorch)", "mnist_cnn (Unbekannt, Keras)",
                               "mobilenet_v2 (Unbekannt, TensorFlow Lite)", "yolov8n (Unbekannt, ONNX)"]

    static func seedAudio(home: URL) {
        guard ModelleTestModus.isOn, SearchHome.isInTmp(home) else { return }
        let whisperCpp = home.appending(path: "whisper.cpp/models")
        save(whisperCpp.appending(path: "ggml-large-v3-turbo-q5_0.bin"), whisperHead(layers: 32, textLayers: 4, mels: 128, ftype: 1_008),
             size: 574_041_195)
        save(whisperCpp.appending(path: "ggml-base.en.bin"), whisperHead(layers: 6, mels: 80, ftype: 1), size: 147_964_211)
        coreML(whisperCpp.appending(path: "ggml-base.en-encoder.mlmodelc"), 37_800_000)

        let cache = home.appending(path: ".cache/whisper")
        torch(cache.appending(path: "large-v3-turbo.pt"), archive: "large-v3-turbo", size: 1_617_000_000)
        torch(cache.appending(path: "base.pt"), archive: "base", size: 145_000_000)

        let macWhisper = home.appending(path: "Library/Application Support/MacWhisper/Models")
        save(macWhisper.appending(path: "ggml-medium.bin"), whisperHead(layers: 24, mels: 80, ftype: 1), size: 1_533_763_059)
        let kit = macWhisper.appending(path: "whisperkit/openai_whisper-large-v3-v20240930_turbo")
        for (part, size) in [("AudioEncoder", 1_270_000_000), ("TextDecoder", 290_000_000), ("MelSpectrogram", 380_000)] {
            coreML(kit.appending(path: "\(part).mlmodelc"), size)
        }
        save(home.appending(path: "Library/Containers/com.goodsnooze.MacWhisper/Data/Library/Application Support/MacWhisper/Models/ggml-small.bin"),
             whisperHead(layers: 12, mels: 80, ftype: 1), size: 487_601_967)
        save(home.appending(path: "Library/Application Support/superwhisper/ggml-small.en.bin"),
             whisperHead(layers: 12, mels: 80, ftype: 1), size: 487_614_201)
    }

    /// Apple Intelligence below the stand-in system root in /tmp (never /System), laid out as macOS keeps it.
    static func seedAppleIntelligence(systemRoot: URL) {
        guard ModelleTestModus.isOn, SearchHome.isInTmp(systemRoot) else { return }
        let assets = systemRoot.appending(path: "System/Library/AssetsV2")
        let generative = assets.appending(path: "com_apple_MobileAsset_UAF_FM_GenerativeModels/purpose_auto/8f2a6c41.asset/AssetData")
        save(generative.appending(path: "model.bin"), Data([0]), size: 3_180_000_000)
        save(generative.appending(path: "Info.plist"), Data("<plist/>".utf8), size: 1_000_000)
        save(assets.appending(path: "com_apple_MobileAsset_UAF_FM_Visual/purpose_auto/1b7d.asset/AssetData/vision.bin"), Data([0]),
             size: 1_119_000_000)
        save(assets.appending(path: "com_apple_MobileAsset_UAF_FM_Overrides/purpose_auto/77c0.asset/AssetData/overrides.bin"), Data([0]),
             size: 4_000_000)
        // Another system asset: no part of Apple Intelligence.
        save(assets.appending(path: "com_apple_MobileAsset_Font8/3e1f.asset/AssetData/font.ttc"), Data([0]), size: 25_000_000)
    }

    /// The part of Apple Intelligence that is made unreadable for the „Größe unbekannt“ check.
    static func appleIntelligenceVisual(systemRoot: URL) -> URL {
        systemRoot.appending(path: "System/Library/AssetsV2/com_apple_MobileAsset_UAF_FM_Visual")
    }

    /// S-012: loose files in five formats outside every Suchordner, for Ganzen Mac durchsuchen, and a Core ML
    /// model inside an app, which belongs to the app.
    static func seedFormats(home: URL) {
        guard ModelleTestModus.isOn, SearchHome.isInTmp(home) else { return }
        let folder = home.appending(path: formatsFolder)
        save(folder.appending(path: "yolov8n.onnx"), Data([0x08, 0x08, 0x12, 0x07] + Array("pytorch".utf8)), size: 12_200_000)
        save(folder.appending(path: "mobilenet_v2.tflite"), Data([0x1C, 0, 0, 0] + Array("TFL3".utf8)), size: 13_300_000)
        save(folder.appending(path: "mnist_cnn.h5"), Data([0x89, 0x48, 0x44, 0x46, 0x0D, 0x0A, 0x1A, 0x0A] + [UInt8](repeating: 0, count: 96)
                                                          + Array("keras_version".utf8)), size: 12_000_000)
        torch(folder.appending(path: "detector.pth"), archive: "detector", size: 6_400_000)
        let package = folder.appending(path: "Resnet50.mlpackage")
        save(package.appending(path: "Manifest.json"), Data(#"{"fileFormatVersion": "1.0.0"}"#.utf8), size: nil)
        save(package.appending(path: "Data/com.apple.CoreML/model.mlmodel"), Data([0x08, 0x07, 0x12, 0x00]), size: 60_000)
        save(package.appending(path: "Data/com.apple.CoreML/weights/weight.bin"), Data([0]), size: 102_000_000)
        coreML(home.appending(path: "Programme/Fotos.app/Contents/Resources/Faces.mlmodelc"), 30_000_000)
    }

    /// A whisper.cpp model head: „lmgg“ and eleven int32 hyperparameters (whisper.cpp models/README.md).
    private static func whisperHead(layers: UInt32, textLayers: UInt32? = nil, mels: UInt32, ftype: UInt32) -> Data {
        var data = Data("lmgg".utf8)
        for value: UInt32 in [51_865, 1_500, 1_280, 20, layers, 448, 1_280, 20, textLayers ?? layers, mels, ftype] {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }

    /// A `torch.save` archive: `<archive>/data.pkl` first, then one stored tensor entry that fills the file
    /// (sparse), then the central directory and its end, as a zip has them. The pickle is a stub: nothing
    /// ever unpickles it.
    static func torch(_ url: URL, archive: String, size: Int) {
        let pickle: [UInt8] = [0x80, 0x02, 0x7D, 0x71, 0x00, 0x2E]   // protocol 2, an empty dict
        let names = ["\(archive)/data.pkl", "\(archive)/data/0"]
        var head = Data()
        func u16(_ v: Int) -> [UInt8] { withUnsafeBytes(of: UInt16(v).littleEndian) { Array($0) } }
        func u32(_ v: Int) -> [UInt8] { withUnsafeBytes(of: UInt32(v).littleEndian) { Array($0) } }
        func local(_ name: String, _ length: Int) -> [UInt8] {
            u32(0x0403_4b50) + u16(20) + u16(0) + u16(0) + u16(0) + u16(0) + u32(0) + u32(length) + u32(length)
                + u16(name.utf8.count) + u16(0) + Array(name.utf8)
        }
        head.append(contentsOf: local(names[0], pickle.count) + pickle)
        let second = head.count
        let directoryLength = names.reduce(0) { $0 + 46 + $1.utf8.count }
        let tensor = size - head.count - local(names[1], 0).count - directoryLength - 22
        head.append(contentsOf: local(names[1], tensor))
        let directoryOffset = head.count + tensor
        var tail = Data()
        for (name, offset, length) in [(names[0], 0, pickle.count), (names[1], second, tensor)] {
            tail.append(contentsOf: u32(0x0201_4b50) + u16(20) + u16(20) + u16(0) + u16(0) + u16(0) + u16(0) + u32(0) + u32(length)
                        + u32(length) + u16(name.utf8.count) + u16(0) + u16(0) + u16(0) + u16(0) + u32(0) + u32(offset) + Array(name.utf8))
        }
        tail.append(contentsOf: u32(0x0605_4b50) + u16(0) + u16(0) + u16(2) + u16(2) + u32(tail.count) + u32(directoryOffset) + u16(0))
        save(url, head, size: directoryOffset)
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: tail)
        try? handle.close()
    }
}
