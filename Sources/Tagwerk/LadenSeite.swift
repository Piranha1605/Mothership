import KIFinderKit
import SwiftUI
import TagwerkKit

/// S-048, S-049 (KIFinders `LoadPage`): die Seite **Laden** unter Modelle. Oben die Downloads und, wenn nötig, was mit Ollama
/// oder LM Studio zu tun ist; darunter die Treffer aus der Ollama-Bibliothek oder von Hugging Face. Gesucht wird im Suchfeld
/// der Werkzeugleiste (dasselbe wie überall, `ContentView`), „Laden für“ wählt das Programm. Die Varianten des gewählten
/// Modells stehen in Info (rechte Spalte, `LadenInfo`).
struct LadenSeite: View {
    @Environment(AppModel.self) private var model
    /// Nur, wenn eine Suche länger dauert als eine halbe Sekunde.
    @State private var zeigtFortschritt = false

    var body: some View {
        @Bindable var laden = model.laden
        VStack(spacing: 0) {
            DownloadLeisten()
            ProgrammLeiste()
            List(laden.results, selection: $laden.selection) { treffer in
                TrefferZeile(treffer: treffer)
                    .tag(treffer.id)
            }
            // Escape lässt das gewählte Modell los, wie in der Modellliste.
            .onKeyPress(.escape) {
                guard laden.selection != nil else { return .ignored }
                laden.selection = nil
                return .handled
            }
            .overlay { leer }
        }
        // Nie mehr Breite verlangen, als zwischen Seitenleiste und rechter Spalte da ist (FIXLOG 2026-12-01).
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .clipped()
        .hinweisUnten()
        .navigationTitle("Laden")
        // Tippen sucht nach einer kurzen Pause, Return sofort (ContentView).
        .task(id: laden.query) {
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { laden.search() }
        }
        .task(id: laden.searchPhase) {
            zeigtFortschritt = false
            guard laden.searchPhase == .busy else { return }
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { zeigtFortschritt = laden.searchPhase == .busy }
        }
        .toolbar {
            ToolbarItem {
                // Zwei feste Ziele, eins gilt: ein Umschalter, auch Darstellung > Laden für … (⌃⌥⌘1, ⌃⌥⌘2).
                Picker("Laden für", selection: Binding(get: { laden.target }, set: { laden.loadFor($0) })) {
                    ForEach(LoadTarget.allCases) { ziel in
                        Text(ziel.program.name).tag(ziel)
                    }
                }
                .pickerStyle(.segmented)
                .help("Wählen, für welches Programm geladen wird (⌃⌥⌘1, ⌃⌥⌘2)")
            }
            if zeigtFortschritt {
                ToolbarItem {
                    ProgressView()
                        .controlSize(.small)
                        .help(laden.target == .ollama ? "Suche in der Ollama-Bibliothek …" : "Suche auf Hugging Face …")
                        .accessibilityLabel(laden.target == .ollama ? "Suche in der Ollama-Bibliothek …" : "Suche auf Hugging Face …")
                }
            }
        }
    }

    @ViewBuilder private var leer: some View {
        let laden = model.laden
        switch laden.searchPhase {
        case .failed(let problem):
            ContentUnavailableView {
                Label(ModellTexte.suchProblem(problem),
                      systemImage: problem == .notAllowed ? "network.slash" : problem == .offline || problem == .hubOffline ? "wifi.slash"
                        : "exclamationmark.triangle")
            } description: {
                Text(ModellTexte.problem(problem))
            } actions: {
                if problem == .notAllowed {
                    // Dieselbe Erlaubnis wie der Schalter „Modelle laden“ in der Internet-Leuchte.
                    Button("Erlauben") {
                        model.internet.pforte.setzen(.modelleLaden, .erlaubt)
                        laden.search(force: true)
                    }
                    .help("Mothership darf zum Laden von Modellen ins Internet; ausschalten in der Internet-Leuchte (⇧⌘I)")
                } else {
                    Button("Erneut versuchen") { laden.search(force: true) }
                }
            }
        case .done where laden.results.isEmpty:
            ContentUnavailableView(
                "Keine Treffer für „\(laden.searchedQuery ?? "")“",
                systemImage: "magnifyingglass",
                description: Text("Prüfe die Schreibweise oder suche nach einem anderen Namen.")
            )
        case .busy where laden.results.isEmpty:
            ProgressView()
                .controlSize(.small)
        default:
            EmptyView()
        }
    }
}

/// Ein Treffer: Name mit Format und Fähigkeiten, die Beschreibung, Modellgrößen, Varianten und Downloads; „Anmeldung nötig“
/// für ein Modell von Hugging Face, das nur mit Anmeldung lädt.
private struct TrefferZeile: View {
    let treffer: CatalogModel

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Text(treffer.name)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(treffer.name)
                let merkmale = [treffer.format].compactMap { $0 } + treffer.capabilities.map(ModellTexte.faehigkeit)
                if !merkmale.isEmpty {
                    Text(merkmale.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if treffer.needsLogin {
                    Label("Anmeldung nötig", systemImage: "lock")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help("Hugging Face gibt dieses Modell nur nach Anmeldung heraus")
                }
            }
            let text = ModellTexte.zusammenfassung(treffer)
            if !text.isEmpty {
                Text(text)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .help(text)
            }
            let zeile = ModellTexte.trefferZeile(treffer)
            if !zeile.isEmpty {
                Text(zeile)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .combine)
    }
}

/// Über den Treffern, solange Ollama nicht läuft oder fehlt, oder der Ordner von LM Studio fehlt: was zu tun ist,
/// „Erneut prüfen“ und, wenn es fehlt, die Seite zum Laden. Mothership startet Ollama und LM Studio nie selbst.
private struct ProgrammLeiste: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let laden = model.laden
        if let problem = problem(laden) {
            ListBar(area: "programm-status") {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                    .frame(width: Space.lg)
                    .accessibilityHidden(true)
                Text(ModellTexte.problem(problem))
                    .lineLimit(3)
                    .help(ModellTexte.problem(problem))
                    .gridProbe("programm-status-text", area: "programm-status", edge: nil)
                    .frame(maxWidth: .infinity, alignment: .leading)
                // Untereinander: im schmalen Fenster passen zwei Knöpfe nicht neben den Satz.
                VStack(alignment: .trailing, spacing: Space.xs) {
                    if problem == .ollamaNotInstalled {
                        Button("ollama.com öffnen") { Webseite.oeffnen(OllamaServer.downloadPage) }
                            .help("Die Seite zum Laden von Ollama im Browser öffnen")
                    }
                    if problem == .lmStudioNotInstalled {
                        Button("lmstudio.ai öffnen") { Webseite.oeffnen(LMStudioLayout.downloadPage) }
                            .help("Die Seite zum Laden von LM Studio im Browser öffnen")
                    }
                    Button("Erneut prüfen") { laden.checkProgram() }
                        .help(laden.target == .ollama ? "Noch einmal fragen, ob Ollama läuft (⌥⇧⌘R)"
                              : "Noch einmal nach dem Ordner von LM Studio sehen (⌥⇧⌘R)")
                }
            }
        }
    }

    private func problem(_ laden: LadenModell) -> LoadProblem? {
        switch laden.target {
        case .ollama:
            switch laden.ollamaStatus {
            case .notRunning: .ollamaNotRunning
            case .notInstalled: .ollamaNotInstalled
            default: nil
            }
        case .lmStudio:
            laden.lmStudio == .missing ? .lmStudioNotInstalled : nil
        }
    }
}

/// Info auf der Seite Laden (KIFinders `LoadInspector`): das gewählte Modell, seine Beschreibung und seine Varianten mit
/// Downloadgröße und „Laden“.
struct LadenInfo: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let laden = model.laden
        if let modell = laden.selectedModel {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text(modell.name)
                        .font(.title3.bold())
                        .textSelection(.enabled)
                        .gridProbe("laden-name", area: "laden-info")
                    let text = ModellTexte.zusammenfassung(modell)
                    if !text.isEmpty {
                        // Kein `.fixedSize`: im schmalen Fenster machte das das Fenster über 2 000 Punkt hoch (KIFinders FIXLOG).
                        Text(text)
                            .foregroundStyle(.secondary)
                            .lineLimit(6)
                            .help(text)
                            .gridProbe("laden-text", area: "laden-info")
                    }
                    if !modell.needsLogin {
                        Text("Varianten")
                            .font(.headline)
                            .padding(.top, Space.sm)
                            .gridProbe("laden-varianten", area: "laden-info")
                    }
                }
                .padding(Space.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .gridArea("laden-info", inset: Space.lg)
                if modell.needsLogin {
                    AnmeldungNoetig()
                } else {
                    varianten
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ContentUnavailableView("Kein Modell gewählt", systemImage: "arrow.down.circle",
                                   description: Text("Wähle links ein Modell, um seine Varianten zu sehen."))
                .frame(maxHeight: .infinity)
        }
    }

    @ViewBuilder private var varianten: some View {
        @Bindable var laden = model.laden
        switch laden.variantPhase {
        case .busy:
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(.needsLogin):
            AnmeldungNoetig()
        case .failed(let problem):
            ContentUnavailableView {
                Label(problem == .offline ? "Keine Verbindung zu ollama.com" : problem == .hubOffline ? "Keine Verbindung zu huggingface.co"
                      : problem == .notAllowed ? "Modelle laden ist nicht erlaubt" : "Varianten nicht lesbar",
                      systemImage: "exclamationmark.triangle")
            } description: {
                Text(ModellTexte.problem(problem))
            } actions: {
                Button("Erneut versuchen") { laden.reloadVariants() }
            }
        case .done where laden.variants.isEmpty && laden.selectedModel?.isOnHub == true:
            ContentUnavailableView("Nichts für LM Studio", systemImage: "doc.questionmark",
                                   description: Text("Dieses Repo hat keine GGUF- oder MLX-Dateien, die LM Studio laden kann."))
        case .done where laden.variants.isEmpty:
            ContentUnavailableView("Nur in der Cloud", systemImage: "cloud",
                                   description: Text("Dieses Modell läuft nur in der Cloud von Ollama; es gibt nichts zum Laden."))
        default:
            List(laden.variants, selection: $laden.chosenVariant) { variante in
                VariantenZeile(variante: variante)
                    .tag(variante.id)
            }
            // Der Hintergrund der rechten Spalte unter den Zeilen, wie unter dem Namen darüber.
            .scrollContentBackground(.hidden)
        }
    }
}

/// Ein Modell auf Hugging Face mit Anmeldung: was das heißt, und nur der Weg zu seiner Seite.
private struct AnmeldungNoetig: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ContentUnavailableView {
            Label("Dieses Modell braucht eine Anmeldung bei Hugging Face", systemImage: "lock")
        } description: {
            Text("Seine Autoren geben es nur Personen, die bei Hugging Face angemeldet sind und zugestimmt haben. Mothership lädt es nicht.")
        } actions: {
            Button("Auf Hugging Face öffnen") { model.laden.openOnHub() }
                .help("Die Seite des Modells im Browser öffnen (⌃⌥⌘O)")
        }
    }
}

/// Eine Variante: Name und Kontext, ob sie in den Arbeitsspeicher passt, die Downloadgröße, und „Laden“, der Stand oder
/// „Geladen“; nach einem abgebrochenen Download „Fortsetzen“.
private struct VariantenZeile: View {
    @Environment(AppModel.self) private var model
    let variante: ModelVariant

    var body: some View {
        let laden = model.laden
        HStack(spacing: Space.sm) {
            VStack(alignment: .leading, spacing: 0) {
                Text(variante.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(variante.reference)
                if let kontext = variante.context {
                    Text("Kontext \(kontext)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let groesse = variante.size {
                    let passt = MemoryFit.of(size: groesse, memory: laden.memory)
                    Label(ModellTexte.passtKurz(passt, speicher: laden.memory), systemImage: passt.symbol)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help(ModellTexte.passt(passt, speicher: laden.memory))
                        .accessibilityLabel(ModellTexte.passt(passt, speicher: laden.memory))
                }
                Text(variante.size.map(SizeText.format) ?? ModellTexte.unbekannt)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: Space.sm)
            hinten
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var hinten: some View {
        let laden = model.laden
        if laden.isInstalled(variante) {
            Label("Geladen", systemImage: "checkmark.circle.fill")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.secondary)
                .help("„\(variante.title)“ liegt schon im Ordner von \(laden.program(of: variante).name)")
        } else if case .running(let stand) = laden.downloads.state(of: variante.reference) {
            Text(stand?.percent.map { "\($0) %" } ?? "…")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityLabel(stand?.percent.map { String(localized: "\($0) Prozent geladen") } ?? String(localized: "Lädt"))
        } else {
            let grund = laden.loadRefusal(for: variante)
            let schon = laden.bytesOnDisk[variante.id] ?? 0
            let groesse = variante.size.map(SizeText.format) ?? String(localized: "Größe unbekannt")
            Button(schon > 0 ? "Fortsetzen" : "Laden") { laden.download(variante) }
                .controlSize(.small)
                .disabled(grund != nil)
                .help(grund ?? (schon > 0 ? String(localized: "Weiterladen ab \(SizeText.format(schon)) von \(groesse)")
                    : laden.program(of: variante) == .ollama ? String(localized: "„\(variante.reference)“ über Ollama laden (\(groesse), ⌘D)")
                    : String(localized: "„\(variante.title)“ in LM Studio laden (\(groesse), ⌘D)")))
        }
    }
}

/// Eine Leiste je Download über der Liste, auf allen Seiten unter Modelle: der Stand, dann die Meldung, wie er endete.
struct DownloadLeisten: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ForEach(model.laden.downloads.items) { eintrag in
            DownloadLeiste(eintrag: eintrag)
        }
    }
}

private struct DownloadLeiste: View {
    @Environment(AppModel.self) private var model
    let eintrag: Downloads.Item

    var body: some View {
        let downloads = model.laden.downloads
        ListBar(area: "download") {
            switch eintrag.state {
            case .running(let stand):
                ProgressView(value: stand?.percent.map { Double($0) / 100 })
                    .progressViewStyle(.linear)
                    // Feste Breite wie in KIFinder; die Seite selbst verlangt trotzdem keine Mindestbreite (sie schneidet ab).
                    .frame(width: Space.section * 3)
                    // Neu je Prozent: ein Fenster im Hintergrund zeichnete den Balken sonst nicht nach (Bilder zeigten 41 % fast leer).
                    .id(stand?.percent)
                    .accessibilityValue(stand?.percent.map { String(localized: "\($0) Prozent") } ?? "")
                VStack(alignment: .leading, spacing: 0) {
                    Text("Lade \(eintrag.title) …")
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(eintrag.id)
                        .gridProbe("download-text", area: "download", edge: nil)
                    Text(ModellTexte.fortschritt(stand))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button("Abbrechen") { downloads.cancel(eintrag.id) }
                    .help(eintrag.program == .ollama ? "Download beenden; Ollama setzt beim nächsten Laden fort (alle: ⌥⌘.)"
                        : "Download beenden; Mothership setzt beim nächsten Laden fort (alle: ⌥⌘.)")
            case .finished:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.tint)
                    .frame(width: Space.lg)
                    .accessibilityHidden(true)
                Text(ModellTexte.geladen(eintrag.title, programm: eintrag.program))
                    .lineLimit(2)
                    .gridProbe("download-text", area: "download", edge: nil)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .task {
                        try? await Task.sleep(for: .seconds(12))
                        if downloads.state(of: eintrag.id) == .finished { downloads.dismiss(eintrag.id) }
                    }
            case .failed(let problem):
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                    .frame(width: Space.lg)
                    .accessibilityHidden(true)
                Text(ModellTexte.problem(problem))
                    .lineLimit(3)
                    .help(ModellTexte.problem(problem))
                    .gridProbe("download-text", area: "download", edge: nil)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Schließen") { downloads.dismiss(eintrag.id) }
                    .help("Die Meldung schließen")
            }
        }
        // VoiceOver sagt, wie der Download endete, auch wenn das Fenster nicht vorne ist.
        .onChange(of: eintrag.state) { _, zustand in
            switch zustand {
            case .finished: AccessibilityNotification.Announcement(ModellTexte.geladen(eintrag.title, programm: eintrag.program)).post()
            case .failed(let problem): AccessibilityNotification.Announcement(ModellTexte.problem(problem)).post()
            case .running: break
            }
        }
    }
}

extension MemoryFit {
    /// Ein Symbol neben dem Satz, damit der Hinweis nie nur an der Farbe hängt.
    var symbol: String {
        switch self {
        case .fits: "checkmark.circle"
        case .tight: "exclamationmark.circle"
        case .tooBig: "xmark.circle"
        }
    }
}
