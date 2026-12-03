import KIFinderKit
import SwiftUI
import TagwerkKit

/// Was in der Seitenleiste gewählt werden kann: eine Seite, eine Modelle-Seite (S-044) oder eine der zuletzt geöffneten Notizen.
enum Seitenwahl: Hashable {
    case seite(SidebarItem)
    case modelle(ModellSeite)
    case notiz(UUID)
    /// S-055: „Alle Eingänge“ oder ein Ordner eines Postfachs.
    case mail(MailOrt)
}

struct ContentView: View {
    @Environment(AppModel.self) private var model

    /// Eine Notiz unter „Zuletzt geöffnet“ öffnet die Seite Notizen; gewählt bleibt dann die Zeile „Notizen“.
    private var seitenwahl: Binding<Seitenwahl?> {
        Binding(get: {
            if let ort = model.post.ort { return .mail(ort) }
            if let seite = model.modelle.seite { return .modelle(seite) }
            // Ist eine der zuletzt geöffneten Notizen offen, bleibt ihre Zeile gewählt (auch für die Pfeiltasten).
            if model.sidebar == .notizen, let offen = model.notizen.gewaehlt,
               model.notizen.seitenleiste.contains(where: { $0.id == offen }) { return .notiz(offen) }
            return model.sidebar.map(Seitenwahl.seite)
        }, set: { neu in
            switch neu {
            case .seite(let seite): model.sidebar = seite
            case .modelle(let seite): model.modelle.seite = seite
            case .notiz(let id): model.oeffne(notizID: id)
            case .mail(let ort): model.post.ort = ort
            case nil: model.sidebar = nil
            }
        })
    }
    @Environment(\.openWindow) private var openWindow
    @FocusState private var suchFokus: Bool

    /// Was im Suchfeld steht: auf den Modelle-Seiten die Suche in den Modellen.
    /// Auf der Seite Laden (S-048) die Suche in der Ollama-Bibliothek oder auf Hugging Face.
    private var suchtext: Binding<String> {
        Binding(get: {
            if model.einstellungenOffen { return model.einstellungsSuche }
            if model.post.ort != nil { return model.post.suchtext }
            // S-104: auf der Seite Dateien sucht das Feld mit Spotlight.
            if model.modelle.seite == nil, model.sidebar == .dateien { return model.dateien.suchtext }
            return switch model.modelle.seite {
            case .laden: model.laden.query
            case .some: model.modelle.suchtext
            case nil: model.suche.text
            }
        }, set: {
            if model.einstellungenOffen { model.einstellungsSuche = $0; return }
            if model.post.ort != nil { model.post.suchtext = $0; return }
            if model.modelle.seite == nil, model.sidebar == .dateien { model.dateien.suchtext = $0; return }
            switch model.modelle.seite {
            case .laden: model.laden.query = $0
            case .some: model.modelle.suchtext = $0
            case nil: model.suche.text = $0
            }
        })
    }

    private var suchHinweis: Text {
        if model.einstellungenOffen { return Text("Einstellungen durchsuchen") }
        if model.post.ort != nil { return Text("E-Mails suchen") }
        if model.modelle.seite == nil, model.sidebar == .dateien { return Text("Dateien suchen") }
        return switch model.modelle.seite {
        case .laden: model.laden.target == .ollama ? Text("In der Ollama-Bibliothek suchen") : Text("Auf Hugging Face suchen")
        case .some: Text("Modelle suchen")
        case nil: Text("Suchen")
        }
    }

    /// Eine Zeile im Abschnitt Modelle: „Alle Modelle“ oder ein Programm, mit Anzahl.
    private func modellZeile(_ seite: ModellSeite) -> some View {
        Label(seite.titel, systemImage: seite.symbol)
            .badge(Text(model.modelle.models(on: seite).count, format: .number))
            // „text-generation-webui“ und „Docker Model Runner“ passen nicht in eine schmale Seitenleiste.
            .help(seite.titel)
            .tag(Seitenwahl.modelle(seite))
    }

    /// Die Seiten, Postfächer und Modelle in der Seitenleiste.
    private var seitenleiste: some View {
        List(selection: seitenwahl) {
            // S-022, Feintuning 18: die drei zuletzt benutzten Notizen, ganz oben; wählen öffnet sie auf der Seite
            // Notizen. Oben, damit aufklappende Postfächer darunter keine Zeile von hier verschieben.
            if !model.notizen.seitenleiste.isEmpty {
                Section("Zuletzt geöffnet") {
                    ForEach(model.notizen.seitenleiste) { notiz in
                        Label(notiz.titel, systemImage: "note.text")
                            .lineLimit(1)
                            .help(notiz.titel)
                            .tag(Seitenwahl.notiz(notiz.id))
                    }
                }
            }
            ForEach(SidebarItem.hauptseiten) { page in
                Label(page.title, systemImage: page.symbol)
                    .tag(Seitenwahl.seite(page))
            }
            // S-055: Alle Eingänge und die Ordner jedes Postfachs, über den Modellen.
            MailSeitenleiste()
            // Feintuning 20: die KI an einer Stelle, direkt über ihren Modellen.
            Section("KI") {
                ForEach(SidebarItem.kiSeiten) { page in
                    Label(page.title, systemImage: page.symbol)
                        .help("\(page.title) (⌃⌘\(String(page.taste.character)))")
                        .tag(Seitenwahl.seite(page))
                }
            }
            // S-044: die Seite Modelle aus KIFinder: alle, dann jedes Programm mit Modellen, je mit Anzahl.
            Section("Modelle") {
                ForEach(model.modelle.seiten.prefix(1)) { modellZeile($0) }
                // S-048: „Laden“ unter „Alle Modelle“, vor den Programmen: immer erreichbar, wie viele Programme auch folgen.
                Label(ModellSeite.laden.titel, systemImage: ModellSeite.laden.symbol)
                    .help("Neue Modelle für Ollama und LM Studio suchen und laden (⌥⌘7)")
                    .tag(Seitenwahl.modelle(.laden))
                ForEach(model.modelle.seiten.dropFirst()) { modellZeile($0) }
            }
        }
    }

    var body: some View {
        // Feintuning 14: die Systemleiste über die ganze Breite unter allen drei Spalten. Kein Einschub: der deckte
        // unten die Seitenleiste ab (sie schwebt über dem Fenster und kennt keine Einschübe).
        VStack(spacing: 0) {
            hauptansicht
            if model.darstellung.systemleiste { SystemleisteAnsicht(modell: model.systemleiste) }
        }
    }

    private var hauptansicht: some View {
        @Bindable var model = model
        return NavigationSplitView {
            Group {
                if model.einstellungenOffen {
                    // Feintuning 10: die Seitenleiste wird zum Menübaum der Einstellungen.
                    EinstellungsLeiste()
                } else {
                    seitenleiste
                }
            }
            // Eine Leiste, kein Einschub: bei vielen Programmen rollen die Zeilen darunter durch und „Belegt“ bleibt lesbar.
            // Feintuning 1: ganz unten „Einstellungen“, wie in neXt; sind sie offen, „Zurück zu Mothership“.
            .safeAreaBar(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    if !model.einstellungenOffen { BelegtZeile() }
                    EinstellungenZeile()
                }
            }
            // Feintuning 3: bei „Flach“ deckend.
            .spaltengrund()
            .navigationSplitViewColumnWidth(min: Spaltenbreite.seitenleiste.min, ideal: Spaltenbreite.seitenleiste.ideal,
                                            max: Spaltenbreite.seitenleiste.max)
            // Die Reihenfolge unter „Zuletzt geöffnet“ ändert sich erst nach dem Verlassen der Notizen, beim
            // Anlegen und Löschen und beim Start.
            .onAppear {
                model.notizen.seitenleisteAuffrischen()
                // S-083: ein Treffer aus Spotlight, während kein Fenster offen ist, öffnet es wieder.
                WikiSpotlight.fensterOeffnen = { [openWindow] in openWindow(id: "main") }
            }
            .onChange(of: model.sidebar) { _, neu in if neu != .notizen { model.notizen.seitenleisteAuffrischen() } }
            .onChange(of: model.notizen.liste.map(\.id)) { model.notizen.seitenleisteAuffrischen() }
            // Feintuning 10: wer eine Seite öffnet (Menü, Tastenkürzel, Suche, Spotlight), verlässt die Einstellungen.
            .onChange(of: SeitenSchluessel(model)) { model.einstellungenOffen = false }
        } detail: {
            if model.einstellungenOffen {
                SettingsView()
            } else if model.post.ort != nil {
                MailSeite()
            } else if model.modelle.seite == .laden {
                LadenSeite()
            } else if let seite = model.modelle.seite {
                ModelleSeite(seite: seite)
            } else if model.suche.aktiv {
                SuchErgebnisse()
            } else {
                PageView(page: model.sidebar ?? .startseite)
            }
        }
        // Ein Suchfeld für alles: auf den Modelle-Seiten sucht es in den Modellen (Name, Programm, Art), sonst in
        // Terminen, Aufgaben und Notizen (S-044); in den Einstellungen filtert es deren Bereiche (Feintuning 10).
        .searchable(text: suchtext, placement: .toolbar, prompt: suchHinweis)
        .searchFocused($suchFokus)
        // ⌘F im Menü setzt `fokus`; das Feld meldet seinen Fokus zurück.
        .onSubmit(of: .search) {
            if model.einstellungenOffen {
                if let erster = SettingsTab.gruppen.joined().first(where: { $0.passt(model.einstellungsSuche) }) {
                    model.settingsTab = erster
                }
                return
            }
            if model.post.ort != nil { model.post.suchen(); return }
            if model.modelle.seite == nil, model.sidebar == .dateien {
                Task {
                    await model.dateien.sucheJetzt()
                    if let erster = model.dateien.eintraege.first { model.dateien.auswahl = [erster.url] }
                }
                return
            }
            switch model.modelle.seite {
            case .laden: model.laden.search()
            case .some: model.modelle.erstesWaehlen()
            case nil: model.erstenSuchtrefferOeffnen()
            }
        }
        .onChange(of: model.suche.fokus) { _, neu in suchFokus = neu }
        .onChange(of: suchFokus) { _, neu in model.suche.fokus = neu }
        // Feintuning 10: die Einstellungen brauchen die Breite; die rechte Spalte kommt danach wieder.
        .inspector(isPresented: Binding(get: { model.showsRightColumn && !model.einstellungenOffen },
                                        set: { if !model.einstellungenOffen { model.showsRightColumn = $0 } })) {
            RightColumn()
                .inspectorColumnWidth(min: Spaltenbreite.rechts.min, ideal: Spaltenbreite.rechts.ideal, max: Spaltenbreite.rechts.max)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                InternetLeuchte(internet: model.internet)
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    model.toggleRightColumn()
                } label: {
                    Label(RightColumnCommand.title(shown: model.showsRightColumn), systemImage: "sidebar.right")
                }
                .help("Rechte Spalte ein- oder ausblenden (\(RightColumnCommand.shortcutText))")
                .disabled(model.einstellungenOffen)
            }
        }
        .internetFrage(model.internet)
        // S-042: einmal nach dem Umzug aus Tagwerk.
        .umzugHinweis()
        .notizenWiederherstellenFrage(model.notizen)
        // Feintuning 12.
        .sheet(isPresented: Binding(get: { model.projektEntwurf != nil }, set: { if !$0 { model.projektEntwurf = nil } })) {
            ProjektBlatt()
        }
        .sheet(isPresented: $model.schnellauswahlBearbeiten) { SchnellauswahlBlatt() }
        .sprechenFrage(model)
        .task { await model.laden() }
        // Ein neuer Tag (Mitternacht, Zeitzone): „heute“ und die Termine neu bestimmen.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            Task { await model.laden() }
        }
        // Zurück aus den Systemeinstellungen: Zugriff und Daten neu lesen.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.laden() }
        }
        .task {
            // S-044: die Modelle bei jedem Start neu suchen (im Prüflauf vorher die Schein-Modelle).
            model.modelle.starten()
            // S-055: Ordner und ungelesene leise auffrischen, wenn „E-Mail“ erlaubt ist.
            model.post.starten()
            // S-066: das Wiki lesen oder eins im Benutzerordner vorschlagen.
            Task { await model.wiki.starten() }
            SelfTest.runIfRequested(model: model)
            ClickProbe.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model)
        }
    }
}

/// Feintuning 10: ändert sich, sobald jemand eine Seite, ein Postfach oder Modelle öffnet; dann schließen die Einstellungen.
private struct SeitenSchluessel: Equatable {
    let seite: SidebarItem?
    let modelle: ModellSeite?
    let mail: MailOrt?
    let suche: Bool

    @MainActor init(_ model: AppModel) {
        seite = model.sidebar
        modelle = model.modelle.seite
        mail = model.post.ort
        suche = model.suche.aktiv
    }
}

/// Die Seite im Arbeitsfenster: erst der Zugriff, dann der Inhalt.
struct PageView: View {
    @Environment(AppModel.self) private var model
    let page: SidebarItem

    var body: some View {
        Group {
            switch page {
            case .startseite: StartseiteView()
            case .kalender: ZugriffsTor(quelle: .kalender) { KalenderSeite() }
            case .aufgaben: ZugriffsTor(quelle: .erinnerungen) { AufgabenListe() }
            case .notizen: NotizenSeite()
            case .wiki: WikiSeite()
            case .dateien: DateienSeite()
            case .agenten: AgentenSeite()
            case .ki: KIUebersicht()
            case .testcenter: TestcenterSeite()
            }
        }
        // Nie mehr Breite verlangen, als zwischen Seitenleiste und rechter Spalte da ist (Startseiten-Kacheln, Listen):
        // sonst pendelt das Fenster beim Ausmessen und Mothership stürzt ab (FIXLOG 2026-12-01). Zu Schmales wird abgeschnitten.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .clipped()
        // Kurze Hinweise (gesperrter Termin, nichts gewählt …) unten im Arbeitsfenster, auf jeder Seite.
        .hinweisUnten()
        .sheet(isPresented: Binding(get: { model.aufgabenEntwurf != nil },
                                    set: { if !$0 { model.aufgabeAbbrechen() } })) {
            AufgabenFormular()
        }
        .navigationTitle(page == .kalender ? model.kalenderTitel
                         : page == .dateien ? model.dateien.titel : page.title)
    }
}

/// Kurze Hinweise unten im Arbeitsfenster (`AppModel.hinweis`), auf jeder Seite; gehen nach fünf Sekunden.
struct HinweisUnten: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let hinweis = model.hinweis {
                Text(hinweis)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Space.lg)
                    .padding(.vertical, Space.sm)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .padding(Space.xl)
                    .task(id: model.hinweisNummer) {
                        try? await Task.sleep(for: .seconds(5))
                        // Ein neuer Hinweis bricht die Wartezeit des alten ab; der alte darf ihn dann nicht wegnehmen
                        // (so ging „„…“ liegt im Papierkorb.“ verloren, wenn kurz davor ein anderer Hinweis stand).
                        guard !Task.isCancelled else { return }
                        model.hinweis = nil
                    }
                    .accessibilityAddTraits(.isStaticText)
                    .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    func hinweisUnten() -> some View { modifier(HinweisUnten()) }
}

/// Die rechte Spalte: oben der Umschalter Info / Chat (S-041), darunter Info oder der KI-Chat (S-024).
struct RightColumn: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            HStack {
                Picker("Rechte Spalte", selection: $model.rechteSpalte) {
                    ForEach(RechteSpalte.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .help("Info (⌃⌘I) oder Chat (⌃⌘K)")
                Spacer()
                if model.rechteSpalte == .chat { NeuerChatKnopf() }
            }
            .padding(Space.lg)
            Divider()
            switch model.rechteSpalte {
            case .info: InfoAnsicht()
            case .chat: ChatAnsicht(mitKopf: false)
            }
        }
        // Feintuning 19: bei Clear das Glas wie links.
        .background(model.darstellung.farben == .clear ? Color.clear(.glas) : Color.clear)
    }
}

/// Info in der rechten Spalte: die Angaben zu dem, was auf der Seite gewählt ist (S-041; Modelle mit S-044).
struct InfoAnsicht: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.post.ort != nil {
            MailInfoAnsicht()
        } else if model.modelle.seite == .laden {
            LadenInfo()
        } else if model.modelle.seite != nil {
            ModellInfoAnsicht()
        } else if model.sidebar == .wiki {
            // Feintuning 2: solange der Graph offen ist, seine Spalte (wie in neXt).
            if model.wiki.graph.offen && !model.wiki.bearbeitet { WikiGraphSpalte() } else { WikiInfoAnsicht() }
        } else if model.sidebar == .dateien {
            DateienInfo()
        } else if model.sidebar == .notizen, let id = model.notizen.gewaehlt, let info = model.notizen.liste.first(where: { $0.id == id }) {
            NotizInfoAnsicht(info: info)
        } else {
            ContentUnavailableView {
                Label("Keine Info", systemImage: "info.circle")
            } description: {
                Text("Hier stehen die Angaben zu dem, was du wählst, zum Beispiel zu einer Notiz.")
            }
            .frame(maxHeight: .infinity)
        }
    }
}

/// Die Angaben zu einer Notiz.
struct NotizInfoAnsicht: View {
    let info: NotizInfo

    var body: some View {
        let datum = Date.FormatStyle(date: .abbreviated, time: .shortened, locale: .tagwerk)
        let woerter = info.volltext.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
        Form {
            Section {
                LabeledContent("Name", value: info.titel)
                LabeledContent("Erstellt", value: info.erstellt.formatted(datum))
                LabeledContent("Geändert", value: info.geaendert.formatted(datum))
                LabeledContent("Wörter", value: woerter.formatted())
                LabeledContent("Zeichen", value: info.volltext.count.formatted())
            } header: {
                Text("Notiz")
            } footer: {
                Text(info.eigenerName == nil ? "Der Name ist die erste Zeile." : "Eigener Name; ⌥⌘R ändert ihn.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// Die Breiten der drei Spalten. Das Fenster ist mindestens so breit, dass alle drei in ihrer größten Breite und das
/// Arbeitsfenster mit seiner Symbolleiste hineinpassen. Ist es schmaler, pendelt der Mac beim Ausmessen zwischen Fenster
/// und Spalten, bis Mothership abstürzt (FIXLOG 2026-12-01). Das Arbeitsfenster braucht dabei etwa 300 Punkt.
enum Spaltenbreite {
    static let seitenleiste = (min: 180.0, ideal: 212.0, max: 260.0)
    static let rechts = (min: 240.0, ideal: 300.0, max: 360.0)
    static let arbeitsfenster = 320.0
    static var fensterMindestens: CGFloat { seitenleiste.max + rechts.max + arbeitsfenster }
}
