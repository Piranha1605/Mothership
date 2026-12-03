import Foundation
import KIFinderKit
import Synchronization

/// S-048 (aus KIFinders `FakeNetwork`): das Schein-Netz jedes Prüflaufs (Selbsttest, Bilder, Klickprobe). Es antwortet, was
/// ollama.com, registry.ollama.ai, Ollama auf 127.0.0.1:11434 und (S-049, `ScheinNetz+HuggingFace.swift`) huggingface.co
/// antworten würden, aus den Tabellen unten, im Markup von ollama.com vom 2026-12-01 (KIFinders docs/research/ollama-bibliothek.md).
/// Es öffnet nie eine Verbindung. Es sitzt hinter der Pforte (`PfortenTransport`): Erlaubnis, Ziele und Protokoll gelten auch im
/// Prüflauf. Ein fertiges Laden schreibt das Modell in den Ollama-Speicher des Suchheims in /tmp, damit die Suche es findet.
enum ScheinNetz {
    nonisolated enum Ollama: Sendable {
        case running
        case stopped
        case missing
    }

    nonisolated enum Pull: Sendable {
        /// The download runs to its end and the model is written.
        case complete
        /// The download stops at about 42 % and waits until it is cancelled (photos, „Abbrechen“).
        case hold
    }

    nonisolated struct Settings: Sendable {
        var ollama = Ollama.running
        var pull = Pull.complete
        /// ollama.com answers; off: every request to it fails like a Mac without internet.
        var online = true
        /// S-015: how a file from Hugging Face arrives.
        var hubPull = Pull.complete
    }

    nonisolated static let settings = Mutex(Settings())

    nonisolated static var isInstalled: Bool { settings.withLock { $0.ollama != .missing } }

    static func set(_ change: (inout Settings) -> Void) {
        settings.withLock { change(&$0) }
    }

    nonisolated static let transport = StubTransport { request in await answer(request) }

    /// The hosts asked so far (self-test: nothing went anywhere else).
    nonisolated static var hostsAsked: Set<String> { Set(transport.requests.compactMap { $0.url?.host }) }

    struct Variant {
        let tag: String
        let size: Int
        let sizeText: String
        let context: String
        /// Two hex digits: the blobs of a pulled variant are named after them.
        let hex: String
        let sizeLabel: String
    }

    struct LibraryModel {
        let name: String
        let summary: String
        let capabilities: [String]
        let downloads: Int
        let variants: [Variant]
        /// Sizes as ollama.com lists them under a result („0.6b“).
        var sizes: [String] {
            variants.filter { $0.tag != "latest" }.map(\.sizeLabel).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        }
    }

    static let library: [LibraryModel] = [
        LibraryModel(name: "qwen3", summary: "Qwen3 is the latest generation of large language models in Qwen series, offering a comprehensive suite of dense and mixture-of-experts (MoE) models.",
                     capabilities: ["tools", "thinking"], downloads: 45_282_889, variants: [
                        Variant(tag: "latest", size: 5_200_000_000, sizeText: "5.2GB", context: "40K", hex: "e1", sizeLabel: "8b"),
                        Variant(tag: "0.6b", size: 523_000_000, sizeText: "523MB", context: "40K", hex: "e2", sizeLabel: "0.6b"),
                        Variant(tag: "1.7b", size: 1_400_000_000, sizeText: "1.4GB", context: "40K", hex: "e3", sizeLabel: "1.7b"),
                        Variant(tag: "8b", size: 5_200_000_000, sizeText: "5.2GB", context: "40K", hex: "e4", sizeLabel: "8b"),
                        Variant(tag: "30b", size: 19_000_000_000, sizeText: "19GB", context: "256K", hex: "e5", sizeLabel: "30b"),
                        Variant(tag: "8b-q8_0", size: 8_900_000_000, sizeText: "8.9GB", context: "40K", hex: "e6", sizeLabel: "8b"),
                     ]),
        LibraryModel(name: "gemma3", summary: "The current, most capable model that runs on a single GPU.",
                     capabilities: ["vision"], downloads: 28_400_000, variants: [
                        Variant(tag: "latest", size: 3_300_000_000, sizeText: "3.3GB", context: "128K", hex: "f1", sizeLabel: "4b"),
                        Variant(tag: "270m", size: 292_000_000, sizeText: "292MB", context: "32K", hex: "f2", sizeLabel: "270m"),
                        Variant(tag: "1b", size: 815_000_000, sizeText: "815MB", context: "32K", hex: "f3", sizeLabel: "1b"),
                        Variant(tag: "12b", size: 8_100_000_000, sizeText: "8.1GB", context: "128K", hex: "f4", sizeLabel: "12b"),
                     ]),
        LibraryModel(name: "llama3.2", summary: "Meta's Llama 3.2 goes small with 1B and 3B models.",
                     capabilities: ["tools"], downloads: 52_100_000, variants: [
                        Variant(tag: "latest", size: 2_000_000_000, sizeText: "2.0GB", context: "128K", hex: "c1", sizeLabel: "3b"),
                        Variant(tag: "1b", size: 1_300_000_000, sizeText: "1.3GB", context: "128K", hex: "c2", sizeLabel: "1b"),
                     ]),
        LibraryModel(name: "nomic-embed-text", summary: "A high-performing open embedding model with a large token context window.",
                     capabilities: ["embedding"], downloads: 51_000_001, variants: [
                        Variant(tag: "latest", size: 274_000_000, sizeText: "274MB", context: "2K", hex: "d1", sizeLabel: "137m"),
                     ]),
        // Only in Ollama's cloud: nothing to load.
        LibraryModel(name: "kimi-k2", summary: "A state-of-the-art mixture-of-experts language model, served in Ollama's cloud.",
                     capabilities: ["tools", "cloud"], downloads: 310_000, variants: []),
    ]

    /// What each request gets.
    static func answer(_ request: URLRequest) async -> StubTransport.Reply {
        guard let url = request.url else { return .failure(.badURL) }
        let current = settings.withLock { $0 }
        switch url.host {
        case "ollama.com", "registry.ollama.ai":
            guard current.online else { return .failure(.notConnectedToInternet) }
            return library(url)
        case "huggingface.co":
            guard current.online else { return .failure(.notConnectedToInternet) }
            return hub(request, mode: current.hubPull)
        case "127.0.0.1":
            guard current.ollama == .running else { return .failure(.cannotConnectToHost) }
            switch url.path {
            case "/api/version": return .body(200, Data(#"{"version":"0.13.1"}"#.utf8))
            case "/api/pull": return pull(request, mode: current.pull)
            default: return .body(404, Data("404 page not found".utf8))
            }
        default:
            return .failure(.cannotFindHost)
        }
    }

    private static func library(_ url: URL) -> StubTransport.Reply {
        let parts = url.pathComponents
        if parts == ["/", "search"] {
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value ?? ""
            let words = query.lowercased().split(separator: " ").map(String.init)
            let found = library.filter { model in words.allSatisfy { model.name.contains($0) || model.summary.lowercased().contains($0) } }
            return .body(200, Data(searchPage(found).utf8))
        }
        if parts.count == 4, parts[1] == "library", parts[3] == "tags", let model = library.first(where: { $0.name == parts[2] }) {
            return .body(200, Data(tagsPage(model).utf8))
        }
        return .body(404, Data("<html><body>404</body></html>".utf8))
    }

    private static func pull(_ request: URLRequest, mode: Pull) -> StubTransport.Reply {
        let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let reference = body?["model"] as? String ?? ""
        let parts = reference.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let model = library.first(where: { $0.name == parts[0] }),
              let variant = model.variants.first(where: { $0.tag == parts[1] }) else {
            return .lines(200, [#"{"status":"pulling manifest"}"#, #"{"error":"pull model manifest: file does not exist"}"#])
        }
        let digest = "sha256:" + String(repeating: variant.hex, count: 32)
        var lines = [#"{"status":"pulling manifest"}"#]
        let steps = 12
        for step in 0...steps {
            let completed = variant.size * step / steps
            lines.append(#"{"status":"pulling \#(variant.hex)","digest":"\#(digest)","total":\#(variant.size),"completed":\#(completed)}"#)
        }
        lines += [
            #"{"status":"pulling 0b","digest":"sha256:0b0b","total":1723,"completed":1723}"#,
            #"{"status":"verifying sha256 digest"}"#, #"{"status":"writing manifest"}"#, #"{"status":"success"}"#,
        ]
        switch mode {
        case .hold:
            // 6 of 12 parts of the weights (about 42 % with the parts so far), then it waits.
            return .lines(200, lines, pause: .milliseconds(120), holdAfter: 7)
        case .complete:
            writePulled(model: model, variant: variant)
            return .lines(200, lines, pause: .milliseconds(40))
        }
    }

    /// The pulled model in the test home's Ollama store, as Ollama leaves it.
    private static func writePulled(model: LibraryModel, variant: Variant) {
        let home = ModelleTestModus.searchHome
        guard ModelleTestModus.isOn, SearchHome.isInTmp(home) else { return }
        ModellFixture.write(store: home.appending(path: ".ollama/models"), name: "\(model.name)/\(variant.tag)", layers: [
            ModellFixture.blob(variant.hex, variant.size,
                             model: .text(model.name, "\(model.name) \(variant.sizeLabel.uppercased())", variant.sizeLabel.uppercased())),
            ModellFixture.blob("0b", 1_723, type: "template"),
            // Without a config a manifest does not read as one (OllamaLocator).
            ModellFixture.blob("0c", 490, type: "config"),
        ])
    }

    // MARK: Pages in ollama.com's markup

    private static func searchPage(_ models: [LibraryModel]) -> String {
        let items = models.map { model in
            """
            <li  class="border-t-[0.5px] border-line first:border-t-0">
              <a href="/library/\(model.name)" class="group grid grid-cols-1 gap-x-4 px-4 py-6">
                <div class="flex min-w-0 items-baseline gap-2.5">
                  <h2 class="min-w-0 truncate text-xl font-medium" title="\(model.name)"><span >\(model.name)</span></h2>
                  <span class="flex-none text-[15px] tabular-nums text-muted" title="Updated October 10, 2025">1y</span>
                </div>
                <div class="order-last mt-3 flex flex-wrap items-center gap-2">\(model.capabilities.map { "<span  class=\"inline-flex\">\($0)</span>" }.joined())</div>
                <p class="mt-1 line-clamp-2 text-[15px] leading-6 text-black sm:col-span-2">\(model.summary)</p>
                <div class="mt-3 flex flex-wrap items-center gap-2 text-sm text-black/60">
                  <span class="inline-flex items-center gap-1.5 tabular-nums" title="\(model.downloads.formatted(.number.locale(Locale(identifier: "en_US")))) downloads"><svg width="15" height="15" aria-hidden="true"><path d="M12 3.5v12"/></svg><span >\(model.downloads / 1_000_000)M</span></span>
                  <span class="inline-flex items-center gap-1.5 tabular-nums"><svg width="15" height="15" aria-hidden="true"><circle cx="8.2" cy="8.2" r="1.1"/></svg><span >\(max(1, model.variants.count)) tags</span></span>
                  \(model.sizes.map { "<span  class=\"inline-flex\">\($0)</span>" }.joined(separator: "\n"))
                </div>
              </a>
            </li>
            """
        }
        let list = items.isEmpty ? #"<li class="px-6 py-16 text-center text-base text-muted">No models found.</li>"# : items.joined(separator: "\n")
        return "<!doctype html><html><body><main><ul role=\"list\">\(list)</ul></main></body></html>"
    }

    private static func tagsPage(_ model: LibraryModel) -> String {
        let variants = model.variants.isEmpty
            ? [Variant(tag: "1t-cloud", size: 0, sizeText: "-", context: "256K", hex: "aa", sizeLabel: "1t")] : model.variants
        let rows = variants.map { variant in
            let digest = String(repeating: variant.hex, count: 6)
            return """
              <div class="group px-4 py-3">
                <a href="/library/\(model.name):\(variant.tag)" class="md:hidden flex flex-col">
                  <span class="group-hover:underline">\(model.name):\(variant.tag)</span>
                  <span><span class="font-mono">\(digest)</span> • \(variant.sizeText) • \(variant.context) context window • Text input • 1 year ago</span>
                </a>
                <div class="hidden md:flex flex-col">
                  <a href="/library/\(model.name):\(variant.tag)" class="group-hover:underline">\(model.name):\(variant.tag)</a>
                  <p class="col-span-2 text-neutral-500 text-[13px]">\(variant.sizeText)</p>
                  <p class="col-span-2 text-neutral-500 text-[13px]">\(variant.context)</p>
                </div>
              </div>
            """
        }
        return "<html><body><nav><a href=\"/library/\(model.name)\">\(model.name)</a></nav>\(rows.joined(separator: "\n"))</body></html>"
    }
}
