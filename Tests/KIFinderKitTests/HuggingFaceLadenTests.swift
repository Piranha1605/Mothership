import Foundation
import Testing
import KIFinderKit

// S-015: loading a model from Hugging Face into LM Studio's folder, at the KIFinderKit seam. No test opens a
// connection: the network is a `StubTransport` with answers in the shape of docs/research/hugging-face-api.md,
// and LM Studio's folder is a folder in /tmp.

@Test("S-015 Der Zielpfad im LM-Studio-Ordner folgt dem Muster org/repo/datei")
func lmStudioTargetPath() {
    let models = URL(fileURLWithPath: "/tmp/KIFinder-unit/.lmstudio/models", isDirectory: true)
    #expect(LMStudioLayout.target(repo: "bartowski/Llama-3.2-1B-Instruct-GGUF", file: "Llama-3.2-1B-Instruct-Q4_K_M.gguf", in: models)?.path
            == "/tmp/KIFinder-unit/.lmstudio/models/bartowski/Llama-3.2-1B-Instruct-GGUF/Llama-3.2-1B-Instruct-Q4_K_M.gguf")
    // A file in a folder of the repo keeps its folder, as LM Studio keeps split models (…-GGUF/Q4_K_M/…-00001-of-00003.gguf),
    // so two folders with the same file name never overwrite each other.
    #expect(LMStudioLayout.target(repo: "unsloth/Qwen3-8B-GGUF", file: "BF16/Qwen3-8B-BF16-00001-of-00002.gguf", in: models)?.path
            == "/tmp/KIFinder-unit/.lmstudio/models/unsloth/Qwen3-8B-GGUF/BF16/Qwen3-8B-BF16-00001-of-00002.gguf")
    // Nothing from the internet ever leaves the folder.
    #expect(LMStudioLayout.target(repo: "../etc", file: "x.gguf", in: models) == nil)
    #expect(LMStudioLayout.target(repo: "org/repo", file: "../../x.gguf", in: models) == nil)
    #expect(LMStudioLayout.target(repo: "org", file: "x.gguf", in: models) == nil)
}

/// A tree entry as `/api/models/<repo>/tree/main?recursive=true` lists it (docs/research/hugging-face-api.md).
func treeEntry(_ path: String, _ size: Int64, sha: String? = nil, type: String = "file") -> String {
    let lfs = sha.map { #","lfs":{"oid":"\#($0)","size":\#(size),"pointerSize":134}"# } ?? ""
    return #"{"type":"\#(type)","oid":"b051f4c2f436ec1c3853bc2b440f49c6b12dc075","size":\#(size)\#(lfs),"path":"\#(path)"}"#
}

let shaA = String(repeating: "a1", count: 32)
let shaB = String(repeating: "b2", count: 32)

@Test("S-015 Die Varianten eines GGUF-Repos werden aus dem Dateibaum gelesen: je Komprimierungsstufe mit Größe, geteilte Teile als eine, ohne Bild-Projektor und imatrix")
func ggufVariantsFromTree() throws {
    let tree = "[" + [
        treeEntry(".gitattributes", 2_842),
        treeEntry("BF16", 0, type: "directory"),
        treeEntry("Qwen3-8B-Q8_0.gguf", 8_709_519_040, sha: shaA),
        treeEntry("Qwen3-8B-Q4_K_M.gguf", 5_027_783_488, sha: shaB),
        treeEntry("Qwen3-8B-UD-Q2_K_XL.gguf", 3_412_000_000, sha: shaA),
        treeEntry("README.md", 6_945),
        treeEntry("imatrix_unsloth.gguf", 13_642_656, sha: shaA),
        treeEntry("mmproj-F16.gguf", 927_607_488, sha: shaA),
        treeEntry("BF16/Qwen3-8B-BF16-00001-of-00002.gguf", 10_000_000_000, sha: shaA),
        treeEntry("BF16/Qwen3-8B-BF16-00002-of-00002.gguf", 6_400_000_000, sha: shaB),
    ].joined(separator: ",") + "]"
    let variants = try HuggingFaceHub.parseTree(Data(tree.utf8), repo: "unsloth/Qwen3-8B-GGUF", format: "GGUF")
    // Smallest first; names as the files write the Komprimierungsstufe.
    #expect(variants.map(\.name) == ["UD-Q2_K_XL", "Q4_K_M", "Q8_0", "BF16"])
    #expect(variants.map(\.size) == [3_412_000_000, 5_027_783_488, 8_709_519_040, 16_400_000_000])
    #expect(variants[1].reference == "unsloth/Qwen3-8B-GGUF/Qwen3-8B-Q4_K_M.gguf")
    #expect(variants[1].files == [VariantFile(path: "Qwen3-8B-Q4_K_M.gguf", size: 5_027_783_488, sha256: shaB)])
    #expect(variants[3].files.map(\.path) == ["BF16/Qwen3-8B-BF16-00001-of-00002.gguf", "BF16/Qwen3-8B-BF16-00002-of-00002.gguf"])
}

@Test("S-015 Ein MLX-Repo ist eine Variante mit der Größe aller Dateien, die Gewichte zuerst und config.json zuletzt")
func mlxVariantFromTree() throws {
    let tree = "[" + [
        treeEntry(".gitattributes", 1_570),
        treeEntry("README.md", 2_187),
        treeEntry("config.json", 4_932),
        treeEntry("model-00001-of-00002.safetensors", 5_343_268_752, sha: shaA),
        treeEntry("model-00002-of-00002.safetensors", 3_000_000_000, sha: shaB),
        treeEntry("model.safetensors.index.json", 218_281),
        treeEntry("tokenizer.json", 19_989_325, sha: shaA),
    ].joined(separator: ",") + "]"
    let variants = try HuggingFaceHub.parseTree(Data(tree.utf8), repo: "lmstudio-community/Qwen3-14B-MLX-4bit", format: "MLX")
    #expect(variants.count == 1)
    #expect(variants.first?.name == "MLX 4 Bit")
    #expect(variants.first?.reference == "lmstudio-community/Qwen3-14B-MLX-4bit")
    // README, config.json, two weights, the index and the tokenizer: 8 363 483 477 bytes.
    #expect(variants.first?.size.flatMap { $0 } == 8_363_483_477)
    // Weights first and config.json last: until the end the folder is no model (KIFinder and LM Studio need config.json).
    #expect(variants.first?.files.first?.path == "model-00001-of-00002.safetensors")
    #expect(variants.first?.files.last?.path == "config.json")
    #expect(variants.first?.files.contains { $0.path == ".gitattributes" } == false)
}

@Test("S-015 Ein Dateibaum, der kein JSON ist, wird als unlesbar gemeldet")
func unreadableTree() {
    #expect(throws: LoadProblem.hubUnreadable) { () throws -> Void in
        _ = try HuggingFaceHub.parseTree(Data("<html>".utf8), repo: "org/repo", format: "GGUF")
    }
}

@Test("S-015 Eine Variante passt in den Arbeitsspeicher, wenn sie mit einem Fünftel Zuschlag in drei Viertel davon passt; bis zum ganzen Speicher ist es knapp")
func memoryFitRule() {
    let sixteen: UInt64 = 17_179_869_184
    // 9 GB · 1,2 = 10,8 GB ≤ 12 GiB (drei Viertel von 16 GiB).
    #expect(MemoryFit.of(size: 9_000_000_000, memory: sixteen) == .fits)
    // Exactly at the line: 10 GiB · 1,2 = 12 GiB.
    #expect(MemoryFit.of(size: 10_737_418_240, memory: sixteen) == .fits)
    #expect(MemoryFit.of(size: 10_737_418_250, memory: sixteen) == .tight)
    // 12,1 GB · 1,2 = 14,5 GB: more than three quarters, less than all of it.
    #expect(MemoryFit.of(size: 12_100_000_000, memory: sixteen) == .tight)
    // 15,7 GB · 1,2 = 18,8 GB: more than the Mac has.
    #expect(MemoryFit.of(size: 15_700_000_000, memory: sixteen) == .tooBig)
    #expect(MemoryFit.fits.text(memory: sixteen) == "Passt in den Arbeitsspeicher (16 GB)")
    #expect(MemoryFit.tight.text(memory: sixteen) == "Knapp: braucht fast den ganzen Arbeitsspeicher (16 GB)")
    #expect(MemoryFit.tooBig.text(memory: sixteen) == "Zu groß für den Arbeitsspeicher (16 GB)")
    #expect([MemoryFit.fits, .tight, .tooBig].map { $0.label(memory: sixteen) } == ["Passt in 16 GB", "Knapp für 16 GB", "Zu groß für 16 GB"])
}

/// A fresh LM Studio models folder in /tmp.
func lmStudioFolder() throws -> URL {
    let folder = URL(fileURLWithPath: "/tmp/KIFinder-unit-\(UUID().uuidString)/.lmstudio/models", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

/// 1 000 bytes that differ from place to place, and their SHA-256 (worked out with Python hashlib).
let fileContent = Data((0..<1_000).map { UInt8(truncatingIfNeeded: $0 * 7 + 3) })
let fileSHA = "1e9bc38cbf860b9ec31918b065f9b52476c549a782e0e7990bed8ce3868d2371"

func smallVariant(sha: String?) -> ModelVariant {
    ModelVariant(reference: "org/Tiny-GGUF/Tiny-Q4_K_M.gguf", name: "Q4_K_M", size: 1_000,
                 files: [VariantFile(path: "Tiny-Q4_K_M.gguf", size: 1_000, sha256: sha)])
}

func run(_ downloader: HuggingFaceDownloader, _ variant: ModelVariant) async throws -> DownloadProgress? {
    var last: DownloadProgress?
    for try await progress in downloader.download(variant) { last = progress }
    return last
}

@Test("S-015 Weiterladen nach Abbruch: der Download fragt ab dem Ende der .part-Datei, hängt den Rest an und benennt sie am Ende um")
func resumeFromPartFile() async throws {
    let models = try lmStudioFolder()
    let target = models.appending(path: "org/Tiny-GGUF/Tiny-Q4_K_M.gguf")
    let part = models.appending(path: "org/Tiny-GGUF/Tiny-Q4_K_M.gguf.part")
    try FileManager.default.createDirectory(at: part.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fileContent.prefix(300).write(to: part)
    let stub = StubTransport { request in
        guard request.value(forHTTPHeaderField: "Range") == "bytes=300-" else { return .data(200, [fileContent]) }
        return .data(206, headers: ["content-range": "bytes 300-999/1000"], [fileContent[300..<600], fileContent[600...]])
    }
    let last = try await run(HuggingFaceDownloader(models: models, transport: stub), smallVariant(sha: nil))
    #expect(last?.phase == .done && last?.completed == 1_000)
    #expect(stub.requests.first?.url?.absoluteString == "https://huggingface.co/org/Tiny-GGUF/resolve/main/Tiny-Q4_K_M.gguf")
    #expect(stub.requests.first?.value(forHTTPHeaderField: "Range") == "bytes=300-")
    #expect(try Data(contentsOf: target) == fileContent)
    #expect(!FileManager.default.fileExists(atPath: part.path))
}

@Test("S-015 Schickt Hugging Face trotz Range die ganze Datei, beginnt die .part-Datei von vorn")
func restartWhenRangeIgnored() async throws {
    let models = try lmStudioFolder()
    let part = models.appending(path: "org/Tiny-GGUF/Tiny-Q4_K_M.gguf.part")
    try FileManager.default.createDirectory(at: part.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(repeating: 0xFF, count: 300).write(to: part)
    let stub = StubTransport { _ in .data(200, [fileContent]) }
    _ = try await run(HuggingFaceDownloader(models: models, transport: stub), smallVariant(sha: nil))
    #expect(try Data(contentsOf: models.appending(path: "org/Tiny-GGUF/Tiny-Q4_K_M.gguf")) == fileContent)
}

@Test("S-015 Abbrechen lässt die .part-Datei liegen; ohne LM-Studio-Ordner beginnt kein Download")
func cancelKeepsPartFile() async throws {
    let models = try lmStudioFolder()
    let stub = StubTransport { _ in .data(200, [fileContent.prefix(400), fileContent.dropFirst(400)], holdAfter: 1) }
    let downloader = HuggingFaceDownloader(models: models, transport: stub)
    let task = Task {
        for try await progress in downloader.download(smallVariant(sha: nil)) where progress.completed >= 400 { break }
    }
    _ = await task.result
    let part = models.appending(path: "org/Tiny-GGUF/Tiny-Q4_K_M.gguf.part")
    #expect((try? Data(contentsOf: part)) == fileContent.prefix(400))
    #expect(!FileManager.default.fileExists(atPath: models.appending(path: "org/Tiny-GGUF/Tiny-Q4_K_M.gguf").path))

    let missing = HuggingFaceDownloader(models: models.appending(path: "gibt-es-nicht"), transport: stub)
    await #expect(throws: LoadProblem.lmStudioNotInstalled) { _ = try await run(missing, smallVariant(sha: nil)) }
}

@Test("S-015 Die geladene Datei wird an Größe und SHA-256 geprüft; stimmt die Prüfsumme nicht, bleibt nichts liegen")
func verifyChecksum() async throws {
    let models = try lmStudioFolder()
    let stub = StubTransport { _ in .data(200, [fileContent]) }
    let downloader = HuggingFaceDownloader(models: models, transport: stub)
    let last = try await run(downloader, smallVariant(sha: fileSHA))
    #expect(last?.phase == .done)
    let other = try lmStudioFolder()
    let wrong = HuggingFaceDownloader(models: other, transport: stub)
    await #expect(throws: LoadProblem.checksumMismatch("Tiny-Q4_K_M.gguf")) { _ = try await run(wrong, smallVariant(sha: shaA)) }
    #expect(!FileManager.default.fileExists(atPath: other.appending(path: "org/Tiny-GGUF/Tiny-Q4_K_M.gguf.part").path))
    #expect(!FileManager.default.fileExists(atPath: other.appending(path: "org/Tiny-GGUF/Tiny-Q4_K_M.gguf").path))
    // Too short: the part stays for the next time.
    let short = StubTransport { _ in .data(200, [fileContent.prefix(10)]) }
    await #expect(throws: LoadProblem.unfinished) { _ = try await run(HuggingFaceDownloader(models: other, transport: short), smallVariant(sha: nil)) }
    #expect((try? Data(contentsOf: other.appending(path: "org/Tiny-GGUF/Tiny-Q4_K_M.gguf.part")))?.count == 10)
}

@Test("S-015 Braucht ein Modell eine Anmeldung bei Hugging Face, endet der Download mit genau diesem Satz; ein fehlendes Repo und andere Fehler bekommen ihren eigenen")
func gatedRepoProblem() async throws {
    #expect(LoadProblem.fromHub(status: 401, headers: ["x-error-code": "GatedRepo"], repo: "meta-llama/Llama-3.2-1B", file: "model.safetensors")
            == .needsLogin("meta-llama/Llama-3.2-1B"))
    #expect(LoadProblem.needsLogin("meta-llama/Llama-3.2-1B").message.hasPrefix("Dieses Modell braucht eine Anmeldung bei Hugging Face."))
    // Hugging Face answers a repo that is not there with 401 too, without GatedRepo.
    #expect(LoadProblem.fromHub(status: 401, headers: [:], repo: "org/weg", file: "x.gguf") == .hubNotFound("x.gguf"))
    #expect(LoadProblem.fromHub(status: 503, headers: [:], repo: "org/repo", file: "x.gguf") == .hubHTTP(503))
    #expect(LoadProblem.from(URLError(.notConnectedToInternet), peer: .huggingFace).message
            == "Keine Verbindung zu huggingface.co. Prüfe die Internetverbindung und versuche es erneut.")

    let models = try lmStudioFolder()
    let stub = StubTransport { _ in .data(401, headers: ["x-error-code": "GatedRepo"], [Data("Access to model org/Tiny-GGUF is restricted.".utf8)]) }
    await #expect(throws: LoadProblem.needsLogin("org/Tiny-GGUF")) {
        _ = try await run(HuggingFaceDownloader(models: models, transport: stub), smallVariant(sha: nil))
    }
    #expect(!FileManager.default.fileExists(atPath: models.appending(path: "org/Tiny-GGUF/Tiny-Q4_K_M.gguf.part").path))
}

/// `/api/models?…&expand[]=…` as Hugging Face answers it (docs/research/hugging-face-api.md).
let searchAnswer = """
[{"_id":"66f457ed2dc07e76a1bde8d6","id":"bartowski/Llama-3.2-1B-Instruct-GGUF","gated":false,"downloads":302195,"pipeline_tag":"text-generation","tags":["gguf","llama","base_model:meta-llama/Llama-3.2-1B-Instruct"]},
 {"_id":"1","id":"meta-llama/Llama-Guard-GGUF","gated":"manual","downloads":5100,"pipeline_tag":"text-generation","tags":["gguf"]},
 {"_id":"2","id":"nomic-ai/nomic-embed-text-v1.5-GGUF","gated":false,"downloads":120000,"pipeline_tag":"sentence-similarity","tags":["gguf"]},
 {"_id":"3","id":"../böse","gated":false,"downloads":1,"tags":[]}]
"""

@Test("S-015 Die Suchergebnisse von Hugging Face werden mit Name, Format, Downloads und Anmeldung gelesen; GGUF und MLX zusammen, die meistgeladenen zuerst")
func hubSearchResults() async throws {
    let models = try HuggingFaceHub.parseSearch(Data(searchAnswer.utf8), format: "GGUF")
    #expect(models.map(\.name) == ["bartowski/Llama-3.2-1B-Instruct-GGUF", "meta-llama/Llama-Guard-GGUF", "nomic-ai/nomic-embed-text-v1.5-GGUF"])
    #expect(models.map(\.needsLogin) == [false, true, false])
    #expect(models.first?.id == "huggingface:bartowski/Llama-3.2-1B-Instruct-GGUF" && models.first?.format == "GGUF")
    #expect(models.first?.detailText == "302 Tsd. Downloads")
    #expect(models.last?.capabilities == ["Einbettung"])
    #expect(throws: LoadProblem.hubUnreadable) { () throws -> Void in _ = try HuggingFaceHub.parseSearch(Data("{}".utf8), format: "GGUF") }

    let mlx = #"[{"_id":"9","id":"lmstudio-community/Qwen3-14B-MLX-4bit","gated":false,"downloads":200000,"tags":["mlx"]}]"#
    let stub = StubTransport { request in
        let query = request.url?.query(percentEncoded: false) ?? ""
        return .body(200, Data((query.contains("filter=mlx") ? mlx : searchAnswer).utf8))
    }
    let found = try await HuggingFaceHub(transport: stub).search("llama 3")
    #expect(found.map(\.name).prefix(3) == ["bartowski/Llama-3.2-1B-Instruct-GGUF", "lmstudio-community/Qwen3-14B-MLX-4bit", "nomic-ai/nomic-embed-text-v1.5-GGUF"])
    let asked = stub.requests.compactMap { $0.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) } }
    #expect(asked.map(\.host) == ["huggingface.co", "huggingface.co"] && asked.allSatisfy { $0.path == "/api/models" })
    #expect(Set(asked.compactMap { $0.queryItems?.first { $0.name == "filter" }?.value }) == ["gguf", "mlx"])
    #expect(asked.allSatisfy { $0.queryItems?.contains(URLQueryItem(name: "search", value: "llama 3")) == true
        && $0.queryItems?.contains(URLQueryItem(name: "sort", value: "downloads")) == true
        && $0.queryItems?.contains(URLQueryItem(name: "expand[]", value: "gated")) == true })
}

@Test("S-015 Für ein Modell mit Anmeldung fragt KIFinder keine Varianten ab; sonst kommen sie aus dem Dateibaum")
func variantsOfHubModel() async throws {
    let stub = StubTransport { request in
        guard request.url?.path == "/api/models/bartowski/Llama-3.2-1B-Instruct-GGUF/tree/main" else { return .body(404, Data()) }
        return .body(200, Data(("[" + treeEntry("Llama-3.2-1B-Instruct-Q4_K_M.gguf", 807_694_464, sha: shaA) + "]").utf8))
    }
    let hub = HuggingFaceHub(transport: stub)
    let gated = CatalogModel(source: "huggingface", name: "meta-llama/Llama-Guard-GGUF", summary: "", format: "GGUF", needsLogin: true)
    await #expect(throws: LoadProblem.needsLogin("meta-llama/Llama-Guard-GGUF")) { _ = try await hub.variants(of: gated) }
    #expect(stub.requests.isEmpty)
    let open = CatalogModel(source: "huggingface", name: "bartowski/Llama-3.2-1B-Instruct-GGUF", summary: "", format: "GGUF")
    #expect(try await hub.variants(of: open).map(\.name) == ["Q4_K_M"])
    #expect(stub.requests.last?.url?.query == "recursive=true")
}

@Test("S-015 Eine halb geladene .part-Datei steht nicht in der Liste, erst die fertige Datei unter LM Studio")
func partFileIsNoModel() throws {
    let home = try makeTempFolder("hf-part")
    defer { try? FileManager.default.removeItem(at: home) }
    let folder = home.appending(path: ".lmstudio/models/org/Tiny-GGUF")
    let head = ggufBytes(pairs: textModelPairs(arch: "llama", name: "Tiny", sizeLabel: "1B", fileType: 15))
    _ = try writeFile(folder.appending(path: "Tiny-Q4_K_M.gguf.part"), bytes: head, size: 4_000)
    #expect(ModelSearch.run(home: home, environment: [:]).models.isEmpty)
    try FileManager.default.moveItem(at: folder.appending(path: "Tiny-Q4_K_M.gguf.part"), to: folder.appending(path: "Tiny-Q4_K_M.gguf"))
    let models = ModelSearch.run(home: home, environment: [:]).models
    #expect(models.map(\.program) == [.lmStudio] && models.first?.location.lastPathComponent == "Tiny-Q4_K_M.gguf")
}

@Test("S-015 Beginnt der Rest an einer anderen Stelle als am Ende der .part-Datei, wird sie verworfen statt verschoben weitergeschrieben")
func shiftedRangeIsDropped() async throws {
    let models = try lmStudioFolder()
    let part = models.appending(path: "org/Tiny-GGUF/Tiny-Q4_K_M.gguf.part")
    try FileManager.default.createDirectory(at: part.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fileContent.prefix(300).write(to: part)
    let stub = StubTransport { _ in .data(206, headers: ["content-range": "bytes 0-999/1000"], [fileContent]) }
    await #expect(throws: LoadProblem.unfinished) { _ = try await run(HuggingFaceDownloader(models: models, transport: stub), smallVariant(sha: nil)) }
    #expect(!FileManager.default.fileExists(atPath: part.path))
    // A GGUF repo without a GGUF file offers nothing; a 403 without GatedRepo is no login question.
    let tree = "[" + treeEntry("config.json", 900) + "," + treeEntry("model.safetensors", 2_000_000, sha: shaA) + "]"
    #expect(try HuggingFaceHub.parseTree(Data(tree.utf8), repo: "org/repo", format: "GGUF").isEmpty)
    #expect(LoadProblem.fromHub(status: 403, headers: [:], repo: "org/repo", file: "x.gguf") == .hubHTTP(403))
}
