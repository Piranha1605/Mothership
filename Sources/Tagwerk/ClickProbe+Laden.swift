import AppKit
import KIFinderKit

/// Klickprobe der Seite Laden (S-048, S-049, aus KIFinders Klickprobe): die Zeile „Laden“ in der Seitenleiste, die Liste der
/// Treffer und die Varianten in Info über ihre Listen gewählt, der Umschalter „Laden für“ in der Werkzeugleiste und die
/// Menübefehle über die echte Menüleiste. Über die Pforte und das Schein-Netz; geladen wird nur ins Suchheim in /tmp.
extension ClickProbe {
    static func laden(model: AppModel, zeile: Int, sidebar: NSTableView, window: NSWindow) async {
        let laden = model.laden, modelle = model.modelle
        await click(row: zeile, in: sidebar)
        await SelfTest.warten(4, bis: { laden.searchPhase == .done && laden.ollamaStatus != nil })
        check("S-048 Klick auf „Laden“ in der Seitenleiste zeigt die Ollama-Bibliothek", modelle.seite == .laden && model.sidebar == nil
              && laden.results.count == ScheinNetz.library.count, "\(String(describing: modelle.seite)) \(laden.results.count)")
        let inhalt = window.contentView ?? NSView()
        guard let treffer = allTables(in: inhalt).first(where: { $0 !== sidebar && $0.numberOfRows == laden.results.count }) else {
            return check("S-048 die Seite Laden zeigt eine Zeile je Modell der Bibliothek", false)
        }
        var gesehen = Set<CatalogModel.ID>()
        for zeile in 0..<treffer.numberOfRows {
            await click(row: zeile, in: treffer)
            if laden.selection.map({ gesehen.insert($0).inserted }) != true {
                check("S-048 Klick auf Treffer \(zeile + 1) wählt ein neues Modell", false)
            }
        }
        check("S-048 jede Trefferzeile (\(treffer.numberOfRows)) wählt ihr Modell", gesehen.count == treffer.numberOfRows,
              "\(gesehen.count) von \(treffer.numberOfRows)")

        // qwen3 wählen: Info zeigt seine Varianten; die zweite Variante über die Liste wählen und mit ⌘D laden.
        guard let qwen = laden.results.firstIndex(where: { $0.name == "qwen3" }) else { return check("S-048 die Bibliothek hat qwen3", false) }
        model.showsRightColumn = true
        model.rechteSpalte = .info
        await click(row: qwen, in: treffer)
        await SelfTest.warten(4, bis: { laden.variantPhase == .done })
        try? await Task.sleep(for: .milliseconds(300))
        guard let varianten = allTables(in: inhalt).first(where: { $0 !== sidebar && $0 !== treffer && $0.numberOfRows == laden.variants.count }) else {
            return check("S-048 Info zeigt die Varianten von qwen3", false)
        }
        await click(row: 1, in: varianten)
        check("S-048 Klick auf Variante 2 wählt qwen3:0.6b", laden.chosenVariant == "qwen3:0.6b", laden.chosenVariant ?? "keine")
        if await menuePunkt("d", [.command]) {
            await laden.downloads.ended("qwen3:0.6b")
            await modelle.scanFinished()
            try? await Task.sleep(for: .milliseconds(300))
            await modelle.scanFinished()
            check("S-048 ⌘D lädt qwen3:0.6b; danach steht es unter Ollama",
                  modelle.models(on: .programm(.ollama)).contains { $0.name == "qwen3:0.6b" }, String(describing: laden.downloads.state(of: "qwen3:0.6b")))
            laden.downloads.dismiss("qwen3:0.6b")
        } else {
            check("S-048 „… laden“ (⌘D) steht im Menü Ablage", false)
        }

        // Ein laufender Download und Ablage > Alle Downloads abbrechen (⌥⌘.).
        ScheinNetz.set { $0.pull = .hold }
        await click(row: 3, in: varianten)
        _ = await menuePunkt("d", [.command])
        await SelfTest.warten(6, bis: {
            if case .running(let stand) = laden.downloads.state(of: "qwen3:8b") { (stand?.percent ?? 0) > 0 } else { false }
        })
        if await menuePunkt(".", [.command, .option]) {
            check("S-048 ⌥⌘. bricht alle Downloads ab", !laden.downloads.isRunning && laden.downloads.items.isEmpty,
                  "\(laden.downloads.items.map { "\($0.id) \($0.state)" }) Menü \(MenuState.shared.laedtHerunter)")
        } else {
            check("S-048 Alle Downloads abbrechen (⌥⌘.) steht im Menü Ablage", false)
        }
        ScheinNetz.set { $0.pull = .complete }

        // Ollama läuft nicht: die Leiste; ⌥⇧⌘R fragt noch einmal.
        ScheinNetz.set { $0.ollama = .stopped }
        _ = await performMenu(key: "r", modifiers: [.command, .option, .shift])
        await SelfTest.warten(2, bis: { laden.ollamaStatus == .notRunning })
        check("S-048 läuft Ollama nicht, sagt es die Seite nach ⌥⇧⌘R", laden.ollamaStatus == .notRunning)
        ScheinNetz.set { $0.ollama = .running }
        _ = await performMenu(key: "r", modifiers: [.command, .option, .shift])
        await SelfTest.warten(2, bis: { laden.ollamaRuns })
        check("S-048 ⌥⇧⌘R findet Ollama wieder", laden.ollamaRuns)

        // S-049: der Umschalter „Laden für“ in der Werkzeugleiste.
        guard let umschalter = segmente(in: window.contentView?.superview ?? inhalt, beschriftet: ["Ollama", "LM Studio"]) else {
            return check("S-049 die Seite Laden hat den Umschalter „Laden für“ in der Werkzeugleiste", false)
        }
        laden.query = ""
        await waehlen(segment: 1, von: umschalter)
        await SelfTest.warten(4, bis: { laden.target == .lmStudio && laden.searchPhase == .done && laden.lmStudio != nil })
        await laden.settled()
        check("S-049 Klick auf „LM Studio“ im Umschalter lädt für LM Studio und zeigt die Modelle von Hugging Face",
              laden.target == .lmStudio && laden.results.count == ScheinNetz.hub.count && MenuState.shared.ladenFuer == .lmStudio,
              "\(laden.target) \(laden.results.count)")
        try? await Task.sleep(for: .milliseconds(300))
        if let hub = allTables(in: inhalt).first(where: { $0 !== sidebar && $0.numberOfRows == laden.results.count }),
           let gesperrt = laden.results.firstIndex(where: \.needsLogin) {
            await click(row: gesperrt, in: hub)
            await laden.settled()
            let vorher = Webseite.imPruefLauf.count
            _ = await menuePunkt("o", [.command, .option, .control])
            check("S-049 ein Modell mit Anmeldung: ⌃⌥⌘O fragt nach seiner Seite auf Hugging Face (nur gemerkt)",
                  Webseite.imPruefLauf.count == vorher + 1 && Webseite.imPruefLauf.last?.path == "/" + (laden.selectedModel?.name ?? ""))
        } else {
            check("S-049 die Liste zeigt die Modelle von Hugging Face mit einem, das Anmeldung braucht", false)
        }
        if await menuePunkt("1", [.command, .option, .control]) {
            await SelfTest.warten(4, bis: { laden.target == .ollama && laden.searchPhase == .done })
            check("S-049 ⌃⌥⌘1 lädt wieder für Ollama, der Umschalter folgt", laden.target == .ollama && umschalter.selectedSegment == 0)
        } else {
            check("S-049 Laden für Ollama (⌃⌥⌘1) steht im Menü Darstellung", false)
        }
        check("S-048 gefragt wurden nur gestellte Hosts",
              ScheinNetz.hostsAsked.isSubset(of: ["ollama.com", "registry.ollama.ai", "127.0.0.1", "huggingface.co"]),
              ScheinNetz.hostsAsked.sorted().joined(separator: ", "))
        laden.selection = nil
    }

    /// Ein Menüpunkt über sein Kürzel, gewählt wie das offene Menü es tut (`MenuBarProbe`: frisch, mit seiner Aktion).
    /// SwiftUI nimmt einem Punkt, der beim letzten Auffrischen nicht ging, die Aktion bis zum nächsten.
    /// Die Menüleiste folgt dem Modell erst, wenn SwiftUI die Befehle neu zeichnet: bis zu zwei Sekunden warten, bis der Punkt geht.
    static func menuePunkt(_ taste: String, _ mit: NSEvent.ModifierFlags) async -> Bool {
        var punkt: NSMenuItem?
        for _ in 0..<40 {
            punkt = MenuBarProbe.allItems.first {
                $0.keyEquivalent == taste && $0.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask) == mit
            }
            if MenuBarProbe.isEnabled(punkt) != false { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard punkt != nil else { return false }
        if MenuBarProbe.isEnabled(punkt) == false { print("WARNING Menüpunkt \(punkt?.title ?? taste) ging nach zwei Sekunden noch nicht") }
        MenuBarProbe.choose(punkt)
        try? await Task.sleep(for: .milliseconds(400))
        return true
    }

    /// Der Umschalter, den SwiftUI für den Picker in der Werkzeugleiste baut.
    private static func segmente(in view: NSView, beschriftet: [String]) -> NSSegmentedControl? {
        if let control = view as? NSSegmentedControl,
           (0..<control.segmentCount).map({ control.label(forSegment: $0) ?? "" }) == beschriftet { return control }
        return view.subviews.lazy.compactMap { segmente(in: $0, beschriftet: beschriftet) }.first
    }

    /// Ein Klick auf ein Segment, wie AppKit ihn anwendet: wählen und die Aktion schicken.
    private static func waehlen(segment: Int, von control: NSSegmentedControl) async {
        control.selectedSegment = segment
        if let action = control.action { NSApp.sendAction(action, to: control.target, from: control) }
        try? await Task.sleep(for: .milliseconds(500))
    }
}
