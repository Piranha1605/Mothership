import Foundation

/// S-014: reads Ollama's pull progress (NDJSON, one JSON object per line) into a `DownloadProgress`.
/// Ollama reports one layer after the other (weights, template, license, parameters), each with
/// `digest`, `total` and `completed`; the percent counts every layer seen so far.
public struct OllamaPullReader: Sendable {
    /// Total and completed bytes per layer (by digest).
    private var layers: [String: (total: Int64, completed: Int64)] = [:]
    private var phase = DownloadProgress.Phase.preparing

    public init() {}

    private struct Line: Decodable {
        let status: String?
        let digest: String?
        let total: Int64?
        let completed: Int64?
        let error: String?
    }

    /// The progress after `line`; nil for an empty line. Throws the problem in an `{"error": …}` line.
    public mutating func read(_ line: String, variant: String) throws(LoadProblem) -> DownloadProgress? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let parsed = try? JSONDecoder().decode(Line.self, from: Data(trimmed.utf8)) else {
            throw .ollama(trimmed)
        }
        if let error = parsed.error { throw LoadProblem.fromOllama(error, variant: variant) }
        let status = parsed.status ?? ""
        if let digest = parsed.digest, let total = parsed.total {
            layers[digest] = (total, min(total, parsed.completed ?? 0))
            phase = .downloading
        } else if status == "success" {
            phase = .done
        } else if status.hasPrefix("verifying") || status.hasPrefix("writing") || status.hasPrefix("removing") {
            phase = .verifying
        }
        let total = layers.values.reduce(0) { $0 + $1.total }
        let completed = layers.values.reduce(0) { $0 + $1.completed }
        return DownloadProgress(phase: phase, completed: phase == .done ? total : completed, total: total)
    }
}

/// Ollama on this Mac, through its HTTP interface (127.0.0.1:11434). KIFinder only asks whether it runs
/// and lets it pull a variant; it never starts Ollama and never writes into Ollama's folder itself.
public struct OllamaServer: ModelDownloader {
    public static let defaultBase = URL(string: "http://127.0.0.1:11434")!
    /// Where people get Ollama („ollama.com öffnen“).
    public static let downloadPage = URL(string: "https://ollama.com/download")!

    /// Whether Ollama answers, and if not, whether it is on the Mac at all.
    public enum Status: Equatable, Sendable {
        case running(version: String)
        case notRunning
        case notInstalled
    }

    public var peer: LoadProblem.Peer { .ollama }
    private let base: URL
    private let transport: any HTTPTransport
    private let isInstalled: @Sendable () -> Bool

    /// `isInstalled` looks for Ollama on the Mac when it does not answer (a normal start: the app and the
    /// command in their usual places; a test run: the stand-in's state).
    public init(base: URL = OllamaServer.defaultBase, transport: any HTTPTransport, isInstalled: @escaping @Sendable () -> Bool) {
        self.base = base
        self.transport = transport
        self.isInstalled = isInstalled
    }

    /// Asks `GET /api/version` (two seconds at most). No answer: Ollama is not running, or not installed.
    public func status() async -> Status {
        struct Version: Decodable { let version: String }
        let request = URLRequest(url: base.appending(path: "api/version"), timeoutInterval: 2)
        if let reply = try? await transport.send(request), reply.status == 200,
           let version = try? JSONDecoder().decode(Version.self, from: reply.body) {
            return .running(version: version.version)
        }
        return isInstalled() ? .notRunning : .notInstalled
    }

    /// `POST /api/pull` with the variant; yields every new percent and phase, the bytes in between at most every `interval`,
    /// with the speed over the last seconds. Cancelling the reader closes the connection, which stops Ollama.
    public func download(_ variant: ModelVariant) -> AsyncThrowingStream<DownloadProgress, any Error> {
        let transport = transport, url = base.appending(path: "api/pull"), installed = isInstalled
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    // Long: Ollama stays silent while it checks a large download.
                    var request = URLRequest(url: url, timeoutInterval: 3_600)
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.httpBody = try JSONSerialization.data(withJSONObject: ["model": variant.reference, "stream": true])
                    let (status, lines) = try await transport.lines(request)
                    var reader = OllamaPullReader()
                    var meter = RateMeter()
                    let clock = ContinuousClock(), start = clock.now
                    var lastSent: ContinuousClock.Instant?
                    var lastPhase: DownloadProgress.Phase?
                    var lastPercent: Int?
                    var body: [String] = []
                    for try await line in lines {
                        guard status == 200 else { body.append(line); continue }
                        guard var progress = try reader.read(line, variant: variant.reference) else { continue }
                        let now = clock.now
                        progress.bytesPerSecond = meter.add(progress.completed, at: (now - start) / .seconds(1))
                        // Every new percent and phase at once (a stall must not hide the last one), else at most
                        // every `interval` for the bytes and the speed.
                        if progress.phase != lastPhase || progress.percent != lastPercent
                            || lastSent.map({ now - $0 >= Self.interval }) ?? true {
                            continuation.yield(progress)
                            lastSent = now
                            lastPhase = progress.phase
                            lastPercent = progress.percent
                        }
                        if progress.phase == .done { break }
                    }
                    // The reader cancelled: the stream just ends.
                    if Task.isCancelled { return continuation.finish(throwing: CancellationError()) }
                    if status != 200 {
                        // Ollama answers a refused pull with {"error": …} and a status other than 200.
                        var errorReader = OllamaPullReader()
                        for line in body { _ = try errorReader.read(line, variant: variant.reference) }
                        throw LoadProblem.ollama("Fehler \(status)")
                    }
                    if lastPhase != .done { throw LoadProblem.ollama("Der Download endete ohne Abschluss.") }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch let problem as LoadProblem {
                    continuation.finish(throwing: problem)
                } catch {
                    if Task.isCancelled { return continuation.finish(throwing: CancellationError()) }
                    let problem = LoadProblem.from(error, peer: .ollama)
                    continuation.finish(throwing: problem == .ollamaNotRunning && !installed() ? .ollamaNotInstalled : problem)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// How often the bar hears about a running download.
    static let interval: Duration = .milliseconds(250)
}
