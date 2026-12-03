import AppKit
import KIFinderKit

/// Selbsttest der Seite Modelle (S-044 bis S-047, nach KIFinders Vorbild). Das Suchheim ist „<APP_STORE>-modelle-home“ in
/// /tmp und beginnt leer; die Prüfungen schreiben die Schein-Modelle selbst (`ModellFixture`). Der Papierkorb ist ein Ordner
/// in /tmp, der Finder und die Systemeinstellungen öffnen sich nie (der Aufruf wird gemerkt).
extension SelfTest {
    static func modelleSeite(model: AppModel) async {
        let modelle = model.modelle
        await modelle.scanFinished()
        await modelleSehen(model: model, modelle: modelle)
        await modelleFinderUndPapierkorb(model: model, modelle: modelle)
        await modelleSuchordner(modelle: modelle)
        await modelleGanzerMac(modelle: modelle)
        await modelleVollzugriff(modelle: modelle)
        // Aus der Prüfung: verlässt die Person die Modelle, bleibt keine unsichtbare Auswahl, auf die das Menü wirkt.
        modelle.seite = .alle
        if let erstes = modelle.visibleModels.first { modelle.selection = erstes.id }
        model.sidebar = .kalender
        modelle.seite = nil
        model.hinweis = nil
        modelle.askToTrash()
        check("S-045 auf einer anderen Seite wirken Finder und Papierkorb nicht auf ein verstecktes Modell",
              modelle.selection == nil && modelle.trashQuestion == nil && model.hinweis == "Wähle zuerst ein Modell.")
        model.sidebar = .startseite
    }

    /// Ein Menüpunkt mit diesem Kürzel, und kein anderer in der Menüleiste hat es.
    static func kuerzel(_ titel: String, in menue: String, _ taste: String, _ mit: NSEvent.ModifierFlags, story: String = "S-044") {
        let eintrag = MenuBarProbe.item(in: menue) { $0.title == titel }
        let gleiche = MenuBarProbe.allItems.filter {
            $0.keyEquivalent.lowercased() == taste && $0.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask) == mit
        }
        check("\(story) \(menue) > \(titel) hat ein eigenes Kürzel, das kein anderer Menüpunkt hat",
              eintrag?.keyEquivalent.lowercased() == taste && eintrag?.keyEquivalentModifierMask == mit && gleiche.count == 1,
              gleiche.map(\.title).joined(separator: ", "))
    }

    /// S-044: Liste, Anzahl, Platz und Info.
    private static func modelleSehen(model: AppModel, modelle: ModellSammlung) async {
        let heim = modelle.searchHome
        let store = ProcessInfo.processInfo.environment["APP_STORE"] ?? ""
        check("S-044 die Suche läuft in „<APP_STORE>-modelle-home“ in /tmp, nie im Benutzerordner",
              heim.path == URL(fileURLWithPath: store + "-modelle-home").standardized.path && SearchHome.isInTmp(heim)
                && heim.path != FileManager.default.homeDirectoryForCurrentUser.path, heim.path)
        let inhalt = (try? FileManager.default.contentsOfDirectory(atPath: heim.path)) ?? ["fehlt"]
        check("S-044 das Suchheim ist leer, Mothership meldet 0 Modelle und „Belegt: 0 Byte“",
              inhalt.isEmpty && modelle.result.models.isEmpty && modelle.belegtText == "Belegt: 0 Byte"
                && modelle.seiten == [.alle], "\(inhalt.count) Einträge, \(modelle.belegtText)")

        kuerzel("Modelle neu durchsuchen", in: "Darstellung", "r", [.command, .option, .shift])
        kuerzel("Ganzen Mac durchsuchen", in: "Darstellung", "f", [.command, .shift])
        kuerzel("Im Finder zeigen", in: "Ablage", "f", [.command, .option])
        kuerzel("In den Papierkorb legen…", in: "Ablage", "p", [.command, .option])
        kuerzel("Modelle", in: "Darstellung", "6", [.command, .option])

        // Zwei Ollama-Modelle und die GGUF-Programme, gefunden über Darstellung > Modelle neu durchsuchen.
        ModellFixture.seedOllama(home: heim)
        ModellFixture.seedPrograms(home: heim)
        MenuBarProbe.choose(MenuBarProbe.item(in: "Darstellung") { $0.title == "Modelle neu durchsuchen" })
        await warten(bis: { modelle.isScanning || !modelle.result.models.isEmpty })
        await modelle.scanFinished()
        let ollama = modelle.models(on: .programm(.ollama)).sorted { $0.size > $1.size }
        check("S-044 „Modelle neu durchsuchen“ findet die Schein-Modelle: llama3.3:70b und qwen3:32b unter Ollama",
              ollama.map(\.name) == ["llama3.3:70b", "qwen3:32b"] && ollama.map { SizeText.format($0.size) } == ["42,5 GB", "20,2 GB"],
              ollama.map(\.name).joined(separator: ", "))
        let erwartet = ["Alle Modelle", "Ollama"] + ModellFixture.programCounts.map(\.program.name)
        check("S-044 die Seitenleiste zeigt „Alle Modelle“ und jedes Programm mit Modellen",
              modelle.seiten.map(\.titel) == erwartet, modelle.seiten.map(\.titel).joined(separator: ", "))
        let anzahlen = ModellFixture.programCounts.map { modelle.models(on: .programm($0.program)).count }
        check("S-044 jedes Programm hat seine Anzahl, „Alle Modelle“ die Summe",
              anzahlen == ModellFixture.programCounts.map(\.count) && modelle.models(on: .alle).count == 2 + anzahlen.reduce(0, +),
              anzahlen.map(String.init).joined(separator: ", "))
        let belegt = modelle.result.occupiedBytes
        check("S-044 unten steht der belegte Platz, die geteilte Ollama-Datei einmal gezählt",
              modelle.belegtText == ModellTexte.belegt(belegt) && belegt < modelle.result.models.map(\.size).reduce(0, +), modelle.belegtText)

        // Die Seite öffnen: die andere Auswahl geht, beim allerersten Mal zeigt die rechte Spalte Info.
        model.showsRightColumn = true
        model.rechteSpalte = .chat
        model.sidebar = .kalender
        MenuBarProbe.choose(MenuBarProbe.item(in: "Darstellung") { $0.title == "Modelle" })
        await warten(bis: { modelle.seite == .alle })
        check("S-044 Darstellung > Modelle (⌥⌘6) zeigt „Alle Modelle“, die Seite Kalender ist nicht mehr gewählt",
              modelle.seite == .alle && model.sidebar == nil)
        check("S-044 beim ersten Öffnen zeigt die rechte Spalte Info", model.rechteSpalte == .info)
        model.rechteSpalte = .chat
        let llama = modelle.result.models.first { $0.name == "llama3.3:70b" }
        modelle.selection = llama?.id
        try? await Task.sleep(for: .milliseconds(300))
        check("S-044 ein Modell wählen, während Chat zu sehen ist: Chat bleibt", model.rechteSpalte == .chat)
        model.rechteSpalte = .info
        let details = modelle.selectedModel.map { ModelDetails(model: $0, in: modelle.result) }
        let gewichte = heim.appending(path: ".ollama/models/blobs/sha256-\(String(repeating: "11", count: 32))")
        check("S-044 Info zeigt Programm, Art, Modellgröße, Komprimierung, Format, Kontextlänge, Größe und Ort",
              details.map { d in
                  d.value("Programm") == "Ollama" && d.value("Art") == "Text" && d.value("Modellgröße") == "70B"
                    && d.value("Komprimierungsstufe") == "Q4_K_M" && d.value("Format") == "GGUF" && d.value("Kontextlänge") == "131.072 Token"
                    && d.value("Größe") == "42,5 GB" && d.value("Ort") == gewichte.path
              } == true,
              details.map { $0.rows.map { "\($0.label)=\($0.value)" }.joined(separator: ", ") } ?? "keine Auswahl")
        check("S-044 Info nennt die Dateien und die geteilte: „Wird auch von 1 anderen Modell benutzt“",
              details?.files.count == 4 && details.map { ModellTexte.geteilt($0.sharedWith.count) } == "Wird auch von 1 anderen Modell benutzt"
                && details?.files.filter { !$0.sharedWith.isEmpty }.count == 1)

        // Suchen und Seiten: dasselbe Suchfeld sucht auf den Modelle-Seiten in den Modellen.
        modelle.selection = nil
        modelle.suchtext = "qwen"
        let treffer = Set(modelle.visibleModels.map(\.name))
        check("S-044 die Suche „qwen“ findet die Qwen-Modelle aus Ollama und LM Studio", treffer == ["qwen3:32b", "Qwen3 235B A22B"],
              treffer.sorted().joined(separator: ", "))
        modelle.seite = .programm(.ollama)
        check("S-044 auf der Seite Ollama findet „qwen“ eines", modelle.visibleModels.map(\.name) == ["qwen3:32b"])
        check("S-044 Termine und Aufgaben werden dabei nicht gesucht", !model.suche.aktiv)
        modelle.suchtext = ""
        modelle.seite = .alle
        let groessen = modelle.visibleModels.map(\.size)
        check("S-044 ohne Suche zeigt die Liste alle Modelle, die größten oben", groessen == groessen.sorted(by: >)
              && modelle.visibleModels.first?.name == "Qwen3 235B A22B", modelle.visibleModels.first?.name ?? "leer")
        modelle.sortOrder = ModelList.Column.name.order
        check("S-044 ein Klick auf den Spaltenkopf Name sortiert von A bis Z",
              modelle.visibleModels.map(\.name) == modelle.visibleModels.map(\.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        modelle.sortOrder = ModelList.defaultOrder
        model.sidebar = .notizen
        check("S-044 eine Seite oben in der Seitenleiste wählen schließt die Modelle", modelle.seite == nil && model.sidebar == .notizen)
        modelle.seite = .alle
    }

    /// S-045: Im Finder zeigen, in den Papierkorb mit Rückfrage, die geteilte Datei bleibt, Apple Intelligence nie.
    private static func modelleFinderUndPapierkorb(model: AppModel, modelle: ModellSammlung) async {
        let finder = MenuBarProbe.item(in: "Ablage") { $0.title == "Im Finder zeigen" }
        let papierkorb = MenuBarProbe.item(in: "Ablage") { $0.title == "In den Papierkorb legen…" }
        modelle.selection = nil
        model.hinweis = nil
        MenuBarProbe.choose(finder)
        await warten(bis: { model.hinweis != nil })
        check("S-045 ohne gewähltes Modell sagt „Im Finder zeigen“, was fehlt", model.hinweis == "Wähle zuerst ein Modell.", model.hinweis ?? "nichts")

        guard let ordner = (modelle.trash as? FolderTrash)?.folder,
              let qwen = modelle.result.models.first(where: { $0.name == "qwen3:32b" }) else {
            return check("S-045 der Prüflauf hat qwen3:32b und einen Papierkorb-Ersatz", false)
        }
        check("S-045 der Papierkorb-Ersatz liegt in /tmp neben dem Suchheim",
              SearchHome.isInTmp(ordner) && ordner.path == modelle.searchHome.path + "-Papierkorb", ordner.path)
        modelle.selection = qwen.id
        try? await Task.sleep(for: .milliseconds(200))
        MenuBarProbe.choose(finder)
        await warten(bis: { FinderZeigen.imPruefLauf.last == qwen.location })
        check("S-045 Im Finder zeigen (⌥⌘F) nennt die Modelldatei; im Prüflauf öffnet sich der Finder nicht",
              FinderZeigen.imPruefLauf.last == qwen.location, FinderZeigen.imPruefLauf.last?.path ?? "nichts")

        let vorher = modelle.result.occupiedBytes
        MenuBarProbe.choose(papierkorb)
        await warten(bis: { modelle.trashQuestion != nil })
        let plan = modelle.trashQuestion
        check("S-045 die Rückfrage nennt Name, frei werdenden Platz und die Datei, die bleibt",
              plan.map(ModellTexte.frage) == "„qwen3:32b“ in den Papierkorb legen?"
                && plan.map(ModellTexte.nachricht) == "20,2 GB werden frei. 1 Datei bleibt, weil ein anderes Modell sie braucht.",
              plan.map { ModellTexte.frage($0) + " " + ModellTexte.nachricht($0) } ?? "keine Frage")
        try? await Task.sleep(for: .milliseconds(600))
        check("S-045 die Rückfrage steht als Dialog am Fenster", Hauptfenster.fenster?.attachedSheet != nil)
        let blobs = Set(["21", "22", "23"].map { "sha256-\(String(repeating: $0, count: 32))" } + ["32b"])
        check("S-045 vor dem Bestätigen liegt nichts im Papierkorb",
              ((try? FileManager.default.contentsOfDirectory(atPath: ordner.path)) ?? []).isEmpty)
        if let plan { modelle.confirmTrash(plan) }
        await modelle.trashFinished()
        let weg = Set((try? FileManager.default.contentsOfDirectory(atPath: ordner.path)) ?? [])
        check("S-045 nach „In den Papierkorb legen“ liegen Manifest und eigene Dateien im Papierkorb-Ersatz",
              weg == blobs, weg.sorted().joined(separator: ", "))
        let geteilt = modelle.searchHome.appending(path: ".ollama/models/blobs/sha256-\(String(repeating: "ab", count: 32))")
        check("S-045 die geteilte Datei, die llama3.3:70b braucht, bleibt liegen",
              FileManager.default.fileExists(atPath: geteilt.path) && modelle.result.models.contains { $0.name == "llama3.3:70b" })
        check("S-045 das Modell ist aus der Liste, „Belegt“ sinkt um 20,2 GB, ein Hinweis sagt es",
              !modelle.result.models.contains { $0.name == "qwen3:32b" } && vorher - modelle.result.occupiedBytes == ModellFixture.qwenSize - 8_192
                && model.hinweis == "„qwen3:32b“ liegt im Papierkorb.", "\(vorher) → \(modelle.result.occupiedBytes), \(model.hinweis ?? "kein Hinweis")")

        // Apple Intelligence gehört zu macOS: keine Rückfrage, nur der Grund.
        check("S-045 im Prüflauf liegt Apple Intelligence unter einem Ordner in /tmp, nie unter /System",
              SearchHome.isInTmp(modelle.systemRoot) && modelle.systemRoot.path == modelle.searchHome.path + "-System", modelle.systemRoot.path)
        ModellFixture.seedAppleIntelligence(systemRoot: modelle.systemRoot)
        modelle.rescan()
        await modelle.scanFinished()
        guard let ai = modelle.result.models.first(where: { $0.program == .appleIntelligence }) else {
            return check("S-045 Apple Intelligence steht in der Liste", false)
        }
        modelle.seite = .programm(.appleIntelligence)
        modelle.selection = ai.id
        model.hinweis = nil
        try? await Task.sleep(for: .milliseconds(200))
        MenuBarProbe.choose(papierkorb)
        await warten(bis: { model.hinweis != nil })
        await modelle.trashFinished()
        check("S-045 Apple Intelligence: keine Rückfrage, der Hinweis sagt warum",
              modelle.trashQuestion == nil && model.hinweis == "macOS erlaubt nicht, \(ai.name) in den Papierkorb zu legen", model.hinweis ?? "nichts")
        check("S-045 Info erklärt es auch ohne Tooltip; der Knopf ist aus",
              ModellTexte.papierkorbHinweis(ai) == "Gehört zu macOS. macOS erlaubt nicht, es in den Papierkorb zu legen."
                && modelle.trashRefusal() != nil)
        modelle.selection = nil
        modelle.seite = .alle
    }

    /// S-046: Einstellungen > Modelle: Suchordner sehen, an und aus, Pfad ändern, eigene hinzufügen und entfernen;
    /// die Übernahme aus KIFinder mit einer Schein-Datei in /tmp.
    private static func modelleSuchordner(modelle: ModellSammlung) async {
        check("S-046 Einstellungen haben den Reiter „Modelle“", SettingsTab.allCases.contains(.modelle) && SettingsTab.modelle.title == "Modelle")
        let store = ProcessInfo.processInfo.environment["APP_STORE"] ?? ""
        check("S-046 die Suchordner liegen im Prüflauf in „<APP_STORE>-suchordner.json“, nicht in Application Support",
              modelle.settingsFile.path == store + "-suchordner.json" && SearchHome.isInTmp(modelle.settingsFile), modelle.settingsFile.path)
        check("S-046 beim Start gab es keine KIFinder-Suchordner zu übernehmen (die Schein-Datei fehlt)",
              modelle.uebernahme == .keineQuelle && SearchHome.isInTmp(ModelleTestModus.kiFinderFile))
        let zeilen = modelle.searchFolders
        check("S-046 die Liste zeigt jeden Standardordner mit Programm und Zustand, alle mit Häkchen",
              zeilen.count > 10 && zeilen.contains { $0.exists } && zeilen.contains { !$0.exists } && zeilen.allSatisfy(\.isOn),
              "\(zeilen.count) Ordner")

        let eigen = ModellFixture.seedOwnFolder(home: modelle.searchHome)
        let dazu = modelle.addFolder(eigen)
        await modelle.scanFinished()
        check("S-046 ein eigener Ordner wird gesichert und gleich durchsucht: „Mein Modell“ unter „Sonstige“",
              dazu && FolderSettings.load(from: modelle.settingsFile).added == [AddedFolder(path: eigen.path, origin: .person)]
                && modelle.models(on: .programm(.other)).map(\.name) == ["Mein Modell"]
                && modelle.searchFolders.contains { $0.key == eigen.path && ModellTexte.herkunft($0, heim: modelle.searchHome) == "Eigener Ordner" })
        check("S-046 derselbe Ordner kommt kein zweites Mal in die Liste",
              !modelle.addFolder(eigen) && modelle.folderProblem == "„Eigene Modelle“ steht schon in der Liste.", modelle.folderProblem ?? "")

        let ollama = zeilen.first { $0.program == .ollama }?.key ?? ""
        modelle.setFolder(key: ollama, on: false)
        await modelle.scanFinished()
        check("S-046 ohne Häkchen wird der Ollama-Ordner nicht durchsucht", modelle.models(on: .programm(.ollama)).isEmpty
              && FolderSettings.load(from: modelle.settingsFile).off == [ollama])
        modelle.setFolder(key: ollama, on: true)
        await modelle.scanFinished()
        check("S-046 mit Häkchen ist Ollama wieder da", !modelle.models(on: .programm(.ollama)).isEmpty)

        let lmStudio = zeilen.first { $0.program == .lmStudio }?.key ?? ""
        modelle.moveFolder(key: lmStudio, to: modelle.searchHome.appending(path: "Platte/LM Studio", directoryHint: .isDirectory))
        await modelle.scanFinished()
        let verlegt = modelle.searchFolders.first { $0.key == lmStudio }
        check("S-046 „Pfad ändern…“ durchsucht den neuen Ordner statt des alten",
              verlegt.map { ModellTexte.herkunft($0, heim: modelle.searchHome) } == "Geändert, sonst ~/.lmstudio/models"
                && !modelle.result.models.contains { $0.location.path.hasPrefix(lmStudio + "/") },
              verlegt.flatMap { ModellTexte.herkunft($0, heim: modelle.searchHome) } ?? "fehlt")
        modelle.resetFolder(key: lmStudio)
        modelle.removeFolder(key: eigen.path)
        await modelle.scanFinished()
        check("S-046 „Standardordner verwenden“ und „Entfernen“ stellen alles wieder her",
              modelle.folderSettings.added.isEmpty && modelle.folderSettings.moved.isEmpty && modelle.models(on: .programm(.other)).isEmpty
                && modelle.result.models.contains { $0.location.path.hasPrefix(lmStudio + "/") })

        // Die Übernahme aus KIFinder: eine Schein-Datei an KIFinders Stelle des Prüflaufs, ein neues Ziel in /tmp.
        let kifinder = ModelleTestModus.kiFinderFile
        var alt = FolderSettings()
        alt.added = [AddedFolder(path: "/tmp/Schein-Platte/KI", origin: .wholeMacSearch), AddedFolder(path: "/tmp/Schein-Eigene", origin: .person),
                     AddedFolder(path: "/tmp/Schein-Platte/KI/", origin: .person)]
        alt.off = [ollama]
        try? alt.save(to: kifinder)
        let neuesZiel = URL(fileURLWithPath: modelle.settingsFile.path + "-uebernahme-\(UUID().uuidString).json")
        let ergebnis = SuchordnerUebernahme.uebernehmen(von: kifinder, nach: neuesZiel)
        let uebernommen = FolderSettings.load(from: neuesZiel)
        check("S-046 ohne eigene Suchordner übernimmt Mothership KIFinders Ordner: nichts doppelt, eigene bleiben eigene",
              ergebnis == .uebernommen(eigeneOrdner: 2) && uebernommen.added == [AddedFolder(path: "/tmp/Schein-Platte/KI", origin: .person),
                                                                                  AddedFolder(path: "/tmp/Schein-Eigene", origin: .person)]
                && uebernommen.off == [ollama] && FileManager.default.fileExists(atPath: kifinder.path), "\(ergebnis)")
        let neustart = ModellSammlung()
        check("S-046 hat Mothership schon eigene Suchordner, bleibt beim nächsten Start alles, wie es ist",
              neustart.uebernahme == .schonEigene && neustart.folderSettings == modelle.folderSettings)
        try? FileManager.default.removeItem(at: kifinder)
        try? FileManager.default.removeItem(at: neuesZiel)
    }

    /// S-047: Ganzen Mac durchsuchen im Suchheim (nie „/“ oder /Volumes).
    private static func modelleGanzerMac(modelle: ModellSammlung) async {
        let wurzeln = ModelleTestModus.wholeMacRoots()
        check("S-047 im Prüflauf durchsucht „Ganzen Mac durchsuchen“ nur das Suchheim in /tmp",
              wurzeln == [modelle.searchHome] && wurzeln.allSatisfy(SearchHome.isInTmp), wurzeln.map(\.path).joined(separator: ", "))
        ModellFixture.seedWholeMac(home: modelle.searchHome)
        let vorher = Set(modelle.result.models.map(\.id))
        let eintrag = MenuBarProbe.item(in: "Darstellung") { $0.title == "Ganzen Mac durchsuchen" }
        MenuBarProbe.choose(eintrag)
        await warten(bis: { modelle.wholeMac.isRunning })
        // Den Titel „Durchsuchen stoppen“ prüft die Klickprobe, deren Lauf langsamer geht (APP_WALK_PAUSE_MS).
        check("S-047 Darstellung > Ganzen Mac durchsuchen (⇧⌘F) läuft im Hintergrund, das Menü weiß es",
              modelle.wholeMac.isRunning && MenuState.shared.ganzerMacLaeuft)
        await modelle.wholeMac.finished()
        let heim = modelle.searchHome
        let erwartet = Set(ModellFixture.wholeMacFolders.map { heim.appending(path: $0).standardized.path })
        let gefunden = modelle.folderSettings.added
        check("S-047 die Suche findet die versteckten Modelle; ihre drei Ordner werden Suchordner",
              Set(gefunden.map(\.path)) == erwartet && gefunden.allSatisfy { $0.origin == .wholeMacSearch },
              gefunden.map(\.path).joined(separator: ", "))
        let neu = modelle.result.models.filter { !vorher.contains($0.id) }
        check("S-047 die neuen Modelle stehen unter „Sonstige“", Set(neu.map(\.name)) == Set(ModellFixture.wholeMacModels)
              && neu.allSatisfy { $0.program == .other }, neu.map(\.name).joined(separator: ", "))
        let ende = modelle.wholeMac.state.summary
        check("S-047 die Meldung sagt „3 neue Modelle gefunden“ und „1 Ordner ohne Zugriff übersprungen“",
              ende.map(ModellTexte.meldung) == "3 neue Modelle gefunden" && ende.flatMap(ModellTexte.detail) == "1 Ordner ohne Zugriff übersprungen",
              [ende.map(ModellTexte.meldung), ende.flatMap(ModellTexte.detail)].compactMap(\.self).joined(separator: " / "))
        check("S-047 Zip, zu kleine Datei, Papierkorb, App-Paket und der gesperrte Ordner bringen nichts",
              !gefunden.contains { ["Archiv", "notizen", ".Trash", "Resources", "Gesperrt"].contains(URL(fileURLWithPath: $0.path).lastPathComponent) })
        modelle.searchWholeMac()
        await modelle.wholeMac.finished()
        check("S-047 ein zweites Mal: „Keine neuen Modelle gefunden“, kein Ordner doppelt",
              modelle.wholeMac.state.summary.map(ModellTexte.meldung) == "Keine neuen Modelle gefunden" && modelle.folderSettings.added.count == 3)
        modelle.searchWholeMac()
        modelle.searchWholeMac()
        await modelle.wholeMac.finished()
        check("S-047 noch einmal ⇧⌘F während des Laufs stoppt ihn: „Gestoppt: …“",
              modelle.wholeMac.state.summary?.stopped == true
                && modelle.wholeMac.state.summary.map(ModellTexte.meldung)?.hasPrefix("Gestoppt") == true)
        modelle.wholeMac.closeMessage()
        check("S-047 die Meldung geht wieder weg", modelle.wholeMac.state == .idle && !MenuState.shared.ganzerMacLaeuft)
    }

    /// S-047: der Hinweis zum Festplattenvollzugriff, mit den Proben in einem Ordner in /tmp (nie der Library der Person).
    private static func modelleVollzugriff(modelle: ModellSammlung) async {
        let zugriff = modelle.accessHome
        check("S-047 im Prüflauf schauen die Proben nur in /tmp, neben dem Suchheim",
              SearchHome.isInTmp(zugriff) && zugriff.path == modelle.searchHome.path + "-Zugriff", zugriff.path)
        check("S-047 ohne Proben auf dem Mac steht kein Hinweis", modelle.diskAccess == nil)
        ModellFixture.seedMissingAccess(accessHome: zugriff)
        modelle.rescan()
        await modelle.scanFinished()
        let hinweis = modelle.diskAccess
        check("S-047 fehlt der Zugriff, sagt der Hinweis in einfachen Worten, was Mothership nicht sieht und was zu tun ist",
              hinweis.map(ModellTexte.zugriff) == "Mothership sieht die Modelle von Draw Things, MacWhisper aus dem App Store und Private LLM nicht."
                && hinweis.map(ModellTexte.zugriffDetail) == "Erlaube den Festplattenvollzugriff, dann erscheinen sie beim nächsten Durchsuchen.",
              hinweis.map(ModellTexte.zugriff) ?? "kein Hinweis")
        let eintrag = MenuBarProbe.item(in: "Hilfe") { $0.title == "Festplattenvollzugriff in den Systemeinstellungen öffnen" }
        let vorher = VollzugriffEinstellungen.imPruefLauf.count
        MenuBarProbe.choose(eintrag)
        await warten(bis: { VollzugriffEinstellungen.imPruefLauf.count > vorher })
        check("S-047 Hilfe > Festplattenvollzugriff … öffnet Datenschutz & Sicherheit > Festplattenvollzugriff (im Prüflauf nur gemerkt)",
              VollzugriffEinstellungen.imPruefLauf.last?.absoluteString == "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles",
              VollzugriffEinstellungen.imPruefLauf.last?.absoluteString ?? "nichts")
        ModellFixture.grantAccess(accessHome: zugriff)
        modelle.rescan()
        await modelle.scanFinished()
        check("S-047 ist der Zugriff erlaubt, ist der Hinweis beim nächsten Durchsuchen weg", modelle.diskAccess == nil)
    }
}
