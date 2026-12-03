import KIFinderKit
import SwiftUI

/// Die Seite **Modelle** im Arbeitsfenster (S-044, aus KIFinder): über der Tabelle „Ganzen Mac durchsuchen“ (S-047) und der
/// Hinweis zum Festplattenvollzugriff, darunter die Modelle der gewählten Seite. Die Details stehen in Info (rechte Spalte).
struct ModelleSeite: View {
    @Environment(AppModel.self) private var model
    let seite: ModellSeite

    var body: some View {
        let modelle = model.modelle
        VStack(spacing: 0) {
            // S-048: die Downloads oben auf jeder Seite unter Modelle: herumschauen, während geladen wird.
            DownloadLeisten()
            GanzerMacLeiste()
            VollzugriffLeiste()
            // Eine neue Tabelle je Seite: eine Tabelle von Seite zu Seite umzubauen ließ AppKit über einen
            // wiedereintretenden Tabellen-Delegaten klagen (KIFinders FIXLOG).
            ModellTabelle(seite: seite)
                .id(seite)
        }
        // Nie mehr Breite verlangen, als zwischen Seitenleiste und rechter Spalte da ist (FIXLOG 2026-12-01).
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .clipped()
        .hinweisUnten()
        .navigationTitle(seite.titel)
        .toolbar {
            // Wenig Platz (das Fenster kann 940 Punkt schmal sein): zwei Knöpfe und ein „…“-Menü mit „Im Finder zeigen“ und
            // „In den Papierkorb legen…“, die auch in Info und im Rechtsklick stehen.
            ToolbarItem {
                Button("Neu durchsuchen", systemImage: "arrow.clockwise") { modelle.rescan() }
                    .disabled(modelle.isScanning)
                    .help("Alle Suchordner noch einmal durchsuchen (⌥⇧⌘R)")
            }
            ToolbarItem {
                Button("Ganzen Mac durchsuchen", systemImage: "internaldrive") { modelle.searchWholeMac() }
                    .disabled(modelle.wholeMac.isRunning)
                    .help("Alle Festplatten nach Modelldateien durchsuchen (⇧⌘F)")
            }
            ToolbarItem {
                Menu {
                    ModellAktionen(id: nil)
                } label: {
                    Label("Aktionen für das Modell", systemImage: "ellipsis.circle")
                }
                .help("Im Finder zeigen (⌥⌘F) oder in den Papierkorb legen (⌥⌘P)")
            }
        }
        // Am Ganzen, nicht an der Tabelle: die wird je Seite neu gebaut und nähme die Frage mit.
        .alert(modelle.trashQuestion.map(ModellTexte.frage) ?? "", isPresented: Binding(
            get: { modelle.trashQuestion != nil },
            set: { if !$0 { modelle.trashQuestion = nil } }
        ), presenting: modelle.trashQuestion) { plan in
            // Ohne Rolle „destructive“: sonst nähme AppKit dem Knopf Return (KIFinders FIXLOG). Der Papierkorb lässt sich leeren
            // oder zurücklegen.
            Button("In den Papierkorb legen") { modelle.confirmTrash(plan) }
                .keyboardShortcut(.defaultAction)
            Button("Abbrechen", role: .cancel) { modelle.trashQuestion = nil }
        } message: { plan in
            Text(ModellTexte.nachricht(plan))
        }
        .alert(modelle.trashProblem ?? "", isPresented: Binding(
            get: { modelle.trashProblem != nil },
            set: { if !$0 { modelle.trashProblem = nil } }
        )) {
            Button("OK") { modelle.trashProblem = nil }
        }
    }
}

/// „Im Finder zeigen“ und „In den Papierkorb legen…“ für das Modell `id` (Rechtsklick) oder das gewählte („…“-Menü).
struct ModellAktionen: View {
    @Environment(AppModel.self) private var model
    let id: Model.ID?

    var body: some View {
        let modelle = model.modelle
        let gewaehlt = id ?? modelle.selection
        Button("Im Finder zeigen") { modelle.showInFinder(id) }
            .disabled(gewaehlt == nil)
        Button("In den Papierkorb legen…") { modelle.askToTrash(id) }
            .disabled(gewaehlt == nil || modelle.trashRefusal(for: id) != nil)
    }
}

/// Die Modelle einer Seite, die größten oben (KIFinders Tabelle).
struct ModellTabelle: View {
    @Environment(AppModel.self) private var model
    let seite: ModellSeite

    var body: some View {
        @Bindable var modelle = model.modelle
        let liste = modelle.visibleModels(on: seite)
        Table(liste, selection: $modelle.selection, sortOrder: $modelle.sortOrder) {
            TableColumn("Name", value: \Model.name, comparator: String.StandardComparator.localizedStandard) { (zeile: Model) in
                Text(zeile.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(zeile.name)
            }
            // Die breiteste Spalte; im schmalen Fenster geben alle nach (keine Mindestbreite, die das Fenster aufzwingt).
            .width(min: 96, ideal: 280)
            TableColumn("Art", value: \.kind.title) { zeile in
                Text(ModellTexte.art(zeile.kind))
                    .lineLimit(1)
            }
            .width(min: 48, ideal: 80, max: 96)
            TableColumn("Programm", value: \.program.name) { zeile in
                Text(ModellTexte.programm(zeile.program))
                    .lineLimit(1)
                    .help(ModellTexte.programm(zeile.program))
            }
            .width(min: 56, ideal: 100, max: 128)
            TableColumn("Größe", value: \.size) { zeile in
                Text(ModellTexte.groesse(zeile))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            // „142,6 GB“ und „07.07.2026“ ganz lesbar; den Rest gibt der Name ab.
            .width(min: 80, ideal: 88, max: 112)
            .alignment(.trailing)
            // Nur der Tag; Info hat auch die Uhrzeit.
            TableColumn("Geändert", value: \.modified) { zeile in
                Text(DateText.day(zeile.modified))
                    .monospacedDigit()
                    .lineLimit(1)
                    .help(DateText.format(zeile.modified))
            }
            .width(min: 80, ideal: 88, max: 112)
        }
        // Entf und ⌘⌫ in der Liste wie Ablage > In den Papierkorb legen…; die Entf-Taste kommt als U+007F an und
        // erreicht .onDeleteCommand aus einer Tabelle nie (KIFinders FIXLOG).
        .onDeleteCommand { modelle.askToTrash() }
        .onKeyPress(phases: .down) { druck in
            let loeschen = druck.characters == "\u{7f}" || druck.key == .deleteForward
            guard loeschen, modelle.selection != nil, druck.modifiers.subtracting([.command, .numericPad]).isEmpty else { return .ignored }
            modelle.askToTrash()
            return .handled
        }
        .contextMenu(forSelectionType: Model.ID.self) { ids in
            if let id = ids.first { ModellAktionen(id: id) }
        }
        // Escape lässt das gewählte Modell los; Info zeigt dann „Kein Modell gewählt“.
        .onKeyPress(.escape) {
            guard modelle.selection != nil else { return .ignored }
            modelle.selection = nil
            return .handled
        }
        .alternatingRowBackgrounds(liste.isEmpty ? .disabled : .enabled)
        .overlay {
            // Erst nach der ersten Suche; solange sie läuft, sagt die Seitenleiste „Durchsuche Ordner …“.
            if liste.isEmpty && modelle.hasSearched {
                if modelle.models(on: seite).isEmpty {
                    ContentUnavailableView {
                        Label("Keine Modelle gefunden", systemImage: "square.stack.3d.up.slash")
                    } description: {
                        Text("Mothership durchsucht die bekannten Ordner der KI-Programme. Weitere Ordner findet „Ganzen Mac durchsuchen“ (⇧⌘F), eigene fügst du in den Einstellungen unter „Modelle“ hinzu.")
                    } actions: {
                        Button("Ganzen Mac durchsuchen") { modelle.searchWholeMac() }
                            .disabled(modelle.wholeMac.isRunning)
                    }
                } else {
                    ContentUnavailableView {
                        Label("Keine Treffer für „\(modelle.suchtext.split(whereSeparator: \.isWhitespace).joined(separator: " "))“",
                              systemImage: "magnifyingglass")
                    } description: {
                        Text("Prüfe die Schreibweise oder suche nach einem anderen Namen, Programm oder einer anderen Art.")
                    }
                }
            }
        }
    }
}

/// Eine Leiste über der Modellliste (Ganzen Mac durchsuchen, Festplattenvollzugriff): eine Zeile auf dem Raster, ohne eigenen
/// Hintergrund, darunter eine Linie. Die Liste beginnt darunter und bleibt bedienbar.
struct ListBar<Content: View>: View {
    let area: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.sm) {
                content
            }
            // Gleich hoch mit Knopf und nur mit Text, damit die Liste nicht springt.
            .frame(minHeight: Space.xxl)
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .gridArea(area, inset: Space.lg)
            .accessibilityElement(children: .contain)
            Divider()
        }
    }
}

/// **Ganzen Mac durchsuchen** über der Liste (S-047): während des Laufs „Durchsuche ~/… (12 Funde)“ mit „Stopp“ (Escape),
/// danach einige Sekunden die Meldung („3 neue Modelle gefunden“), die VoiceOver vorliest.
struct GanzerMacLeiste: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let modelle = model.modelle
        Group {
            switch modelle.wholeMac.state {
            case .idle:
                EmptyView()
            case .running(let stand):
                ListBar(area: "ganzer-mac") {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: Space.lg)
                    Text(ModellTexte.fortschritt(stand, heim: modelle.searchHome))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                        .gridProbe("ganzer-mac-text", area: "ganzer-mac", edge: nil)
                    Spacer(minLength: Space.md)
                    // Kein Escape: das hebt in der Liste die Auswahl auf und darf keinen langen Lauf beenden.
                    Button("Stopp") { modelle.wholeMac.stop() }
                        .help("Ganzen Mac durchsuchen beenden (⇧⌘F); was schon gefunden ist, bleibt")
                }
            case .finished(let ende):
                ListBar(area: "ganzer-mac") {
                    Image(systemName: ende.newModels > 0 ? "checkmark.circle.fill" : "info.circle")
                        .foregroundStyle(ende.newModels > 0 ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .frame(width: Space.lg)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(ModellTexte.meldung(ende))
                            .gridProbe("ganzer-mac-text", area: "ganzer-mac", edge: nil)
                        if let detail = ModellTexte.detail(ende) {
                            Text(detail)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .onChange(of: modelle.wholeMac.state) { _, zustand in
            guard case .finished(let ende) = zustand else { return }
            let worte = [ModellTexte.meldung(ende), ModellTexte.detail(ende)].compactMap(\.self).joined(separator: ". ")
            AccessibilityNotification.Announcement(worte).post()
        }
    }
}

/// Der Hinweis über der Liste, solange der **Festplattenvollzugriff** fehlt (S-047): welche Modelle Mothership nicht sieht,
/// und „Systemeinstellungen öffnen“ (auch Hilfe > Festplattenvollzugriff erlauben …). Weg nach dem nächsten Durchsuchen,
/// sobald der Zugriff da ist.
struct VollzugriffLeiste: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let hinweis = model.modelle.diskAccess {
            ListBar(area: "zugriff") {
                Image(systemName: "lock")
                    .foregroundStyle(.secondary)
                    .frame(width: Space.lg)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(ModellTexte.zugriff(hinweis))
                        .gridProbe("zugriff-text", area: "zugriff", edge: nil)
                    Text(ModellTexte.zugriffDetail(hinweis))
                        .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Button("Systemeinstellungen öffnen") { VollzugriffEinstellungen.oeffnen() }
                    .help("Datenschutz & Sicherheit > Festplattenvollzugriff in den Systemeinstellungen öffnen; dort Mothership einschalten")
            }
        }
    }
}

/// Unten in der Seitenleiste: „Belegt: 62,7 GB“, während der Suche „Durchsuche Ordner …“.
struct BelegtZeile: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let modelle = model.modelle
        HStack(spacing: Space.sm) {
            if modelle.isScanning && !modelle.hasSearched {
                ProgressView()
                    .controlSize(.small)
                Text("Durchsuche Ordner …")
            } else {
                Text(modelle.belegtText)
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.xl)
        .padding(.vertical, Space.md)
        .help("Platz, den alle gefundenen Modelle zusammen auf der Festplatte brauchen")
        .accessibilityElement(children: .combine)
    }
}

/// Ganz unten in der Seitenleiste: öffnet das Einstellungsfenster, wie ⌘, im Menü Mothership.
/// Feintuning 1 und 10: ganz unten „Einstellungen“; sind sie offen, führt dieselbe Zeile zurück.
struct EinstellungenZeile: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let offen = model.einstellungenOffen
        Button { model.einstellungenUmschalten() } label: {
            Group {
                if offen {
                    Label("Zurück zu Mothership", systemImage: "chevron.backward")
                } else {
                    Label("Einstellungen", systemImage: "gearshape")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Space.xl)
        .padding(.bottom, Space.md)
        .help(offen ? "Einstellungen schließen (⌘, oder Escape)" : "Einstellungen öffnen (⌘,)")
    }
}
