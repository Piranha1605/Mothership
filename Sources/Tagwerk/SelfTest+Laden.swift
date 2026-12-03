import AppKit
import KIFinderKit
import TagwerkKit

/// Selbsttest für Version 6 (S-048 bis S-050, aus KIFinders `SelfTest+Laden` und `SelfTest+LMStudio`). Alles geht über die
/// Internetpforte (Zweck „Modelle laden“) und dahinter über das Schein-Netz (`ScheinNetz`): nie ollama.com, huggingface.co oder
/// 127.0.0.1:11434. Geladen wird nur ins Suchheim in /tmp. S-050 spricht mit dem Schein-KI-Programm von selftest.sh.
extension SelfTest {
    static func version6(model: AppModel) async {
        await modelleLadenOllama(model: model)
        await modelleLadenLMStudio(model: model)
        await imChatAusprobieren(model: model)
        model.laden.query = ""
        model.laden.selection = nil
        model.modelle.seite = nil
        model.sidebar = .startseite
    }

    /// Wartet höchstens `sekunden`, bis `bedingung` gilt.
    static func warten(_ sekunden: Double, bis bedingung: () -> Bool) async {
        for _ in 0..<Int(sekunden * 20) where !bedingung() { try? await Task.sleep(for: .milliseconds(50)) }
    }

    /// Anfragen, die durch die Pforte müssen: alles außer Ollama auf diesem Mac, und dessen Laden.
    private static var internetAnfragen: Int {
        ScheinNetz.transport.requests.filter { $0.url?.host != "127.0.0.1" || $0.url?.path == "/api/pull" }.count
    }

    // MARK: S-048

    private static func modelleLadenOllama(model: AppModel) async {
        let laden = model.laden, modelle = model.modelle, pforte = model.internet.pforte
        await modelle.scanFinished()
        check("S-048 im Prüflauf geht die Seite Laden über die Pforte und dahinter über das Schein-Netz, noch ohne eine Anfrage",
              (laden.transport as? PfortenTransport)?.netz is StubTransport && ScheinNetz.hostsAsked.isEmpty,
              ScheinNetz.hostsAsked.sorted().joined(separator: ", "))
        check("S-048 die Seitenleiste hat „Laden“ unter „Alle Modelle“, nicht als Liste", ModellSeite.laden.titel == "Laden"
              && !modelle.seiten.contains(.laden) && modelle.models(on: .laden).isEmpty)
        kuerzel("Modelle laden", in: "Darstellung", "7", [.command, .option], story: "S-048")
        kuerzel("Alle Downloads abbrechen", in: "Ablage", ".", [.command, .option], story: "S-048")
        kuerzel("Variante laden", in: "Ablage", "d", [.command], story: "S-048")

        // Beim ersten Mal fragt Mothership, wie für Wetter und Recherche; bis zur Antwort geht nichts ins Internet.
        pforte.setzen(.modelleLaden, .nieGefragt)
        let gesendetVorher = pforte.gesendet
        MenuBarProbe.choose(MenuBarProbe.item(in: "Darstellung") { $0.title == "Modelle laden" })
        await warten(4, bis: { model.internet.frage == .modelleLaden })
        check("S-048 Darstellung > Modelle laden (⌥⌘7) zeigt Laden und fragt um Erlaubnis; nichts ging ins Internet",
              modelle.seite == .laden && model.sidebar == nil && laden.offen && model.internet.frage == .modelleLaden
                && internetAnfragen == 0 && pforte.gesendet == gesendetVorher,
              "\(String(describing: modelle.seite)) Frage \(String(describing: model.internet.frage)), \(internetAnfragen) Anfragen")
        check("S-048 die Frage nennt den Zweck „Modelle laden“ und wohin gesendet wird",
              Zweck.modelleLaden.worte.frage == "Darf Mothership zum Laden von Modellen ins Internet?"
                && Zweck.modelleLaden.worte.erklaerung.contains("huggingface.co"))
        model.internet.beantworten(true)
        await warten(4, bis: { laden.searchPhase == .done && laden.ollamaStatus != nil })
        check("S-048 nach „Erlauben“ zeigt Laden die Modelle der Ollama-Bibliothek, Ollama läuft (Schein-Ollama auf 127.0.0.1)",
              pforte.erlaubnis(.modelleLaden) == .erlaubt && laden.results.map(\.name) == ScheinNetz.library.map(\.name)
                && laden.ollamaStatus == .running(version: "0.13.1"),
              "\(laden.results.map(\.name)) \(String(describing: laden.ollamaStatus))")
        let eintrag = pforte.protokoll.first
        check("S-048 die Suche steht im Internet-Protokoll: Modelle laden · ollama.com, fertig; die Frage an Ollama auf diesem Mac nicht",
              eintrag?.zweck == .modelleLaden && eintrag?.ziel == "ollama.com" && eintrag?.ausgang == .fertig
                && eintrag?.was == "Beliebte Modelle der Ollama-Bibliothek"
                && !pforte.protokoll.contains { $0.adresse.contains("/api/version") },
              "\(eintrag?.ziel ?? "-") \(eintrag?.was ?? "-")")

        // Ohne Erlaubnis geht nichts raus; die Seite sagt, wo man es erlaubt.
        pforte.setzen(.modelleLaden, .verboten)
        let anfragenVorher = internetAnfragen
        laden.query = "gemma"
        laden.search()
        await laden.settled()
        check("S-048 ist „Modelle laden“ verboten, geht keine Anfrage raus und die Seite sagt es",
              laden.searchPhase == .failed(.notAllowed) && internetAnfragen == anfragenVorher
                && ModellTexte.problem(.notAllowed).contains("Internet-Leuchte"),
              String(describing: laden.searchPhase))
        pforte.setzen(.modelleLaden, .erlaubt)

        let zaehlerVorher = (pforte.gesendet, internetAnfragen)
        laden.query = "qwen"
        laden.search()
        await laden.settled()
        check("S-048 die Suche nach „qwen“ findet qwen3 mit Modellgrößen, Varianten und Downloads",
              laden.results.map(\.name) == ["qwen3"]
                && laden.results.first.map(ModellTexte.trefferZeile) == "0.6B, 1.7B, 8B, 30B · 6 Varianten · 45,3 Mio. Downloads",
              laden.results.map(ModellTexte.trefferZeile).joined(separator: " | "))
        laden.selection = "ollama:qwen3"
        await warten(4, bis: { laden.variantPhase == .done })
        check("S-048 das gewählte Modell zeigt in Info seine Varianten mit Downloadgröße, die erste ist gewählt",
              laden.variants.map(\.name) == ["latest", "0.6b", "1.7b", "8b", "30b", "8b-q8_0"]
                && laden.variants.dropFirst().first.flatMap(\.size).map(SizeText.format) == "523 MB"
                && laden.chosenVariant == "qwen3:latest",
              laden.variants.map { "\($0.name) \($0.size.map(SizeText.format) ?? "-")" }.joined(separator: ", "))
        check("S-048 jede Anfrage ins Internet zählt für die Leuchte (so viele Einträge wie Anfragen)",
              pforte.gesendet - zaehlerVorher.0 == internetAnfragen - zaehlerVorher.1 && pforte.gesendet > zaehlerVorher.0,
              "\(pforte.gesendet - zaehlerVorher.0) Einträge, \(internetAnfragen - zaehlerVorher.1) Anfragen")

        // Laden über Ablage > „qwen3:0.6b“ laden (⌘D), wie der Knopf an der Variante.
        laden.chosenVariant = "qwen3:0.6b"
        try? await Task.sleep(for: .milliseconds(200))
        let ladenPunkt = MenuBarProbe.item(in: "Ablage") { $0.keyEquivalent == "d" && $0.keyEquivalentModifierMask == .command }
        check("S-048 Ablage > „qwen3:0.6b“ laden hat ⌘D und geht", ladenPunkt?.title == "„qwen3:0.6b“ laden"
              && MenuBarProbe.isEnabled(ladenPunkt) == true, ladenPunkt?.title ?? "fehlt")
        MenuBarProbe.choose(ladenPunkt)
        check("S-048 der Download beginnt und steht als Leiste über der Liste",
              laden.downloads.items.map(\.id) == ["qwen3:0.6b"] && MenuState.shared.laedtHerunter)
        await laden.downloads.ended("qwen3:0.6b")
        await warten(2, bis: { modelle.isScanning })
        await modelle.scanFinished()
        let geholt = modelle.models(on: .programm(.ollama)).first { $0.name == "qwen3:0.6b" }
        check("S-048 nach dem Laden steht „qwen3:0.6b“ unter Ollama (523 MB plus Vorlage und Konfiguration)",
              laden.downloads.state(of: "qwen3:0.6b") == .finished && geholt?.size == 523_002_213,
              "\(String(describing: laden.downloads.state(of: "qwen3:0.6b"))), \(geholt?.size ?? -1)")
        let ueberOllama = pforte.protokoll.first { $0.adresse.hasSuffix("/api/pull") }
        check("S-048 das Laden durch Ollama steht im Protokoll mit der Registry als Ziel",
              ueberOllama?.ziel == "registry.ollama.ai" && ueberOllama?.was == "Ollama auf diesem Mac lädt „qwen3:0.6b“"
                && ueberOllama?.ausgang == .fertig, "\(ueberOllama?.ziel ?? "-") \(ueberOllama?.was ?? "-")")
        let klein = laden.variants.first { $0.reference == "qwen3:0.6b" }!
        try? await Task.sleep(for: .milliseconds(200))
        check("S-048 die geladene Variante zeigt „Geladen“, Laden und ⌘D ruhen",
              laden.isInstalled(klein) && laden.loadRefusal(for: klein) == "„qwen3:0.6b“ ist schon geladen"
                && MenuBarProbe.isEnabled(ladenPunkt) == false)
        laden.downloads.dismiss("qwen3:0.6b")

        // Abbrechen: der Download hält an, nichts landet im Ordner von Ollama, die Leuchte geht aus.
        ScheinNetz.set { $0.pull = .hold }
        let acht = laden.variants.first { $0.reference == "qwen3:8b" }!
        laden.download(acht)
        await warten(6, bis: {
            if case .running(let stand) = laden.downloads.state(of: "qwen3:8b") { (stand?.percent ?? 0) >= 40 } else { false }
        })
        let laeuft = laden.downloads.state(of: "qwen3:8b")
        check("S-048 ein laufender Download zeigt Prozent, Bytes und MB/s",
              { if case .running(let stand?) = laeuft { stand.percent == 41 && ModellTexte.fortschritt(stand).hasPrefix("41 % · 2,17 GB von 5,2 GB") } else { false } }(),
              String(describing: laeuft))
        check("S-048 solange er läuft, leuchtet die Internet-Leuchte (eine laufende Verbindung)", pforte.laufend >= 1, "\(pforte.laufend)")
        let alleAbbrechen = MenuBarProbe.item(in: "Ablage") { $0.title == "Alle Downloads abbrechen" }
        check("S-048 Ablage > Alle Downloads abbrechen geht, solange einer läuft", MenuBarProbe.isEnabled(alleAbbrechen) == true)
        MenuBarProbe.choose(alleAbbrechen)
        await warten(2, bis: { pforte.laufend == 0 })
        modelle.rescan()
        await modelle.scanFinished()
        check("S-048 Abbrechen beendet den Download, die Leiste geht weg, qwen3:8b steht nicht unter Ollama, das Protokoll sagt „abgebrochen“",
              laden.downloads.items.isEmpty && !MenuState.shared.laedtHerunter && pforte.laufend == 0
                && !modelle.models(on: .programm(.ollama)).contains { $0.name == "qwen3:8b" }
                && pforte.protokoll.first { $0.adresse.hasSuffix("/api/pull") }?.ausgang == .abgebrochen,
              "laufend \(pforte.laufend), \(String(describing: pforte.protokoll.first?.ausgang))")
        // Aus der Prüfung: wer „Modelle laden“ verbietet, hält auch laufende Downloads an. Mit einer anderen Variante als
        // qwen3:8b: der Prüfteil „schmales Fenster“ lädt die später noch einmal.
        let andere = laden.variants.first { $0.reference == "qwen3:1.7b" } ?? acht
        laden.download(andere)
        await warten(6, bis: { laden.downloads.isRunning })
        let vorher = pforte.erlaubnis(.modelleLaden)
        pforte.setzen(.modelleLaden, .verboten)
        await warten(2, bis: { !laden.downloads.isRunning && pforte.laufend == 0 })
        check("S-048 „Modelle laden“ verbieten hält einen laufenden Download an",
              !laden.downloads.isRunning && pforte.laufend == 0, "laufend \(pforte.laufend)")
        // Vorher war es erlaubt (oder wurde beim ersten Laden erlaubt); danach wieder erlaubt.
        pforte.setzen(.modelleLaden, vorher == .verboten ? .verboten : .erlaubt)
        for item in laden.downloads.items { laden.downloads.dismiss(item.id) }
        ScheinNetz.set { $0.pull = .complete }

        let unbekannt = ModelVariant(reference: "qwen3:99b", name: "99b", size: nil)
        laden.download(unbekannt)
        await laden.downloads.ended("qwen3:99b")
        check("S-048 eine Variante, die Ollama nicht kennt, endet mit einem klaren Satz in der Leiste",
              laden.downloads.state(of: "qwen3:99b") == .failed(.unknownVariant("qwen3:99b"))
                && ModellTexte.problem(.unknownVariant("qwen3:99b")) == "„qwen3:99b“ gibt es bei Ollama nicht.",
              String(describing: laden.downloads.state(of: "qwen3:99b")))
        laden.downloads.dismiss("qwen3:99b")

        laden.query = "kimi"
        laden.search()
        await laden.settled()
        laden.selection = "ollama:kimi-k2"
        await warten(4, bis: { laden.variantPhase == .done })
        check("S-048 ein Modell nur in der Cloud hat keine Variante zum Laden", laden.variants.isEmpty && laden.variantPhase == .done)

        ScheinNetz.set { $0.ollama = .stopped }
        laden.checkOllama()
        await laden.settled()
        check("S-048 läuft Ollama nicht, sagt die Seite es, und Laden ruht mit Grund",
              laden.ollamaStatus == .notRunning && laden.loadRefusal(for: acht) == "Ollama läuft nicht"
                && ModellTexte.problem(.ollamaNotRunning).contains("„ollama serve“"),
              String(describing: laden.ollamaStatus))
        laden.download(acht)
        check("S-048 ohne Ollama beginnt kein Download", laden.downloads.items.isEmpty)
        ScheinNetz.set { $0.ollama = .missing }
        laden.checkOllama()
        await laden.settled()
        check("S-048 fehlt Ollama, heißt es „nicht installiert“", laden.ollamaStatus == .notInstalled
                && laden.loadRefusal(for: acht) == "Ollama ist nicht installiert")
        let geoeffnet = Webseite.imPruefLauf.count
        MenuBarProbe.choose(MenuBarProbe.item(in: "Hilfe") { $0.title == "Ollama auf ollama.com laden" })
        check("S-048 Hilfe > Ollama auf ollama.com laden fragt nach ollama.com/download (im Prüflauf nur gemerkt)",
              Webseite.imPruefLauf.count == geoeffnet + 1 && Webseite.imPruefLauf.last == OllamaServer.downloadPage)
        ScheinNetz.set { $0.ollama = .running }
        MenuBarProbe.choose(MenuBarProbe.item(in: "Darstellung") { $0.title == "Modelle neu durchsuchen" })
        await warten(2, bis: { laden.ollamaRuns })
        await laden.settled()
        check("S-048 „Modelle neu durchsuchen“ (⌥⇧⌘R) fragt auf der Seite Laden Ollama noch einmal und findet es", laden.ollamaRuns)

        ScheinNetz.set { $0.online = false }
        laden.query = "gemma"
        laden.search()
        await laden.settled()
        check("S-048 ohne Internet sagt die Seite „Keine Verbindung zu ollama.com“, das Protokoll „keine Verbindung“",
              laden.searchPhase == .failed(.offline) && laden.results.isEmpty && pforte.protokoll.first?.ausgang == .keineVerbindung,
              String(describing: laden.searchPhase))
        ScheinNetz.set { $0.online = true }
        laden.search(force: true)
        await laden.settled()
        check("S-048 „Erneut versuchen“ sucht noch einmal und findet gemma3", laden.results.map(\.name) == ["gemma3"])

        // Aus der Prüfung: auf einer anderen Seite wirkt ⌘D nicht auf eine Variante, die niemand sieht.
        laden.selection = "ollama:gemma3"
        await warten(4, bis: { laden.variantPhase == .done })
        modelle.seite = .alle
        try? await Task.sleep(for: .milliseconds(200))
        check("S-048 auf einer anderen Seite ruht ⌘D", !laden.offen && MenuBarProbe.isEnabled(ladenPunkt) == false
              && MenuBarProbe.item(in: "Ablage") { $0.keyEquivalent == "d" && $0.keyEquivalentModifierMask == .command }?.title == "Variante laden")
        modelle.seite = .laden
        check("S-048 gefragt wurden nur ollama.com, registry.ollama.ai und 127.0.0.1 (alle gestellt)",
              ScheinNetz.hostsAsked.isSubset(of: ["ollama.com", "registry.ollama.ai", "127.0.0.1"]),
              ScheinNetz.hostsAsked.sorted().joined(separator: ", "))
        laden.query = ""
        laden.selection = nil
    }

    // MARK: S-049

    private static func modelleLadenLMStudio(model: AppModel) async {
        let laden = model.laden, modelle = model.modelle, pforte = model.internet.pforte
        let heim = modelle.searchHome
        let ordner = heim.appending(path: ".lmstudio/models")
        kuerzel("Laden für LM Studio", in: "Darstellung", "2", [.command, .option, .control], story: "S-049")
        kuerzel("Laden für Ollama", in: "Darstellung", "1", [.command, .option, .control], story: "S-049")
        kuerzel("Auf Hugging Face öffnen", in: "Ablage", "o", [.command, .option, .control], story: "S-049")
        modelle.seite = nil
        model.sidebar = .kalender
        MenuBarProbe.choose(MenuBarProbe.item(in: "Darstellung") { $0.title == "Laden für LM Studio" })
        await warten(4, bis: { laden.searchPhase == .done && laden.lmStudio != nil })
        await laden.settled()
        check("S-049 ⌃⌥⌘2 zeigt Laden für LM Studio mit den meistgeladenen GGUF- und MLX-Modellen von Hugging Face",
              modelle.seite == .laden && laden.target == .lmStudio && MenuState.shared.ladenFuer == .lmStudio
                && laden.results.map(\.name) == ScheinNetz.hub.sorted { $0.downloads > $1.downloads }.map(\.id),
              laden.results.map(\.name).joined(separator: ", "))
        check("S-049 der Ordner von LM Studio ist der Suchordner im Suchheim in /tmp",
              lmStudioPfad(laden) == ordner.path && SearchHome.isInTmp(ordner), String(describing: laden.lmStudio))
        check("S-049 die Suche auf Hugging Face steht im Protokoll mit dem Ziel huggingface.co",
              pforte.protokoll.first?.ziel == "huggingface.co" && pforte.protokoll.first?.was == "Beliebte Modelle auf Hugging Face",
              pforte.protokoll.first?.was ?? "-")

        laden.query = "qwen3 14b"
        laden.search()
        await laden.settled()
        check("S-049 die Suche nach „qwen3 14b“ findet das GGUF- und das MLX-Repo mit Format und Downloads",
              laden.results.map { "\($0.name) \($0.format ?? "-")" } == ["bartowski/Qwen3-14B-GGUF GGUF", "lmstudio-community/Qwen3-14B-MLX-4bit MLX"]
                && laden.results.first.map(ModellTexte.trefferZeile) == "412 Tsd. Downloads"
                && laden.results.first.map(ModellTexte.zusammenfassung) == "Fassung von Qwen/Qwen3-14B",
              laden.results.map(ModellTexte.trefferZeile).joined(separator: " | "))
        laden.selection = "huggingface:bartowski/Qwen3-14B-GGUF"
        await warten(4, bis: { laden.variantPhase == .done })
        let passt = laden.variants.map { MemoryFit.of(size: $0.size ?? 0, memory: laden.memory) }
        check("S-049 die Varianten stehen je Komprimierungsstufe mit Größe, BF16 aus zwei Teilen, ohne imatrix",
              laden.variants.map(\.name) == ["Q2_K", "Q4_K_M", "Q6_K", "Q8_0", "BF16"]
                && laden.variants.map { $0.size.map(SizeText.format) ?? "-" } == ["5,75 GB", "9 GB", "12,1 GB", "15,7 GB", "29,5 GB"],
              laden.variants.map { "\($0.name) \($0.size.map(SizeText.format) ?? "-")" }.joined(separator: ", "))
        check("S-049 mit 16 GB Arbeitsspeicher passen Q2_K und Q4_K_M, Q6_K ist knapp, Q8_0 und BF16 sind zu groß",
              passt == [.fits, .fits, .tight, .tooBig, .tooBig] && ModellTexte.passt(.tight, speicher: laden.memory).hasSuffix("(16 GB)"),
              String(describing: passt))
        laden.selection = "huggingface:lmstudio-community/Qwen3-14B-MLX-4bit"
        await warten(4, bis: { laden.variantPhase == .done && laden.selectedModel?.format == "MLX" })
        check("S-049 ein MLX-Repo ist eine Variante „MLX 4 Bit“ mit der Größe aller Dateien",
              laden.variants.map(\.name) == ["MLX 4 Bit"] && laden.variants.first?.size == 8_321_423_878,
              laden.variants.map { "\($0.name) \($0.size ?? -1)" }.joined())

        // Ein kleines GGUF über Ablage > „…“ laden (⌘D).
        laden.query = "smollm2"
        laden.search()
        await laden.settled()
        laden.selection = "huggingface:unsloth/SmolLM2-135M-Instruct-GGUF"
        await warten(4, bis: { laden.variantPhase == .done && laden.variants.count == 3 })
        guard let klein = laden.variants.first(where: { $0.name == "Q2_K" }) else { return check("S-049 SmolLM2 hat die Variante Q2_K", false) }
        laden.chosenVariant = klein.id
        try? await Task.sleep(for: .milliseconds(200))
        let ladenPunkt = MenuBarProbe.item(in: "Ablage") { $0.keyEquivalent == "d" && $0.keyEquivalentModifierMask == .command }
        check("S-049 Ablage > „SmolLM2-135M-Instruct-Q2_K.gguf“ laden hat ⌘D und geht",
              ladenPunkt?.title == "„SmolLM2-135M-Instruct-Q2_K.gguf“ laden" && MenuBarProbe.isEnabled(ladenPunkt) == true, ladenPunkt?.title ?? "fehlt")
        MenuBarProbe.choose(ladenPunkt)
        check("S-049 der Download beginnt und steht als Leiste über der Liste",
              laden.downloads.items.map(\.title) == ["SmolLM2-135M-Instruct-Q2_K.gguf"] && MenuState.shared.laedtHerunter)
        await laden.downloads.ended(klein.reference)
        await warten(2, bis: { modelle.isScanning })
        await modelle.scanFinished()
        let datei = ordner.appending(path: "unsloth/SmolLM2-135M-Instruct-GGUF/SmolLM2-135M-Instruct-Q2_K.gguf")
        let geladen = modelle.models(on: .programm(.lmStudio)).first { $0.location.standardizedFileURL.path == datei.path }
        check("S-049 nach dem Laden liegt die Datei unter org/repo/datei im LM-Studio-Ordner in /tmp und steht unter LM Studio",
              laden.downloads.state(of: klein.reference) == .finished && geladen?.size == 88_200_000
                && !FileManager.default.fileExists(atPath: datei.path + ".part") && SearchHome.isInTmp(datei),
              "\(String(describing: laden.downloads.state(of: klein.reference))), \(geladen?.name ?? "nicht in der Liste")")
        try? await Task.sleep(for: .milliseconds(200))
        check("S-049 die geladene Variante zeigt „Geladen“, ⌘D ruht",
              laden.isInstalled(klein) && laden.loadRefusal(for: klein) == "„SmolLM2-135M-Instruct-Q2_K.gguf“ ist schon geladen"
                && MenuBarProbe.isEnabled(ladenPunkt) == false)
        check("S-049 die Datei steht im Protokoll mit Ziel huggingface.co, fertig",
              pforte.protokoll.contains { $0.was == "Datei SmolLM2-135M-Instruct-Q2_K.gguf" && $0.ziel == "huggingface.co" && $0.ausgang == .fertig })
        laden.downloads.dismiss(klein.reference)

        // Abbrechen lässt die .part-Datei liegen; das nächste Laden setzt an ihrem Ende fort.
        ScheinNetz.set { $0.hubPull = .hold }
        let acht = laden.variants.first { $0.name == "Q8_0" }!
        laden.download(acht)
        await warten(6, bis: {
            if case .running(let stand) = laden.downloads.state(of: acht.reference) { (stand?.completed ?? 0) >= 6 << 20 } else { false }
        })
        let laeuft = laden.downloads.state(of: acht.reference)
        check("S-049 ein laufender Download zeigt Prozent, Bytes von 144,8 MB und MB/s",
              { if case .running(let stand?) = laeuft {
                  let text = ModellTexte.fortschritt(stand)
                  return text.hasPrefix("4 % · ") && text.contains(" MB von 144,8 MB · ") && text.hasSuffix("/s") } else { return false } }(),
              String(describing: laeuft))
        MenuBarProbe.choose(MenuBarProbe.item(in: "Ablage") { $0.title == "Alle Downloads abbrechen" })
        await warten(4, bis: { (laden.bytesOnDisk[acht.id] ?? 0) > 0 })
        let part = ordner.appending(path: "unsloth/SmolLM2-135M-Instruct-GGUF/SmolLM2-135M-Instruct-Q8_0.gguf.part")
        let partGroesse = (try? FileManager.default.attributesOfItem(atPath: part.path)[.size] as? Int64) ?? -1
        check("S-049 Abbrechen lässt die .part-Datei liegen, die Variante zeigt „Fortsetzen“ ab ihrer Größe",
              laden.downloads.items.isEmpty && partGroesse >= 6 << 20 && laden.bytesOnDisk[acht.id] == partGroesse,
              "\(partGroesse) \(laden.bytesOnDisk[acht.id] ?? -1)")
        ScheinNetz.set { $0.hubPull = .complete }
        laden.download(acht)
        await laden.downloads.ended(acht.reference)
        let fortgesetzt = ScheinNetz.transport.requests.last { $0.url?.lastPathComponent == "SmolLM2-135M-Instruct-Q8_0.gguf" }
        check("S-049 Fortsetzen fragt nur den Rest ab (Range ab dem Ende der .part-Datei), prüft die Prüfsumme und benennt um",
              fortgesetzt?.value(forHTTPHeaderField: "Range") == "bytes=\(partGroesse)-" && laden.downloads.state(of: acht.reference) == .finished
                && FileManager.default.fileExists(atPath: part.path.replacingOccurrences(of: ".part", with: ""))
                && !FileManager.default.fileExists(atPath: part.path),
              "\(fortgesetzt?.value(forHTTPHeaderField: "Range") ?? "-") \(String(describing: laden.downloads.state(of: acht.reference)))")
        check("S-049 das Protokoll nennt, ab wo fortgesetzt wurde",
              pforte.protokoll.contains { $0.was.hasPrefix("Datei SmolLM2-135M-Instruct-Q8_0.gguf ab ") })
        laden.downloads.dismiss(acht.reference)

        // Ein Modell mit Anmeldung: keine Varianten, nur der Weg zur Website.
        laden.query = "gemma"
        laden.search()
        await laden.settled()
        laden.selection = "huggingface:google/gemma-3-4b-it-qat-q4_0-gguf"
        await laden.settled()
        check("S-049 ein Modell mit Anmeldung zeigt „Anmeldung nötig“ und fragt keine Varianten ab",
              laden.selectedModel?.needsLogin == true && laden.variantPhase == .failed(.needsLogin("google/gemma-3-4b-it-qat-q4_0-gguf"))
                && !ScheinNetz.transport.requests.contains { $0.url?.path.contains("gemma-3-4b-it-qat-q4_0-gguf/tree") == true },
              String(describing: laden.variantPhase))
        let geoeffnet = Webseite.imPruefLauf.count
        MenuBarProbe.choose(MenuBarProbe.item(in: "Ablage") { $0.title == "Auf Hugging Face öffnen" })
        check("S-049 Ablage > Auf Hugging Face öffnen fragt nach der Seite des Modells (im Prüflauf nur gemerkt)",
              Webseite.imPruefLauf.count == geoeffnet + 1
                && Webseite.imPruefLauf.last?.absoluteString == "https://huggingface.co/google/gemma-3-4b-it-qat-q4_0-gguf")
        let gesperrt = ModelVariant(reference: "google/gemma-3-4b-it-qat-q4_0-gguf/gemma-3-4b-it-q4_0.gguf", name: "Q4_0", size: 3_160_000_000,
                                    files: [VariantFile(path: "gemma-3-4b-it-q4_0.gguf", size: 3_160_000_000)])
        laden.download(gesperrt)
        await laden.downloads.ended(gesperrt.reference)
        check("S-049 verweigert Hugging Face den Download mit Anmeldung, sagt die Leiste genau das",
              laden.downloads.state(of: gesperrt.reference) == .failed(.needsLogin("google/gemma-3-4b-it-qat-q4_0-gguf"))
                && ModellTexte.problem(.needsLogin("x")).hasPrefix("Dieses Modell braucht eine Anmeldung bei Hugging Face."),
              String(describing: laden.downloads.state(of: gesperrt.reference)))
        laden.downloads.dismiss(gesperrt.reference)

        // LM Studio fehlt: die Leiste, und Laden ruht.
        ModellFixture.hideLMStudio(home: heim)
        laden.checkProgram()
        await laden.settled()
        check("S-049 fehlt der Ordner von LM Studio, heißt es „nicht installiert“, und Laden ruht mit Grund",
              laden.lmStudio == .missing && laden.loadRefusal(for: klein) == "LM Studio ist nicht installiert"
                && ModellTexte.problem(.lmStudioNotInstalled).hasPrefix("LM Studio ist nicht installiert."),
              String(describing: laden.lmStudio))
        ModellFixture.showLMStudio(home: heim)
        MenuBarProbe.choose(MenuBarProbe.item(in: "Darstellung") { $0.title == "Modelle neu durchsuchen" })
        await warten(2, bis: { lmStudioPfad(laden) != nil })
        await laden.settled()
        check("S-049 „Modelle neu durchsuchen“ findet LM Studio wieder", lmStudioPfad(laden) == ordner.path, String(describing: laden.lmStudio))

        ScheinNetz.set { $0.online = false }
        laden.query = "qwen"
        laden.search()
        await laden.settled()
        check("S-049 ohne Internet sagt die Seite „Keine Verbindung zu huggingface.co“",
              laden.searchPhase == .failed(.hubOffline), String(describing: laden.searchPhase))
        ScheinNetz.set { $0.online = true }

        check("S-049 gefragt wurden nur gestellte Hosts, geschrieben nur in /tmp",
              ScheinNetz.hostsAsked.isSubset(of: ["ollama.com", "registry.ollama.ai", "127.0.0.1", "huggingface.co"]) && SearchHome.isInTmp(ordner),
              ScheinNetz.hostsAsked.sorted().joined(separator: ", "))
        check("S-049 jeder Eintrag von „Modelle laden“ im Protokoll ging an ein erlaubtes Ziel",
              pforte.protokoll.filter { $0.zweck == .modelleLaden }.allSatisfy { Zweck.modelleLaden.erlaubt($0.ziel) })
        MenuBarProbe.choose(MenuBarProbe.item(in: "Darstellung") { $0.title == "Laden für Ollama" })
        check("S-049 ⌃⌥⌘1 geht zurück zu Laden für Ollama", laden.target == .ollama && MenuState.shared.ladenFuer == .ollama)
        await laden.settled()
        laden.query = ""
        laden.selection = nil
    }

    /// Der Ordner, den die Seite für LM Studio fand, als Pfad (eine Ordner-URL kann auf „/“ enden).
    private static func lmStudioPfad(_ laden: LadenModell) -> String? {
        if case .found(let ordner) = laden.lmStudio { ordner.standardizedFileURL.path } else { nil }
    }

    // MARK: S-050

    private static func imChatAusprobieren(model: AppModel) async {
        let modelle = model.modelle, ki = model.ki
        kuerzel("Im Chat ausprobieren", in: "Ablage", "k", [.command, .option, .control], story: "S-050")
        let kiVorher = ki.einstellungen.an
        ki.einstellungen.an = true
        model.showsRightColumn = true
        model.rechteSpalte = .info

        // Ein Modell, das Mothership nicht im Chat ausprobieren kann (GPT4All): ein Satz, kein Knopf.
        await modelle.scanFinished()
        modelle.seite = .alle
        if let fremd = modelle.result.models.first(where: { $0.program == .gpt4All }) {
            modelle.selection = fremd.id
            model.hinweis = nil
            model.imChatAusprobieren()
            check("S-050 ein Modell eines anderen Programms bekommt keinen Knopf und einen Satz",
                  !AppModel.ausprobierbar(fremd) && model.hinweis == "Im Chat ausprobieren geht mit Text-Modellen von Ollama und LM Studio.",
                  model.hinweis ?? "-")
        }

        // Läuft das Programm nicht: ein Satz, was zu tun ist; der Chat bleibt, wie er war.
        let attrappe = ki.leitung
        let aus = TestLeitung()
        aus.laeuft = false
        ki.leitung = aus
        let chatVorher = ki.verwaltung.modell(fuer: .chat)?.id
        guard let ollamaModell = modelle.result.models.first(where: { $0.program == .ollama && $0.name == "qwen3:0.6b" }) else {
            ki.leitung = attrappe
            return check("S-050 das geladene qwen3:0.6b steht unter Ollama", false)
        }
        modelle.selection = ollamaModell.id
        model.imChatAusprobieren()
        await warten(4, bis: { !model.probiertAus })
        check("S-050 läuft Ollama nicht, sagt Mothership in einem Satz, was zu tun ist; der Chat behält sein Modell",
              model.hinweis == "Ollama antwortet nicht. Öffne Ollama und versuche es noch einmal." && ki.verwaltung.modell(fuer: .chat)?.id == chatVorher
                && model.rechteSpalte == .info, model.hinweis ?? "-")
        ki.leitung = attrappe

        guard let probe = ProcessInfo.processInfo.environment["APP_PROGRAMM_PROBE"], let adresse = Programmadresse.pruefen(probe) else {
            print("SKIP S-050 ohne Schein-KI-Programm (APP_PROGRAMM_PROBE) wird der Chat mit dem Modell nicht geprüft")
            ki.einstellungen.an = kiVorher
            return
        }
        // Das Schein-KI-Programm spricht wie Ollama und kennt „probe:1b“; dasselbe Modell liegt im Ollama-Speicher des Suchheims.
        ki.leitung = NetzLeitung()
        ModellFixture.write(store: modelle.searchHome.appending(path: ".ollama/models"), name: "probe/1b", layers: [
            ModellFixture.blob("a7", 1_300_000, model: .text("llama", "Probe 1B", "1B")),
            ModellFixture.blob("a8", 490, type: "config"),
        ])
        modelle.rescan()
        await modelle.scanFinished()

        // Ein Modell, das das Programm nicht kennt.
        modelle.selection = ollamaModell.id
        model.imChatAusprobieren()
        await warten(4, bis: { !model.probiertAus })
        check("S-050 kennt das Programm das Modell nicht, sagt Mothership es; der Chat behält sein Modell",
              model.hinweis == "Ollama kennt „qwen3:0.6b“ nicht. Lade es in Ollama neu oder wähle ein anderes Modell."
                && ki.verwaltung.modell(fuer: .chat)?.id == chatVorher, model.hinweis ?? "-")

        guard let probeModell = modelle.result.models.first(where: { $0.program == .ollama && $0.name == "probe:1b" }) else {
            ki.leitung = attrappe
            return check("S-050 das Schein-Modell probe:1b steht unter Ollama", false)
        }
        modelle.selection = probeModell.id
        model.rechteSpalte = .info
        check("S-050 Info von probe:1b hat „Im Chat ausprobieren“", AppModel.ausprobierbar(probeModell))
        MenuBarProbe.choose(MenuBarProbe.item(in: "Ablage") { $0.title == "Im Chat ausprobieren" })
        await warten(4, bis: { !model.probiertAus && model.hinweis != nil })
        check("S-050 Ablage > Im Chat ausprobieren verbindet das Programm (127.0.0.1 und sein Anschluss), stellt den Chat auf probe:1b und zeigt ihn",
              Programmadresse.pruefen(ki.verwaltung.adresse)?.port == adresse.port && ki.verwaltung.modell(fuer: .chat)?.name == "probe:1b"
                && model.showsRightColumn && model.rechteSpalte == .chat && model.chat.nachrichten.isEmpty
                && model.hinweis == "Der Chat nutzt jetzt „probe:1b“ aus Ollama.",
              "\(ki.verwaltung.adresse) \(ki.verwaltung.modell(fuer: .chat)?.name ?? "-") \(model.hinweis ?? "-")")
        check("S-050 der Chat spricht jetzt mit dem Programm", (model.chat.anbieter as? ProgrammKI)?.modell == "probe:1b")
        model.chat.senden("Hallo", rahmen: model.chatRahmen)
        await warten(6, bis: { !model.chat.beschaeftigt })
        check("S-050 mit dem Schein-KI-Programm: der Chat antwortet mit dem gewählten Modell",
              model.chat.nachrichten.last?.text == "Hallo vom Programm.", model.chat.nachrichten.last?.text ?? "-")
        check("S-050 der Chat mit dem Programm auf diesem Mac geht nicht durch die Internet-Pforte",
              !model.internet.pforte.protokoll.contains { $0.adresse.contains("/api/chat") })

        // Ein Modell aus LM Studio, während Ollama verbunden ist und den Chat hat: Mothership stellt nicht um (aus der Prüfung).
        if let lmModell = modelle.result.models.first(where: { $0.program == .lmStudio && $0.location.lastPathComponent == "SmolLM2-135M-Instruct-Q2_K.gguf" }) {
            let adresseVorher = ki.verwaltung.adresse
            modelle.selection = lmModell.id
            model.imChatAusprobieren()
            await warten(4, bis: { !model.probiertAus })
            check("S-050 ist ein anderes Programm mit Aufgaben verbunden, stellt Mothership nicht um und sagt, wo man wechselt",
                  model.hinweis?.hasPrefix("Mothership ist gerade mit einem anderen KI-Programm verbunden") == true
                    && ki.verwaltung.modell(fuer: .chat)?.name == "probe:1b" && ki.verwaltung.adresse == adresseVorher,
                  model.hinweis ?? "-")
        }

        // Zurück wie vorher: Apple-KI im Chat, kein Programm, die Attrappe.
        ki.programmTrennen()
        ki.leitung = attrappe
        ki.zuordnen(.chat, Modelleintrag.appleKI.id)
        ki.modellHinweis = nil
        ki.programmStand = .ohne
        model.chat.neuerChat()
        ki.einstellungen.an = kiVorher
        model.hinweis = nil
        modelle.selection = nil
    }
}
