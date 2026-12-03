import Foundation
import Testing
import KIFinderKit

/// The plan for the model whose name is `name`.
private func plan(_ result: ScanResult, _ name: String) throws -> TrashPlan {
    let model = try #require(result.models.first { $0.name == name })
    return try #require(TrashPlan(model: model, in: result))
}

/// Paths below `home`, so the expectations read like the folder layout. A link stays the link.
private func relative(_ urls: [URL], to home: URL) -> Set<String> {
    let base = home.resolvingSymlinksInPath().path + "/"
    return Set(urls.map { url in
        let path = url.deletingLastPathComponent().resolvingSymlinksInPath().appending(path: url.lastPathComponent).path
        return path.replacingOccurrences(of: base, with: "")
    })
}

@Test("S-007 Für ein Ollama-Modell mit geteiltem Blob plant der Papierkorb Manifest und eigene Blobs, nicht den geteilten")
func ollamaPlanKeepsTheSharedBlob() throws {
    let home = try makeTempFolder("trash-ollama")
    defer { try? FileManager.default.removeItem(at: home) }
    let store = home.appending(path: ".ollama/models")
    let library = "registry.ollama.ai/library"
    // a and b share the license blob; everything else is their own.
    try writeOllamaModel(store: store, path: "\(library)/a/latest", config: .config(digest("c1"), 10),
                         layers: [.model(digest("a1"), 5_000), .license(digest("b1"), 300)])
    try writeOllamaModel(store: store, path: "\(library)/b/latest", config: .config(digest("c2"), 10),
                         layers: [.model(digest("a2"), 4_000), .license(digest("b1"), 300)])
    let result = ModelSearch.run(home: home, environment: [:])

    let trash = try plan(result, "a:latest")

    #expect(relative(trash.items, to: home) == [
        ".ollama/models/manifests/\(library)/a/latest",
        ".ollama/models/blobs/sha256-\(digest("a1"))",
        ".ollama/models/blobs/sha256-\(digest("c1"))",
    ])
    #expect(trash.kept.map(\.url.lastPathComponent) == ["sha256-\(digest("b1"))"])
    #expect(trash.freedBytes == 5_010)
}

@Test("S-007 Bei Hugging Face wird der ganze Repo-Ordner geplant; eine Datei mit weiterem Hardlink außerhalb bleibt")
func huggingFacePlanTakesTheRepoFolder() throws {
    let home = try makeTempFolder("trash-hf")
    defer { try? FileManager.default.removeItem(at: home) }
    let hub = home.appending(path: ".cache/huggingface/hub")
    let config = HFFile.json("config.json", ["model_type": "qwen3", "architectures": ["Qwen3ForCausalLM"]])
    let qwen = try writeHFRepo(hub: hub, repo: "Qwen/Qwen3-0.6B", files: [
        config, .safetensors("model.safetensors", blob: "w1", [TensorSpec("model.embed_tokens.weight", "BF16", [1000, 64])]),
    ])
    let phi = try writeHFRepo(hub: hub, repo: "microsoft/phi-4", files: [
        config, .safetensors("model.safetensors", blob: "w2", [TensorSpec("model.embed_tokens.weight", "BF16", [2000, 64])]),
    ])
    // The person keeps a second name for Phi's weights outside every search folder.
    try FileManager.default.createDirectory(at: home.appending(path: "Kopie"), withIntermediateDirectories: true)
    try FileManager.default.linkItem(at: phi.appending(path: "blobs/w2"), to: home.appending(path: "Kopie/phi.safetensors"))
    let result = ModelSearch.run(home: home, environment: [:])

    let whole = try plan(result, "Qwen/Qwen3-0.6B")
    let partly = try plan(result, "microsoft/phi-4")

    #expect(relative(whole.items, to: home) == [".cache/huggingface/hub/models--Qwen--Qwen3-0.6B"])
    #expect(whole.kept.isEmpty && qwen.lastPathComponent == "models--Qwen--Qwen3-0.6B")
    // Everything of Phi goes but the weights: the repo folder and its blobs folder stay.
    let phiFolder = ".cache/huggingface/hub/models--microsoft--phi-4"
    let configBlob = try #require(try FileManager.default.contentsOfDirectory(atPath: phi.appending(path: "blobs").path).first { $0 != "w2" })
    #expect(relative(partly.items, to: home) == ["\(phiFolder)/blobs/\(configBlob)", "\(phiFolder)/refs", "\(phiFolder)/snapshots"])
    #expect(partly.kept.map(\.url.lastPathComponent) == ["w2"])
    #expect(partly.message.hasSuffix("1 Datei bleibt, weil sie noch woanders gebraucht wird."))
}

@Test("S-007 Ein Blob im gemeinsamen hub/blobs-Speicher geht nur mit, wenn kein anderes Repo darauf zeigt")
func sharedStoreBlobGoesOnlyWhenNoOtherRepoLinksToIt() throws {
    let home = try makeTempFolder("trash-store")
    defer { try? FileManager.default.removeItem(at: home) }
    let hub = home.appending(path: ".cache/huggingface/hub")
    let config = HFFile.json("config.json", ["model_type": "whisper", "architectures": ["WhisperForConditionalGeneration"]])
    let whisper = try writeHFRepo(hub: hub, repo: "openai/whisper-small", files: [
        config, .safetensors("model.safetensors", blob: "w1", [TensorSpec("model.encoder.conv1.weight", "F16", [800, 100])]),
    ])
    let tiny = try writeHFRepo(hub: hub, repo: "openai/whisper-tiny", files: [
        config, .safetensors("model.safetensors", blob: "w2", [TensorSpec("model.encoder.conv1.weight", "F16", [400, 100])]),
    ])
    // huggingface_hub 2: the repo blobs are links into the shared store. A dataset (no model)
    // links to Tiny's weights too.
    for (repo, blob) in [(whisper, "w1"), (tiny, "w2")] {
        let store = hub.appending(path: "blobs/\(blob.prefix(1))/\(blob)")
        try FileManager.default.createDirectory(at: store.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: repo.appending(path: "blobs/\(blob)"), to: store)
        try FileManager.default.createSymbolicLink(at: repo.appending(path: "blobs/\(blob)"), withDestinationURL: store)
    }
    let dataset = hub.appending(path: "datasets--someone--audio/blobs")
    try FileManager.default.createDirectory(at: dataset, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: dataset.appending(path: "w2"), withDestinationURL: hub.appending(path: "blobs/w/w2"))
    let result = ModelSearch.run(home: home, environment: [:])

    let small = try plan(result, "openai/whisper-small")
    let alsoUsed = try plan(result, "openai/whisper-tiny")

    #expect(relative(small.items, to: home) == [".cache/huggingface/hub/models--openai--whisper-small", ".cache/huggingface/hub/blobs/w/w1"])
    #expect(relative(alsoUsed.items, to: home) == [".cache/huggingface/hub/models--openai--whisper-tiny"])
    #expect(alsoUsed.kept.map(\.url.lastPathComponent) == ["w2"])
}

@Test("S-007 Eine Verknüpfung geht mit, die echte Datei nur, wenn kein anderes Modell sie braucht")
func linksGoTheRealFileOnlyWhenNothingElseNeedsIt() throws {
    let home = try makeTempFolder("trash-links")
    defer { try? FileManager.default.removeItem(at: home) }
    let pairs = textModelPairs(arch: "llama", name: "Llama 3.2 3B", sizeLabel: "3B", fileType: 15)
    // `lms import` leaves a link in LM Studio to a file elsewhere; GPT4All has its own link to a second file,
    // which also lies in llama.cpp's folder.
    let original = try writeFile(home.appending(path: "Modelle/llama.gguf"), bytes: ggufBytes(pairs: pairs), size: 3_000)
    let lmStudio = home.appending(path: ".lmstudio/models/import/llama")
    try FileManager.default.createDirectory(at: lmStudio, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: lmStudio.appending(path: "llama.gguf"), withDestinationURL: original)
    let shared = try writeFile(home.appending(path: "Library/Caches/llama.cpp/phi.gguf"),
                               bytes: ggufBytes(pairs: textModelPairs(arch: "phi3", name: "Phi", sizeLabel: "4B", fileType: 15)), size: 2_000)
    let gpt4All = home.appending(path: "Library/Application Support/nomic.ai/GPT4All")
    try FileManager.default.createDirectory(at: gpt4All, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: gpt4All.appending(path: "phi.gguf"), withDestinationURL: shared)
    let result = ModelSearch.run(home: home, environment: [:])
    let phiInGPT4All = try #require(result.models.first { $0.program == .gpt4All })

    let alone = try plan(result, "Llama 3.2 3B")
    let needed = try #require(TrashPlan(model: phiInGPT4All, in: result))

    #expect(relative(alone.items, to: home) == [".lmstudio/models/import/llama/llama.gguf", "Modelle/llama.gguf"])
    #expect(relative(needed.items, to: home) == ["Library/Application Support/nomic.ai/GPT4All/phi.gguf"])
    #expect(needed.freedBytes == 0 && needed.kept.count == 1)
}

@Test("S-007 Im Testlauf geht der Papierkorb in einen Ordner unter /tmp, nie in den echten")
func testRunsTrashIntoTmp() throws {
    let real = URL(fileURLWithPath: "/Users/someone", isDirectory: true)
    let folder = try #require(SearchHome.trashFolder(environment: ["APP_STORE": "/tmp/x.store", "APP_HOME": "/tmp/KIFinder-self-home"], home: real))
    #expect(folder.path == "/tmp/KIFinder-self-home-Papierkorb")
    #expect(SearchHome.trashFolder(environment: ["APP_STORE": "/Users/someone/x.store"], home: real).map(SearchHome.isInTmp) == true)
    #expect(SearchHome.trashFolder(environment: [:], home: real) == nil)
    #expect(FolderTrash(folder: real.appending(path: ".Trash")) == nil)
}

@Test("S-007 Der Plan läuft in den Papierkorb-Ersatz; die Rückfrage nennt Name, Platz und was bleibt")
func planRunsIntoTheStandInTrash() throws {
    let home = try makeTempFolder("trash-run")
    let bin = URL(fileURLWithPath: home.path + "-Papierkorb")
    defer { try? FileManager.default.removeItem(at: home); try? FileManager.default.removeItem(at: bin) }
    let store = home.appending(path: ".ollama/models")
    let library = "registry.ollama.ai/library"
    try writeOllamaModel(store: store, path: "\(library)/a/latest", config: .config(digest("c1"), 10),
                         layers: [.model(digest("a1"), 42_499_989_504), .license(digest("b1"), 300)])
    try writeOllamaModel(store: store, path: "\(library)/b/latest", config: .config(digest("c2"), 10),
                         layers: [.model(digest("a2"), 4_000), .license(digest("b1"), 300)])
    let trash = try plan(ModelSearch.run(home: home, environment: [:]), "a:latest")

    let outcome = trash.run(with: try #require(FolderTrash(folder: bin)))

    #expect(trash.question == "„a:latest“ in den Papierkorb legen?")
    #expect(trash.message == "42,5 GB werden frei. 1 Datei bleibt, weil ein anderes Modell sie braucht.")
    #expect(outcome.problem == nil && outcome.moved.count == 3)
    #expect(Set(try FileManager.default.contentsOfDirectory(atPath: bin.path)) == ["latest", "sha256-\(digest("a1"))", "sha256-\(digest("c1"))"])
    #expect(ModelSearch.run(home: home, environment: [:]).models.map(\.name) == ["b:latest"])
}
