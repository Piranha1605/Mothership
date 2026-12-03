import Foundation
import KIFinderKit

/// S-048 (KIFinders `Downloads`): jeder Download, den die Person gestartet hat, mit seinem Stand, für die Leisten über der Liste.
/// Kennt den Lader nur als `ModelDownloader` (Ollama, oder S-049 der Ordner von LM Studio).
@Observable
final class Downloads {
    struct Item: Identifiable, Equatable {
        /// Die Kennung der Variante („qwen3:0.6b“, S-049 „org/repo/datei.gguf“).
        let id: String
        /// Wie Leiste und Meldung sie nennen (`ModelVariant.title`).
        let title: String
        /// Das Programm, unter dem das Modell danach steht; die Meldung nennt es.
        let program: Program
        var state: State
    }

    enum State: Equatable {
        /// Nil, bis der erste Stand kommt.
        case running(DownloadProgress?)
        case finished
        case failed(LoadProblem)
    }

    private(set) var items: [Item] = []
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    /// Nach jeder Änderung, damit das Menü folgt (`MenuState`).
    @ObservationIgnored var onChange: () -> Void = {}
    /// S-049: ein Download endete, scheiterte oder wurde abgebrochen (was auf der Platte liegt, hat sich geändert).
    @ObservationIgnored var onEnded: () -> Void = {}

    var isRunning: Bool { items.contains { if case .running = $0.state { true } else { false } } }

    func state(of reference: String) -> State? { items.first { $0.id == reference }?.state }

    /// Startet den Download, wenn er nicht schon läuft; `finished` danach, wenn er gut endete (die Suche neu).
    func start(_ variant: ModelVariant, into program: Program, with downloader: any ModelDownloader,
               finished: @escaping () -> Void) {
        let id = variant.reference, title = variant.title
        if case .running = state(of: id) { return }
        set(id, Item(id: id, title: title, program: program, state: .running(nil)))
        tasks[id] = Task {
            var last: DownloadProgress?
            do {
                for try await progress in downloader.download(variant) {
                    last = progress
                    set(id, Item(id: id, title: title, program: program, state: .running(progress)))
                }
                // Abbrechen beendet den Strom ohne Fehler.
                if Task.isCancelled { return }
                guard last?.phase == .done else { throw LoadProblem.unfinished }
                set(id, Item(id: id, title: title, program: program, state: .finished))
                onEnded()
                finished()
            } catch is CancellationError {
                return
            } catch {
                if Task.isCancelled { return }
                set(id, Item(id: id, title: title, program: program, state: .failed(LoadProblem.from(error, peer: downloader.peer))))
                onEnded()
            }
            tasks[id] = nil
        }
    }

    /// „Abbrechen“: die Verbindung schließt; Ollama, oder Mothership in seiner `.part`-Datei (S-049), behält, was da ist.
    func cancel(_ id: String) {
        let task = tasks[id]
        task?.cancel()
        tasks[id] = nil
        dismiss(id)
        // Neu gezählt, wenn der Leser steht; ein neuer Download derselben Variante wartet auf den Schreiber.
        Task {
            await task?.value
            onEnded()
        }
    }

    /// Ablage > Alle Downloads abbrechen.
    func cancelAll() {
        for item in items { if case .running = item.state { cancel(item.id) } }
    }

    /// „Schließen“ an einer Meldung, oder ihre Zeit ist um.
    func dismiss(_ id: String) {
        items.removeAll { $0.id == id }
        onChange()
    }

    /// Wartet, bis der Download zu Ende ist (Selbsttest).
    func ended(_ id: String) async {
        await tasks[id]?.value
    }

    private func set(_ id: String, _ item: Item) {
        if let index = items.firstIndex(where: { $0.id == id }) {
            items[index] = item
        } else {
            items.append(item)
        }
        onChange()
    }
}
