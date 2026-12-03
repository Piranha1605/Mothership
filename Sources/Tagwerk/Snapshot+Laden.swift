import AppKit
import KIFinderKit

/// Bilder der Seite Laden (S-048, S-049) und von „Im Chat ausprobieren“ (S-050), über die Pforte und das Schein-Netz:
/// `modelle-laden` (wie die Seite aufgeht), `modelle-laden-ollama` (qwen3 gewählt, Varianten in Info, eine geladen, eine lädt
/// bei 41 %), `modelle-laden-ollama-aus` (Leiste „Ollama läuft nicht“), `modelle-laden-lmstudio` (Qwen3 14B mit dem Hinweis zum
/// Arbeitsspeicher, Q2_K geladen, Q4_K_M lädt weiter ab einer .part-Datei), `modelle-laden-lmstudio-anmeldung`,
/// `modelle-laden-lmstudio-fehlt` und `modelle-info-chat` (Info eines Ollama-Modells mit „Im Chat ausprobieren“).
/// `APP_SNAPSHOT_PAGES=laden` macht nur diese. Was ein Bild in den Testordner legt, nimmt es danach wieder weg.
extension Snapshot {
    static func ladenBilder(model: AppModel, dir: String, mode: String, only: Set<String>?) async {
        let namen = ["modelle-laden", "modelle-laden-ollama", "modelle-laden-ollama-aus", "modelle-laden-lmstudio",
                     "modelle-laden-lmstudio-anmeldung", "modelle-laden-lmstudio-fehlt", "modelle-info-chat"]
        func gewollt(_ name: String) -> Bool { only == nil || only?.contains("laden") == true || only?.contains(name) == true }
        guard namen.contains(where: gewollt) else { return }
        let laden = model.laden, modelle = model.modelle
        await modelle.scanFinished()
        let spalteVorher = model.rechteSpalte
        model.showsRightColumn = true
        model.rechteSpalte = .info
        laden.loadFor(.ollama)
        laden.query = ""
        laden.selection = nil
        await laden.settled()

        if gewollt("modelle-laden") {
            try? await Task.sleep(for: .seconds(1.2))
            await laden.settled()
            capture(to: "\(dir)/modelle-laden-\(mode).png")
        }
        if gewollt("modelle-laden-ollama") {
            laden.query = "qwen"
            laden.search()
            await laden.settled()
            laden.selection = "ollama:qwen3"
            try? await Task.sleep(for: .seconds(0.3))
            await laden.settled()
            // Erst eine Variante geladen: das Bild zeigt „Geladen“ und die Meldung neben dem laufenden Download.
            if let klein = laden.variants.first(where: { $0.name == "0.6b" }), !laden.isInstalled(klein) {
                laden.download(klein)
                await laden.downloads.ended(klein.reference)
                await modelle.scanFinished()
                try? await Task.sleep(for: .seconds(0.3))
                await modelle.scanFinished()
            }
            ScheinNetz.set { $0.pull = .hold }
            if let acht = laden.variants.first(where: { $0.name == "8b" }) {
                laden.chosenVariant = acht.id
                laden.download(acht)
            }
            try? await Task.sleep(for: .seconds(1.8))
            if !laden.downloads.isRunning { print("SNAPSHOT no running download") }
            capture(to: "\(dir)/modelle-laden-ollama-\(mode).png")
            laden.downloads.cancelAll()
            ScheinNetz.set { $0.pull = .complete }
            for item in laden.downloads.items { laden.downloads.dismiss(item.id) }
            // Das geladene qwen3:0.6b geht wieder, damit das dunkle Bild der Modelle dem hellen gleicht.
            let manifest = modelle.searchHome.appending(path: ".ollama/models/manifests/registry.ollama.ai/library/qwen3/0.6b")
            if SearchHome.isInTmp(manifest) { try? FileManager.default.removeItem(at: manifest) }
            modelle.rescan()
            await modelle.scanFinished()
        }
        if gewollt("modelle-laden-ollama-aus") {
            ScheinNetz.set { $0.ollama = .stopped }
            laden.checkOllama()
            await laden.settled()
            try? await Task.sleep(for: .seconds(0.8))
            capture(to: "\(dir)/modelle-laden-ollama-aus-\(mode).png")
            ScheinNetz.set { $0.ollama = .running }
            laden.checkOllama()
            await laden.settled()
        }
        if ["modelle-laden-lmstudio", "modelle-laden-lmstudio-anmeldung", "modelle-laden-lmstudio-fehlt"].contains(where: gewollt) {
            await lmStudioBilder(model: model, dir: dir, mode: mode, gewollt: gewollt)
        }
        laden.query = ""
        laden.selection = nil
        if gewollt("modelle-info-chat") {
            modelle.seite = .alle
            // Erst die Tabelle aufbauen lassen, dann wählen: beides in einem Zug ließ AppKit über einen wiedereintretenden
            // Tabellen-Delegaten klagen.
            try? await Task.sleep(for: .seconds(0.8))
            modelle.selection = modelle.result.models.first { $0.name == "llama3.3:70b" }?.id
            model.rechteSpalte = .info
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/modelle-info-chat-\(mode).png")
            // Die Auswahl erst loslassen, dann die Seite verlassen (sonst klagt AppKit über die Tabelle).
            modelle.selection = nil
            try? await Task.sleep(for: .seconds(0.5))
        }
        modelle.seite = nil
        model.sidebar = .startseite
        model.rechteSpalte = spalteVorher
        try? await Task.sleep(for: .seconds(0.5))
    }

    private static func lmStudioBilder(model: AppModel, dir: String, mode: String, gewollt: (String) -> Bool) async {
        let laden = model.laden, modelle = model.modelle
        laden.loadFor(.lmStudio)
        await laden.settled()
        guard case .found(let ordner) = laden.lmStudio, SearchHome.isInTmp(ordner) else {
            return print("SNAPSHOT no LM Studio folder in /tmp")
        }
        let repo = "bartowski/Qwen3-14B-GGUF"
        let gesaet = ordner.appending(path: repo)
        if gewollt("modelle-laden-lmstudio") {
            // Eine Variante liegt schon im Ordner von LM Studio, von einer anderen ein abgebrochener Download.
            if let schein = ScheinNetz.hub.first(where: { $0.id == repo }),
               let fertig = LMStudioLayout.target(repo: repo, file: "Qwen3-14B-Q2_K.gguf", in: ordner) {
                ModellFixture.file(fertig, schein.head, 5_750_000_000)
                ModellFixture.seedPart(models: ordner, repo: repo, file: "Qwen3-14B-Q4_K_M.gguf", bytes: 3_690_000_000)
            }
            modelle.rescan()
            await modelle.scanFinished()
            laden.query = "qwen3 14b"
            laden.search()
            await laden.settled()
            laden.selection = "huggingface:\(repo)"
            try? await Task.sleep(for: .seconds(0.3))
            await laden.settled()
            ScheinNetz.set { $0.hubPull = .hold }
            if let vier = laden.variants.first(where: { $0.name == "Q4_K_M" }) {
                laden.chosenVariant = vier.id
                laden.download(vier)
            }
            try? await Task.sleep(for: .seconds(1.8))
            if !laden.downloads.isRunning { print("SNAPSHOT no running download") }
            capture(to: "\(dir)/modelle-laden-lmstudio-\(mode).png")
            laden.downloads.cancelAll()
            ScheinNetz.set { $0.hubPull = .complete }
            try? await Task.sleep(for: .seconds(0.5))
        }
        if gewollt("modelle-laden-lmstudio-anmeldung") {
            laden.query = "gemma"
            laden.search()
            await laden.settled()
            laden.selection = "huggingface:google/gemma-3-4b-it-qat-q4_0-gguf"
            await laden.settled()
            try? await Task.sleep(for: .seconds(0.8))
            capture(to: "\(dir)/modelle-laden-lmstudio-anmeldung-\(mode).png")
        }
        if gewollt("modelle-laden-lmstudio-fehlt") {
            ModellFixture.hideLMStudio(home: modelle.searchHome)
            laden.selection = nil
            laden.checkProgram()
            await laden.settled()
            try? await Task.sleep(for: .seconds(0.8))
            capture(to: "\(dir)/modelle-laden-lmstudio-fehlt-\(mode).png")
            ModellFixture.showLMStudio(home: modelle.searchHome)
        }
        // Was das Bild gesät hat, geht wieder; die späteren Bilder bleiben gleich.
        try? FileManager.default.removeItem(at: gesaet)
        let org = gesaet.deletingLastPathComponent()
        if (try? FileManager.default.contentsOfDirectory(atPath: org.path))?.isEmpty == true { try? FileManager.default.removeItem(at: org) }
        laden.loadFor(.ollama)
        await laden.settled()
        modelle.rescan()
        await modelle.scanFinished()
    }
}
