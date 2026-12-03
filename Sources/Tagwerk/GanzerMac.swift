import Foundation
import KIFinderKit
import Synchronization

/// S-047 (aus KIFinder): was ein Lauf von **Ganzen Mac durchsuchen** von der Modellliste braucht: den Stand einer
/// fertigen Suche und einen Weg, gefundene Ordner zu Suchordnern zu machen. `ModellSammlung` ist die Liste.
protocol WholeMacList: AnyObject {
    /// Wartet, bis keine Suche läuft; dann die Modelle, jeder bekannte Suchordner (der Lauf überspringt sie) und die
    /// Ordner, die die Person entfernt hat (nie wieder hinzugefügt).
    func settledList() async -> SettledList
    /// Jeder Ordner wird Suchordner („Gefunden bei „Ganzen Mac durchsuchen““) und gleich durchsucht.
    func addFoundFolders(_ folders: [URL], besides known: [SearchFolder])
}

/// Die Liste nach einer fertigen Suche, wie ein Lauf von Ganzen Mac durchsuchen sie sieht.
struct SettledList {
    var models: Set<Model.ID>
    var known: [SearchFolder]
    var dismissed: Set<String>
}

/// Was **Ganzen Mac durchsuchen** über der Liste zeigt.
enum WholeMacState: Equatable {
    /// Nichts: noch kein Lauf, oder die Meldung ist weg.
    case idle
    /// Läuft; der Fortschritt kommt mit dem ersten Ordner.
    case running(WholeMacSearch.Progress?)
    /// Fertig (oder gestoppt), mit der Meldung, für `ModellZeit.ganzerMacMeldung`.
    case finished(WholeMacSummary)

    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    var summary: WholeMacSummary? {
        if case .finished(let summary) = self { return summary }
        return nil
    }
}

/// Wie lange Hinweise der Seite Modelle stehen bleiben.
enum ModellZeit {
    /// „3 neue Modelle gefunden“ über der Liste.
    static let ganzerMacMeldung: Duration = .seconds(12)
}

/// Der Lauf von **Ganzen Mac durchsuchen** (⇧⌘F): Start, „Stopp“, Fortschritt und Meldung („3 neue Modelle gefunden“),
/// die nach `ModellZeit.ganzerMacMeldung` von selbst geht. Die Liste wird hereingereicht; der Lauf weiß nichts von Fenstern.
@Observable
final class WholeMacRunner {
    private(set) var state: WholeMacState = .idle {
        didSet { if oldValue.isRunning != isRunning { laeuftGeaendert(isRunning) } }
    }
    var isRunning: Bool { state.isRunning }
    /// Menüs beobachten dieses Modell nicht; sie lesen einen Spiegel (`MenuState`).
    @ObservationIgnored private let laeuftGeaendert: (Bool) -> Void
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Zählt die Läufe, damit die Meldung eines früheren Laufs nie einen späteren schließt.
    @ObservationIgnored private var run = 0
    @ObservationIgnored private let roots: @Sendable () -> [URL]
    @ObservationIgnored private let pause: TimeInterval?

    init(laeuftGeaendert: @escaping (Bool) -> Void = { _ in }, roots: @escaping @Sendable () -> [URL] = ModelleTestModus.wholeMacRoots,
         pause: TimeInterval? = ModelleTestModus.walkPause) {
        self.laeuftGeaendert = laeuftGeaendert
        self.roots = roots
        self.pause = pause
    }

    /// Durchläuft die Wurzeln neben dem Hauptfaden, ohne die bekannten Suchordner; jeder neue Ordner mit Modelldateien
    /// wird Suchordner von `list`. „Stopp“ behält, was schon gefunden ist. Nichts geschieht, solange ein Lauf geht.
    func start(for list: some WholeMacList) {
        guard task == nil else { return }
        state = .running(nil)
        run += 1
        let thisRun = run, pause = pause, roots = roots
        task = Task {
            let before = await list.settledList()
            let throttle = ProgressThrottle { progress in
                Task { @MainActor in self.show(progress) }
            }
            let (outcome, folders) = await Self.walk(roots: roots, skipping: before.known, dismissed: before.dismissed,
                                                     pause: pause, report: throttle)
            list.addFoundFolders(folders, besides: before.known)
            let after = await list.settledList()
            let new = after.models.subtracting(before.models).count
            state = .finished(WholeMacSummary(newModels: new, unreadableFolders: outcome.unreadableFolders, stopped: outcome.stopped))
            task = nil
            Task {
                try? await Task.sleep(for: ModellZeit.ganzerMacMeldung)
                if run == thisRun { closeMessage() }
            }
        }
    }

    /// „Stopp“ (Escape) oder Darstellung > Durchsuchen stoppen: der Lauf endet sofort; Gefundenes bleibt.
    func stop() {
        task?.cancel()
    }

    func closeMessage() {
        if case .finished = state { state = .idle }
    }

    /// Wartet, bis ein Lauf zu Ende ist (seine Meldung steht).
    func finished() async {
        while isRunning { await task?.value }
    }

    private func show(_ progress: WholeMacSearch.Progress) {
        if isRunning { state = .running(progress) }
    }

    @concurrent
    private nonisolated static func walk(roots: @Sendable () -> [URL], skipping known: [SearchFolder], dismissed: Set<String>,
                                         pause: TimeInterval?, report: ProgressThrottle) async -> (WholeMacSearch.Outcome, [URL]) {
        let outcome = WholeMacSearch.walk(roots: roots(), skipping: known.map(\.url),
                                          shouldStop: { Task.isCancelled }) { progress in
            if let pause { Thread.sleep(forTimeInterval: pause) }
            report.offer(progress)
        }
        return (outcome, WholeMacSearch.newFolders(for: outcome.finds, known: known, dismissed: dismissed))
    }
}

/// Gibt den Fortschritt höchstens zehnmal je Sekunde weiter, damit das Fenster nicht mit jedem Ordner neu zeichnet.
nonisolated final class ProgressThrottle: Sendable {
    private let last = Mutex<ContinuousClock.Instant?>(nil)
    private let show: @Sendable (WholeMacSearch.Progress) -> Void

    init(show: @escaping @Sendable (WholeMacSearch.Progress) -> Void) {
        self.show = show
    }

    func offer(_ progress: WholeMacSearch.Progress) {
        let now = ContinuousClock.now
        let due = last.withLock { last in
            guard last.map({ now - $0 >= .milliseconds(100) }) ?? true else { return false }
            last = now
            return true
        }
        if due { show(progress) }
    }
}
