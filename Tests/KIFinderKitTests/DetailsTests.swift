import Foundation
import Testing
import KIFinderKit

/// The details the Inspektor shows for the model whose weights file is `fileName`.
private func details(_ result: ScanResult, file fileName: String) throws -> ModelDetails {
    let model = try #require(result.models.first { $0.location.lastPathComponent == fileName })
    return ModelDetails(model: model, in: result)
}

@Test("S-005 Die Kontextlänge kommt aus dem GGUF-Kopf oder aus config.json; fehlt sie, steht „unbekannt“")
func contextLengthFromGGUFAndConfig() throws {
    let home = try makeTempFolder("details-context")
    defer { try? FileManager.default.removeItem(at: home) }
    let lmStudio = home.appending(path: ".lmstudio/models/publisher")
    // The key names the architecture, which may come after it in the file.
    try writeFile(lmStudio.appending(path: "llama-3.1-8b.gguf"), bytes: ggufBytes(pairs: [
        ("llama.context_length", .uint32(131_072)),
    ] + textModelPairs(arch: "llama", name: "Llama 3.1 8B", sizeLabel: "8B", fileType: 15)), size: 4_000)
    // Another architecture's key says nothing about this model.
    try writeFile(lmStudio.appending(path: "phi.gguf"), bytes: ggufBytes(pairs: [
        ("llama.context_length", .uint32(4_096)),
    ] + textModelPairs(arch: "phi3", name: "Phi", sizeLabel: "4B", fileType: 15)), size: 4_000)
    try writeHFRepo(hub: home.appending(path: ".cache/huggingface/hub"), repo: "Qwen/Qwen3-0.6B", files: [
        .json("config.json", ["model_type": "qwen3", "architectures": ["Qwen3ForCausalLM"], "max_position_embeddings": 40_960]),
        .safetensors("model.safetensors", blob: "w1", [TensorSpec("model.embed_tokens.weight", "BF16", [1000, 64])]),
    ])

    let result = ModelSearch.run(home: home, environment: [:])

    #expect(try details(result, file: "llama-3.1-8b.gguf").value("Kontextlänge") == "131.072 Token")
    #expect(try details(result, file: "model.safetensors").value("Kontextlänge") == "40.960 Token")
    #expect(try details(result, file: "phi.gguf").value("Kontextlänge") == "unbekannt")
}

@Test("S-005 Teilen sich Ollama-Modelle eine Datei, nennt der Inspektor die Zahl der anderen Modelle")
func sharedFilesNameTheOtherModels() throws {
    let home = try makeTempFolder("details-shared")
    defer { try? FileManager.default.removeItem(at: home) }
    let store = home.appending(path: ".ollama/models")
    let library = "registry.ollama.ai/library"
    // a and b share the weights, c shares only the license with a, d shares nothing.
    try writeOllamaModel(store: store, path: "\(library)/a/latest", config: .config(digest("c1"), 10),
                         layers: [.model(digest("a1"), 5_000), .license(digest("b1"), 300)])
    try writeOllamaModel(store: store, path: "\(library)/b/latest", config: .config(digest("c2"), 10),
                         layers: [.model(digest("a1"), 5_000)])
    try writeOllamaModel(store: store, path: "\(library)/c/latest", config: .config(digest("c3"), 10),
                         layers: [.model(digest("a3"), 4_000), .license(digest("b1"), 300)])
    try writeOllamaModel(store: store, path: "\(library)/d/latest", config: .config(digest("c4"), 10),
                         layers: [.model(digest("a4"), 4_000)])

    let result = ModelSearch.run(home: home, environment: [:])
    let notes = Dictionary(uniqueKeysWithValues: result.models.map { ($0.name, ModelDetails(model: $0, in: result).sharedNote) })

    #expect(notes["a:latest"] == "Wird auch von 2 anderen Modellen benutzt")
    #expect(notes["b:latest"] == "Wird auch von 1 anderen Modell benutzt")
    #expect(notes["c:latest"] == "Wird auch von 1 anderen Modell benutzt")
    #expect(notes["d:latest"] == .some(nil))
}

@Test("S-005 Ein Zusatz trägt seine Rolle im Namen, damit er sich vom Modell daneben unterscheidet")
func addonsNameTheirRole() throws {
    let home = try makeTempFolder("details-addon")
    defer { try? FileManager.default.removeItem(at: home) }
    let gemma = home.appending(path: ".lmstudio/models/lmstudio-community/gemma-3-12b-it-GGUF")
    try writeFile(gemma.appending(path: "gemma-3-12b-it-Q4_K_M.gguf"),
                  bytes: ggufBytes(pairs: textModelPairs(arch: "gemma3", name: "Gemma 3 12B It", sizeLabel: "12B", fileType: 15)),
                  size: 8_000)
    // LM Studio's projector carries the name of the model it belongs to.
    try writeFile(gemma.appending(path: "mmproj-model-f16.gguf"), bytes: ggufBytes(pairs: [
        ("general.architecture", .string("clip")), ("general.type", .string("mmproj")),
        ("general.name", .string("Gemma 3 12B It")), ("general.file_type", .uint32(1)),
    ]), size: 800)
    try writeFile(home.appending(path: ".lmstudio/models/me/pirate/pirate-lora.gguf"), bytes: ggufBytes(pairs: [
        ("general.architecture", .string("llama")), ("general.type", .string("adapter")),
        ("adapter.type", .string("lora")), ("general.name", .string("Pirate Style")),
    ]), size: 600)

    let names = ModelSearch.run(home: home, environment: [:]).models.map(\.name).sorted()

    #expect(names == ["Gemma 3 12B It", "Gemma 3 12B It – Bild-Projektor", "Pirate Style – LoRA"])
}
