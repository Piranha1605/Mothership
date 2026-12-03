import Foundation
import Testing
import KIFinderKit

// S-014: the Laden page's rules at the KIFinderKit seam. No test opens a connection: the network is
// a `StubTransport` with answers written here (shapes from docs/research/ollama-bibliothek.md).

@Test("S-014 Die Fortschrittsmeldungen von Ollama werden richtig in Prozent umgerechnet, über alle Schichten")
func pullProgressInPercent() throws {
    // As `POST /api/pull` streams it: the weights (1 000 bytes), then a small layer (1 000 bytes here, so the
    // numbers stay readable); Ollama leaves out `completed` while it is 0.
    let lines = [
        #"{"status":"pulling manifest"}"#,
        #"{"status":"pulling aaa","digest":"sha256:aaa","total":1000}"#,
        #"{"status":"pulling aaa","digest":"sha256:aaa","total":1000,"completed":250}"#,
        #"{"status":"pulling aaa","digest":"sha256:aaa","total":1000,"completed":1000}"#,
        #"{"status":"pulling bbb","digest":"sha256:bbb","total":1000}"#,
        #"{"status":"pulling bbb","digest":"sha256:bbb","total":1000,"completed":500}"#,
        #"{"status":"verifying sha256 digest"}"#,
        #"{"status":"writing manifest"}"#,
        #"{"status":"success"}"#,
    ]
    var reader = OllamaPullReader()
    let read = try lines.map { try reader.read($0, variant: "qwen3:0.6b") }
    #expect(read.map { $0?.percent } == [nil, 0, 25, 99, 50, 75, 75, 75, 100])
    #expect(read.map { $0?.phase } == [.preparing, .downloading, .downloading, .downloading, .downloading, .downloading,
                                      .verifying, .verifying, .done])
    #expect(read[5]?.completed == 1_500 && read[5]?.total == 2_000)
}

@Test("S-014 Eine Fehlerzeile von Ollama beendet den Download mit einem klaren Satz")
func pullErrorLine() throws {
    var reader = OllamaPullReader()
    #expect(throws: LoadProblem.unknownVariant("qwen3:99b")) { () throws -> Void in
        _ = try reader.read(#"{"error":"pull model manifest: file does not exist"}"#, variant: "qwen3:99b")
    }
    #expect(try reader.read("", variant: "qwen3:99b") == nil)
}

@Test("S-014 Laden über Ollama: der Download endet mit 100 Prozent und fragt Ollama nur auf seinem Port")
func pullThroughServer() async throws {
    let stub = StubTransport { request in
        guard request.url?.path == "/api/pull", request.httpMethod == "POST" else { return .failure(.badURL) }
        return .lines(200, [
            #"{"status":"pulling manifest"}"#,
            #"{"status":"pulling aaa","digest":"sha256:aaa","total":4000,"completed":1000}"#,
            #"{"status":"pulling aaa","digest":"sha256:aaa","total":4000,"completed":4000}"#,
            #"{"status":"success"}"#,
        ])
    }
    let ollama = OllamaServer(transport: stub, isInstalled: { true })
    var last: DownloadProgress?
    for try await progress in ollama.download(ModelVariant(reference: "qwen3:0.6b", name: "0.6b", size: 4000)) {
        last = progress
    }
    #expect(last?.phase == .done && last?.percent == 100)
    let request = try #require(stub.requests.first)
    #expect(request.url?.absoluteString == "http://127.0.0.1:11434/api/pull")
    let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
    #expect(body?["model"] as? String == "qwen3:0.6b" && body?["stream"] as? Bool == true)
}

@Test("S-014 Die Suchergebnisse der Ollama-Bibliothek werden mit Name, Beschreibung, Modellgrößen und Downloads gelesen")
func searchResultsRead() throws {
    let models = try OllamaLibrary.parseSearch(OllamaPages.search)
    #expect(models.map(\.name) == ["qwen3", "gemma3n", "nomic-embed-text"])
    let qwen = try #require(models.first)
    #expect(qwen.summary.hasPrefix("Qwen3 is the latest generation") && qwen.summary.hasSuffix("(MoE) models."))
    #expect(qwen.sizes == ["0.6B", "1.7B", "4B", "8B", "14B", "30B", "32B", "235B"])
    #expect(qwen.capabilities == ["Werkzeuge", "Denken"])
    #expect(qwen.downloads == 45_282_889 && qwen.variantCount == 58 && qwen.source == "ollama" && qwen.id == "ollama:qwen3")
    #expect(models[1].sizes == ["E2B", "E4B"] && models[1].capabilities.isEmpty)
    #expect(models[2].summary == "A high-performing open embedding model with a large token context window & more."
            && models[2].capabilities == ["Einbettung"] && models[2].sizes.isEmpty)
}

@Test("S-014 Keine Treffer ergeben eine leere Liste, eine geänderte Seite wird als unlesbar gemeldet")
func searchEmptyOrChanged() throws {
    #expect(try OllamaLibrary.parseSearch(OllamaPages.noResults).isEmpty)
    #expect(throws: LoadProblem.libraryUnreadable) { () throws -> Void in
        _ = try OllamaLibrary.parseSearch(OllamaPages.changedSearch)
    }
}

@Test("S-014 Die Suche fragt ollama.com/search mit dem Suchtext, ohne Text nach den beliebtesten Modellen")
func searchAsksTheLibrary() async throws {
    let stub = StubTransport { _ in .body(200, Data(OllamaPages.search.utf8)) }
    let library = OllamaLibrary(transport: stub)
    let found = try await library.search(" qwen 3 ")
    _ = try await library.search("")
    #expect(found.count == 3)
    #expect(stub.requests.map { $0.url?.absoluteString } == ["https://ollama.com/search?q=qwen%203", "https://ollama.com/search"])
}

@Test("S-014 Die Varianten eines Modells werden mit Downloadgröße gelesen, Cloud-Varianten fallen weg")
func variantsWithSize() {
    let variants = OllamaLibrary.parseTags(OllamaPages.tags, model: "qwen3")
    #expect(variants.map(\.name) == ["latest", "0.6b", "8b", "235b", "8b-q4_K_M"])
    #expect(variants.map(\.reference) == ["qwen3:latest", "qwen3:0.6b", "qwen3:8b", "qwen3:235b", "qwen3:8b-q4_K_M"])
    // ollama.com writes decimal units: 523MB = 523 000 000 bytes.
    #expect(variants.map(\.size) == [5_200_000_000, 523_000_000, 5_200_000_000, 142_000_000_000, 5_200_000_000])
    #expect(variants.map(\.context) == ["40K", "40K", "40K", "256K", "40K"])
    #expect(variants.first?.digest == "500a1f067a9f" && variants.dropFirst(2).first?.digest == variants.first?.digest)
}

@Test("S-014 Ohne lesbare Variantenliste gilt „latest“ mit der Größe aus dem Manifest der Registry")
func variantsFallBackToLatest() async throws {
    let stub = StubTransport { request in
        switch request.url?.host {
        case "ollama.com": .body(200, Data("<html><body><main>Tags</main></body></html>".utf8))
        case "registry.ollama.ai": .body(200, Data(OllamaPages.manifest.utf8))
        default: .failure(.badURL)
        }
    }
    let qwen = CatalogModel(source: "ollama", name: "qwen3", summary: "")
    let variants = try await OllamaLibrary(transport: stub).variants(of: qwen)
    // 490 + 522 640 096 + 1 723 + 11 338 + 120 bytes.
    #expect(variants == [ModelVariant(reference: "qwen3:latest", name: "latest", size: 522_653_767)])
    #expect(stub.requests.map { $0.url?.absoluteString } == [
        "https://ollama.com/library/qwen3/tags", "https://registry.ollama.ai/v2/library/qwen3/manifests/latest",
    ])
    #expect(stub.requests.last?.value(forHTTPHeaderField: "Accept") == "application/vnd.docker.distribution.manifest.v2+json")
}

@Test("S-014 Ein Modell nur in der Cloud hat keine Variante zum Laden, und ein fremder Name geht nie in eine Adresse")
func variantsCloudOnlyAndNames() async throws {
    let cloudOnly = "<html>\(OllamaPages.tagRow("kimi-k2", "1t-cloud", digest: "aaaaaaaaaaaa", size: "-", context: "256K"))</html>"
    let stub = StubTransport { _ in .body(200, Data(cloudOnly.utf8)) }
    let library = OllamaLibrary(transport: stub)
    #expect(try await library.variants(of: CatalogModel(source: "ollama", name: "kimi-k2", summary: "")).isEmpty)
    await #expect(throws: LoadProblem.libraryUnreadable) {
        try await library.variants(of: CatalogModel(source: "ollama", name: "../../v2/x", summary: ""))
    }
    #expect(stub.requests.count == 1)
}

@Test("S-014 Fehler werden zu klaren Sätzen: Ollama läuft nicht, ist nicht installiert, kein Internet")
func connectionProblems() async {
    #expect(LoadProblem.from(URLError(.cannotConnectToHost), peer: .ollama) == .ollamaNotRunning)
    #expect(LoadProblem.from(URLError(.timedOut), peer: .ollama) == .ollamaNotRunning)
    for code in [URLError.Code.notConnectedToInternet, .timedOut, .cannotFindHost, .networkConnectionLost, .cannotConnectToHost] {
        #expect(LoadProblem.from(URLError(code), peer: .library) == .offline)
    }
    let refused = StubTransport { _ in .failure(.cannotConnectToHost) }
    #expect(await OllamaServer(transport: refused, isInstalled: { true }).status() == .notRunning)
    #expect(await OllamaServer(transport: refused, isInstalled: { false }).status() == .notInstalled)
    let running = StubTransport { request in
        request.url?.absoluteString == "http://127.0.0.1:11434/api/version" ? .body(200, Data(#"{"version":"0.13.1"}"#.utf8)) : .failure(.badURL)
    }
    #expect(await OllamaServer(transport: running, isInstalled: { false }).status() == .running(version: "0.13.1"))

    #expect(LoadProblem.ollamaNotRunning.message
            == "Ollama läuft nicht. Öffne Ollama aus dem Ordner Programme oder starte im Terminal „ollama serve“.")
    #expect(LoadProblem.ollamaNotInstalled.message
            == "Ollama ist nicht installiert. Lade es von ollama.com, öffne es und klicke dann auf „Erneut prüfen“.")
    #expect(LoadProblem.offline.message == "Keine Verbindung zu ollama.com. Prüfe die Internetverbindung und versuche es erneut.")
}

@Test("S-014 Fehler von Ollama werden zu klaren Sätzen: unbekannte Variante, kein Platz, kein Internet")
func ollamaProblems() {
    #expect(LoadProblem.fromOllama("write /x/.ollama/models/blobs/sha256-ab-partial: no space left on device", variant: "qwen3:8b") == .diskFull)
    #expect(LoadProblem.fromOllama(#"pull model manifest: Get "https://registry.ollama.ai/v2/library/qwen3/manifests/8b": dial tcp: lookup registry.ollama.ai: no such host"#,
                                   variant: "qwen3:8b") == .ollamaOffline)
    #expect(LoadProblem.fromOllama("max retries exceeded: unexpected EOF", variant: "qwen3:8b") == .ollama("max retries exceeded: unexpected EOF"))
    #expect(LoadProblem.unknownVariant("qwen3:99b").message == "„qwen3:99b“ gibt es bei Ollama nicht.")
    #expect(LoadProblem.diskFull.message
            == "Auf dem Mac ist nicht genug Platz für dieses Modell. Lege Modelle, die du nicht brauchst, in den Papierkorb.")
    #expect(LoadProblem.ollamaOffline.message == "Ollama erreicht das Internet nicht. Prüfe die Verbindung und versuche es erneut.")
    #expect(LoadProblem.ollama("max retries exceeded").message == "Ollama meldet: max retries exceeded")
    #expect(LoadProblem.libraryUnreadable.message
            == "ollama.com hat seine Seite geändert; KIFinder kann sie nicht lesen. Ein Update von KIFinder behebt das.")
}

@Test("S-014 Die Geschwindigkeit (MB/s) folgt den letzten Sekunden des Downloads, nicht dem ganzen Lauf")
func speedFollowsLastSeconds() {
    var meter = RateMeter(window: 3)
    #expect(meter.add(0, at: 0) == nil)
    #expect(meter.add(2_500_000, at: 0.25) == nil)          // too short to say
    #expect(meter.add(5_000_000, at: 0.5) == 10_000_000)    // 5 MB in half a second
    _ = meter.add(10_000_000, at: 1)
    _ = meter.add(20_000_000, at: 2)
    _ = meter.add(21_000_000, at: 3)
    _ = meter.add(22_000_000, at: 4)
    // The fast start is more than three seconds ago: 20 → 23 MB from second 2 to 5.
    #expect(meter.add(23_000_000, at: 5) == 1_000_000)
    let progress = DownloadProgress(phase: .downloading, completed: 220_000_000, total: 523_000_000, bytesPerSecond: 12_500_000)
    #expect(progress.text == "42 % · 220 MB von 523 MB · 12,5 MB/s")
}

@Test("S-014 Downloads und Modellgrößen eines Treffers stehen deutsch in einer Zeile")
func resultLineInGerman() {
    let qwen = CatalogModel(source: "ollama", name: "qwen3", summary: "", sizes: ["0.6B", "8B", "235B"],
                            downloads: 45_282_889, variantCount: 58)
    #expect(qwen.detailText == "0.6B, 8B, 235B · 58 Varianten · 45,3 Mio. Downloads")
    #expect(CatalogModel(source: "ollama", name: "x", summary: "", downloads: 281_277, variantCount: 1).detailText
            == "1 Variante · 281 Tsd. Downloads")
    #expect(CatalogModel(source: "ollama", name: "x", summary: "", downloads: 950).detailText == "950 Downloads")
}

@Test("S-014 Steht der Download still, kommt der letzte Prozentwert trotzdem an")
func lastPercentBeforeStall() async throws {
    // Three quick lines, then Ollama goes quiet (the stream stays open until the reader cancels).
    let stub = StubTransport { _ in
        .lines(200, [
            #"{"status":"pulling aaa","digest":"sha256:aaa","total":1000,"completed":100}"#,
            #"{"status":"pulling aaa","digest":"sha256:aaa","total":1000,"completed":200}"#,
            #"{"status":"pulling aaa","digest":"sha256:aaa","total":1000,"completed":410}"#,
        ], holdAfter: 3)
    }
    let ollama = OllamaServer(transport: stub, isInstalled: { true })
    var seen: [Int?] = []
    for try await progress in ollama.download(ModelVariant(reference: "qwen3:8b", name: "8b", size: 1000)) {
        seen.append(progress.percent)
        if progress.percent == 41 { break }
    }
    #expect(seen.last == 41)
}
