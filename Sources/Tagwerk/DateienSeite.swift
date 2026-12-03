import AppKit
import SwiftUI
import TagwerkKit

/// S-095: die Seite Dateien. Links die Orte wie in der Seitenleiste des Finders, in der Mitte der Ordner als Liste,
/// unten die Pfadleiste. Zurück, Vor und Übergeordneter Ordner in der Werkzeugleiste und im Menü Gehe zu.
struct DateienSeite: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let dateien = model.dateien
        ListeUndInhalt {
            DateienOrte()
            HStack(spacing: 0) { Divider() }
            VStack(spacing: 0) {
                // S-100: über der Liste, solange kopiert oder bewegt wird.
                DateienFortschrittsleiste()
                if dateien.suchAktiv {
                    DateienSuchleiste()
                    Divider()
                }
                DateienMitte()
                Divider()
                DateienPfadleiste()
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button("Zurück", systemImage: "chevron.left") { Task { await dateien.zurueck() } }
                    .disabled(!dateien.kannZurueck)
                    .help("Zurück (\(WikiVerlaufBefehl.zurueckText))")
                Button("Vor", systemImage: "chevron.right") { Task { await dateien.vor() } }
                    .disabled(!dateien.kannVor)
                    .help("Vor (\(WikiVerlaufBefehl.vorText))")
            }
            // S-096: Liste oder Symbole, wie im Finder.
            ToolbarItem {
                Picker("Darstellung", selection: Binding(get: { dateien.ansicht }, set: { dateien.ansicht = $0 })) {
                    ForEach(DateienModell.Ansicht.allCases) { ansicht in
                        Label(ansicht.titel, systemImage: ansicht.symbol).tag(ansicht)
                    }
                }
                .pickerStyle(.segmented)
                .help("Als Symbole (⌘1), als Liste (⌘2), als Spalten (⌘3) oder als Galerie (⌘4)")
            }
            // S-099: wie das Menü „Aktionen“ im Finder.
            ToolbarItem {
                Menu {
                    DateienOrdnenKnoepfe()
                } label: {
                    Label("Aktionen", systemImage: "ellipsis.circle")
                }
                .help("Neuer Ordner, Umbenennen, Duplizieren, In den Papierkorb legen")
            }
            // S-107: die gewählten Dateien in den Chat.
            ToolbarItem { DateienKIKnopf() }
            ToolbarItem {
                Button("Übergeordneter Ordner", systemImage: "arrow.up") { Task { await dateien.hoch() } }
                    .disabled(!dateien.kannHoch)
                    .help("Übergeordneter Ordner (⌘↑)")
            }
        }
        // S-097: die Übersicht; Pfeiltasten im Fenster der Übersicht gehen durch den Ordner. Im Prüflauf nie ein echtes Fenster.
        .quickLookPreview(dateien.testlauf ? .constant(nil) : Binding(get: { dateien.quickLook }, set: { dateien.quickLook = $0 }),
                          in: dateien.eintraege.map(\.url))
        .onChange(of: dateien.ordner) { dateien.quickLook = nil }
        .modifier(DateienEndungFrage())
        .modifier(DateienKollisionFrage())
        .modifier(DateienNeuesTag())
        .task { await dateien.starten() }
        .onAppear {
            MenuState.shared.aufDateiseite = true
            dateien.menueAuffrischen()
        }
        .onDisappear {
            MenuState.shared.aufDateiseite = false
            dateien.quickLook = nil
        }
        // Liegt ein anderes Fenster vorn (Einstellungen, Schreibfenster), gelten die Kürzel der Seite Dateien nicht:
        // sonst legte ⌥⌘P dort die Auswahl der Seite Dateien in den Papierkorb.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { nachricht in
            let vorn = (nachricht.object as? NSWindow) === Hauptfenster.fenster
            if MenuState.shared.aufDateiseite != vorn { MenuState.shared.aufDateiseite = vorn }
        }
        // Solange ein Blatt (Rückfrage, Unterschrift) offen ist, gelten die Kürzel nicht. Schließt es, gilt die Seite
        // wieder, auch wenn das Hauptfenster nicht neu Key wird (App im Hintergrund).
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEndSheetNotification)) { nachricht in
            guard let haupt = Hauptfenster.fenster, (nachricht.object as? NSWindow) === haupt else { return }
            let vorne = NSApp.keyWindow
            let vorn = vorne == nil || vorne === haupt || vorne?.sheetParent === haupt
            if MenuState.shared.aufDateiseite != vorn { MenuState.shared.aufDateiseite = vorn }
        }
        // Zurück aus den Systemeinstellungen (Zugriff erlaubt) oder aus dem Finder: den Ordner neu lesen.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await dateien.laden() }
        }
    }
}

/// S-107: „KI fragen“ in der Werkzeugleiste. Eine eigene Ansicht: nur sie liest die Auswahl, nicht die ganze Seite (sonst
/// rechnet SwiftUI bei jeder Auswahl die Seite samt ihren Hinweisfenstern neu, und das Schließen eines Hinweises stürzte ab).
struct DateienKIKnopf: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button("KI fragen", systemImage: "sparkles") { model.dateienKIFragen() }
            .disabled(!model.dateien.gewaehlteEintraege.contains { !$0.istOrdner })
            .help("Die KI zu den gewählten Dateien fragen (⌥⌘K)")
    }
}

/// Links: die Orte und die eingehängten Laufwerke. Gewählt ist der Ort, dessen Ordner gerade offen ist.
struct DateienOrte: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let dateien = model.dateien
        let orte = dateien.orte(wiki: model.wiki.ordner)
        let offen = dateien.ordner.standardizedFileURL
        List(selection: Binding<URL?>(
            get: {
                if let tag = dateien.tagFilter { return DateienModell.tagAdresse(tag) }
                return (orte + dateien.laufwerke).first { $0.url.standardizedFileURL == offen }?.url
            },
            set: { neu in
                guard let neu else { return }
                // S-105: ein Tag zeigt alle Dateien mit dem Tag.
                if let tag = DateienModell.tagName(neu) { Task { await dateien.tagZeigen(tag) } } else { Task { await dateien.oeffnen(neu) } }
            })) {
            Section("Orte") {
                ForEach(orte) { ort in
                    Label(ort.name, systemImage: ort.symbol)
                        .lineLimit(1)
                        .dropDestination(for: URL.self) { urls, _ in
                            dateien.abgelegt(urls, auf: ort.url, wahltaste: NSEvent.modifierFlags.contains(.option), undo: Hauptfenster.undo)
                        }
                        .help(ort.tastenText.map { "\(ort.name) (\($0))" } ?? ort.url.path(percentEncoded: false))
                        .tag(ort.url)
                }
            }
            if !dateien.laufwerke.isEmpty {
                Section("Laufwerke") {
                    ForEach(dateien.laufwerke) { ort in
                        Label(ort.name, systemImage: ort.symbol)
                            .lineLimit(1)
                            .help(ort.url.path(percentEncoded: false))
                            .tag(ort.url)
                    }
                }
            }
            // S-105: die farbigen Tags des Finders.
            Section("Tags") {
                ForEach(DateienModell.farbTags) { tag in
                    Label {
                        Text(tag.name).lineLimit(1)
                    } icon: {
                        Image(nsImage: Tagpunkt.bild(tag.farbe))
                    }
                    .help("Alle Objekte mit dem Tag „\(tag.name)“")
                    .tag(DateienModell.tagAdresse(tag.name))
                }
            }
        }
        .listStyle(.sidebar)
        .accessibilityLabel("Orte")
    }
}

/// Die Mitte: der Ordner als Liste, oder warum er nicht zu sehen ist.
struct DateienMitte: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let dateien = model.dateien
        let name = dateien.anzeigename(dateien.ordner)
        switch dateien.zustand {
        case .laedt:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ohneZugriff:
            ContentUnavailableView {
                Label("Kein Zugriff auf „\(name)“", systemImage: "lock")
            } description: {
                Text("macOS fragt für Schreibtisch, Dokumente und Downloads einzeln. Erlaube Mothership den Zugriff in den Systemeinstellungen unter „Dateien und Ordner“ oder schalte den Festplattenvollzugriff ein. Bei anderen Ordnern fehlen dir vielleicht die Rechte; das zeigt Informationen im Finder.")
            } actions: {
                Button("Systemeinstellungen öffnen") { dateien.einstellungenOeffnen() }
                    .buttonStyle(.borderedProminent)
                    .help("Datenschutz & Sicherheit > Dateien und Ordner in den Systemeinstellungen öffnen")
            }
            .frame(maxHeight: .infinity)
        case .fehlt:
            ContentUnavailableView {
                Label("„\(name)“ ist nicht mehr da.", systemImage: "questionmark.folder")
            } description: {
                Text(dateien.ordner.path(percentEncoded: false))
            } actions: {
                Button("Zum Benutzerordner") { Task { await dateien.oeffnen(dateien.heim) } }
            }
            .frame(maxHeight: .infinity)
        case .bereit:
            if let tabelle = dateien.tabelle {
                DateienTabelle(dokument: tabelle)
            } else if let text = dateien.textDokument {
                // Feintuning 13
                DateienTextAnsicht(dokument: text)
            } else if let pdf = dateien.pdfDokument {
                DateienPDFAnsicht(dokument: pdf)
            } else if dateien.trefferAktiv {
                // S-104: Treffer als Liste (Symbole bleiben Symbole), wie im Finder.
                if dateien.eintraege.isEmpty, let tag = dateien.tagFilter {
                    ContentUnavailableView("Keine Objekte mit dem Tag „\(tag)“", systemImage: "tag",
                                           description: Text("Tags vergibst du im Rechtsklick auf ein Objekt oder in Info."))
                        .frame(maxHeight: .infinity)
                } else if dateien.eintraege.isEmpty {
                    ContentUnavailableView.search(text: dateien.suchtext)
                        .frame(maxHeight: .infinity)
                } else if dateien.ansicht == .symbole {
                    DateienSymbole()
                } else {
                    DateienListe()
                }
            // In Spalten bleibt ein leerer Ordner eine leere Spalte neben den anderen.
            } else if dateien.eintraege.isEmpty, dateien.ansicht != .spalten {
                ContentUnavailableView("Dieser Ordner ist leer", systemImage: "folder")
                    .frame(maxHeight: .infinity)
            } else {
                switch dateien.ansicht {
                case .symbole: DateienSymbole()
                case .liste: DateienListe()
                case .spalten: DateienSpalten()
                case .galerie: DateienGalerie()
                }
            }
        }
    }
}

/// Die Liste-Ansicht: Name, Änderungsdatum, Größe, Art; Spalten sortierbar. Doppelklick geht in einen Ordner.
struct DateienListe: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var dateien = model.dateien
        let datum = Date.FormatStyle(date: .abbreviated, time: .shortened, locale: .tagwerk)
        Table(of: Dateimanager.Eintrag.self, selection: $dateien.auswahl, sortOrder: $dateien.sortierung) {
            TableColumn("Name", value: \Dateimanager.Eintrag.name, comparator: .localizedStandard) { eintrag in
                HStack(spacing: Space.sm) {
                    DateiSymbol(url: eintrag.url, groesse: 16)
                    if dateien.umbenennen == eintrag.url {
                        DateiNamensfeld(eintrag: eintrag)
                    } else {
                        Text(eintrag.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .help(eintrag.name)
            }
            .width(min: 140, ideal: 240)
            TableColumn("Änderungsdatum", value: \Dateimanager.Eintrag.geaendert) { eintrag in
                Text(eintrag.geaendert.formatted(datum))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .width(min: 100, ideal: 150)
            TableColumn("Größe", value: \Dateimanager.Eintrag.sortGroesse) { eintrag in
                Text(eintrag.groesse.map { $0.formatted(.byteCount(style: .file)) } ?? "--")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 56, ideal: 72)
            TableColumn("Art", value: \Dateimanager.Eintrag.art) { eintrag in
                Text(eintrag.art)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .width(min: 60, ideal: 120)
        } rows: {
            // S-100: jede Zeile lässt sich ziehen (auch zum Finder); ein Ordner nimmt Gezogenes auf.
            ForEach(dateien.eintraege) { eintrag in
                if eintrag.istOrdner {
                    TableRow(eintrag)
                        .itemProvider { NSItemProvider(object: eintrag.url as NSURL) }
                        .dropDestination(for: URL.self) { urls in
                            _ = dateien.abgelegt(urls, auf: eintrag.url.resolvingSymlinksInPath(),
                                                 wahltaste: NSEvent.modifierFlags.contains(.option), undo: Hauptfenster.undo)
                        }
                } else {
                    TableRow(eintrag)
                        .itemProvider { NSItemProvider(object: eintrag.url as NSURL) }
                }
            }
        }
        // Ins Leere der Liste gezogen: in den offenen Ordner.
        .dropDestination(for: URL.self) { urls, _ in
            dateien.abgelegt(urls, auf: dateien.ordner, wahltaste: NSEvent.modifierFlags.contains(.option), undo: Hauptfenster.undo)
        }
        .dateienZwischenablage()
        .contextMenu(forSelectionType: URL.self) { urls in
            DateienKontextmenue(ziele: urls)
        } primaryAction: { urls in
            dateien.auswahl = urls
            Task { await dateien.oeffnenGewaehlte() }
        }
        .dateienTasten()
        .accessibilityLabel("Dateien in „\(dateien.anzeigename(dateien.ordner))“")
    }
}

/// Das Symbol eines Objekts, wie der Finder es zeigt.
struct DateiSymbol: View {
    let url: URL
    let groesse: CGFloat

    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false)))
            .resizable()
            .interpolation(.high)
            .frame(width: groesse, height: groesse)
            .accessibilityHidden(true)
    }
}

/// Unten: der Pfad des offenen Ordners, jeder Teil anklickbar (wie die Pfadleiste im Finder).
struct DateienPfadleiste: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let dateien = model.dateien
        // S-104: bei Treffern der Ort des gewählten Treffers.
        let gezeigt = dateien.offenesDokument ?? (dateien.trefferAktiv ? (dateien.gewaehlteEintraege.last?.url ?? dateien.ordner) : dateien.ordner)
        let teile = Dateimanager.pfadteile(gezeigt)
        HStack(spacing: Space.sm) {
            pfad(teile)
            // S-096: die Größe der Symbole, rechts unten wie im Finder.
            if dateien.ansicht == .symbole {
                @Bindable var dateien = dateien
                Slider(value: $dateien.symbolGroesse, in: DateienModell.symbolGroessen) {
                    Text("Symbolgröße")
                } minimumValueLabel: {
                    Image(systemName: "square.grid.3x3").imageScale(.small)
                } maximumValueLabel: {
                    Image(systemName: "square.grid.2x2").imageScale(.medium)
                }
                .labelsHidden()
                .frame(width: 140)
                .padding(.trailing, Space.lg)
                .help("Größe der Symbole")
            }
        }
    }

    /// Passt der ganze Pfad nicht, fallen vorn Teile weg („…“); der offene Ordner bleibt immer zu sehen.
    private func pfad(_ teile: [URL]) -> some View {
        ViewThatFits(in: .horizontal) {
            zeile(teile, ab: 0)
            ForEach([3, 2], id: \.self) { anzahl in
                if teile.count > anzahl { zeile(teile, ab: teile.count - anzahl) }
            }
            zeile(teile, ab: teile.count - 1)
        }
        .padding(.horizontal, Space.lg)
        .frame(maxWidth: .infinity, minHeight: Space.xxl + Space.xs, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pfad")
    }

    /// Die Teile ab `ab`; davor „…“, wenn welche fehlen.
    private func zeile(_ teile: [URL], ab: Int) -> some View {
        let dateien = model.dateien
        return HStack(spacing: Space.xs) {
            if ab > 0 {
                Text(verbatim: "…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .help(teile[ab - 1].path(percentEncoded: false))
            }
            ForEach(Array(teile.enumerated()).dropFirst(ab), id: \.offset) { nummer, teil in
                if nummer > 0 {
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                Button {
                    Task { await dateien.oeffnen(teil) }
                } label: {
                    HStack(spacing: Space.xs) {
                        DateiSymbol(url: teil, groesse: 14)
                        Text(dateien.anzeigename(teil))
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .font(.callout)
                .foregroundStyle(nummer == teile.count - 1 ? .primary : .secondary)
                .help(teil.path(percentEncoded: false))
            }
        }
        .fixedSize(horizontal: ab < teile.count - 1, vertical: false)
    }
}

/// S-097: Tasten wie im Finder in Liste und Symbolen: Leertaste Übersicht, ⌘↓ öffnen, ⌘↑ übergeordneter Ordner.
struct DateienTasten: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        let dateien = model.dateien
        content
            .onKeyPress(.space) {
                dateien.uebersichtUmschalten()
                return .handled
            }
            // S-099: Return bearbeitet den Namen, ⌘⌫ legt in den Papierkorb (wie im Finder; nicht als Menükürzel).
            .onKeyPress(.return) {
                guard dateien.umbenennen == nil, dateien.auswahl.count == 1 else { return .ignored }
                dateien.umbenennenBeginnen()
                return .handled
            }
            .onKeyPress(keys: [.delete], phases: .down) { druck in
                guard druck.modifiers == .command, !dateien.auswahl.isEmpty else { return .ignored }
                Task { await dateien.inDenPapierkorb(undo: Hauptfenster.undo) }
                return .handled
            }
            .onKeyPress(keys: [.downArrow, .upArrow], phases: .down) { druck in
                guard druck.modifiers == .command else { return .ignored }
                Task { druck.key == .downArrow ? await dateien.oeffnenGewaehlte() : await dateien.hoch() }
                return .handled
            }
    }
}

extension View {
    func dateienTasten() -> some View { modifier(DateienTasten()) }
}

/// S-100: ⌘C, ⌘V (Bearbeiten > Kopieren, Einsetzen) in Liste und Symbolen; die Dateien gehen über die Zwischenablage
/// des Macs, also auch zum und vom Finder.
struct DateienZwischenablage: ViewModifier {
    @Environment(AppModel.self) private var model

    /// Im Prüflauf ohne: ⌘C und ⌘V gingen sonst an die Zwischenablage der Person (Prüfläufe nehmen `kopieren()`
    /// mit der eigenen Test-Zwischenablage und ⌥⌘V).
    @ViewBuilder
    func body(content: Content) -> some View {
        let dateien = model.dateien
        if dateien.testlauf {
            content
        } else {
            content
            .copyable(dateien.gewaehlteEintraege.map(\.url))
            .pasteDestination(for: URL.self) { urls in
                Task { await dateien.uebertragen(urls.filter(\.isFileURL), nach: dateien.ordner, art: .kopieren, undo: Hauptfenster.undo) }
            } validator: { urls in
                urls.filter(\.isFileURL)
            }
        }
    }
}

extension View {
    func dateienZwischenablage() -> some View { modifier(DateienZwischenablage()) }
}
