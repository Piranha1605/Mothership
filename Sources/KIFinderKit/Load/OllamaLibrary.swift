import Foundation

/// S-014: the Ollama-Bibliothek. Ollama offers no interface to search it (docs/research/ollama-bibliothek.md),
/// so KIFinder reads its pages: `ollama.com/search?q=` and `ollama.com/library/<name>/tags`, only at their links
/// and text patterns, never at CSS classes. Exact sizes come from the registry Ollama itself pulls from.
public struct OllamaLibrary: ModelCatalog {
    public static let site = URL(string: "https://ollama.com")!
    public static let registry = URL(string: "https://registry.ollama.ai")!

    private let transport: any HTTPTransport

    public init(transport: any HTTPTransport) {
        self.transport = transport
    }

    public func search(_ query: String) async throws -> [CatalogModel] {
        let html = try await page(Self.searchURL(query))
        return try Self.parseSearch(html)
    }

    /// `https://ollama.com/search?q=qwen%203`; without words the page lists the most popular models.
    public static func searchURL(_ query: String) -> URL {
        let words = query.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var components = URLComponents(url: site.appending(path: "search"), resolvingAgainstBaseURL: false)!
        if !words.isEmpty { components.queryItems = [URLQueryItem(name: "q", value: words)] }
        return components.url!
    }

    /// A page of ollama.com as text; a status other than 200 and a failed connection become a `LoadProblem`.
    private func page(_ url: URL) async throws -> String {
        let reply = try await fetch(url, accept: "text/html")
        return String(decoding: reply, as: UTF8.self)
    }

    private func fetch(_ url: URL, accept: String) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        // A plain name, nothing about the person or the Mac.
        request.setValue("Mothership", forHTTPHeaderField: "User-Agent")
        let reply: HTTPReply
        do {
            reply = try await transport.send(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw LoadProblem.from(error, peer: .library)
        }
        guard reply.status == 200 else { throw LoadProblem.http(reply.status) }
        return reply.body
    }

    /// The variants from the tags page. A page without any variant link counts as changed: then `latest`
    /// with its exact size from the registry. A page whose variants all run in Ollama's cloud gives none.
    public func variants(of model: CatalogModel) async throws -> [ModelVariant] {
        let name = model.name
        guard Self.isName(name) else { throw LoadProblem.libraryUnreadable }
        let html = try await page(Self.site.appending(path: "library/\(name)/tags"))
        if html.contains("href=\"/library/\(name):") { return Self.parseTags(html, model: name) }
        let manifest = try await fetch(Self.registry.appending(path: "v2/library/\(name)/manifests/latest"),
                                       accept: "application/vnd.docker.distribution.manifest.v2+json")
        guard let size = Self.manifestSize(manifest) else { throw LoadProblem.libraryUnreadable }
        return [ModelVariant(reference: "\(name):latest", name: "latest", size: size)]
    }

    /// Names as the library has them („qwen3“, „nomic-embed-text“, „llama3.2“), never a path.
    static func isName(_ name: String) -> Bool {
        name.range(of: #"^[a-z0-9][a-z0-9._-]*$"#, options: .regularExpression) != nil && !name.contains("..")
    }

    /// The results of a search page. Throws `.libraryUnreadable` when the page has results KIFinder cannot read.
    public static func parseSearch(_ html: String) throws(LoadProblem) -> [CatalogModel] {
        var models: [CatalogModel] = []
        // One <li> per result; the link to /library/<name> marks it.
        for item in html.components(separatedBy: "<li").dropFirst() {
            guard let name = HTMLText.first(#"href="/library/([a-z0-9][a-z0-9._-]*)""#, in: item),
                  !models.contains(where: { $0.name == name }) else { continue }
            let summary = HTMLText.first("<p[^>]*>(.*?)</p>", in: item, options: .dotMatchesLineSeparators).map(HTMLText.text) ?? ""
            let spans = HTMLText.captures("<span[^>]*>([^<]*)</span>", in: item).map { HTMLText.text($0) }
            let sizes = spans.filter { $0.range(of: sizePattern, options: .regularExpression) != nil }
                .map { $0.uppercased() }
            let capabilities = spans.compactMap { capabilityWords[$0.lowercased()] }
            let downloads = HTMLText.first(#"title="([0-9][0-9,.]*) downloads?""#, in: item)
                .flatMap { Int($0.filter(\.isNumber)) }
            let tags = HTMLText.first(#">\s*([0-9]+)\s+tags?\s*<"#, in: item).flatMap(Int.init)
            models.append(CatalogModel(source: "ollama", name: name, summary: summary, sizes: sizes,
                                       capabilities: capabilities, downloads: downloads, variantCount: tags))
        }
        // No links and no „No models found.“: the page changed under KIFinder.
        if models.isEmpty && !html.contains("No models found") { throw .libraryUnreadable }
        return models
    }

    /// „8b“, „0.6b“, „e2b“, „8x7b“, „335m“; lower case only: the download count („45.3M“) is upper case.
    private static let sizePattern = #"^(e|[0-9]+x)?[0-9]+(\.[0-9]+)?[bmkt]$"#
    /// What ollama.com writes as a model's abilities, in the app's words.
    private static let capabilityWords = ["tools": "Werkzeuge", "thinking": "Denken", "vision": "Bilder",
                                          "embedding": "Einbettung", "audio": "Audio", "cloud": "Cloud"]

    /// The variants on a tags page, without those that run only in Ollama's cloud.
    public static func parseTags(_ html: String, model: String) -> [ModelVariant] {
        guard isName(model) else { return [] }
        // Each variant has two links (narrow and wide layout); the text from a link to the next one belongs to it.
        var order: [String] = []
        var texts: [String: String] = [:]
        for chunk in html.components(separatedBy: "href=\"/library/\(model):").dropFirst() {
            guard let tag = chunk.split(separator: "\"", maxSplits: 1).first.map(String.init),
                  tag.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil else { continue }
            if texts[tag] == nil { order.append(tag) }
            texts[tag, default: ""] += " " + HTMLText.text("<a " + chunk)
        }
        return order.filter { !$0.lowercased().hasSuffix("cloud") }.map { tag in
            let text = texts[tag] ?? ""
            return ModelVariant(reference: "\(model):\(tag)", name: tag, size: size(in: text),
                                context: HTMLText.first(#"([0-9]+(?:\.[0-9]+)?[KM]?) context window"#, in: text),
                                digest: HTMLText.first(#"\b([0-9a-f]{12})\b"#, in: text))
        }
    }

    /// „523MB“, „5.2GB“: decimal units, as ollama.com writes them.
    private static func size(in text: String) -> Int64? {
        guard let regex = try? NSRegularExpression(pattern: #"\b([0-9]+(?:\.[0-9]+)?) ?(KB|MB|GB|TB)\b"#),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let number = Range(match.range(at: 1), in: text).flatMap({ Double(text[$0]) }),
              let unit = Range(match.range(at: 2), in: text).map({ String(text[$0]) }) else { return nil }
        let factor: Double = ["KB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12][unit] ?? 1
        return Int64((number * factor).rounded())
    }

    /// The bytes a registry manifest names (config and every layer).
    public static func manifestSize(_ data: Data) -> Int64? {
        struct Manifest: Decodable {
            struct Layer: Decodable { let size: Int64 }
            let config: Layer?
            let layers: [Layer]
        }
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: data), !manifest.layers.isEmpty else { return nil }
        return (manifest.config?.size ?? 0) + manifest.layers.reduce(0) { $0 + $1.size }
    }
}
