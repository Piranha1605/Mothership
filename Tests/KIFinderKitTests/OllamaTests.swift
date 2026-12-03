import Foundation
import Testing
import KIFinderKit

@Test("S-002 Zwei Manifeste mit gemeinsamem Blob ergeben zwei Modelle, der Blob zählt im Gesamtplatz einmal")
func sharedBlobCountsOnce() throws {
    let home = try makeTempFolder("ollama-shared")
    defer { try? FileManager.default.removeItem(at: home) }
    let store = home.appending(path: ".ollama/models")
    // Two tags of one model, as `ollama pull llama3.2` and `ollama pull llama3.2:3b` leave them.
    try writeOllamaModel(store: store, path: "registry.ollama.ai/library/llama3.2/latest",
                         config: .config(digest("c1"), 100),
                         layers: [.model(digest("a1"), 5_000), .license(digest("b1"), 300)])
    try writeOllamaModel(store: store, path: "registry.ollama.ai/library/llama3.2/3b",
                         config: .config(digest("c2"), 120),
                         layers: [.model(digest("a1"), 5_000), .license(digest("b1"), 300)])

    let result = ModelSearch.run(home: home, environment: [:])

    #expect(result.models.map(\.name).sorted() == ["llama3.2:3b", "llama3.2:latest"])
    #expect(result.models.map(\.size).sorted() == [5_400, 5_420])
    #expect(result.models.allSatisfy { $0.program == .ollama && $0.kind == .text && $0.format == .gguf })
    // 5 000 + 300 + 100 + 120: the model and license blobs once.
    #expect(result.occupiedBytes == 5_520)
}

@Test("S-002 OLLAMA_MODELS ersetzt den Standardordner")
func ollamaModelsReplacesDefault() throws {
    let home = try makeTempFolder("ollama-env")
    defer { try? FileManager.default.removeItem(at: home) }
    try writeOllamaModel(store: home.appending(path: ".ollama/models"), path: "registry.ollama.ai/library/old/latest",
                         config: .config(digest("c1"), 10), layers: [.model(digest("a1"), 1_000)])
    let moved = home.appending(path: "Platte/ollama")
    try writeOllamaModel(store: moved, path: "registry.ollama.ai/library/qwen3/32b",
                         config: .config(digest("c2"), 10), layers: [.model(digest("a2"), 2_000)])

    #expect(ModelSearch.run(home: home, environment: ["OLLAMA_MODELS": moved.path]).models.map(\.name) == ["qwen3:32b"])
    #expect(ModelSearch.run(home: home, environment: ["OLLAMA_MODELS": "~/Platte/ollama"]).models.map(\.name) == ["qwen3:32b"])
    #expect(ModelSearch.run(home: home, environment: ["OLLAMA_MODELS": ""]).models.map(\.name) == ["old:latest"])
}

@Test("S-002 Eine Modelldatei mit zwei Namen (Hardlink) zählt im Gesamtplatz einmal")
func hardlinkCountsOnce() throws {
    let home = try makeTempFolder("ollama-hardlink")
    defer { try? FileManager.default.removeItem(at: home) }
    let store = home.appending(path: ".ollama/models")
    try writeOllamaModel(store: store, path: "registry.ollama.ai/library/gemma3/4b",
                         config: .config(digest("c1"), 10), layers: [.model(digest("a1"), 3_000)])
    // A second store entry that is the same data under another name, as RamaLama links them.
    try FileManager.default.linkItem(at: store.appending(path: "blobs/sha256-\(digest("a1"))"),
                                     to: store.appending(path: "blobs/sha256-\(digest("a2"))"))
    try writeOllamaModel(store: store, path: "hf.co/google/gemma-3-4b-it-GGUF/Q4_K_M",
                         config: .config(digest("c2"), 20), layers: [.model(digest("a2"), 3_000)])

    let result = ModelSearch.run(home: home, environment: [:])
    #expect(result.models.map(\.name).sorted() == ["gemma3:4b", "hf.co/google/gemma-3-4b-it-GGUF:Q4_K_M"])
    #expect(result.occupiedBytes == 3_030)
}
