import AppKit
import SwiftUI
import TagwerkKit

/// S-066: die Seite Wiki. Ohne Ordner der erste Schritt, sonst links die Themen mit ihren Seiten, rechts die gewählte Seite.
struct WikiSeite: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let wiki = model.wiki
        Group {
            switch wiki.zustand {
            case .keinOrdner:
                if let vorschlag = wiki.vorschlag {
                    ContentUnavailableView {
                        Label("Noch kein Wiki", systemImage: "books.vertical")
                    } description: {
                        Text("In deinem Benutzerordner liegt ein Wiki: \(vorschlag.lastPathComponent)")
                    } actions: {
                        Button("Diesen Ordner nehmen") { Task { await wiki.waehlen(vorschlag) } }
                            .buttonStyle(.borderedProminent)
                        Button("Anderen Ordner wählen …") { wiki.ordnerWaehlenDialog() }
                    }
                } else {
                    ContentUnavailableView {
                        Label("Noch kein Wiki", systemImage: "books.vertical")
                    } description: {
                        Text("Wähle den Ordner, in dem dein Wiki liegt. Mothership arbeitet direkt mit den Dateien dort und macht keine Kopie.")
                    } actions: {
                        WikiOrdnerKnopf()
                    }
                }
            case .laedt:
                ProgressView("Das Wiki wird gelesen …")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .fehlt:
                ContentUnavailableView {
                    Label("Der Wiki-Ordner ist nicht mehr da.", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(wiki.ordner?.path(percentEncoded: false) ?? "")
                } actions: {
                    WikiOrdnerKnopf()
                }
            case .nichtLesbar:
                ContentUnavailableView {
                    Label("Mothership kann den Wiki-Ordner nicht lesen.", systemImage: "lock")
                } description: {
                    Text("Prüf in den Informationen des Ordners im Finder, ob du ihn lesen darfst, oder wähle einen anderen.")
                } actions: {
                    WikiOrdnerKnopf()
                }
            case .keinWiki:
                ContentUnavailableView {
                    Label("In diesem Ordner ist kein Wiki", systemImage: "questionmark.folder")
                } description: {
                    Text("Ein Wiki hat einen Ordner „wiki“ und eine Datei „AGENTS.md“ oder „index.md“. Mothership hat nichts angelegt.")
                } actions: {
                    WikiOrdnerKnopf()
                }
            case .bereit:
                ListeUndInhalt {
                    WikiListe()
                    HStack(spacing: 0) { Divider() }
                    // S-078: der Graph statt der Seite (nicht während des Bearbeitens).
                    if wiki.graph.offen && !wiki.bearbeitet {
                        WikiGraphAnsicht()
                    } else if case .vorschlag = wiki.nebenansicht, !wiki.bearbeitet {
                        // S-088: ein Vorschlag statt der Seite.
                        WikiVorschlagAnsicht()
                    } else if wiki.nebenansicht == .pruefen, !wiki.bearbeitet {
                        // S-089: die Prüfung statt der Seite.
                        WikiPruefAnsicht()
                    } else {
                        WikiInhalt()
                    }
                }
            }
        }
        .toolbar {
            // S-067: Zurück und Vor wie im Finder.
            ToolbarItemGroup(placement: .navigation) {
                Button("Zurück", systemImage: "chevron.left") { wiki.zurueck() }
                    .disabled(!wiki.kannZurueck)
                    .help("Zurück (\(WikiVerlaufBefehl.zurueckText))")
                Button("Vor", systemImage: "chevron.right") { wiki.vor() }
                    .disabled(!wiki.kannVor)
                    .help("Vor (\(WikiVerlaufBefehl.vorText))")
            }
            // S-074: schnell öffnen.
            ToolbarItem {
                Button("Schnell öffnen …", systemImage: "doc.text.magnifyingglass") { wiki.schnellOeffnenOffen = true }
                    .disabled(wiki.zustand != .bereit || wiki.bearbeitet)
                    .help("Schnell öffnen (⇧⌘O)")
            }
            // S-078: Graph des Wikis.
            ToolbarItem {
                Toggle(isOn: Binding(get: { wiki.graph.offen }, set: { _ in wiki.graphUmschalten() })) {
                    Label("Graph", systemImage: "point.3.connected.trianglepath.dotted")
                }
                .disabled(!wiki.graph.offen && !wiki.darfGraph)
                .help(wiki.graph.offen ? String(localized: "Seite zeigen (⌥⌘G)") : String(localized: "Graph des Wikis zeigen (⌥⌘G)"))
            }
            // S-071: neue Seite.
            ToolbarItem {
                Button("Neue Wiki-Seite …", systemImage: "plus") { wiki.neueSeiteOeffnen() }
                    .disabled(wiki.zustand != .bereit || wiki.bearbeitet)
                    .help("Neue Wiki-Seite (⌘N)")
            }
            // S-073: Aktionen der Seite.
            ToolbarItem {
                Menu {
                    WikiSeitenAktionen()
                } label: {
                    Label("Aktionen für die Seite", systemImage: "ellipsis.circle")
                }
                .disabled(!wiki.darfPflegen)
                .help("Umbenennen, verschieben, zusammenführen, Versionen, in den Papierkorb legen")
            }
            // S-069: Bearbeiten und Fertig.
            ToolbarItem {
                Button(wiki.bearbeitet ? String(localized: "Fertig") : String(localized: "Bearbeiten"),
                       systemImage: wiki.bearbeitet ? "checkmark" : "pencil") { wiki.bearbeitenUmschalten() }
                    .disabled(!wiki.bearbeitet && !wiki.darfBearbeiten)
                    .help(wiki.imEingang ? String(localized: "Seiten im Eingang sind Quellen und bleiben unverändert.")
                          : (wiki.bearbeitet ? String(localized: "Fertig (⇧⌘E oder Escape)") : String(localized: "Seite bearbeiten (⇧⌘E)")))
            }
            ToolbarItem {
                Button(WikiOrdnerBefehl.titel, systemImage: "folder.badge.gearshape") { wiki.ordnerWaehlenDialog() }
                    .help(WikiOrdnerBefehl.titel + " (" + WikiOrdnerBefehl.kuerzelText + ")")
            }
        }
        // Die Seite Wiki verlassen: was im Editor steht, sichern. ⌘N gilt hier „Neue Wiki-Seite“ (S-071).
        .onAppear { MenuState.shared.aufWikiseite = true }
        .onDisappear {
            MenuState.shared.aufWikiseite = false
            wiki.bearbeitenBeenden()
        }
        .sheet(isPresented: Binding(get: { wiki.neueSeite != nil }, set: { if !$0 { wiki.neueSeite = nil } })) {
            WikiNeueSeiteBlatt()
        }
        // S-086: Artikel in den Eingang.
        .sheet(isPresented: Binding(get: { model.artikel.offen != nil }, set: { if !$0 { model.artikel.offen = nil } })) {
            ArtikelEingangBlatt()
        }
        // S-074: schnell öffnen.
        .sheet(isPresented: Binding(get: { wiki.schnellOeffnenOffen && wiki.zustand == .bereit && !wiki.bearbeitet },
                                    set: { wiki.schnellOeffnenOffen = $0 })) {
            WikiSchnellOeffnenBlatt()
        }
        // S-080: mit einer anderen Seite zusammenführen.
        .sheet(isPresented: Binding(get: { wiki.zusammenfuehrenOffen && wiki.darfPflegen }, set: { wiki.zusammenfuehrenOffen = $0 })) {
            WikiZusammenfuehrenBlatt()
        }
        // S-079: Versionen der Seite.
        .sheet(isPresented: Binding(get: { wiki.versionenOffen && wiki.darfVersionen }, set: { wiki.versionenOffen = $0 })) {
            WikiVersionenBlatt()
        }
        // S-073: umbenennen; vor dem Löschen fragen, wie viele Seiten darauf verweisen.
        .sheet(isPresented: Binding(get: { wiki.umbenennenOffen }, set: { wiki.umbenennenOffen = $0 })) {
            WikiUmbenennenBlatt()
        }
        .sheet(isPresented: Binding(get: { wiki.loeschenFrage }, set: { wiki.loeschenFrage = $0 })) {
            WikiLoeschenBlatt()
        }
        // S-071: warum ⌘Z eine neue Seite nicht zurücknahm, unten als kurzer Satz.
        .onChange(of: wiki.zuruecknehmenHinweis) { _, neu in
            guard let neu else { return }
            model.hinweis = neu
            wiki.zuruecknehmenHinweis = nil
        }
        // Zurück auf der Seite: was Claude Code oder Syncthing inzwischen geändert haben, zeigen.
        .task { await wiki.laden() }
        // Ein Ordner ohne Wiki, während schon ein Wiki da ist: das Wiki bleibt, ein Satz unten sagt warum.
        .onChange(of: wiki.fehlgriff) { _, neu in
            guard let neu, wiki.zustand == .bereit else { return }
            model.hinweis = String(localized: "In „\(neu.lastPathComponent)“ ist kein Wiki. Mothership zeigt weiter dein bisheriges.")
        }
    }
}

/// Der Hauptknopf der leeren Zustände: „Wiki-Ordner wählen …“.
struct WikiOrdnerKnopf: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button(WikiOrdnerBefehl.titel) { model.wiki.ordnerWaehlenDialog() }
            .buttonStyle(.borderedProminent)
    }
}

/// Die Liste links: ein Feld zum Filtern, darunter die Themen mit ihren Seiten.
struct WikiListe: View {
    @Environment(AppModel.self) private var model

    /// Feintuning 15: ein Abschnitt auf- oder zuklappen (beim Filtern bleibt alles offen).
    private func offen(_ abschnitt: String) -> Binding<Bool> {
        let wiki = model.wiki
        return Binding(get: { wiki.istOffen(abschnitt) }, set: { offen in
            if offen { wiki.zugeklappt.remove(abschnitt) } else { wiki.zugeklappt.insert(abschnitt) }
        })
    }
    /// S-077: die Seite wurde über ihr Lesezeichen gewählt: dann ist die Lesezeichen-Zeile markiert, nicht die im Thema.
    @State private var ueberLesezeichen: String?

    var body: some View {
        @Bindable var wiki = model.wiki
        VStack(spacing: 0) {
            TextField("Seiten filtern", text: $wiki.filter, prompt: Text("Seiten filtern"))
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, Space.md)
                .padding(.vertical, Space.sm)
            // S-076: die Liste zeigt nur Seiten mit einem Tag: das Tag oben, mit einem Knopf zum Aufheben.
            if let tag = wiki.tagFilter {
                VStack(spacing: 0) {
                    Divider()
                    HStack(spacing: Space.sm) {
                        Label(tag, systemImage: "tag").lineLimit(1)
                        Spacer()
                        Button("Alle Seiten zeigen", systemImage: "xmark.circle.fill") { wiki.tagFilter = nil }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                            .help("Alle Seiten zeigen")
                    }
                    .font(.callout)
                    .padding(.horizontal, Space.md)
                    .padding(.vertical, Space.xs)
                    Divider()
                }
                .background(.bar)
            }
            if wiki.gruppen.isEmpty && wiki.tags.isEmpty {
                ContentUnavailableView(wiki.filter.isEmpty && wiki.tagFilter == nil ? "Das Wiki hat noch keine Seiten" : "Keine Seite passt",
                                       systemImage: wiki.filter.isEmpty && wiki.tagFilter == nil ? "books.vertical" : "magnifyingglass")
                    .frame(maxHeight: .infinity)
            } else {
                // S-076: Tags sind Zeilen derselben Liste; wählt man eine (Klick, Pfeiltasten), filtert sie die Liste,
                // die gewählte Seite bleibt.
                List(selection: Binding(get: {
                    if let ansicht = wiki.nebenansicht { return WikiNebenZeile.auswahl(ansicht) }
                    if let pfad = ueberLesezeichen, pfad == wiki.gewaehlt, wiki.lesezeichen.contains(pfad) {
                        return WikiLesezeichenZeile.auswahl(pfad)
                    }
                    return wiki.gewaehlt
                }, set: { neu in
                    if let neu, let ansicht = WikiNebenZeile.ansicht(aus: neu) {
                        // S-088: ein Vorschlag (die Seite bleibt gewählt, rechts steht der Vorschlag).
                        if case .vorschlag(let id) = ansicht { wiki.vorschlagZeigen(id) } else { wiki.pruefenZeigen() }
                        return
                    }
                    if let neu, let tag = WikiTagZeile.tag(aus: neu) {
                        wiki.tagFilter = wiki.tagFilter?.lowercased() == tag.lowercased() ? nil : tag
                    } else if let neu, let pfad = WikiLesezeichenZeile.pfad(aus: neu) {
                        ueberLesezeichen = pfad
                        wiki.gewaehlt = pfad
                    } else {
                        ueberLesezeichen = nil
                        wiki.gewaehlt = neu
                    }
                    // S-078: eine Seite aus der Liste zeigt die Seite, auch wenn gerade der Graph offen ist.
                    if let neu, WikiTagZeile.tag(aus: neu) == nil, wiki.graph.offen { wiki.graphOeffnen(wiki.gewaehlt ?? neu) }
                })) {
                    // S-089: ganz oben „Wiki prüfen“ mit der Zahl der Funde der letzten Prüfung; nicht beim Filtern.
                    if wiki.filter.isEmpty, wiki.tagFilter == nil {
                        Section {
                            // Wie bei den Tags: die Kennung der Schleife ist der Wert in der Auswahl (sonst wählt die Liste nichts).
                            ForEach([WikiNebenZeile.auswahl(.pruefen)], id: \.self) { auswahl in
                                Label("Wiki prüfen", systemImage: "checklist")
                                    .badge(wiki.pruefung?.funde.count ?? 0)
                                    .help("Das Wiki nach festen Regeln prüfen, ohne KI (⇧⌘K)")
                                    .tag(auswahl as String?)
                            }
                        }
                    }
                    // S-088: ganz oben die Vorschläge, solange es welche gibt; nicht beim Filtern.
                    if wiki.filter.isEmpty, wiki.tagFilter == nil, !wiki.vorschlaege.isEmpty {
                        Section(isExpanded: offen("#vorschlaege")) {
                            ForEach(wiki.vorschlaege.map { (auswahl: WikiNebenZeile.auswahl(.vorschlag($0.id)), vorschlag: $0) },
                                    id: \.auswahl) { zeile in
                                let vorschlag = zeile.vorschlag
                                Label {
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(vorschlag.titel).lineLimit(1)
                                        Text(WikiVorschlagAnsicht.unterzeile(vorschlag))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                } icon: {
                                    Image(systemName: "sparkles.rectangle.stack")
                                }
                                .help(vorschlag.warum)
                                .tag(zeile.auswahl as String?)
                                .contextMenu {
                                    Button("Verwerfen") {
                                        wiki.vorschlagZeigen(vorschlag.id)
                                        wiki.vorschlagVerwerfen(undo: Hauptfenster.undo)
                                    }
                                }
                            }
                        } header: {
                            WikiThemaKopf(titel: String(localized: "Vorschläge"), anzahl: wiki.vorschlaege.count,
                                          beschreibung: wiki.vorschlaege.count == 1 ? String(localized: "Vorschläge, 1 offen")
                                            : String(localized: "Vorschläge, \(wiki.vorschlaege.count) offen"))
                        }
                    }
                    // S-085: ganz oben der Eingang mit den neuen Quellen; nicht beim Filtern.
                    if wiki.filter.isEmpty, wiki.tagFilter == nil, wiki.hatEingang {
                        Section(isExpanded: offen("#eingang")) {
                            ForEach(wiki.neueQuellen, id: \.self) { pfad in
                                WikiEingangZeile(pfad: pfad, titel: wiki.quellenTitel(pfad), stand: WikiEingangZeile.stand(pfad, wiki: wiki))
                                    .tag(pfad as String?)
                                    .contextMenu {
                                        // S-090: die KI einarbeiten lassen oder die Quelle liegen lassen.
                                        Button("Jetzt verarbeiten") { wiki.quelleVerarbeiten(pfad) }
                                            .disabled(wiki.eingangInArbeit != nil || wiki.hatVorschlag(pfad) || wiki.bearbeitet)
                                        if wiki.eingangLiegen.contains(pfad) {
                                            Button("Wieder verarbeiten") { wiki.eingangLiegenSetzen(pfad, false, undo: Hauptfenster.undo) }
                                        } else {
                                            Button("Nicht verarbeiten") { wiki.eingangLiegenSetzen(pfad, true, undo: Hauptfenster.undo) }
                                                .disabled(wiki.eingangInArbeit == pfad)
                                        }
                                        Divider()
                                        Button("Quellseite anlegen …") { wiki.gewaehlt = pfad; wiki.quellseiteAnlegen(pfad) }
                                            .disabled(wiki.bearbeitet)
                                        if !pfad.lowercased().hasSuffix(".md"), wiki.quelleDarfOeffnen(pfad) {
                                            Button("Öffnen") { wiki.quelleOeffnen(pfad) }
                                        }
                                        Button("Im Finder zeigen") { wiki.quelleImFinderZeigen(pfad) }
                                    }
                            }
                            if wiki.neueQuellen.isEmpty {
                                Text("Keine neuen Quellen")
                                    .foregroundStyle(.secondary)
                                    .selectionDisabled()
                            }
                        } header: {
                            WikiThemaKopf(titel: String(localized: "Eingang"), anzahl: wiki.neueQuellen.count,
                                          beschreibung: wiki.neueQuellen.count == 1 ? String(localized: "Eingang, 1 neue Quelle")
                                            : String(localized: "Eingang, \(wiki.neueQuellen.count) neue Quellen"))
                        }
                    }
                    // S-077: Lesezeichen oben, Reihenfolge per Ziehen; nicht beim Filtern (dann zählt nur, was passt).
                    if wiki.filter.isEmpty, wiki.tagFilter == nil, !wiki.sichtbareLesezeichen.isEmpty {
                        Section(isExpanded: offen("#lesezeichen")) {
                            ForEach(wiki.sichtbareLesezeichen.map { (auswahl: WikiLesezeichenZeile.auswahl($0.pfad), eintrag: $0) },
                                    id: \.auswahl) { zeile in
                                Label(zeile.eintrag.titel, systemImage: "bookmark")
                                    .lineLimit(1)
                                    .help(zeile.eintrag.titel)
                                    .tag(zeile.auswahl as String?)
                                    .contextMenu {
                                        Button("Lesezeichen entfernen") { wiki.lesezeichenUmschalten(zeile.eintrag.pfad) }
                                    }
                            }
                            .onMove { quelle, ziel in wiki.lesezeichenVerschieben(von: quelle, nach: ziel) }
                        } header: {
                            Text("Lesezeichen")
                        }
                    }
                    ForEach(wiki.gruppen) { gruppe in
                        Section(isExpanded: offen(gruppe.id)) {
                            ForEach(gruppe.eintraege) { eintrag in
                                Text(eintrag.titel)
                                    .lineLimit(1)
                                    .help(eintrag.titel)
                                    .tag(eintrag.pfad as String?)
                                    // S-073: Aktionen im Rechtsklick (wählt die Zeile zuerst).
                                    .contextMenu {
                                        if !wiki.bearbeitet {
                                        Button("Umbenennen …") { wiki.gewaehlt = eintrag.pfad; wiki.umbenennenOffen = true }
                                        Menu("Verschieben nach") {
                                            ForEach(wiki.wiki?.themen ?? [], id: \.self) { thema in
                                                Button(thema.titel) {
                                                    wiki.gewaehlt = eintrag.pfad
                                                    wiki.verschieben(nach: thema, undo: Hauptfenster.undo)
                                                }
                                            }
                                        }
                                        Button(wiki.lesezeichen.contains(eintrag.pfad) ? "Lesezeichen entfernen" : "Als Lesezeichen anheften") {
                                            wiki.lesezeichenUmschalten(eintrag.pfad)
                                        }
                                        Divider()
                                        Button("Mit Seite zusammenführen …") { wiki.gewaehlt = eintrag.pfad; wiki.zusammenfuehrenOffen = true }
                                        Button("In den Papierkorb legen …") { wiki.gewaehlt = eintrag.pfad; wiki.loeschenFrage = true }
                                        }
                                    }
                            }
                        } header: {
                            WikiThemaKopf(titel: gruppe.thema?.titel ?? String(localized: "Ohne Thema"), anzahl: gruppe.eintraege.count)
                        }
                    }
                    if wiki.gruppen.isEmpty {
                        ContentUnavailableView("Keine Seite passt", systemImage: "magnifyingglass")
                            .listRowSeparator(.hidden)
                            .selectionDisabled()
                    }
                    // S-076: unter den Themen die Tags aus den Kopfzeilen, wie die Tags im Finder; ein Klick filtert die Liste.
                    if !wiki.tags.isEmpty {
                        Section(isExpanded: offen("#tags")) {
                            // Die Kennung der Schleife ist zugleich der Wert in der Auswahl: „#tag:…“, nie ein Seitenpfad.
                            ForEach(wiki.tags.map { (auswahl: WikiTagZeile.auswahl($0.name), tag: $0) }, id: \.auswahl) { zeile in
                                WikiTagZeile(tag: zeile.tag, gewaehlt: wiki.tagFilter?.lowercased() == zeile.tag.id)
                                    .tag(zeile.auswahl as String?)
                            }
                        } header: {
                            Text("Tags")
                        }
                    }
                }
                // Feintuning 15: Abschnitte zum Auf- und Zuklappen, wie in der Seitenleiste des Finders.
                .listStyle(.sidebar)
                .clearRollgrund()
                // S-073: die Löschtaste in der Liste fragt, bevor die Seite in den Papierkorb geht.
                .onDeleteCommand {
                    // S-088: in den Vorschlägen verwirft die Löschtaste den gezeigten Vorschlag (⌘Z holt ihn zurück).
                    if wiki.gezeigterVorschlag != nil { wiki.vorschlagVerwerfen(undo: Hauptfenster.undo) }
                    else if wiki.darfPflegen { wiki.loeschenFrage = true }
                }
            }
        }
    }
}

/// S-088 und S-089: Vorschläge und Prüfung in der Liste haben eigene Auswahlwerte (Seiten haben Pfade, die nie so beginnen).
enum WikiNebenZeile {
    static func auswahl(_ ansicht: WikiNebenansicht) -> String {
        switch ansicht {
        case .vorschlag(let id): "#vorschlag:" + (id?.uuidString ?? "")
        case .pruefen: "#pruefen"
        }
    }
    static func ansicht(aus auswahl: String) -> WikiNebenansicht? {
        if auswahl == "#pruefen" { return .pruefen }
        guard auswahl.hasPrefix("#vorschlag:") else { return nil }
        return .vorschlag(UUID(uuidString: String(auswahl.dropFirst(11))))
    }
}

/// S-077: ein Lesezeichen in der Liste hat einen eigenen Auswahlwert (dieselbe Seite steht auch unter ihrem Thema).
enum WikiLesezeichenZeile {
    static func auswahl(_ pfad: String) -> String { "#lesezeichen:" + pfad }
    static func pfad(aus auswahl: String) -> String? {
        auswahl.hasPrefix("#lesezeichen:") ? String(auswahl.dropFirst(13)) : nil
    }
}

/// S-076: ein Tag in der Liste: Name und Zahl der Seiten; das gewählte Tag ist hervorgehoben.
struct WikiTagZeile: View {
    let tag: WikiTag
    let gewaehlt: Bool

    /// Der Wert einer Tag-Zeile in der Auswahl der Liste (Seiten haben Pfade, die nie so beginnen).
    static func auswahl(_ name: String) -> String { "#tag:" + name }
    static func tag(aus auswahl: String) -> String? {
        auswahl.hasPrefix("#tag:") ? String(auswahl.dropFirst(5)) : nil
    }

    var body: some View {
        HStack {
            Label(tag.name, systemImage: gewaehlt ? "tag.fill" : "tag")
                .lineLimit(1)
                .fontWeight(gewaehlt ? .semibold : .regular)
            Spacer()
            Text(tag.anzahl, format: .number).monospacedDigit().foregroundStyle(.secondary)
        }
        .help(gewaehlt ? String(localized: "Alle Seiten zeigen") : String(localized: "Seiten mit dem Tag „\(tag.name)“ zeigen"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tag.anzahl == 1 ? String(localized: "Tag \(tag.name), 1 Seite") : String(localized: "Tag \(tag.name), \(tag.anzahl) Seiten"))
        .accessibilityAddTraits(gewaehlt ? .isSelected : [])
    }
}

/// Kopf eines Themas: Titel und Zahl der Seiten; VoiceOver liest „Thema Systeme und Geräte, 24 Seiten“.
struct WikiThemaKopf: View {
    let titel: String
    let anzahl: Int
    /// Für VoiceOver, wenn es kein Thema ist (S-085: der Eingang).
    var beschreibung: String?

    var body: some View {
        HStack {
            Text(titel)
            Spacer()
            Text(anzahl, format: .number)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(beschreibung ?? (anzahl == 1 ? String(localized: "Thema \(titel), 1 Seite") : String(localized: "Thema \(titel), \(anzahl) Seiten")))
    }
}

/// S-085: eine neue Quelle im Eingang: Titel aus der Datei, darunter ihr Name; das Symbol nach der Art der Datei.
struct WikiEingangZeile: View {
    /// S-090: was mit der Quelle gerade ist.
    enum Stand: Equatable { case wartet, inArbeit, vorschlag, liegt, fehler(String) }

    let pfad: String
    let titel: String
    var stand: Stand = .wartet

    static func stand(_ pfad: String, wiki: WikiModell) -> Stand {
        if wiki.eingangInArbeit == pfad { return .inArbeit }
        if wiki.hatVorschlag(pfad) { return .vorschlag }
        if let fehler = wiki.eingangFehler[pfad] { return .fehler(fehler) }
        if wiki.eingangLiegen.contains(pfad) { return .liegt }
        return .wartet
    }

    var body: some View {
        let name = (pfad as NSString).lastPathComponent
        Label {
            VStack(alignment: .leading, spacing: 0) {
                Text(titel).lineLimit(1)
                switch stand {
                case .inArbeit:
                    Text("KI arbeitet sie ein …").font(.caption).foregroundStyle(.tint).lineLimit(1)
                case .vorschlag:
                    Text("Vorschlag wartet").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                case .liegt:
                    Text("Nicht verarbeiten").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                case .fehler:
                    Text("Ging nicht, mit Rechtsklick erneut").font(.caption).foregroundStyle(.orange).lineLimit(1)
                case .wartet:
                    if titel != (name as NSString).deletingPathExtension {
                        Text(name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        } icon: {
            // Die Denk-Animation an der Quelle, solange die KI an ihr arbeitet (S-090).
            if stand == .inArbeit {
                Image(systemName: "sparkles")
                    .foregroundStyle(.tint)
                    .symbolEffect(.variableColor.iterative.reversing, options: .repeating)
            } else {
                Image(systemName: Self.symbol(pfad))
            }
        }
        .help(Self.hilfe(pfad, stand))
    }

    static func hilfe(_ pfad: String, _ stand: Stand) -> String {
        switch stand {
        case .fehler(let satz): "\(pfad): \(satz)"
        case .vorschlag: String(localized: "\(pfad): ein Vorschlag wartet oben unter „Vorschläge“")
        default: pfad
        }
    }

    static func symbol(_ pfad: String) -> String {
        switch (pfad as NSString).pathExtension.lowercased() {
        case "md", "txt": "doc.text"
        case "pdf": "doc.richtext"
        case "png", "jpg", "jpeg", "heic", "gif", "webp": "photo"
        case "html", "htm", "webarchive": "globe"
        default: "doc"
        }
    }
}

/// S-066: Einstellungen > Wiki: der Ordner, ändern, im Finder zeigen.
struct WikiEinstellungen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let wiki = model.wiki
        Section {
            if let ordner = wiki.ordner {
                LabeledContent("Ordner") {
                    Text(ordner.path(percentEncoded: false))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(ordner.path(percentEncoded: false))
                }
                HStack {
                    Spacer()
                    Button("Im Finder zeigen") { wiki.imFinderZeigen() }
                    Button("Ändern …") { wiki.ordnerWaehlenDialog() }
                }
            } else {
                LabeledContent("Ordner") {
                    Text("Kein Wiki-Ordner gewählt").foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Button(WikiOrdnerBefehl.titel) { wiki.ordnerWaehlenDialog() }
                }
            }
            if let fehlgriff = wiki.fehlgriff {
                Text("In „\(fehlgriff.lastPathComponent)“ ist kein Wiki. Ein Wiki hat einen Ordner „wiki“ und eine Datei „AGENTS.md“ oder „index.md“.")
                    .font(.callout)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Wiki-Ordner")
        } footer: {
            Text("Mothership arbeitet direkt mit den Dateien im Wiki-Ordner und macht keine Kopie. Was unter „raw“ und „files“ liegt, ändert es nie.")
                .foregroundStyle(.secondary)
        }
        if wiki.ordner != nil {
            ArtikelAbschnitt()
            DateiSucheAbschnitt()
            SpotlightAbschnitt()
        }
    }
}

/// S-083: Einstellungen > Wiki: Wiki-Seiten in der Suche des Mac (Spotlight).
struct SpotlightAbschnitt: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var spotlight = model.wiki.spotlight
        Section {
            Toggle("Wiki-Seiten in Spotlight zeigen", isOn: $spotlight.an)
            if spotlight.an {
                LabeledContent("In Spotlight") {
                    Text(spotlight.anzahl == 1 ? String(localized: "1 Seite") : String(localized: "\(spotlight.anzahl) Seiten"))
                        .foregroundStyle(.secondary).monospacedDigit()
                }
            }
        } header: {
            Text("Suche des Mac")
        } footer: {
            Text("Titel, Text und Tags der Wiki-Seiten stehen in Spotlight; ein Treffer dort öffnet die Seite in Mothership. Alles bleibt auf diesem Mac. Dateien aus dem Wiki-Ordner trägt Mothership nicht ein, die findet Spotlight selbst. Ausschalten entfernt die Einträge.")
                .foregroundStyle(.secondary)
        }
    }
}

/// S-082: Einstellungen > Wiki: welche Dateien die Suche liest, ausgenommene Ordner, der Index.
struct DateiSucheAbschnitt: View {
    @Environment(AppModel.self) private var model
    static let groessen = [10, 50, 100, 500]

    var body: some View {
        @Bindable var dateien = model.wiki.dateien
        Section {
            Toggle("Textdateien (.txt, .md, .csv …)", isOn: art(.text, $dateien.einstellungen))
            Toggle("PDF-Dokumente", isOn: art(.pdf, $dateien.einstellungen))
            Toggle("Word-Dokumente (.docx, .rtf, .odt)", isOn: art(.word, $dateien.einstellungen))
            Picker("Größte Datei", selection: $dateien.einstellungen.groessteMB) {
                ForEach(Self.groessen, id: \.self) { mb in Text("\(mb) MB").tag(mb) }
            }
            .help("Größere Dateien findet die Suche nur mit ihrem Namen.")
            LabeledContent("Ausgenommene Ordner") {
                VStack(alignment: .trailing, spacing: Space.xs) {
                    if dateien.einstellungen.ausnahmen.isEmpty {
                        Text("Keine").foregroundStyle(.secondary)
                    }
                    ForEach(dateien.einstellungen.ausnahmen, id: \.self) { ordner in
                        HStack(spacing: Space.sm) {
                            Text(ordner).lineLimit(1).truncationMode(.middle).help(ordner)
                            Button("Ordner wieder durchsuchen", systemImage: "minus.circle") {
                                dateien.einstellungen.ausnahmen.removeAll { $0 == ordner }
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .help("„\(ordner)“ wieder durchsuchen")
                        }
                    }
                    Button("Ordner ausnehmen …") { ordnerAusnehmen() }
                }
            }
            LabeledContent("Index") {
                Text(zustand).foregroundStyle(.secondary).monospacedDigit()
            }
            HStack {
                Spacer()
                Button("Index neu aufbauen") { dateien.neuAufbauen() }
                    .disabled(dateien.stand == .aus)
                    .help("Alle Dateien noch einmal lesen")
            }
        } header: {
            Text("Dateien in der Suche")
        } footer: {
            Text("Die Suche findet auch Dateien im Wiki-Ordner außerhalb der Wiki-Seiten, mit ihrem Text. Der Ordner „files/privat“ bleibt immer draußen. Der Index liegt in Motherships eigenem Ordner, nie im Wiki.")
                .foregroundStyle(.secondary)
        }
    }

    private var zustand: String {
        switch model.wiki.dateien.stand {
        case .aus: String(localized: "Aus")
        case .baut(let fertig, let gesamt):
            gesamt == 0 ? String(localized: "Wird geprüft …") : String(localized: "Wird gebaut: \(fertig) von \(gesamt)")
        case .bereit:
            model.wiki.dateien.anzahl == 1 ? String(localized: "1 Datei") : String(localized: "\(model.wiki.dateien.anzahl) Dateien")
        }
    }

    private func art(_ art: Dateiart, _ einstellungen: Binding<Dateisucheinstellungen>) -> Binding<Bool> {
        Binding(get: { einstellungen.wrappedValue.arten.contains(art) }, set: { an in
            if an { einstellungen.wrappedValue.arten.insert(art) } else { einstellungen.wrappedValue.arten.remove(art) }
        })
    }

    /// Einen Ordner im Wiki-Ordner wählen; er wird relativ zum Wiki-Ordner gemerkt.
    private func ordnerAusnehmen() {
        guard let wiki = model.wiki.ordner, !Store.isOverridden else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = wiki
        panel.prompt = String(localized: "Ausnehmen")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let basis = wiki.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        let gewaehlt = url.resolvingSymlinksInPath().standardizedFileURL.path
        guard gewaehlt.hasPrefix(basis) else {
            model.hinweis = String(localized: "Nur Ordner im Wiki-Ordner lassen sich ausnehmen.")
            return
        }
        let relativ = String(gewaehlt.dropFirst(basis.count))
        if !model.wiki.dateien.einstellungen.ausnahmen.contains(relativ) {
            model.wiki.dateien.einstellungen.ausnahmen.append(relativ)
        }
    }
}
