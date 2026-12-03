import Foundation
import KIFinderKit

/// Schein-Modelle für Prüfläufe (aus KIFinder), geschrieben ins Suchheim in /tmp („<APP_STORE>-modelle-home“).
///   APP_FIXTURE=none     nichts (so beginnt der Selbsttest; er schreibt die Ordner selbst, Geschichte für Geschichte)
///   APP_FIXTURE=ollama   nur der Ollama-Speicher
///   sonst                jeder Speicher unten: damit beginnen Bilder, Klickprobe und ein Start mit APP_STORE
/// Große Dateien sind „sparse“: sie belegen fast nichts, haben aber die Größe, die das Programm hätte.
/// Ohne Laden (LM Studio über Hugging Face, Ollama-Bibliothek): das kommt mit Version 6.
enum ModellFixture {
    /// Sizes the self-test expects; written by hand, not computed by the search.
    static let llamaSize: Int64 = 42_499_999_232      // "42,5 GB"
    static let qwenSize: Int64 = 20_199_998_976       // "20,2 GB"
    /// Both models list the same params blob (8 192 bytes); it counts once.
    static let occupied: Int64 = 62_699_990_016      // "62,7 GB"

    /// S-003: the three parts of Qwen3 235B in LM Studio, together "142,6 GB".
    static let qwenPartSizes = [49_950_000_000, 49_950_000_000, 42_700_000_000]
    static let qwenPartsTotal: Int64 = 142_600_000_000
    /// S-003: models per program in `seedPrograms`, in search order.
    static let programCounts: [(program: Program, count: Int)] = [
        (.lmStudio, 4), (.llamaCpp, 1), (.gpt4All, 1), (.jan, 1), (.anythingLLM, 1), (.localAI, 1),
    ]

    /// Füllt das Suchheim vor der ersten Suche. Nur in einem Prüflauf und nur unter /tmp, also nie in den Ordnern der Person.
    static func seedIfRequested(home: URL) {
        guard ModelleTestModus.isOn, !SelfTest.requested else { return }
        switch ProcessInfo.processInfo.environment["APP_FIXTURE"] {
        case "none":
            break
        case "ollama":
            seedOllama(home: home)
        default:
            seedOllama(home: home)
            seedPrograms(home: home)
            seedHuggingFace(home: home)
            seedImagePrograms(home: home)
            seedAudio(home: home)
            seedAppleIntelligence(systemRoot: ModelleTestModus.systemRoot)
            seedTools(home: home)
            seedLlamafile(home: home)
            seedOwnFolder(home: home)
            seedWholeMac(home: home)
            spreadDates(home: home)
        }
    }

    /// S-006: gives every file its own date in the year before 28.11.2026, 11:00, the same in every run
    /// (from its path below `home`), so „Geändert“ differs from model to model.
    static func spreadDates(home: URL) {
        guard ModelleTestModus.isOn, SearchHome.isInTmp(home),
              let walk = FileManager.default.enumerator(at: home, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        else { return }
        let base = Date(timeIntervalSince1970: 1_795_860_000)   // 28.11.2026, 11:00 MEZ
        for case let url as URL in walk {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values?.isRegularFile == true, values?.isSymbolicLink != true else { continue }
            let relative = url.path.dropFirst(home.path.count)
            let hash = relative.utf8.reduce(UInt32(7)) { $0 &* 31 &+ UInt32($1) }
            let date = base.addingTimeInterval(-Double(hash % 365) * 86_400 - Double(hash % 600) * 60)
            try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        }
    }

    /// S-008: a folder of the person's own that no program knows, with one GGUF model. It is
    /// searched only once Settings › Ordner adds it (then under „Sonstige“).
    @discardableResult
    static func seedOwnFolder(home: URL) -> URL {
        let folder = home.appending(path: "Eigene Modelle", directoryHint: .isDirectory)
        guard ModelleTestModus.isOn, SearchHome.isInTmp(home) else { return folder }
        file(folder.appending(path: "mein-modell.Q4_K_M.gguf"), .text("llama", "Mein Modell", "1B"), 700_000_000)
        return folder
    }

    /// S-009: model files outside every Suchordner, for Ganzen Mac durchsuchen. Three new models in
    /// three new folders: a GGUF named .bin in a hidden folder, a GGUF in two parts on a stand-in
    /// external disk, an MLX folder (config.json + safetensors). Never found: a zip, a GGUF below
    /// the minimum size, one in the Papierkorb, one inside an app, one in a folder without access.
    static let wholeMacModels = ["Phi 3 Mini", "Mistral Nemo Instruct", "Qwen2.5-0.5B-Instruct-4bit"]
    static let wholeMacFolders = ["Projekte/alt/.versteckt", "Externe Platte/KI",
                                  "Externe Platte/Modelle/mlx-community/Qwen2.5-0.5B-Instruct-4bit"]
    /// The folder the walk cannot open; the tools give it access back before they delete the home.
    static let lockedFolder = "Gesperrt"

    static func seedWholeMac(home: URL) {
        guard ModelleTestModus.isOn, SearchHome.isInTmp(home) else { return }
        file(home.appending(path: "Projekte/alt/.versteckt/phi-3-mini-4k-instruct.Q4_K_M.bin"),
             .text("phi3", "Phi 3 Mini", "3.8B", context: 4_096), 2_390_000_000)
        let disk = home.appending(path: "Externe Platte/KI")
        file(disk.appending(path: "Mistral-Nemo-Instruct-Q4_K_M-00001-of-00002.gguf"), .text("llama", "Mistral Nemo Instruct", "12B"), 3_700_000_000)
        file(disk.appending(path: "Mistral-Nemo-Instruct-Q4_K_M-00002-of-00002.gguf"), Head(keys: [], fileType: nil), 3_400_000_000)
        let mlx = home.appending(path: "Externe Platte/Modelle/mlx-community/Qwen2.5-0.5B-Instruct-4bit")
        plain(mlx.appending(path: "config.json"),
              #"{"model_type": "qwen2", "architectures": ["Qwen2ForCausalLM"], "quantization": {"group_size": 64, "bits": 4}}"#)
        let tensors = #"{"__metadata__":{"format":"mlx"},"model.embed_tokens.weight":{"dtype":"U32","shape":[10000,7000],"data_offsets":[0,280000000]}}"#
        var weights = Data()
        withUnsafeBytes(of: UInt64(tensors.utf8.count).littleEndian) { weights.append(contentsOf: $0) }
        weights.append(Data(tensors.utf8))
        save(mlx.appending(path: "model.safetensors"), weights, size: weights.count + 280_000_000)

        save(home.appending(path: "Projekte/Archiv/fotos-2024.zip"), Data("PK\u{3}\u{4}".utf8), size: 48_000_000)
        file(home.appending(path: "Projekte/notizen/vokabular.gguf"), Head(keys: [("general.architecture", "llama")], fileType: nil), 300_000)
        file(home.appending(path: ".Trash/altes-modell.gguf"), .text("llama", "Im Papierkorb", "1B"), 900_000_000)
        file(home.appending(path: "Programme/Werkzeug.app/Contents/Resources/eingebaut.gguf"), .text("llama", "Eingebaut", "1B"), 50_000_000)
        let locked = home.appending(path: lockedFolder)
        file(locked.appending(path: "geheim.gguf"), .text("llama", "Geheim", "1B"), 600_000_000)
        chmod(locked.path, 0)
    }

    /// S-010: the access is missing. Below the access home in /tmp (never the test home, which Ganzen
    /// Mac durchsuchen walks): every probe of `DiskAccess` locked, as macOS refuses them without the
    /// access, and the containers of every known protected place. The tools give the probes their
    /// rights back before they delete the folder.
    static func seedMissingAccess(accessHome: URL) {
        guard ModelleTestModus.isOn, SearchHome.isInTmp(accessHome) else { return }
        for place in DiskAccess.protectedPlaces {
            try? FileManager.default.createDirectory(at: accessHome.appending(path: place.path), withIntermediateDirectories: true)
        }
        for path in DiskAccess.probes {
            let probe = accessHome.appending(path: path)
            try? FileManager.default.createDirectory(at: probe, withIntermediateDirectories: true)
            chmod(probe.path, 0)
        }
    }

    /// S-010: the person allowed the access: the probes open.
    static func grantAccess(accessHome: URL) {
        guard ModelleTestModus.isOn, SearchHome.isInTmp(accessHome) else { return }
        for path in DiskAccess.probes { chmod(accessHome.appending(path: path).path, 0o755) }
    }

    /// `~/.ollama/models` with llama3.3:70b and qwen3:32b, as `ollama pull` leaves them.
    static func seedOllama(home: URL) {
        guard ModelleTestModus.isOn, SearchHome.isInTmp(home) else { return }
        let store = home.appending(path: ".ollama/models")
        let params = blob("ab", 8_192)
        write(store: store, name: "llama3.3/70b", layers: [
            blob("11", 42_499_989_504, model: .text("llama", "Llama 3.3 70B Instruct", "70B", context: 131_072)),
            blob("12", 1_024, type: "template"), params, blob("13", 512, type: "config"),
        ])
        write(store: store, name: "qwen3/32b", layers: [
            blob("21", 20_199_989_248, model: .text("qwen3", "Qwen3 32B", "32B", context: 40_960)),
            blob("22", 1_024, type: "template"), params, blob("23", 512, type: "config"),
        ])
    }

    /// S-003: the GGUF programs, laid out as each program leaves its downloads
    /// (docs/research/anbieter-und-speicherorte.md). LM Studio uses both of its folders.
    static func seedPrograms(home: URL) {
        guard ModelleTestModus.isOn, SearchHome.isInTmp(home) else { return }
        let lmStudio = home.appending(path: ".lmstudio/models")
        let gemma = lmStudio.appending(path: "lmstudio-community/gemma-3-12b-it-GGUF")
        file(gemma.appending(path: "gemma-3-12b-it-Q4_K_M.gguf"), .text("gemma3", "Gemma 3 12B It", "12B", context: 131_072), 7_300_000_000)
        file(gemma.appending(path: "mmproj-model-f16.gguf"),
             Head(keys: [("general.architecture", "clip"), ("general.type", "mmproj"), ("general.name", "Gemma 3 12B It")],
                  fileType: 1), 854_000_000)
        let qwen = lmStudio.appending(path: "unsloth/Qwen3-235B-A22B-GGUF/Q4_K_M")
        for (index, size) in qwenPartSizes.enumerated() {
            let part = String(format: "Qwen3-235B-A22B-Q4_K_M-%05d-of-00003.gguf", index + 1)
            // Only the first part carries the whole head; the others say which part they are.
            let head = index == 0 ? Head.text("qwen3moe", "Qwen3 235B A22B", "235B") : Head(keys: [], fileType: nil)
            file(qwen.appending(path: part), head, size)
        }
        file(home.appending(path: ".cache/lm-studio/models/TheBloke/Mistral-7B-Instruct-v0.2-GGUF/mistral-7b-instruct-v0.2.Q4_K_M.gguf"),
             .text("llama", "Mistral 7B Instruct v0.2", "7B"), 4_370_000_000)

        // llama.cpp (--model-url): flat files with an ETag file next to them.
        let llama = home.appending(path: "Library/Caches/llama.cpp")
        file(llama.appending(path: "bartowski_Llama-3.2-3B-Instruct-GGUF_Llama-3.2-3B-Instruct-Q4_K_M.gguf"),
             .text("llama", "Llama 3.2 3B Instruct", "3B"), 2_020_000_000)
        plain(llama.appending(path: "bartowski_Llama-3.2-3B-Instruct-GGUF_Llama-3.2-3B-Instruct-Q4_K_M.gguf.json"),
              "{\"etag\": \"\\\"5c1d\\\"\"}")

        file(home.appending(path: "Library/Application Support/nomic.ai/GPT4All/Meta-Llama-3-8B-Instruct.Q4_0.gguf"),
             .text("llama", "Meta Llama 3 8B Instruct", "8B", fileType: 2), 4_660_000_000)

        let jan = home.appending(path: "Library/Application Support/Jan/data/llamacpp/models/Menlo/Jan-nano-gguf")
        file(jan.appending(path: "Jan-nano-Q4_K_M.gguf"), .text("qwen3", "Jan Nano", "4B"), 2_500_000_000)
        plain(jan.appending(path: "model.yml"), "name: Jan-nano\nmodel_path: Jan-nano-Q4_K_M.gguf\n")

        file(home.appending(path: "Library/Application Support/anythingllm-desktop/storage/models/nomic-embed-text-v1.5.Q8_0.gguf"),
             .text("nomic-bert", "nomic-embed-text-v1.5", "137M", fileType: 7), 146_000_000)

        let localAI = home.appending(path: ".localai/models")
        file(localAI.appending(path: "phi-4-Q4_K_M.gguf"), .text("phi3", "Phi 4", "15B"), 9_050_000_000)
        plain(localAI.appending(path: "phi-4.yaml"), "name: phi-4\nparameters:\n  model: phi-4-Q4_K_M.gguf\n")
    }

    /// The GGUF head of a model file: string keys and `general.file_type`.
    struct Head {
        var keys: [(String, String)]
        var fileType: UInt32?
        /// S-005: written as `<architecture>.context_length`.
        var contextLength: UInt32?

        /// The head llama.cpp writes for a model, by default in Q4_K_M (file type 15).
        static func text(_ architecture: String, _ name: String, _ sizeLabel: String, fileType: UInt32 = 15,
                         context: UInt32? = nil) -> Head {
            Head(keys: [("general.architecture", architecture), ("general.name", name), ("general.size_label", sizeLabel)],
                 fileType: fileType, contextLength: context)
        }
    }

    struct Blob {
        var hex: String
        var size: Int
        var mediaType: String
        var model: Head?
    }

    static func blob(_ tag: String, _ size: Int, type: String = "params", model: Head? = nil) -> Blob {
        let mediaType = model != nil ? "application/vnd.ollama.image.model"
            : type == "config" ? "application/vnd.docker.container.image.v1+json"
            : "application/vnd.ollama.image.\(type)"
        return Blob(hex: String(repeating: tag, count: 32), size: size, mediaType: mediaType, model: model)
    }

    static func write(store: URL, name: String, layers: [Blob]) {
        func entry(_ blob: Blob) -> [String: Any] {
            ["mediaType": blob.mediaType, "digest": "sha256:\(blob.hex)", "size": blob.size]
        }
        let config = layers.first { $0.mediaType.hasSuffix("+json") }
        let manifest: [String: Any] = [
            "schemaVersion": 2, "mediaType": "application/vnd.docker.distribution.manifest.v2+json",
            "config": config.map(entry) ?? [:],
            "layers": layers.filter { !$0.mediaType.hasSuffix("+json") }.map(entry),
        ]
        let url = store.appending(path: "manifests/registry.ollama.ai/library/\(name)")
        save(url, (try? JSONSerialization.data(withJSONObject: manifest)) ?? Data(), size: nil)
        for blob in layers {
            save(store.appending(path: "blobs/sha256-\(blob.hex)"), blob.model.map(gguf) ?? Data("{}".utf8), size: blob.size)
        }
    }

    /// A GGUF model file of `size` bytes.
    static func file(_ url: URL, _ head: Head, _ size: Int) {
        save(url, gguf(head), size: size)
    }

    /// A small text file next to the models (ETag, YAML, model.yml).
    static func plain(_ url: URL, _ text: String) {
        save(url, Data(text.utf8), size: nil)
    }

    /// Writes `head`; with a `size`, then makes the file that long, sparse: the rest reads
    /// as zeros and takes no space.
    static func save(_ url: URL, _ head: Data, size: Int?) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? head.write(to: url)
        guard let size, let handle = try? FileHandle(forWritingTo: url) else { return }
        try? handle.truncate(atOffset: UInt64(size))
        try? handle.close()
    }

    /// A GGUF version 3 head with the given keys and no tensors.
    static func gguf(_ head: Head) -> Data {
        var data = Data("GGUF".utf8)
        func int<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        func string(_ text: String) { int(UInt64(text.utf8.count)); data.append(contentsOf: Array(text.utf8)) }
        int(UInt32(3)); int(UInt64(0))
        int(UInt64(head.keys.count + (head.fileType == nil ? 0 : 1) + (head.contextLength == nil ? 0 : 1)))
        for (key, value) in head.keys {
            string(key); int(UInt32(8)); string(value)
        }
        if let context = head.contextLength, let architecture = head.keys.first(where: { $0.0 == "general.architecture" })?.1 {
            string("\(architecture).context_length"); int(UInt32(4)); int(context)
        }
        if let fileType = head.fileType {
            string("general.file_type"); int(UInt32(4)); int(fileType)
        }
        return data
    }
}
