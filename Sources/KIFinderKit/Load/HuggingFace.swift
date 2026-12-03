import CryptoKit
import Foundation
import Synchronization

/// S-015: where a model from Hugging Face lands in LM Studio's models folder: `<org>/<repo>/<datei>`,
/// as LM Studio lays out its own downloads (docs/research/anbieter-und-speicherorte.md).
public enum LMStudioLayout {
    /// Where people get LM Studio („lmstudio.ai öffnen“).
    public static let downloadPage = URL(string: "https://lmstudio.ai/download")!
    /// The file `file` (a path in the repo, „BF16/x-00001-of-00002.gguf“) of `repo` („org/repo“) in `models`, with the
    /// repo's folders kept, as LM Studio keeps split models; nil when a part of the path is not a plain name.
    public static func target(repo: String, file: String, in models: URL) -> URL? {
        guard HuggingFaceHub.isRepo(repo) else { return nil }
        let parts = file.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !parts.isEmpty, parts.allSatisfy(isFileName) else { return nil }
        return models.appending(path: repo, directoryHint: .isDirectory).appending(path: file, directoryHint: .notDirectory)
    }

    /// „org/repo“ of a Hugging Face variant („org/repo/datei.gguf“ or „org/repo“).
    public static func repo(of variant: ModelVariant) -> String {
        variant.reference.split(separator: "/").prefix(2).joined(separator: "/")
    }

    /// Where a loaded variant lies: its (first) file, or the folder of a whole repo; nil for no Hugging Face variant.
    public static func place(of variant: ModelVariant, in models: URL) -> URL? {
        guard let first = variant.files.first else { return nil }
        let repo = repo(of: variant)
        return variant.reference.split(separator: "/").count > 2 ? target(repo: repo, file: first.path, in: models) : folder(repo: repo, in: models)
    }

    /// The folder a whole repo lands in (an MLX model): `<org>/<repo>`.
    public static func folder(repo: String, in models: URL) -> URL? {
        HuggingFaceHub.isRepo(repo) ? models.appending(path: repo, directoryHint: .isDirectory) : nil
    }

    /// A name as Hugging Face allows it in a path, never „..“ or a hidden name.
    static func isFileName(_ name: String) -> Bool {
        name.range(of: #"^[A-Za-z0-9_][A-Za-z0-9._+-]*$"#, options: .regularExpression) != nil && !name.contains("..")
    }
}

/// S-015: Hugging Face's public interface (docs/research/hugging-face-api.md), without an account.
public struct HuggingFaceHub: ModelCatalog {
    public static let site = URL(string: "https://huggingface.co")!
    /// `CatalogModel.source` of its models.
    public static let source = "huggingface"

    private let transport: any HTTPTransport

    public init(transport: any HTTPTransport) {
        self.transport = transport
    }

    /// The formats LM Studio loads, as Hugging Face tags them, with the name the app shows.
    static let formats = [("gguf", "GGUF"), ("mlx", "MLX")]

    /// GGUF and MLX models fitting `query` (without words: the most loaded ones), 20 of each, together by downloads.
    public func search(_ query: String) async throws -> [CatalogModel] {
        let words = query.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var found: [CatalogModel] = []
        for (tag, format) in Self.formats {
            let data = try await fetch(Self.searchURL(words, filter: tag))
            found += try Self.parseSearch(data, format: format)
        }
        // A repo tagged both gguf and mlx comes once.
        var seen = Set<String>()
        found = found.filter { seen.insert($0.id).inserted }
        return found.enumerated().sorted { ($0.element.downloads ?? 0, -$0.offset) > ($1.element.downloads ?? 0, -$1.offset) }.map(\.element)
    }

    /// `/api/models?search=…&filter=gguf&sort=downloads&direction=-1&limit=20&expand[]=…`.
    public static func searchURL(_ words: String, filter: String) -> URL {
        var components = URLComponents(url: site.appending(path: "api/models"), resolvingAgainstBaseURL: false)!
        var items = [URLQueryItem(name: "filter", value: filter), URLQueryItem(name: "sort", value: "downloads"),
                     URLQueryItem(name: "direction", value: "-1"), URLQueryItem(name: "limit", value: "20")]
        if !words.isEmpty { items.insert(URLQueryItem(name: "search", value: words), at: 0) }
        items += ["downloads", "gated", "pipeline_tag", "tags"].map { URLQueryItem(name: "expand[]", value: $0) }
        components.queryItems = items
        return components.url!
    }

    /// The variants from the repo's file tree; a repo that needs a login is not asked.
    public func variants(of model: CatalogModel) async throws -> [ModelVariant] {
        if model.needsLogin { throw LoadProblem.needsLogin(model.name) }
        guard Self.isRepo(model.name) else { throw LoadProblem.hubUnreadable }
        var components = URLComponents(url: Self.site.appending(path: "api/models/\(model.name)/tree/main"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "recursive", value: "true")]
        return try Self.parseTree(try await fetch(components.url!), repo: model.name, format: model.format)
    }

    /// An answer of the Hub as data; a status other than 200 and a failed connection become a `LoadProblem`.
    private func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // A plain name, nothing about the person or the Mac.
        request.setValue("Mothership", forHTTPHeaderField: "User-Agent")
        let reply: HTTPReply
        do {
            reply = try await transport.send(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw LoadProblem.from(error, peer: .huggingFace)
        }
        guard reply.status == 200 else { throw LoadProblem.hubHTTP(reply.status) }
        return reply.body
    }

    /// The results of `/api/models` for one format; names that are no plain „org/repo“ are left out.
    public static func parseSearch(_ data: Data, format: String) throws(LoadProblem) -> [CatalogModel] {
        struct Gated: Decodable {
            let value: Bool
            init(from decoder: any Decoder) throws {
                let container = try decoder.singleValueContainer()
                // false, or „auto“ / „manual“.
                value = (try? container.decode(Bool.self)) ?? ((try? container.decode(String.self)).map { !$0.isEmpty } ?? false)
            }
        }
        struct Result: Decodable {
            let id: String
            let downloads: Int?
            let gated: Gated?
            let pipeline_tag: String?
            let tags: [String]?
        }
        guard let results = try? JSONDecoder().decode([Result].self, from: data) else { throw .hubUnreadable }
        return results.filter { isRepo($0.id) }.map { result in
            let base = result.tags?.lazy.compactMap { tag in
                tag.hasPrefix("base_model:") ? tag.split(separator: ":").last.map(String.init) : nil
            }.first
            return CatalogModel(source: source, name: result.id, summary: base.map { "Fassung von \($0)" } ?? "",
                                capabilities: result.pipeline_tag.flatMap { pipelineWords[$0] }.map { [$0] } ?? [],
                                downloads: result.downloads, format: format, needsLogin: result.gated?.value ?? false)
        }
    }

    /// What a model does, as Hugging Face's `pipeline_tag` says it, in the app's words.
    private static let pipelineWords = ["image-text-to-text": "Bilder", "sentence-similarity": "Einbettung",
                                        "feature-extraction": "Einbettung", "automatic-speech-recognition": "Audio",
                                        "text-to-image": "Bild"]

    /// „org/repo“ as the Hub writes model names; never a path that leaves its folder.
    public static func isRepo(_ name: String) -> Bool {
        let parts = name.split(separator: "/", omittingEmptySubsequences: false)
        return parts.count == 2 && parts.allSatisfy { LMStudioLayout.isFileName(String($0)) }
    }

    /// `https://huggingface.co/<org>/<repo>/resolve/main/<datei>`, which forwards to Hugging Face's file servers.
    public static func resolveURL(repo: String, path: String) -> URL {
        site.appending(path: repo).appending(path: "resolve/main").appending(path: path)
    }

    /// The variants in a repo's file tree (`/api/models/<repo>/tree/main?recursive=true`).
    /// A GGUF repo has one variant per Komprimierungsstufe (the parts of a split file are one), smallest first,
    /// without Bild-Projektor and imatrix; any other repo (MLX) is one variant with every file but `.gitattributes`.
    public static func parseTree(_ data: Data, repo: String, format: String?) throws(LoadProblem) -> [ModelVariant] {
        struct Entry: Decodable {
            struct LFS: Decodable { let oid: String }
            let type: String
            let path: String
            let size: Int64?
            let lfs: LFS?
        }
        guard isRepo(repo), let entries = try? JSONDecoder().decode([Entry].self, from: data) else { throw .hubUnreadable }
        let files = entries.filter { $0.type == "file" && $0.path != ".gitattributes" }.map { entry in
            VariantFile(path: entry.path, size: entry.size ?? 0,
                        sha256: entry.lfs?.oid.range(of: #"^[0-9a-f]{64}$"#, options: .regularExpression) != nil ? entry.lfs?.oid : nil)
        }
        let weights = files.filter { isGGUFVariantFile($0.path) }
        // A GGUF repo without a GGUF file has nothing LM Studio loads.
        if format == "GGUF" && weights.isEmpty { return [] }
        guard format != "MLX", !weights.isEmpty else {
            guard !files.isEmpty else { return [] }
            return [ModelVariant(reference: repo, name: mlxName(repo), size: files.reduce(0) { $0 + $1.size },
                                 files: files.sorted { order($0.path) < order($1.path) })]
        }
        // The parts „-00001-of-00002“ of one file form one variant.
        var groups: [String: [VariantFile]] = [:]
        for file in weights {
            let key = file.path.replacingOccurrences(of: #"-[0-9]{5}-of-[0-9]{5}(?=\.gguf$)"#, with: "", options: [.regularExpression, .caseInsensitive])
            groups[key, default: []].append(file)
        }
        return groups.map { key, parts in
            let parts = parts.sorted { $0.path < $1.path }
            return ModelVariant(reference: "\(repo)/\(parts[0].path)", name: quantization(of: key),
                                size: parts.reduce(0) { $0 + $1.size }, files: parts)
        }
        .sorted { ($0.size ?? 0, $0.name) < ($1.size ?? 0, $1.name) }
    }

    /// A GGUF file that is a model of its own: not a Bild-Projektor, not the imatrix of a quantization.
    static func isGGUFVariantFile(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent.lowercased()
        return name.hasSuffix(".gguf") && !name.contains("mmproj") && !name.hasPrefix("imatrix")
    }

    /// The Komprimierungsstufe in a file name: „Qwen3-8B-UD-Q4_K_XL.gguf“ → „UD-Q4_K_XL“; else the name without „.gguf“.
    static func quantization(of path: String) -> String {
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let pattern = #"(?i)(UD-)?(I?Q[0-9]+(_[A-Z0-9]+)*|BF16|F16|F32|MXFP4(_[A-Z0-9]+)*|TQ[0-9]_[0-9])$"#
        guard let range = name.range(of: pattern, options: .regularExpression) else { return name }
        return name[range].uppercased()
    }

    /// „…-MLX-4bit“ → „MLX 4 Bit“.
    static func mlxName(_ repo: String) -> String {
        guard let range = repo.range(of: #"(?i)([0-9]+)-?bit"#, options: .regularExpression) else { return "MLX" }
        return "MLX \(repo[range].filter(\.isNumber)) Bit"
    }

    /// Download order of a whole repo: weights first, then small files, config.json last, so the folder
    /// becomes a model (for KIFinder and LM Studio) only when everything is there.
    static func order(_ path: String) -> (Int, String) {
        if path == "config.json" { return (2, path) }
        let lower = path.lowercased()
        return (lower.hasSuffix(".safetensors") || lower.hasSuffix(".gguf") ? 0 : 1, path)
    }
}

/// S-015: whether a variant fits the Mac's Arbeitsspeicher, by a rule of thumb (docs/DECISIONS.md).
public enum MemoryFit: Equatable, Sendable {
    case fits
    case tight
    case tooBig

    /// A model needs about its file size plus a fifth (context and working memory) while it runs. macOS lets the
    /// graphics use about three quarters of the Arbeitsspeicher (docs/research/hugging-face-api.md, Q8): up to there
    /// it fits, up to all of it it is tight, beyond it is too big. In whole numbers: 1,2 · size ≤ 0,75 · memory.
    public static func of(size: Int64, memory: UInt64) -> MemoryFit {
        let size = UInt64(max(0, size))
        if size * 24 <= memory * 15 { return .fits }
        if size * 6 <= memory * 5 { return .tight }
        return .tooBig
    }

    /// The short line under the variant, where the Inspektor is narrow: „Passt in 16 GB“.
    public func label(memory: UInt64) -> String {
        let total = SizeText.memory(memory)
        switch self {
        case .fits: return "Passt in \(total)"
        case .tight: return "Knapp für \(total)"
        case .tooBig: return "Zu groß für \(total)"
        }
    }

    /// The whole sentence (tooltip, VoiceOver), with the Mac's memory as the system names it („16 GB“).
    public func text(memory: UInt64) -> String {
        let total = SizeText.memory(memory)
        switch self {
        case .fits: return "Passt in den Arbeitsspeicher (\(total))"
        case .tight: return "Knapp: braucht fast den ganzen Arbeitsspeicher (\(total))"
        case .tooBig: return "Zu groß für den Arbeitsspeicher (\(total))"
        }
    }
}

/// S-015: loads a variant from Hugging Face into LM Studio's models folder, `<org>/<repo>/<datei>`.
/// Each file is written as `<datei>.part` first; Abbrechen leaves it, and the next download goes on from its end
/// (`Range`). At the end the size and, where Hugging Face names one, the SHA-256 are checked, then it is renamed.
public struct HuggingFaceDownloader: ModelDownloader {
    public var peer: LoadProblem.Peer { .huggingFace }
    /// LM Studio's models folder.
    public let models: URL
    private let transport: any HTTPTransport

    public init(models: URL, transport: any HTTPTransport) {
        self.models = models
        self.transport = transport
    }

    /// Bytes of the variant already in LM Studio's folder: finished files and `.part` files („Fortsetzen“).
    public func bytesOnDisk(of variant: ModelVariant) -> Int64 {
        let repo = LMStudioLayout.repo(of: variant)
        return variant.files.reduce(0) { sum, file in
            guard let target = LMStudioLayout.target(repo: repo, file: file.path, in: models) else { return sum }
            if let size = Self.size(of: target), size == file.size { return sum + size }
            return sum + min(file.size, Self.size(of: Self.part(target)) ?? 0)
        }
    }

    public func download(_ variant: ModelVariant) -> AsyncThrowingStream<DownloadProgress, any Error> {
        let models = models, transport = transport
        return AsyncThrowingStream { continuation in
            let task = Task.detached {
                do {
                    try await Self.run(variant, models: models, transport: transport) { continuation.yield($0) }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch let problem as LoadProblem {
                    continuation.finish(throwing: Task.isCancelled ? CancellationError() : problem)
                } catch {
                    continuation.finish(throwing: Task.isCancelled ? CancellationError() : LoadProblem.from(error, peer: .huggingFace))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// The variants being written right now: a second download of the same variant waits until the first has
    /// stopped writing (after Abbrechen the writer may still be in its last piece or in the SHA-256).
    private static let writing = Mutex<Set<String>>([])

    private static func run(_ variant: ModelVariant, models: URL, transport: any HTTPTransport,
                            yield: @Sendable (DownloadProgress) -> Void) async throws {
        guard ModelSearch.isFolder(models) else { throw LoadProblem.lmStudioNotInstalled }
        let key = models.appending(path: variant.reference).path
        while !writing.withLock({ $0.insert(key).inserted }) {
            try await Task.sleep(for: .milliseconds(50))
        }
        defer { _ = writing.withLock { $0.remove(key) } }
        let repo = LMStudioLayout.repo(of: variant)
        let targets = try variant.files.map { file -> (VariantFile, URL) in
            guard let target = LMStudioLayout.target(repo: repo, file: file.path, in: models) else { throw LoadProblem.hubUnreadable }
            return (file, target)
        }
        let total = variant.files.reduce(0) { $0 + $1.size }
        var done: Int64 = 0
        var meter = RateMeter()
        let clock = ContinuousClock(), start = clock.now
        var lastSent: ContinuousClock.Instant?
        var lastPercent: Int?
        yield(DownloadProgress(phase: .preparing, total: total))
        for (file, target) in targets {
            if size(of: target) == file.size {
                done += file.size
                continue
            }
            let part = part(target)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            var offset = resumeOffset(partSize: size(of: part), expected: file.size)
            if offset == 0 { try? FileManager.default.removeItem(at: part) }
            if offset < file.size {
                var request = URLRequest(url: HuggingFaceHub.resolveURL(repo: repo, path: file.path), timeoutInterval: 60)
                request.setValue("Mothership", forHTTPHeaderField: "User-Agent")
                if offset > 0 { request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range") }
                let reply = try await transport.chunks(request)
                switch reply.status {
                case 206 where offset > 0:
                    // The rest must start where the part ends; anything else would shift the file.
                    if let range = reply.headers["content-range"], !range.hasPrefix("bytes \(offset)-") {
                        try? FileManager.default.removeItem(at: part)
                        throw LoadProblem.unfinished
                    }
                case 200: offset = 0
                default: throw LoadProblem.fromHub(status: reply.status, headers: reply.headers, repo: repo, file: file.path)
                }
                if !FileManager.default.fileExists(atPath: part.path) || offset == 0 {
                    guard FileManager.default.createFile(atPath: part.path, contents: nil) else {
                        throw LoadProblem.writeFailed(part.lastPathComponent)
                    }
                }
                let handle = try FileHandle(forWritingTo: part)
                defer { try? handle.close() }
                try handle.truncate(atOffset: UInt64(offset))
                try handle.seekToEnd()
                for try await chunk in reply.chunks {
                    try Task.checkCancellation()
                    do {
                        try handle.write(contentsOf: chunk)
                    } catch {
                        throw (error as NSError).code == Int(ENOSPC) || (error as NSError).code == NSFileWriteOutOfSpaceError
                            ? LoadProblem.diskFull : LoadProblem.writeFailed(part.lastPathComponent)
                    }
                    offset += Int64(chunk.count)
                    var progress = DownloadProgress(phase: .downloading, completed: done + min(offset, file.size), total: total)
                    let now = clock.now
                    progress.bytesPerSecond = meter.add(progress.completed, at: (now - start) / .seconds(1))
                    if progress.percent != lastPercent || lastSent.map({ now - $0 >= interval }) ?? true {
                        yield(progress)
                        lastSent = now
                        lastPercent = progress.percent
                    }
                }
                try Task.checkCancellation()
            }
            // Too short: the part stays and the next download goes on from its end; too long: it is broken.
            let written = size(of: part) ?? 0
            if written > file.size {
                try? FileManager.default.removeItem(at: part)
                throw LoadProblem.checksumMismatch((file.path as NSString).lastPathComponent)
            }
            guard written == file.size else { throw LoadProblem.unfinished }
            if let sha = file.sha256 {
                yield(DownloadProgress(phase: .verifying, completed: done + file.size, total: total))
                guard try sha256(of: part) == sha else {
                    try? FileManager.default.removeItem(at: part)
                    throw LoadProblem.checksumMismatch((file.path as NSString).lastPathComponent)
                }
            }
            try? FileManager.default.removeItem(at: target)
            do {
                try FileManager.default.moveItem(at: part, to: target)
            } catch {
                throw LoadProblem.writeFailed(target.lastPathComponent)
            }
            done += file.size
        }
        yield(DownloadProgress(phase: .done, completed: total, total: total))
    }

    /// Where a download goes on: the end of the `.part` file, or 0 when there is none or it is longer than the file.
    public static func resumeOffset(partSize: Int64?, expected: Int64) -> Int64 {
        guard let partSize, partSize <= expected else { return 0 }
        return partSize
    }

    /// „<datei>.part“ next to the file.
    static func part(_ target: URL) -> URL {
        target.deletingLastPathComponent().appending(path: target.lastPathComponent + ".part")
    }

    static func size(of url: URL) -> Int64? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
    }

    /// The SHA-256 of a file, read in pieces of 4 MB.
    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let data = try handle.read(upToCount: 1 << 22), !data.isEmpty {
            try Task.checkCancellation()
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// How often the bar hears about a running download.
    static let interval: Duration = .milliseconds(250)
}
