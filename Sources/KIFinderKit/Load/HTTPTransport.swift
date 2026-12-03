import Foundation
import Synchronization

/// S-014: the system boundary to the network. Everything KIFinder sends over HTTP (the Ollama-Bibliothek
/// on ollama.com, the local Ollama, from S-015 Hugging Face) goes through this protocol. A normal start
/// passes `URLSessionTransport`; unit tests and every test run of the app pass `StubTransport`, so no
/// test ever reaches the internet or the person's own Ollama.
public protocol HTTPTransport: Sendable {
    /// The whole answer.
    func send(_ request: URLRequest) async throws -> HTTPReply
    /// The answer line by line as it arrives (Ollama's NDJSON progress).
    func lines(_ request: URLRequest) async throws -> (status: Int, lines: AsyncThrowingStream<String, any Error>)
    /// S-015: the answer in pieces as they arrive, with its headers (names in lower case), for files of many gigabytes.
    func chunks(_ request: URLRequest) async throws -> HTTPStream
}

/// S-015: an answer that arrives in pieces.
public struct HTTPStream: Sendable {
    public let status: Int
    /// Header names in lower case („content-range“, „x-error-code“).
    public let headers: [String: String]
    public let chunks: AsyncThrowingStream<Data, any Error>

    public init(status: Int, headers: [String: String], chunks: AsyncThrowingStream<Data, any Error>) {
        self.status = status
        self.headers = headers
        self.chunks = chunks
    }
}

public struct HTTPReply: Sendable {
    public let status: Int
    public let body: Data

    public init(status: Int, body: Data) {
        self.status = status
        self.body = body
    }
}

/// The real network: an ephemeral session (no cookies, no cache, nothing stored on disk).
/// Mothership (S-048): `follows` decides each redirect; one it refuses ends the request with the redirect's answer.
public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession
    private let redirects: RedirectFilter

    public init(follows: @escaping @Sendable (URL) -> Bool = { _ in true }) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
        redirects = RedirectFilter(follows: follows)
    }

    public func send(_ request: URLRequest) async throws -> HTTPReply {
        let (data, response) = try await session.data(for: request, delegate: redirects)
        return HTTPReply(status: (response as? HTTPURLResponse)?.statusCode ?? 0, body: data)
    }

    public func lines(_ request: URLRequest) async throws -> (status: Int, lines: AsyncThrowingStream<String, any Error>) {
        let (bytes, response) = try await session.bytes(for: request, delegate: redirects)
        let stream = AsyncThrowingStream<String, any Error> { continuation in
            let task = Task {
                do {
                    for try await line in bytes.lines { continuation.yield(line) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, stream)
    }

    /// S-015: the bytes in the pieces URLSession receives them in (a per-task delegate), so a download of
    /// gigabytes costs one call per piece, not per byte. URLSession follows redirects itself.
    public func chunks(_ request: URLRequest) async throws -> HTTPStream {
        let task = session.dataTask(with: request)
        let receiver = ChunkReceiver(follows: redirects.follows)
        task.delegate = receiver
        return try await withTaskCancellationHandler {
            try await receiver.start(task)
        } onCancel: {
            task.cancel()
        }
    }
}

/// Mothership (S-048): asks before every redirect whether it may be followed.
private final class RedirectFilter: NSObject, URLSessionTaskDelegate, Sendable {
    let follows: @Sendable (URL) -> Bool

    init(follows: @escaping @Sendable (URL) -> Bool) {
        self.follows = follows
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let url = request.url, follows(url) else { return nil }
        return request
    }
}

/// S-015: hands the answer of one data task over as an `HTTPStream`: the head once it arrives, then the pieces.
private final class ChunkReceiver: NSObject, URLSessionDataDelegate, Sendable {
    private let head = Mutex<CheckedContinuation<HTTPStream, any Error>?>(nil)
    private let pieces: AsyncThrowingStream<Data, any Error>
    private let continuation: AsyncThrowingStream<Data, any Error>.Continuation
    private let follows: @Sendable (URL) -> Bool

    init(follows: @escaping @Sendable (URL) -> Bool) {
        self.follows = follows
        (pieces, continuation) = AsyncThrowingStream.makeStream(of: Data.self, throwing: (any Error).self)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(request.url.map(follows) == true ? request : nil)
    }

    func start(_ task: URLSessionDataTask) async throws -> HTTPStream {
        continuation.onTermination = { _ in task.cancel() }
        return try await withCheckedThrowingContinuation { waiting in
            head.withLock { $0 = waiting }
            task.resume()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        let http = response as? HTTPURLResponse
        var headers: [String: String] = [:]
        for (key, value) in http?.allHeaderFields ?? [:] {
            if let key = key as? String, let value = value as? String { headers[key.lowercased()] = value }
        }
        let waiting = head.withLock { current in defer { current = nil }; return current }
        waiting?.resume(returning: HTTPStream(status: http?.statusCode ?? 0, headers: headers, chunks: pieces))
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        continuation.yield(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let waiting = head.withLock { current in defer { current = nil }; return current }
        waiting?.resume(throwing: error ?? URLError(.badServerResponse))
        if let error { continuation.finish(throwing: error) } else { continuation.finish() }
    }
}

/// Stand-in network for tests and test runs: a handler answers every request, and every request is
/// logged, so a test can say where the app would have gone. Never opens a connection.
public final class StubTransport: HTTPTransport, Sendable {
    public enum Reply: Sendable {
        /// A whole answer.
        case body(Int, Data)
        /// Lines with a pause before each; with `holdAfter`, the stream stays open after that many lines
        /// until the reader cancels it (a download that runs while a photo is taken).
        case lines(Int, [String], pause: Duration = .zero, holdAfter: Int? = nil)
        /// The connection fails as URLSession would fail it (`.cannotConnectToHost`: nobody listens).
        case failure(URLError.Code)
        /// S-015: bytes in pieces with headers; with `holdAfter`, the stream stays open after that many pieces.
        case data(Int, headers: [String: String] = [:], [Data], pause: Duration = .zero, holdAfter: Int? = nil)
    }

    private let handler: @Sendable (URLRequest) async -> Reply
    private let log = Mutex<[URLRequest]>([])

    public init(_ handler: @escaping @Sendable (URLRequest) async -> Reply) {
        self.handler = handler
    }

    /// Every request answered so far, oldest first.
    public var requests: [URLRequest] { log.withLock { $0 } }

    public func send(_ request: URLRequest) async throws -> HTTPReply {
        switch await answer(request) {
        case .body(let status, let data): return HTTPReply(status: status, body: data)
        case .lines(let status, let lines, _, _): return HTTPReply(status: status, body: Data(lines.joined(separator: "\n").utf8))
        case .data(let status, _, let pieces, _, _): return HTTPReply(status: status, body: pieces.reduce(Data(), +))
        case .failure(let code): throw URLError(code)
        }
    }

    public func lines(_ request: URLRequest) async throws -> (status: Int, lines: AsyncThrowingStream<String, any Error>) {
        switch await answer(request) {
        case .body(let status, let data):
            let lines = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
            return (status, Self.stream(lines, pause: .zero, holdAfter: nil))
        case .lines(let status, let lines, let pause, let holdAfter):
            return (status, Self.stream(lines, pause: pause, holdAfter: holdAfter))
        case .data(let status, _, let pieces, let pause, let holdAfter):
            let lines = String(decoding: pieces.reduce(Data(), +), as: UTF8.self).split(separator: "\n").map(String.init)
            return (status, Self.stream(lines, pause: pause, holdAfter: holdAfter))
        case .failure(let code):
            throw URLError(code)
        }
    }

    public func chunks(_ request: URLRequest) async throws -> HTTPStream {
        switch await answer(request) {
        case .body(let status, let data):
            return HTTPStream(status: status, headers: [:], chunks: Self.stream([data], pause: .zero, holdAfter: nil))
        case .lines(let status, let lines, let pause, let holdAfter):
            return HTTPStream(status: status, headers: [:],
                              chunks: Self.stream(lines.map { Data(($0 + "\n").utf8) }, pause: pause, holdAfter: holdAfter))
        case .data(let status, let headers, let pieces, let pause, let holdAfter):
            return HTTPStream(status: status, headers: headers, chunks: Self.stream(pieces, pause: pause, holdAfter: holdAfter))
        case .failure(let code):
            throw URLError(code)
        }
    }

    private func answer(_ request: URLRequest) async -> Reply {
        log.withLock { $0.append(request) }
        return await handler(request)
    }

    private static func stream<Piece: Sendable>(_ lines: [Piece], pause: Duration, holdAfter: Int?) -> AsyncThrowingStream<Piece, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                for (index, line) in lines.enumerated() {
                    if let holdAfter, index == holdAfter { break }
                    if pause > .zero { try? await Task.sleep(for: pause) }
                    if Task.isCancelled { return continuation.finish(throwing: CancellationError()) }
                    continuation.yield(line)
                }
                if holdAfter != nil {
                    while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
                    return continuation.finish(throwing: CancellationError())
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
