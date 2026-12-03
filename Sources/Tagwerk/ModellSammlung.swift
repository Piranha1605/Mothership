import Foundation
import KIFinderKit

/// Eine Seite des Abschnitts **Modelle** in der Seitenleiste (S-044): „Alle Modelle“ oder ein Programm mit Modellen.
enum ModellSeite: Hashable, Identifiable {
    case alle
    case programm(Program)
    /// S-048: neue Modelle suchen und laden (die Seite Laden, `LadenSeite`); steht in der Seitenleiste unter „Alle Modelle“.
    case laden

    /// Kurz und ASCII, für Bilder und Prüfungen („alle“, „ollama“).
    var id: String {
        switch self {
        case .alle: "alle"
        case .programm(let programm): programm.id
        case .laden: "laden"
        }
    }

    var titel: String {
        switch self {
        case .alle: String(localized: "Alle Modelle")
        case .programm(let programm): ModellTexte.programm(programm)
        case .laden: String(localized: "Laden")
        }
    }

    var symbol: String {
        switch self {
        case .alle: "square.stack.3d.up"
        case .programm: "cube"
        case .laden: "arrow.down.circle"
        }
    }
}

/// Die Seite **Modelle** aus KIFinder (S-044 bis S-047), ohne Laden (Version 6): was die Suche fand, die gewählte Seite
/// und das gewählte Modell, Papierkorb, Suchordner und „Ganzen Mac durchsuchen“. Es wird nichts gespeichert außer den
/// Suchordnern; die Modelle werden bei jedem Start neu gesucht.
@Observable
final class ModellSammlung {
    init() {
        // S-046: beim ersten Start KIFinders Suchordner übernehmen (nur wenn Mothership noch keine eigenen hat).
        uebernahme = SuchordnerUebernahme.uebernehmen(von: ModelleTestModus.kiFinderFile, nach: ModelleTestModus.settingsFile)
        folderSettings = FolderSettings.loadCleaned(from: ModelleTestModus.settingsFile, home: ModelleTestModus.searchHome)
        wholeMac = WholeMacRunner(laeuftGeaendert: { MenuState.shared.ganzerMacLaeuft = $0 })
    }

    /// Was die Übernahme aus KIFinder beim Start ergab.
    @ObservationIgnored private(set) var uebernahme: SuchordnerUebernahme.Ergebnis = .keineQuelle

    /// Die Seite, die das Arbeitsfenster zeigt; nil, solange eine andere Seite (Startseite …) gewählt ist.
    var seite: ModellSeite? {
        didSet {
            if seite != nil, oldValue == nil { geoeffnet?() }
            // Seite Modelle verlassen: keine unsichtbare Auswahl, auf die das Menü wirken könnte.
            if seite == nil {
                selection = nil
                trashQuestion = nil
            }
            dropHiddenSelection()
            if seite != oldValue { seiteGewechselt?(seite) }
        }
    }
    /// S-048: ruft `AppModel` nach jedem Wechsel der Seite (die Seite Laden weiß dann, ob sie zu sehen ist).
    @ObservationIgnored var seiteGewechselt: ((ModellSeite?) -> Void)?
    /// Ruft `AppModel`, wenn die Person eine Modelle-Seite öffnet (die andere Auswahl der Seitenleiste geht dann).
    @ObservationIgnored var geoeffnet: (() -> Void)?
    /// Kurze Hinweise unten im Arbeitsfenster („… liegt im Papierkorb.“, „Wähle zuerst ein Modell.“).
    @ObservationIgnored var melden: ((String) -> Void)?

    /// Die Seite, deren Modelle die Liste zeigt.
    var aktuelleSeite: ModellSeite { seite ?? .alle }

    var selection: Model.ID?
    /// Größte zuerst; ein Klick auf einen Spaltenkopf ändert es. Bleibt beim Seitenwechsel.
    var sortOrder = ModelList.defaultOrder
    /// Was im Suchfeld steht, solange eine Modelle-Seite offen ist.
    var suchtext = "" {
        didSet { dropHiddenSelection() }
    }
    var result: ScanResult = .empty
    private(set) var isScanning = false
    /// Die erste Suche ist fertig; vorher wäre „Keine Modelle gefunden“ falsch.
    private(set) var hasSearched = false
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var rescanPending = false

    /// Die Rückfrage vor dem Papierkorb; das Fenster zeigt sie, solange sie gesetzt ist.
    var trashQuestion: TrashPlan?
    /// Was zuletzt schiefging, als Hinweisfenster.
    var trashProblem: String?
    @ObservationIgnored private var trashTask: Task<Void, Never>?
    @ObservationIgnored let trash: any TrashCan = ModelleTestModus.trash
    let searchHome = ModelleTestModus.searchHome
    private(set) var folderSettings: FolderSettings
    @ObservationIgnored let settingsFile = ModelleTestModus.settingsFile
    /// Unter der Tabelle in Einstellungen > Modelle, wenn eine Änderung nicht ging.
    var folderProblem: String?

    let wholeMac: WholeMacRunner
    /// Gesetzt, solange der Festplattenvollzugriff fehlt: der Hinweis über der Liste.
    private(set) var diskAccess: DiskAccessHint?
    @ObservationIgnored let accessHome = ModelleTestModus.accessHome
    @ObservationIgnored let systemRoot = ModelleTestModus.systemRoot

    /// Jeder Suchordner mit seinem Zustand, für Einstellungen > Modelle.
    private(set) var searchFolders: [SearchFolder] = []
    @ObservationIgnored private var foldersTask: Task<Void, Never>?

    private var searchSettings: FolderSettings {
        SearchHome.searchSettings(folderSettings, environment: ModelleTestModus.umgebung)
    }

    /// Beim Start: im Prüflauf die Schein-Modelle, dann die erste Suche.
    func starten() {
        ModellFixture.seedIfRequested(home: searchHome)
        rescan()
    }

    // MARK: Seiten und Liste

    /// „Alle Modelle“, dann jedes Programm mit Modellen. „Laden“ (S-048) steht in der Seitenleiste dazwischen, ist aber keine Liste.
    var seiten: [ModellSeite] { [.alle] + result.programs.map(ModellSeite.programm) }

    func models(on seite: ModellSeite) -> [Model] {
        switch seite {
        case .alle: result.models
        case .programm(let programm): result.models.filter { $0.program == programm }
        case .laden: []
        }
    }

    func visibleModels(on seite: ModellSeite) -> [Model] {
        ModelList.sorted(ModelList.matching(models(on: seite), query: suchtext, extra: { [ModellTexte.art($0.kind)] }), by: sortOrder)
    }

    var visibleModels: [Model] { visibleModels(on: aktuelleSeite) }

    var selectedModel: Model? {
        selection.flatMap { id in result.models.first { $0.id == id } }
    }

    var belegtText: String { ModellTexte.belegt(result.occupiedBytes) }

    /// Info zeigt nur ein Modell, das die Liste zeigt.
    private func dropHiddenSelection() {
        if let selected = selectedModel, !visibleModels.contains(selected) { selection = nil }
    }

    private func chosenModel(_ id: Model.ID?) -> Model? {
        (id ?? selection).flatMap { id in result.models.first { $0.id == id } }
    }

    /// Return im Suchfeld: das erste Modell der Liste wählen.
    func erstesWaehlen() {
        if let erstes = visibleModels.first { selection = erstes.id }
    }

    // MARK: Finder und Papierkorb (S-045)

    /// Warum das gewählte (oder dieses) Modell nicht in den Papierkorb darf; nil, wenn es darf.
    func trashRefusal(for id: Model.ID? = nil) -> String? { chosenModel(id).flatMap(ModellTexte.verweigert) }

    /// Ablage > Im Finder zeigen (⌥⌘F): der Finder mit der Gewichtsdatei.
    func showInFinder(_ id: Model.ID? = nil) {
        guard let chosen = chosenModel(id) else {
            melden?(String(localized: "Wähle zuerst ein Modell."))
            return
        }
        FinderZeigen.zeigen(chosen.location)
    }

    /// Ablage > In den Papierkorb legen… (⌥⌘P), Entf in der Liste: plant, was geht, dann fragt Mothership.
    func askToTrash(_ id: Model.ID? = nil) {
        guard let chosen = chosenModel(id) else {
            melden?(String(localized: "Wähle zuerst ein Modell."))
            return
        }
        // Apple Intelligence (und was sein Programm selbst verwaltet) bekommt keine Frage, nur den Grund.
        if let grund = ModellTexte.verweigert(chosen) {
            melden?(grund)
            return
        }
        guard trashQuestion == nil, trashTask == nil else { return }
        let found = result
        trashTask = Task {
            trashQuestion = await Self.plan(chosen, in: found)
            trashTask = nil
        }
    }

    /// „In den Papierkorb legen“ in der Rückfrage: legt weg, was der Plan sagt, dann sucht Mothership neu.
    func confirmTrash(_ plan: TrashPlan) {
        guard trashTask == nil else { return }
        trashQuestion = nil
        let trash = trash
        trashTask = Task {
            let outcome = await Self.run(plan, with: trash)
            if !outcome.moved.isEmpty { melden?(ModellTexte.imPapierkorb(plan.model.name)) }
            trashProblem = ModellTexte.problem(outcome)
            if selection == plan.model.id { selection = nil }
            rescan()
            await scanFinished()
            trashTask = nil
        }
    }

    func trashFinished() async {
        await trashTask?.value
    }

    @concurrent
    private nonisolated static func plan(_ model: Model, in result: ScanResult) async -> TrashPlan? {
        TrashPlan(model: model, in: result)
    }

    @concurrent
    private nonisolated static func run(_ plan: TrashPlan, with trash: any TrashCan) async -> TrashOutcome {
        plan.run(with: trash)
    }

    // MARK: Suchordner (S-046)

    /// „Ordner hinzufügen…“: ein eigener Suchordner. False mit Hinweis, wenn er schon in der Liste steht.
    @discardableResult
    func addFolder(_ url: URL) -> Bool {
        var changed = folderSettings
        guard changed.add(url, origin: .person, besides: searchFolders) else {
            folderProblem = String(localized: "„\(url.lastPathComponent)“ steht schon in der Liste.")
            return false
        }
        apply(changed)
        return true
    }

    func removeFolder(key: String) { change { $0.remove(key: key) } }
    func setFolder(key: String, on isOn: Bool) { change { $0.setOn(isOn, key: key) } }
    func moveFolder(key: String, to url: URL) { change { $0.move(key: key, to: url) } }
    func resetFolder(key: String) { change { $0.reset(key: key) } }

    /// Für Bilder und Prüfungen: andere Suchordner-Einstellungen auf einmal (etwa alle aus, dann wieder die alten).
    func ordnerEinstellungen(_ neu: FolderSettings) { apply(neu) }

    private func change(_ edit: (inout FolderSettings) -> Void) {
        var changed = folderSettings
        edit(&changed)
        apply(changed)
    }

    /// Sichert die Änderung, frischt die Ordnerliste auf und sucht gleich neu.
    private func apply(_ changed: FolderSettings) {
        folderSettings = changed
        folderProblem = nil
        do {
            try changed.save(to: settingsFile)
        } catch {
            folderProblem = String(localized: "Konnte die Ordner nicht sichern: \(error.localizedDescription)")
        }
        let home = searchHome, environment = ModelleTestModus.searchEnvironment, settings = searchSettings, system = systemRoot
        foldersTask = Task { searchFolders = await Self.folders(home: home, environment: environment, settings: settings, system: system) }
        rescan()
    }

    /// S-049: die Suchordner, frisch von der Platte (wo LM Studio seine Modelle hat).
    func suchordnerJetzt() async -> [SearchFolder] {
        let home = searchHome, environment = ModelleTestModus.searchEnvironment, settings = searchSettings, system = systemRoot
        return await Self.folders(home: home, environment: environment, settings: settings, system: system)
    }

    @concurrent
    private nonisolated static func folders(home: URL, environment: [String: String], settings: FolderSettings,
                                            system: URL) async -> [SearchFolder] {
        ModelSearch.searchFolders(home: home, environment: environment, settings: settings, system: system)
    }

    // MARK: Suchen (S-044, S-047)

    /// Darstellung > Ganzen Mac durchsuchen (⇧⌘F), noch einmal: Durchsuchen stoppen.
    func searchWholeMac() {
        if wholeMac.isRunning { wholeMac.stop() } else { wholeMac.start(for: self) }
    }

    /// Darstellung > Modelle neu durchsuchen (⌥⇧⌘R). Läuft neben dem Hauptfaden; ein Aufruf während einer Suche
    /// sucht danach noch einmal, damit keine Änderung verloren geht.
    func rescan() {
        guard !isScanning else {
            rescanPending = true
            return
        }
        isScanning = true
        let home = searchHome, environment = ModelleTestModus.searchEnvironment, settings = searchSettings, accessHome = accessHome
        let system = systemRoot
        scanTask = Task {
            // Erst der Zugriff: ohne ihn bleiben die Container anderer Apps undurchsucht (sonst fragt macOS die Person).
            let access = await Self.checkAccess(home: accessHome)
            let found = await Self.search(home: home, environment: environment, settings: settings,
                                          searchProtected: access == nil, system: system)
            searchFolders = await Self.folders(home: home, environment: environment, settings: settings, system: system)
            diskAccess = access
            result = found
            // Ein Programm ohne Modelle verlässt die Seitenleiste; seine Seite wird „Alle Modelle“.
            if case .programm(let programm) = seite, !found.programs.contains(programm) { seite = .alle }
            if let selection, !found.models.contains(where: { $0.id == selection }) { self.selection = nil }
            hasSearched = true
            isScanning = false
            if rescanPending {
                rescanPending = false
                rescan()
            }
        }
    }

    func scanFinished() async {
        await foldersTask?.value
        while isScanning { await scanTask?.value }
    }

    @concurrent
    private nonisolated static func checkAccess(home: URL) async -> DiskAccessHint? {
        DiskAccess.check(home: home)
    }

    @concurrent
    private nonisolated static func search(home: URL, environment: [String: String], settings: FolderSettings,
                                           searchProtected: Bool, system: URL) async -> ScanResult {
        ModelSearch.run(home: home, environment: environment, settings: settings, searchProtected: searchProtected, system: system)
    }
}

/// Ganzen Mac durchsuchen meldet an die Liste: sie liest die fertige Suche und nimmt die gefundenen Ordner auf.
extension ModellSammlung: WholeMacList {
    func settledList() async -> SettledList {
        await scanFinished()
        // Ein Lauf ohne neue Ordner startet keine Suche: der Hinweis zum Festplattenvollzugriff folgt ihm trotzdem.
        diskAccess = await Self.checkAccess(home: accessHome)
        return SettledList(models: Set(result.models.map(\.id)), known: searchFolders, dismissed: folderSettings.dismissed)
    }

    func addFoundFolders(_ folders: [URL], besides known: [SearchFolder]) {
        var changed = folderSettings
        var added = false
        for folder in folders {
            added = changed.add(folder, origin: .wholeMacSearch, besides: known) || added
        }
        if added { apply(changed) }
    }
}
