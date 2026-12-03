import AppKit
import KIFinderKit
import TagwerkKit

/// S-048, S-049 (KIFinders `LoadModel` und die Laden-Teile ihres `AppModel`): der Zustand der Seite **Laden** unter Modelle.
/// Die Suche in der Quelle des gewählten Programms (Ollama-Bibliothek oder Hugging Face), das gewählte Modell mit seinen
/// Varianten, ob Ollama läuft und wo LM Studio seine Modelle hat, und jeder Download. Ins Netz geht die Seite nur, wenn sie
/// fragt (Öffnen, Suche, gewähltes Modell, „Erneut prüfen“), nie im Hintergrund, und nur durch die Pforte (`PfortenTransport`).
@Observable
final class LadenModell {
    enum Phase: Equatable {
        case idle
        case busy
        case done
        case failed(LoadProblem)
    }

    /// Ob der Modelle-Ordner von LM Studio da ist.
    enum Place: Equatable {
        case found(URL)
        case missing
    }

    @ObservationIgnored let transport: any HTTPTransport
    @ObservationIgnored let catalogs: [LoadTarget: any ModelCatalog]
    @ObservationIgnored let ollama: OllamaServer
    @ObservationIgnored private unowned let modelle: ModellSammlung
    let downloads = Downloads()
    /// Der Arbeitsspeicher des Mac, für den Hinweis an jeder Variante; in jedem Prüflauf 16 GB, damit Bilder gleich bleiben.
    let memory: UInt64 = Store.isOverridden ? 17_179_869_184 : ProcessInfo.processInfo.physicalMemory

    init(pforte: Internetpforte, modelle: ModellSammlung) {
        let transport = PfortenTransport.mothership(pforte: pforte)
        self.transport = transport
        self.modelle = modelle
        catalogs = [.ollama: OllamaLibrary(transport: transport), .lmStudio: HuggingFaceHub(transport: transport)]
        let installiert: @Sendable () -> Bool
        if Store.isOverridden { installiert = { ScheinNetz.isInstalled } } else { installiert = { LadenModell.ollamaAufDemMac() } }
        ollama = OllamaServer(transport: transport, isInstalled: installiert)
        downloads.onChange = { [weak self] in self?.spiegeln() }
        downloads.onEnded = { [weak self] in Task { await self?.countBytesOnDisk() } }
    }

    /// Ollama ist auf dem Mac, wenn es nicht antwortet: die App oder der Befehl an ihren üblichen Orten (nur ob es sie gibt).
    nonisolated private static func ollamaAufDemMac() -> Bool {
        let heim = FileManager.default.homeDirectoryForCurrentUser.path
        return ["/Applications/Ollama.app", heim + "/Applications/Ollama.app", "/opt/homebrew/bin/ollama", "/usr/local/bin/ollama"]
            .contains { FileManager.default.fileExists(atPath: $0) }
    }

    // MARK: Zustand der Seite

    /// nil, bis die Seite gefragt hat.
    private(set) var lmStudio: Place? {
        didSet { spiegeln() }
    }
    @ObservationIgnored private var lmStudioTask: Task<Void, Never>?

    /// Der Lader in den Ordner von LM Studio, sobald der Ordner bekannt ist.
    var lmStudioDownloader: HuggingFaceDownloader? {
        if case .found(let folder) = lmStudio { HuggingFaceDownloader(models: folder, transport: transport) } else { nil }
    }

    /// Was von jeder Variante schon im Ordner von LM Studio liegt (`.part` eines abgebrochenen Downloads).
    private(set) var bytesOnDisk: [ModelVariant.ID: Int64] = [:]

    /// Das Programm, für das die Seite lädt; ein anderes leert die Liste und sucht mit denselben Worten in seiner Quelle.
    var target = LoadTarget.ollama {
        didSet {
            guard target != oldValue else { return }
            searchTask?.cancel()
            pendingQuery = nil
            results = []
            searchedQuery = nil
            selection = nil
            checkProgram()
            search(force: true)
            spiegeln()
        }
    }

    var catalog: any ModelCatalog { catalogs[target]! }

    /// Was im Suchfeld steht, solange die Seite Laden offen ist.
    var query = ""
    private(set) var results: [CatalogModel] = []
    private(set) var searchPhase = Phase.idle
    /// Die Worte, zu denen die Treffer gehören; dieselben Worte werden nicht noch einmal gesendet.
    private(set) var searchedQuery: String?
    @ObservationIgnored private var pendingQuery: String?
    @ObservationIgnored private var searchTask: Task<Void, Never>?

    var selection: CatalogModel.ID? {
        didSet {
            if selection != oldValue { loadVariants() }
            spiegeln()
        }
    }
    var selectedModel: CatalogModel? { results.first { $0.id == selection } }
    private(set) var variants: [ModelVariant] = []
    private(set) var variantPhase = Phase.idle
    @ObservationIgnored private var variantTask: Task<Void, Never>?
    /// Die Variante, die ⌘D lädt; die erste, wenn die Varianten kommen.
    var chosenVariant: ModelVariant.ID? {
        didSet { spiegeln() }
    }
    var chosen: ModelVariant? { variants.first { $0.id == chosenVariant } }

    /// nil, bis die Seite gefragt hat.
    private(set) var ollamaStatus: OllamaServer.Status? {
        didSet { spiegeln() }
    }
    @ObservationIgnored private var statusTask: Task<Void, Never>?

    var ollamaRuns: Bool { if case .running = ollamaStatus { true } else { false } }

    /// Die Seite Laden ist zu sehen (das Menü wirkt nur dann auf ihre Auswahl).
    var offen = false {
        didSet {
            if offen, !oldValue { open() }
            spiegeln()
        }
    }

    /// Die Seite kam auf den Bildschirm: das Programm fragen und die Liste einmal füllen.
    func open() {
        checkProgram()
        if searchedQuery == nil { search(force: true) }
    }

    /// „Erneut prüfen“: ob Ollama läuft, oder ob der Ordner von LM Studio da ist.
    func checkProgram() {
        switch target {
        case .ollama: checkOllama()
        case .lmStudio: checkLMStudio()
        }
    }

    /// Sucht den Modelle-Ordner von LM Studio (nur auf der Platte, nie bei LM Studio selbst).
    func checkLMStudio() {
        lmStudioTask?.cancel()
        lmStudioTask = Task {
            let folder = await lmStudioFolder()
            guard !Task.isCancelled else { return }
            lmStudio = folder.map(Place.found) ?? .missing
            await countBytesOnDisk()
        }
    }

    /// Wie viel von jeder Variante im Ordner von LM Studio liegt (nach einem Download, der endete oder abgebrochen wurde).
    func countBytesOnDisk() async {
        guard let downloader = lmStudioDownloader else {
            bytesOnDisk = [:]
            return
        }
        let list = variants
        bytesOnDisk = await Self.bytes(of: list, with: downloader)
    }

    @concurrent
    private nonisolated static func bytes(of variants: [ModelVariant], with downloader: HuggingFaceDownloader) async -> [ModelVariant.ID: Int64] {
        Dictionary(uniqueKeysWithValues: variants.filter { !$0.files.isEmpty }.map { ($0.id, downloader.bytesOnDisk(of: $0)) })
    }

    /// „Erneut prüfen“, und jedes Mal, wenn die Seite aufgeht.
    func checkOllama() {
        statusTask?.cancel()
        let ollama = ollama
        statusTask = Task {
            let status = await ollama.status()
            if !Task.isCancelled { ollamaStatus = status }
        }
    }

    /// Sucht nach `query`; dieselben Worte wie gezeigt gehen nur mit `force` („Erneut versuchen“) noch einmal raus.
    func search(force: Bool = false) {
        let words = query.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard words != pendingQuery, force || words != searchedQuery else { return }
        searchTask?.cancel()
        searchPhase = .busy
        pendingQuery = words
        let catalog = catalog
        searchTask = Task {
            defer { if pendingQuery == words { pendingQuery = nil } }
            do {
                let found = try await catalog.search(words)
                guard !Task.isCancelled else { return }
                results = found
                searchedQuery = words
                searchPhase = .done
                if !found.contains(where: { $0.id == selection }) { selection = nil }
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                results = []
                searchedQuery = words
                selection = nil
                searchPhase = .failed(LoadProblem.from(error, peer: target == .ollama ? .library : .huggingFace))
            }
        }
    }

    /// Wartet auf die laufende Suche, die Varianten und die Antwort des Programms (Selbsttest, Bilder).
    func settled() async {
        await searchTask?.value
        await variantTask?.value
        await statusTask?.value
        await lmStudioTask?.value
    }

    /// „Erneut versuchen“ unter Varianten, die nicht lesbar waren.
    func reloadVariants() { loadVariants() }

    private func loadVariants() {
        variantTask?.cancel()
        variants = []
        chosenVariant = nil
        guard let model = selectedModel else {
            variantPhase = .idle
            return
        }
        variantPhase = .busy
        let catalog = catalog, peer: LoadProblem.Peer = target == .ollama ? .library : .huggingFace
        variantTask = Task {
            do {
                let found = try await catalog.variants(of: model)
                guard !Task.isCancelled else { return }
                variants = found
                chosenVariant = found.first?.id
                await countBytesOnDisk()
                guard !Task.isCancelled else { return }
                variantPhase = .done
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                variantPhase = .failed(LoadProblem.from(error, peer: peer))
            }
        }
    }

    // MARK: Laden (aus KIFinders AppModel)

    /// Das Programm einer Variante: Varianten von Hugging Face bringen ihre Dateien mit (LM Studio), die von Ollama nicht.
    func program(of variant: ModelVariant) -> Program { variant.files.isEmpty ? .ollama : .lmStudio }

    /// Die Variante liegt schon im Ordner ihres Programms (die letzte Suche der Seite Modelle fand sie dort).
    func isInstalled(_ variant: ModelVariant) -> Bool {
        let models = modelle.result.models
        guard program(of: variant) == .lmStudio else {
            return models.contains { $0.program == .ollama && $0.name == variant.reference }
        }
        guard case .found(let folder) = lmStudio, let place = LMStudioLayout.place(of: variant, in: folder)?.standardizedFileURL.path
        else { return false }
        return models.contains { $0.program == .lmStudio && ($0.id == place || $0.location.standardizedFileURL.path == place) }
    }

    /// Warum „Laden“ für diese Variante ruht; nil, wenn sie laden darf. Auch der Tooltip des ausgegrauten Knopfs.
    func loadRefusal(for variant: ModelVariant) -> String? {
        if program(of: variant) == .ollama {
            switch ollamaStatus {
            case .notRunning: return String(localized: "Ollama läuft nicht")
            case .notInstalled: return String(localized: "Ollama ist nicht installiert")
            case nil: return String(localized: "Prüfe, ob Ollama läuft …")
            case .running: break
            }
        } else {
            switch lmStudio {
            case .missing: return String(localized: "LM Studio ist nicht installiert")
            case nil: return String(localized: "Prüfe, ob LM Studio da ist …")
            case .found: break
            }
        }
        if isInstalled(variant) { return String(localized: "„\(variant.title)“ ist schon geladen") }
        if case .running = downloads.state(of: variant.reference) { return String(localized: "„\(variant.title)“ wird gerade geladen") }
        return nil
    }

    /// „Laden“ an einer Variante, Ablage > „… laden“ (⌘D): Ollama holt sie, oder (S-049) Mothership lädt sie von Hugging Face
    /// in den Ordner von LM Studio; danach sucht die Seite Modelle neu, und das Modell steht unter seinem Programm.
    func download(_ variant: ModelVariant? = nil) {
        guard let variant = variant ?? (offen ? chosen : nil), loadRefusal(for: variant) == nil else { return }
        let downloader: any ModelDownloader
        if program(of: variant) == .ollama {
            downloader = ollama
        } else {
            // Ein Prüflauf schreibt nur ins Suchheim in /tmp, nie in den Ordner von LM Studio der Person.
            guard let lmStudio = lmStudioDownloader, !Store.isOverridden || SearchHome.isInTmp(lmStudio.models) else { return }
            downloader = lmStudio
        }
        downloads.start(variant, into: program(of: variant), with: downloader) { [weak self] in
            guard let self else { return }
            // Danach steht das Modell unter seinem Programm; „Geladen“ und ⌘D folgen der neuen Suche.
            modelle.rescan()
            Task {
                await self.modelle.scanFinished()
                self.spiegeln()
            }
        }
    }

    /// Der Modelle-Ordner von LM Studio: der erste LM-Studio-Suchordner, den es gibt (Einstellungen > Modelle kann ihn
    /// verlegen); im Prüflauf nur einer in /tmp.
    func lmStudioFolder() async -> URL? {
        let folders = await modelle.suchordnerJetzt()
        guard let folder = folders.first(where: { $0.program == .lmStudio && $0.exists })?.url,
              !Store.isOverridden || SearchHome.isInTmp(folder) else { return nil }
        return folder
    }

    /// Darstellung > Laden für Ollama / Laden für LM Studio, der Umschalter in der Werkzeugleiste: zeigt die Seite Laden.
    func loadFor(_ ziel: LoadTarget) {
        modelle.seite = .laden
        target = ziel
    }

    /// Ablage > Auf Hugging Face öffnen, der Knopf an einem Modell mit Anmeldung: seine Seite im Browser.
    func openOnHub() {
        guard offen, let model = selectedModel, model.isOnHub, HuggingFaceHub.isRepo(model.name) else { return }
        Webseite.oeffnen(HuggingFaceHub.site.appending(path: model.name))
    }

    /// Darstellung > Modelle neu durchsuchen auf der Seite Laden: das Programm und die Suche noch einmal.
    func refresh() {
        checkProgram()
        search(force: true)
    }

    /// Was das Menü über die Seite Laden wissen muss.
    private func spiegeln() {
        let menu = MenuState.shared
        let gewaehlt = offen ? chosen : nil
        let titel = gewaehlt.map { String(localized: "„\($0.title)“ laden") } ?? String(localized: "Variante laden")
        if menu.ladenTitel != titel { menu.ladenTitel = titel }
        let kann = gewaehlt.map { loadRefusal(for: $0) == nil } ?? false
        if menu.kannLaden != kann { menu.kannLaden = kann }
        if menu.laedtHerunter != downloads.isRunning { menu.laedtHerunter = downloads.isRunning }
        if menu.ladenFuer != target { menu.ladenFuer = target }
        let hub = offen && selectedModel?.isOnHub == true
        if menu.kannAufHubOeffnen != hub { menu.kannAufHubOeffnen = hub }
    }
}

/// Eine Webseite im Browser („ollama.com öffnen“). Prüfläufe öffnen nie den Browser; sie merken sich den Aufruf.
enum Webseite {
    private(set) static var imPruefLauf: [URL] = []

    static func oeffnen(_ url: URL) {
        if Store.isOverridden { imPruefLauf.append(url) } else { NSWorkspace.shared.open(url) }
    }
}
