import SwiftUI
import TagwerkKit

/// Die Seite Notizen: links die Liste, rechts die gewählte Notiz mit der Format-Leiste (wie Apples Notizen).
struct NotizenSeite: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let notizen = model.notizen
        Group {
            if !notizen.verfuegbar {
                ContentUnavailableView("Der Ordner für Notizen ist nicht erreichbar.", systemImage: "exclamationmark.triangle")
            } else if notizen.liste.isEmpty {
                ContentUnavailableView {
                    Label("Keine Notizen", systemImage: "note.text")
                } description: {
                    Text("Notizen liegen nur auf diesem Mac.")
                } actions: {
                    Button("Neue Notiz") { notizen.neu() }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                ListeUndInhalt {
                    NotizenListe()
                    // Senkrecht nur in einer HStack.
                    HStack(spacing: 0) { Divider() }
                    if let id = notizen.gewaehlt {
                        VStack(spacing: 0) {
                            FormatLeiste(steuerung: notizen.steuerung, hoertZu: model.sprechen.ziel == .notiz) {
                                model.sprechenUmschalten(.notiz)
                            }
                            Divider()
                            if model.sprechen.ziel == .notiz {
                                HoertZuAnzeige(vorlaeufig: model.sprechen.vorlaeufig) { model.sprechenUmschalten(.notiz) }
                                Divider()
                            }
                            NotizEditor(id: id, modell: notizen, ladeNummer: notizen.ladeNummer)
                        }
                        // S-040: die Aktionen der gewählten Notiz sichtbar, nicht nur im Rechtsklick.
                        .toolbar {
                            ToolbarItem {
                                Menu {
                                    NotizAktionen(id: id)
                                } label: {
                                    Label("Aktionen für die Notiz", systemImage: "ellipsis.circle")
                                }
                                .help("Umbenennen, exportieren, Aufgaben daraus machen")
                            }
                            ToolbarItem {
                                Button("Notiz löschen", systemImage: "trash") { notizen.loeschen(id, undo: Hauptfenster.undo) }
                                    .help("Notiz löschen (⌘Z holt sie zurück)")
                            }
                        }
                        .sheet(item: Binding(get: { notizen.steuerung.diagrammBearbeitung },
                                             set: { if $0 == nil { notizen.steuerung.diagrammBearbeitung = nil } })) { b in
                            DiagrammEditor(bearbeitung: b, kiModell: notizen.steuerung.diagrammKI) { notizen.steuerung.diagrammUebernehmen($0) }
                        }
                    } else {
                        ContentUnavailableView("Wähle eine Notiz", systemImage: "note.text")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        // S-026: die Vorschläge aus einer Notiz.
        .sheet(isPresented: Binding(get: { model.notizaufgaben.offen }, set: { if !$0 { model.notizaufgaben.schliessen() } })) {
            NotizAufgabenBlatt()
        }
        // Wechselt die Seite (⌥⌘1 …), endet das Blatt mit; es soll nicht später wieder auftauchen.
        // Auch das Zuhören für die Notiz endet, wie bei einer anderen Notiz.
        .onDisappear {
            model.notizen.umbenennenFuer = nil
            model.notizaufgaben.schliessen()
            if model.sprechen.ziel == .notiz { Task { await model.sprechen.stoppen(liefern: false) } }
        }
        // Eine andere Notiz: was noch käme, gehört nicht in die neue.
        .onChange(of: model.notizen.gewaehlt) { if model.sprechen.ziel == .notiz { Task { await model.sprechen.stoppen(liefern: false) } } }
    }
}

/// Liste links, Trennlinie, Inhalt rechts (Notizen, Agenten). Die Liste ist 260 Punkt breit, solange Platz ist,
/// im schmalen Fenster höchstens 38 Prozent, damit der Text Platz behält. Verlangt nie eine Mindestbreite: sonst
/// pendelt das Fenster beim Ausmessen und die App stürzt ab (FIXLOG 2026-12-01).
struct ListeUndInhalt: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 800, height: 600))
    }

    nonisolated static let hoechstens: CGFloat = 260

    static func listenbreite(_ breite: CGFloat) -> CGFloat {
        min(Self.hoechstens, max(0, (breite * 0.38).rounded()))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let liste = Self.listenbreite(bounds.width)
        let linie: CGFloat = 1
        let rest = max(0, bounds.width - liste - linie)
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: liste, height: bounds.height))
        subviews[1].place(at: CGPoint(x: bounds.minX + liste, y: bounds.minY), proposal: ProposedViewSize(width: linie, height: bounds.height))
        subviews[2].place(at: CGPoint(x: bounds.minX + liste + linie, y: bounds.minY), proposal: ProposedViewSize(width: rest, height: bounds.height))
    }
}

/// Die Liste der Notizen, zuletzt geänderte zuerst.
struct NotizenListe: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let notizen = model.notizen
        VStack(spacing: 0) {
            HStack {
                Text(notizen.liste.count == 1 ? String(localized: "\(notizen.liste.count) Notiz") : String(localized: "\(notizen.liste.count) Notizen"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    notizen.neu()
                } label: {
                    Label("Neue Notiz", systemImage: "square.and.pencil")
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Neue Notiz (⌥⌘N)")
            }
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.sm)
            List(selection: Binding(get: { notizen.gewaehlt }, set: { notizen.waehlen($0) })) {
                ForEach(notizen.liste) { info in
                    NotizZeile(info: info).tag(info.id as UUID?)
                }
            }
            .contextMenu(forSelectionType: UUID?.self) { auswahl in
                if let id = auswahl.first ?? nil {
                    NotizAktionen(id: id)
                    Divider()
                    Button("Notiz löschen") { notizen.loeschen(id, undo: Hauptfenster.undo) }
                }
            } primaryAction: { auswahl in
                // S-040: Doppelklick auf eine Notiz öffnet „Notiz umbenennen“.
                if let id = auswahl.first ?? nil { notizen.umbenennenBeginnen(id) }
            }
            .onDeleteCommand {
                if let id = notizen.gewaehlt { notizen.loeschen(id, undo: Hauptfenster.undo) }
            }
        }
    }
}

/// Umbenennen, Exportieren und Aufgaben: im Rechtsklick der Liste und im Knopf „Aktionen“ der Werkzeugleiste (S-040).
struct NotizAktionen: View {
    @Environment(AppModel.self) private var model
    let id: UUID

    var body: some View {
        let notizen = model.notizen
        Button("Umbenennen …") { notizen.umbenennenBeginnen(id) }
        Divider()
        Button(Exportart.pdf.titel) { notizen.exportieren(.pdf, id: id) }
        Button(Exportart.html.titel) { notizen.exportieren(.html, id: id) }
        Divider()
        Button("Aufgaben daraus machen…") { model.aufgabenAusNotiz(id) }
    }
}

private struct NotizZeile: View {
    @Environment(AppModel.self) private var model
    let info: NotizInfo
    /// S-040: Umbenennen direkt in der Zeile, wie im Finder.
    @State private var name = ""
    /// Der Name beim Öffnen des Felds: nur was davon abweicht, wird übernommen.
    @State private var vorher = ""
    @State private var fertig = false
    @FocusState private var imFeld: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if model.notizen.umbenennenFuer == info.id {
                TextField("Name der Notiz", text: $name, prompt: Text("Leer: die erste Zeile ist der Name"))
                    .textFieldStyle(.plain)
                    .fontWeight(.semibold)
                    .focused($imFeld)
                    .onAppear {
                        fertig = false
                        name = info.eigenerName ?? (info.titel == Notizablage.ohneTitel ? "" : info.titel)
                        vorher = name
                        imFeld = true
                    }
                    .onSubmit { beenden(uebernehmen: true) }
                    .onExitCommand { beenden(uebernehmen: false) }
                    // Woanders hinklicken übernimmt, wie im Finder.
                    .onChange(of: imFeld) { _, drin in if !drin { beenden(uebernehmen: true) } }
            } else {
                Text(info.titel).fontWeight(.semibold).lineLimit(1).help(info.titel)
            }
            HStack(spacing: Space.xs) {
                Text(info.geaendert.formatted(.dateTime.day().month(.abbreviated).year().locale(.tagwerk)))
                    .lineLimit(1)
                    .fixedSize()
                Text(info.anfang.isEmpty ? String(localized: "Kein weiterer Text") : info.anfang).lineLimit(1)
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: model.notizen.umbenennenFuer == info.id ? .contain : .combine)
    }

    private func beenden(uebernehmen: Bool) {
        guard !fertig else { return }
        fertig = true
        // Unverändert ist kein neuer Name: sonst bliebe die erste Zeile für immer der Name. Ein geleertes Feld ohne
        // eigenen Namen ändert auch nichts.
        let neu = name.trimmingCharacters(in: .whitespaces)
        let nichts = neu == vorher || (neu.isEmpty && info.eigenerName == nil)
        // ⌘Z soll das Umbenennen treffen, auch wenn das Feld durch einen Klick in den Text endet (der Text hat
        // seinen eigenen Rückgängig-Verlauf).
        let rueck = Hauptfenster.fenster?.firstResponder?.undoManager ?? Hauptfenster.undo
        if uebernehmen, !nichts { model.notizen.umbenennen(info.id, neu, undo: rueck) }
        model.notizen.umbenennenFuer = nil
    }
}

/// Die Format-Leiste über dem Text: Stil, Fett, Kursiv, Unterstrichen, Listen, Tabelle, Bild, Sprechen.
struct FormatLeiste: View {
    let steuerung: EditorSteuerung
    var hoertZu = false
    var sprechen: () -> Void = {}

    var body: some View {
        // Waagerecht scrollbar: ist die Spalte schmaler als die Leiste, verlangt die Leiste nicht mehr Breite
        // (sonst schieben sich Fenster und Spalte endlos hin und her, FIXLOG 2026-11-27).
        HStack(spacing: 0) {
        ScrollView(.horizontal) {
        HStack(spacing: Space.sm) {
            Picker("Stil", selection: Binding(get: { steuerung.stil }, set: { steuerung.stil($0) })) {
                ForEach(Absatzstil.allCases) { stil in Text(stil.name).tag(stil) }
            }
            .labelsHidden()
            .fixedSize()
            .help("Stil des Absatzes (⌃⌘1, ⌃⌘2, ⌃⌘3, ⌃⌘0)")
            Divider().frame(height: 20)
            HStack(spacing: Space.xs) {
                knopf(String(localized: "Fett"), "bold", "⌘B") { steuerung.merkmal(.fett) }
                knopf(String(localized: "Kursiv"), "italic", "⌘I") { steuerung.merkmal(.kursiv) }
                knopf(String(localized: "Unterstrichen"), "underline", "⌘U") { steuerung.unterstreichen() }
            }
            HStack(spacing: Space.xs) {
                ForEach(Listenart.allCases, id: \.self) { art in
                    knopf(art.name, art.symbol, "⇧⌘\(String(art.taste.character).uppercased())") { steuerung.liste(art) }
                }
            }
            knopf(String(localized: "Tabelle einfügen"), "tablecells", "⌥⇧⌘T") { steuerung.tabelleEinfuegen() }
            knopf(String(localized: "Bild einfügen…"), "photo", "⌥⇧⌘B") { steuerung.bildEinfuegen() }
            knopf(String(localized: "Diagramm einfügen…"), "flowchart", "⌥⇧⌘D") { steuerung.diagrammEinfuegen() }
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.sm)
        }
        .scrollIndicators(.never)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Sprechen steht immer rechts, auch wenn die Leiste rollt (S-029).
        Divider().frame(height: Space.xl)
        knopf(hoertZu ? String(localized: "Nicht mehr zuhören") : String(localized: "Sprechen"), hoertZu ? "mic.fill" : "mic", "⌃⌥⌘S", aktion: sprechen)
            .foregroundStyle(hoertZu ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
            .padding(.horizontal, Space.sm)
        }
    }

    private func knopf(_ name: String, _ symbol: String, _ kuerzel: String?, aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) { Label(name, systemImage: symbol) }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .frame(width: Space.section - Space.xs, height: Space.xxl)
            .help(kuerzel.map { "\(name) (\($0))" } ?? name)
    }
}
