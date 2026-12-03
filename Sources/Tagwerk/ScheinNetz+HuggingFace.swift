import CryptoKit
import Foundation
import KIFinderKit
import Synchronization

/// S-049 (aus KIFinders `TestFixture+LMStudio`): huggingface.co im Schein-Netz: die Suche (`/api/models`), die Dateibäume und
/// die Dateien selbst, wie in KIFinders docs/research/hugging-face-api.md. Mothership schreibt, was es lädt, in den
/// LM-Studio-Ordner des Suchheims in /tmp; das Schein-Netz selbst schreibt nichts.
extension ScheinNetz {
    struct HubFile {
        let path: String
        let size: Int
    }

    struct HubRepo {
        let id: String
        let format: String
        let downloads: Int
        let gated: Bool
        let base: String
        let pipeline: String
        let files: [HubFile]
        /// The GGUF head of its files: the list shows the loaded model with name and Modellgröße.
        var head: ModellFixture.Head { .text("llama", id.split(separator: "/").last.map(String.init) ?? id, "135M") }
    }

    static let hub: [HubRepo] = [
        HubRepo(id: "bartowski/Qwen3-14B-GGUF", format: "gguf", downloads: 412_118, gated: false, base: "Qwen/Qwen3-14B",
                pipeline: "text-generation", files: [
                    HubFile(path: "README.md", size: 7_512),
                    HubFile(path: "Qwen3-14B-Q2_K.gguf", size: 5_750_000_000),
                    HubFile(path: "Qwen3-14B-Q4_K_M.gguf", size: 9_000_000_000),
                    HubFile(path: "Qwen3-14B-Q6_K.gguf", size: 12_100_000_000),
                    HubFile(path: "Qwen3-14B-Q8_0.gguf", size: 15_700_000_000),
                    HubFile(path: "Qwen3-14B-bf16/Qwen3-14B-bf16-00001-of-00002.gguf", size: 19_800_000_000),
                    HubFile(path: "Qwen3-14B-bf16/Qwen3-14B-bf16-00002-of-00002.gguf", size: 9_700_000_000),
                    HubFile(path: "Qwen3-14B.imatrix", size: 8_000_000),
                ]),
        HubRepo(id: "lmstudio-community/Qwen3-14B-MLX-4bit", format: "mlx", downloads: 230_407, gated: false, base: "Qwen/Qwen3-14B",
                pipeline: "text-generation", files: [
                    HubFile(path: "config.json", size: 1_224),
                    HubFile(path: "model-00001-of-00002.safetensors", size: 5_360_000_000),
                    HubFile(path: "model-00002-of-00002.safetensors", size: 2_950_000_000),
                    HubFile(path: "tokenizer.json", size: 11_422_654),
                ]),
        HubRepo(id: "unsloth/SmolLM2-135M-Instruct-GGUF", format: "gguf", downloads: 98_360, gated: false,
                base: "HuggingFaceTB/SmolLM2-135M-Instruct", pipeline: "text-generation", files: [
                    HubFile(path: "SmolLM2-135M-Instruct-Q2_K.gguf", size: 88_200_000),
                    HubFile(path: "SmolLM2-135M-Instruct-Q4_K_M.gguf", size: 105_500_000),
                    HubFile(path: "SmolLM2-135M-Instruct-Q8_0.gguf", size: 144_800_000),
                ]),
        HubRepo(id: "google/gemma-3-4b-it-qat-q4_0-gguf", format: "gguf", downloads: 51_002, gated: true, base: "google/gemma-3-4b-it",
                pipeline: "image-text-to-text", files: [
                    HubFile(path: "gemma-3-4b-it-q4_0.gguf", size: 3_160_000_000),
                    HubFile(path: "mmproj-model-f16-4B.gguf", size: 851_000_000),
                ]),
    ]

    /// Files up to this size are served whole with their real SHA-256; bigger ones only ever run held (photos).
    static let servedWhole = 200_000_000

    private static let hashes = Mutex<[String: String]>([:])

    /// What each request to huggingface.co gets.
    static func hub(_ request: URLRequest, mode: Pull) -> StubTransport.Reply {
        guard let url = request.url else { return .failure(.badURL) }
        let parts = Array(url.pathComponents.dropFirst())
        if parts == ["api", "models"] {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let words = (items.first { $0.name == "search" }?.value ?? "").lowercased().split(separator: " ")
            let filter = items.first { $0.name == "filter" }?.value ?? ""
            let found = hub.filter { repo in repo.format == filter && words.allSatisfy { repo.id.lowercased().contains($0) } }
                .sorted { $0.downloads > $1.downloads }
            return .body(200, json(found.map(searchEntry)))
        }
        if parts.count == 6, parts[0] == "api", parts[1] == "models", parts[4] == "tree", parts[5] == "main",
           let repo = hub.first(where: { $0.id == "\(parts[2])/\(parts[3])" }) {
            return .body(200, json(repo.files.map { treeEntry($0, repo: repo) }))
        }
        if parts.count >= 5, parts[2] == "resolve", parts[3] == "main",
           let repo = hub.first(where: { $0.id == "\(parts[0])/\(parts[1])" }) {
            if repo.gated {
                return .data(401, headers: ["x-error-code": "GatedRepo"],
                             [Data("Access to model \(repo.id) is restricted. Please log in.".utf8)])
            }
            let path = parts.dropFirst(4).joined(separator: "/")
            guard let file = repo.files.first(where: { $0.path == path }) else {
                return .data(404, headers: ["x-error-code": "EntryNotFound"], [Data("Entry not found".utf8)])
            }
            return serve(file, of: repo, range: request.value(forHTTPHeaderField: "Range"), mode: mode)
        }
        return .data(401, headers: [:], [Data("Invalid username or password.".utf8)])
    }

    /// The file from the asked offset on (206) or whole (200); held: 8 pieces of 1 MB, then it waits.
    private static func serve(_ file: HubFile, of repo: HubRepo, range: String?, mode: Pull) -> StubTransport.Reply {
        let start = range.flatMap { Int($0.replacingOccurrences(of: "bytes=", with: "").replacingOccurrences(of: "-", with: "")) } ?? 0
        guard start < file.size else { return .data(416, [Data()]) }
        let headers = start > 0 ? ["content-range": "bytes \(start)-\(file.size - 1)/\(file.size)"] : [:]
        let status = start > 0 ? 206 : 200
        switch mode {
        case .hold:
            let pieces = (0..<8).map { content(of: file, repo: repo, from: start + $0 * piece, count: min(piece, file.size - start - $0 * piece)) }
            return .data(status, headers: headers, pieces.filter { !$0.isEmpty }, pause: .milliseconds(120), holdAfter: 8)
        case .complete:
            guard file.size <= servedWhole else { return .data(503, [Data()]) }
            let pieces = stride(from: start, to: file.size, by: piece).map {
                content(of: file, repo: repo, from: $0, count: min(piece, file.size - $0))
            }
            return .data(status, headers: headers, pieces)
        }
    }

    private static let piece = 1 << 20

    /// The bytes of a file: a GGUF head (so the search finds a model with its name), then zeros.
    private static func content(of file: HubFile, repo: HubRepo, from offset: Int, count: Int) -> Data {
        guard count > 0 else { return Data() }
        var data = Data(count: count)
        let head = file.path.hasSuffix(".gguf") ? ModellFixture.gguf(repo.head) : Data("{}".utf8)
        if offset < head.count {
            let length = min(head.count - offset, count)
            data.replaceSubrange(0..<length, with: head[offset..<(offset + length)])
        }
        return data
    }

    /// The real SHA-256 of a file served whole; a made-up one for the big files only photos load.
    private static func sha256(of file: HubFile, repo: HubRepo) -> String {
        guard file.size <= servedWhole else { return String(repeating: "5e", count: 32) }
        let key = "\(repo.id)/\(file.path)"
        if let known = hashes.withLock({ $0[key] }) { return known }
        var hasher = SHA256()
        for offset in stride(from: 0, to: file.size, by: piece) {
            hasher.update(data: content(of: file, repo: repo, from: offset, count: min(piece, file.size - offset)))
        }
        let hash = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        hashes.withLock { $0[key] = hash }
        return hash
    }

    private static func searchEntry(_ repo: HubRepo) -> [String: Any] {
        ["_id": String(repo.id.hashValue, radix: 16), "id": repo.id, "downloads": repo.downloads,
         "gated": repo.gated ? "manual" : false as Any, "pipeline_tag": repo.pipeline,
         "tags": [repo.format, "base_model:quantized:\(repo.base)", "region:us"]]
    }

    private static func treeEntry(_ file: HubFile, repo: HubRepo) -> [String: Any] {
        var entry: [String: Any] = ["type": "file", "oid": "b051f4c2f436ec1c3853bc2b440f49c6b12dc075", "size": file.size, "path": file.path]
        if file.size > 1_000_000 { entry["lfs"] = ["oid": sha256(of: file, repo: repo), "size": file.size, "pointerSize": 134] }
        return entry
    }

    private static func json(_ object: Any) -> Data {
        (try? JSONSerialization.data(withJSONObject: object)) ?? Data("[]".utf8)
    }
}

extension ModellFixture {
    /// S-015: LM Studio „not installed“ in the test home: its two folders move aside (only in /tmp).
    static func hideLMStudio(home: URL) {
        moveLMStudio(home: home, from: "", to: "-versteckt")
    }

    /// S-015: LM Studio's folders back.
    static func showLMStudio(home: URL) {
        moveLMStudio(home: home, from: "-versteckt", to: "")
    }

    private static func moveLMStudio(home: URL, from: String, to: String) {
        guard ModelleTestModus.isOn, SearchHome.isInTmp(home) else { return }
        for folder in [".lmstudio", ".cache/lm-studio"] {
            let source = home.appending(path: folder + from), destination = home.appending(path: folder + to)
            guard FileManager.default.fileExists(atPath: source.path) else { continue }
            try? FileManager.default.moveItem(at: source, to: destination)
        }
    }

    /// S-015: a `.part` file of `bytes` (sparse), as a cancelled download leaves it.
    static func seedPart(models: URL, repo: String, file: String, bytes: Int) {
        guard ModelleTestModus.isOn, SearchHome.isInTmp(models), let target = LMStudioLayout.target(repo: repo, file: file, in: models),
              let fake = ScheinNetz.hub.first(where: { $0.id == repo }) else { return }
        save(target.deletingLastPathComponent().appending(path: target.lastPathComponent + ".part"),
             file.hasSuffix(".gguf") ? gguf(fake.head) : Data(), size: bytes)
    }
}
