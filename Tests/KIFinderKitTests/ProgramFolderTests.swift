import Foundation
import Testing
import KIFinderKit

private let home = URL(fileURLWithPath: "/tmp/KIFinder-unit-person", isDirectory: true)

/// The Suchordner of one program, as paths relative to `home` where they lie below it.
private func folders(of program: Program, _ environment: [String: String] = [:]) -> [String] {
    ModelSearch.searchFolders(home: home, environment: environment)
        .filter { $0.program == program }
        .map { $0.url.path.replacingOccurrences(of: home.path + "/", with: "~/") }
}

@Test("S-003 Jedes Programm liefert seine Standardordner (docs/research/anbieter-und-speicherorte.md)")
func everyProgramHasItsDefaultFolders() {
    #expect(folders(of: .ollama) == ["~/.ollama/models"])
    #expect(folders(of: .lmStudio) == ["~/.lmstudio/models", "~/.cache/lm-studio/models"])
    #expect(folders(of: .llamaCpp) == ["~/Library/Caches/llama.cpp"])
    #expect(folders(of: .gpt4All) == ["~/Library/Application Support/nomic.ai/GPT4All"])
    #expect(folders(of: .jan) == ["~/Library/Application Support/Jan/data/llamacpp/models",
                                  "~/Library/Application Support/Jan/data/mlx/models", "~/jan/models"])
    #expect(folders(of: .anythingLLM) == ["~/Library/Application Support/anythingllm-desktop/storage/models"])
    #expect(folders(of: .localAI) == ["~/.localai/models"])
    #expect(folders(of: .osaurus) == ["~/MLXModels"])
}

@Test("S-003 Umgebungsvariablen haben Vorrang vor den Standardordnern")
func variablesReplaceDefaultFolders() {
    let environment = ["LLAMA_CACHE": "/tmp/llama", "LOCALAI_MODELS_PATH": "~/LocalAI",
                       "OSU_MODELS_DIR": "/Volumes/Platte/MLX", "OLLAMA_MODELS": "/tmp/ollama"]
    #expect(folders(of: .llamaCpp, environment) == ["/tmp/llama"])
    #expect(folders(of: .localAI, environment) == ["~/LocalAI"])
    #expect(folders(of: .osaurus, environment) == ["/Volumes/Platte/MLX"])
    #expect(folders(of: .ollama, environment) == ["/tmp/ollama"])
    // An empty variable, or a path relative to some unknown start folder, counts as not set.
    #expect(folders(of: .llamaCpp, ["LLAMA_CACHE": " "]) == ["~/Library/Caches/llama.cpp"])
    #expect(folders(of: .localAI, ["LOCALAI_MODELS_PATH": "./models"]) == ["~/.localai/models"])
}

@Test("S-003 Teildateien eines GGUF-Modells werden zu einem Modell mit der Summe der Größen")
func ggufShardsBecomeOneModel() throws {
    let home = try makeTempFolder("shards")
    defer { try? FileManager.default.removeItem(at: home) }
    let repo = home.appending(path: ".lmstudio/models/unsloth/Qwen3-235B-A22B-GGUF")
    // Only the first part carries the full head; the others name their part number.
    try writeFile(repo.appending(path: "Qwen3-235B-A22B-Q4_K_M-00001-of-00003.gguf"),
                  bytes: ggufBytes(pairs: textModelPairs(arch: "qwen3moe", name: "Qwen3 235B A22B", sizeLabel: "235B", fileType: 15)),
                  size: 50_000)
    for part in [2, 3] {
        try writeFile(repo.appending(path: "Qwen3-235B-A22B-Q4_K_M-0000\(part)-of-00003.gguf"),
                      bytes: ggufBytes(pairs: [("split.no", .uint32(UInt32(part - 1)))]), size: 40_000)
    }
    // A single file next to them stays its own model.
    try writeFile(repo.appending(path: "Qwen3-0.6B-Q8_0.gguf"),
                  bytes: ggufBytes(pairs: textModelPairs(arch: "qwen3", name: "Qwen3 0.6B", sizeLabel: "0.6B", fileType: 7)),
                  size: 7_000)

    let models = ModelSearch.run(home: home, environment: [:]).models.sorted { $0.size > $1.size }

    #expect(models.map(\.name) == ["Qwen3 235B A22B", "Qwen3 0.6B"])
    #expect(models.map(\.size) == [130_000, 7_000])
    #expect(models.first?.files.count == 3)
    #expect(models.first?.location.lastPathComponent == "Qwen3-235B-A22B-Q4_K_M-00001-of-00003.gguf")
    #expect(models.allSatisfy { $0.program == .lmStudio })
}

@Test("S-003 Ohne Namen im GGUF-Kopf heißt das Modell wie seine Datei")
func nameFallsBackToFileName() throws {
    let home = try makeTempFolder("gguf-name")
    defer { try? FileManager.default.removeItem(at: home) }
    try writeFile(home.appending(path: "Library/Caches/llama.cpp/bartowski_Llama-3.2-3B-Instruct-GGUF_Llama-3.2-3B-Instruct-Q4_K_M.gguf"),
                  bytes: ggufBytes(pairs: [("general.architecture", .string("llama"))]), size: 3_000)
    // Begleitdateien von llama.cpp sind keine Modelle.
    try writeFile(home.appending(path: "Library/Caches/llama.cpp/bartowski_Llama-3.2-3B-Instruct-GGUF_Llama-3.2-3B-Instruct-Q4_K_M.gguf.json"),
                  bytes: Array("{\"etag\":\"x\"}".utf8))

    let models = ModelSearch.run(home: home, environment: [:]).models
    #expect(models.map(\.name) == ["bartowski_Llama-3.2-3B-Instruct-GGUF_Llama-3.2-3B-Instruct-Q4_K_M"])
    #expect(models.first?.program == .llamaCpp)
}

@Test("S-003 Jan- und GPT4All-Modelle erscheinen unter ihrem Programm, eine Verknüpfung zählt einmal")
func programsKeepTheirModels() throws {
    let home = try makeTempFolder("programs")
    defer { try? FileManager.default.removeItem(at: home) }
    let head = ggufBytes(pairs: textModelPairs(arch: "llama", name: "Llama 3.2 3B Instruct", sizeLabel: "3B", fileType: 15))
    let jan = try writeFile(home.appending(path: "Library/Application Support/Jan/data/llamacpp/models/bartowski/Llama-3.2-3B/model.gguf"),
                            bytes: head, size: 2_000)
    try writeFile(home.appending(path: "Library/Application Support/nomic.ai/GPT4All/Llama-3.2-3B-Instruct-Q4_0.gguf"),
                  bytes: head, size: 1_800)
    // `lms import` can link a file instead of copying it: the same data twice in one folder.
    let lmstudio = home.appending(path: ".lmstudio/models/import")
    try FileManager.default.createDirectory(at: lmstudio, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: lmstudio.appending(path: "a.gguf"), withDestinationURL: jan)
    try FileManager.default.createSymbolicLink(at: lmstudio.appending(path: "b.gguf"), withDestinationURL: jan)

    let result = ModelSearch.run(home: home, environment: [:])
    #expect(result.programs == [.lmStudio, .gpt4All, .jan])
    #expect(result.models.filter { $0.program == .lmStudio }.count == 1)
    #expect(result.occupiedBytes == 3_800)
}

@Test("S-003 Ein Modellordner, der per Verknüpfung auf eine andere Platte zeigt, wird durchsucht; Schleifen nicht")
func linkedFoldersAreFollowedOnce() throws {
    let home = try makeTempFolder("linked-folder")
    defer { try? FileManager.default.removeItem(at: home) }
    let moved = home.appending(path: "Platte/bartowski")
    try writeFile(moved.appending(path: "Phi-4-GGUF/phi-4-Q4_K_M.gguf"),
                  bytes: ggufBytes(pairs: textModelPairs(arch: "phi3", name: "Phi 4", sizeLabel: "15B", fileType: 15)), size: 9_000)
    let models = home.appending(path: ".lmstudio/models")
    try FileManager.default.createDirectory(at: models, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: models.appending(path: "bartowski"), withDestinationURL: moved)
    // A link back up the tree must not make the walk go round in circles.
    try FileManager.default.createSymbolicLink(at: moved.appending(path: "zurück"), withDestinationURL: models)

    let found = ModelSearch.run(home: home, environment: [:]).models
    #expect(found.map(\.name) == ["Phi 4"], "\(found.map(\.location.path))")
}
