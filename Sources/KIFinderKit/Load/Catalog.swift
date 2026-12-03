import Foundation

/// S-014: a model offered for download, as a search lists it (the Ollama-Bibliothek; from S-015 Hugging Face).
public struct CatalogModel: Identifiable, Hashable, Sendable {
    /// Unique across sources: „ollama:qwen3“.
    public var id: String { "\(source):\(name)" }
    /// Where it comes from: „ollama“ (S-015: „huggingface“).
    public let source: String
    /// The name the source uses: „qwen3“ (S-015: „org/repo“).
    public let name: String
    public let summary: String
    /// Modellgrößen as the person reads them: „0.6B“, „8B“, „E2B“.
    public let sizes: [String]
    /// What the model can do, in German: „Werkzeuge“, „Denken“, „Bilder“.
    public let capabilities: [String]
    public let downloads: Int?
    public let variantCount: Int?
    /// S-015: the **Format** of its files on Hugging Face: „GGUF“ or „MLX“.
    public let format: String?
    /// S-015: Hugging Face lets only people who are logged in and agreed load it (a „gated“ repo).
    public let needsLogin: Bool
    /// S-015: the model comes from Hugging Face (and loads into LM Studio).
    public var isOnHub: Bool { source == HuggingFaceHub.source }

    public init(source: String, name: String, summary: String, sizes: [String] = [], capabilities: [String] = [],
                downloads: Int? = nil, variantCount: Int? = nil, format: String? = nil, needsLogin: Bool = false) {
        self.source = source
        self.name = name
        self.summary = summary
        self.sizes = sizes
        self.capabilities = capabilities
        self.downloads = downloads
        self.variantCount = variantCount
        self.format = format
        self.needsLogin = needsLogin
    }
}

/// A **Variante**: one loadable form of a model with its **Downloadgröße**.
public struct ModelVariant: Identifiable, Hashable, Sendable {
    public var id: String { reference }
    /// What the downloader needs: „qwen3:0.6b“ (S-015: „org/repo/datei.gguf“).
    public let reference: String
    /// What the person reads: „0.6b“.
    public let name: String
    /// Bytes, nil when unknown.
    public let size: Int64?
    /// „40K“ as the source writes it.
    public let context: String?
    /// The weights' digest (Ollama: 12 hex digits); equal digests are the same download.
    public let digest: String?
    /// S-015: the files a download writes (Hugging Face); empty when the program fetches them itself (Ollama).
    public let files: [VariantFile]

    public init(reference: String, name: String, size: Int64?, context: String? = nil, digest: String? = nil,
                files: [VariantFile] = []) {
        self.reference = reference
        self.name = name
        self.size = size
        self.context = context
        self.digest = digest
        self.files = files
    }
}

extension ModelVariant {
    /// What the bar, the menu and messages call it: Ollama's „qwen3:0.6b“; for Hugging Face the file
    /// („Qwen3-14B-Q4_K_M.gguf“) or, for a whole repo, its name („Qwen3-14B-MLX-4bit“).
    public var title: String {
        guard !files.isEmpty else { return reference }
        return reference.split(separator: "/").last.map(String.init) ?? reference
    }
}

/// S-015: one file of a variant on Hugging Face, with its size and, for large files, its SHA-256.
public struct VariantFile: Hashable, Sendable {
    /// The path in the repo: „Llama-3.2-1B-Instruct-Q4_K_M.gguf“, „BF16/x-00001-of-00002.gguf“.
    public let path: String
    public let size: Int64
    /// 64 hex digits (`lfs.oid`); nil for small files Hugging Face keeps in Git.
    public let sha256: String?

    public init(path: String, size: Int64, sha256: String? = nil) {
        self.path = path
        self.size = size
        self.sha256 = sha256
    }
}

/// Searching a source of models.
public protocol ModelCatalog: Sendable {
    /// Models fitting `query`; an empty query lists the most popular ones.
    func search(_ query: String) async throws -> [CatalogModel]
    func variants(of model: CatalogModel) async throws -> [ModelVariant]
}

/// Getting a variant onto the Mac. The stream ends after a progress with phase `.done`;
/// it throws `LoadProblem` when the download fails, and stops when the reader cancels.
public protocol ModelDownloader: Sendable {
    /// Who a failed connection was talking to, for errors that are no `LoadProblem` yet.
    var peer: LoadProblem.Peer { get }
    func download(_ variant: ModelVariant) -> AsyncThrowingStream<DownloadProgress, any Error>
}

/// S-015: the **Programm** a model is loaded for on the Laden page; each has its own source of models.
public enum LoadTarget: String, CaseIterable, Identifiable, Sendable {
    /// The Ollama-Bibliothek, loaded through the running Ollama.
    case ollama
    /// Hugging Face, loaded by KIFinder into LM Studio's models folder.
    case lmStudio

    public var id: String { rawValue }
    public var program: Program { self == .ollama ? .ollama : .lmStudio }
}

/// Where a download stands.
public struct DownloadProgress: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        /// Asking for the manifest, before bytes flow.
        case preparing
        case downloading
        /// Checking the files (Ollama: sha256).
        case verifying
        case done
    }

    public var phase: Phase
    public var completed: Int64
    public var total: Int64
    public var bytesPerSecond: Double?

    public init(phase: Phase, completed: Int64 = 0, total: Int64 = 0, bytesPerSecond: Double? = nil) {
        self.phase = phase
        self.completed = completed
        self.total = total
        self.bytesPerSecond = bytesPerSecond
    }

    /// 0 to 100, rounded down; 100 only when done. Nil while nothing is known.
    public var percent: Int? {
        if phase == .done { return 100 }
        guard total > 0 else { return nil }
        return min(99, Int(completed * 100 / total))
    }

    /// The line in the bar: „42 % · 220 MB von 523 MB · 12,5 MB/s“.
    public var text: String {
        switch phase {
        case .preparing: return "Bereite vor …"
        case .verifying: return "Prüfe die Dateien …"
        case .done: return "Fertig"
        case .downloading:
            var parts: [String] = []
            if let percent { parts.append("\(percent) %") }
            if total > 0 { parts.append("\(SizeText.format(completed)) von \(SizeText.format(total))") }
            if let bytesPerSecond, bytesPerSecond > 0 { parts.append("\(SizeText.format(Int64(bytesPerSecond)))/s") }
            return parts.isEmpty ? "Lade …" : parts.joined(separator: " · ")
        }
    }
}

/// S-014: bytes per second over the last few seconds of a download, so the speed follows
/// what happens now and not the whole run.
public struct RateMeter: Sendable {
    private var samples: [(time: Double, bytes: Int64)] = []
    /// How far back the speed looks.
    public let window: Double

    public init(window: Double = 3) {
        self.window = window
    }

    /// Adds the bytes done so far at `time` (seconds, any start) and returns the speed, nil until
    /// at least half a second lies between the oldest and the newest sample.
    public mutating func add(_ bytes: Int64, at time: Double) -> Double? {
        samples.append((time, bytes))
        samples.removeAll { $0.time < time - window }
        guard let first = samples.first, time - first.time >= 0.5 else { return nil }
        return Double(bytes - first.bytes) / (time - first.time)
    }
}

extension CatalogModel {
    /// The line under a result: „0.6B, 8B, 235B · 58 Varianten · 45,3 Mio. Downloads“.
    public var detailText: String {
        var parts: [String] = []
        if !sizes.isEmpty { parts.append(sizes.joined(separator: ", ")) }
        if let variantCount { parts.append(variantCount == 1 ? "1 Variante" : "\(variantCount) Varianten") }
        if let downloads { parts.append("\(Self.count(downloads)) Downloads") }
        return parts.joined(separator: " · ")
    }

    /// „950“, „281 Tsd.“, „45,3 Mio.“, „1,2 Mrd.“: one decimal below 100 of a unit, none from 100 on.
    static func count(_ value: Int) -> String {
        let german = Locale(identifier: "de_DE")
        func short(_ number: Double, _ unit: String) -> String {
            let digits = number >= 100 ? 0 : 1
            return number.formatted(.number.precision(.fractionLength(0...digits)).locale(german)) + " " + unit
        }
        switch value {
        case ..<1_000: return "\(value)"
        case ..<1_000_000: return short(Double(value) / 1e3, "Tsd.")
        case ..<1_000_000_000: return short(Double(value) / 1e6, "Mio.")
        default: return short(Double(value) / 1e9, "Mrd.")
        }
    }
}
