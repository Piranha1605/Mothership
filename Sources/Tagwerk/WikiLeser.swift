import AppKit
import SwiftUI
import TagwerkKit

/// S-067: die gewählte Wiki-Seite schön gesetzt: Überschriften, Absätze mit Formatierung, Listen, Aufgaben, Zitate,
/// Tabellen, Code, Diagramme, Formeln (als Text), Trennlinien und Bilder. Wikilinks öffnen die Seite, tote sind rot
/// und gestrichelt unterstrichen, Links ins Internet öffnen im Browser des Mac.
struct WikiInhalt: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let wiki = model.wiki
        Group {
            if wiki.bearbeitet {
                // Der Editor steht, solange bearbeitet wird, auch wenn die Datei inzwischen weg ist.
                WikiEditor(wiki: wiki, neu: wiki.editorNeu, sprung: wiki.sprungZeile)
            } else if wiki.gewaehlteGeloescht {
                // S-070: von außen gelöscht oder umbenannt.
                ContentUnavailableView {
                    Label("Diese Seite wurde gelöscht.", systemImage: "trash")
                } actions: {
                    Button("Zurück") { wiki.vonGeloeschterSeiteZurueck() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let pfad = wiki.gewaehlt, let seite = wiki.gewaehlteSeite {
                if let text = seite.text {
                    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        // „Bearbeiten“ kommt mit S-069.
                        ContentUnavailableView("Diese Seite hat noch keinen Text", systemImage: "doc")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        WikiLeser(pfad: pfad, titel: seite.titel, bloecke: seite.bloecke)
                    }
                } else if wiki.imEingang, !pfad.lowercased().hasSuffix(".md") {
                    // S-085: eine Quelle, die kein Text ist (PDF, Bild, Webseite): im passenden Programm öffnen.
                    ContentUnavailableView {
                        Label((pfad as NSString).lastPathComponent, systemImage: WikiEingangZeile.symbol(pfad))
                    } description: {
                        if wiki.quelleDarfOeffnen(pfad) {
                            Text("Mothership zeigt hier nur Text. Öffne die Datei im passenden Programm.")
                        } else {
                            Text("Programme und Skripte öffnet Mothership nie.")
                        }
                    } actions: {
                        if wiki.quelleDarfOeffnen(pfad) {
                            Button("Öffnen") { wiki.quelleOeffnen(pfad) }
                        } else {
                            Button("Im Finder zeigen") { wiki.quelleImFinderZeigen(pfad) }
                        }
                        if wiki.gewaehlteIstNeueQuelle {
                            Button("Quellseite anlegen …") { wiki.quellseiteAnlegen() }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView {
                        Label("Diese Seite lässt sich nicht öffnen.", systemImage: "exclamationmark.triangle")
                    } actions: {
                        Button("Im Finder zeigen") { wiki.seiteImFinderZeigen() }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ContentUnavailableView("Wähle links eine Seite", systemImage: "doc.text")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // Unten: ein toter Link wurde angeklickt; „Gesichert“ nach dem Sichern.
        // S-075: darunter Wörter und Zeichen, beim Bearbeiten links „Gesichert“.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if let tot = wiki.toterLink {
                    ToterLinkLeiste(name: tot, anlegen: { wiki.neueSeiteAusLink(tot) }, schliessen: { wiki.toterLink = nil })
                }
                if wiki.bearbeitet || wiki.gewaehlteSeite?.text?.isEmpty == false {
                    WikiStatusLeiste(menge: wiki.textmenge, bearbeitet: wiki.bearbeitet, um: wiki.gesichertUm, fehler: wiki.schreibfehler)
                }
            }
        }
        // S-069: Seiten im Eingang sind Quellen; sie bleiben, wie sie sind. S-070: Konfliktfassungen von Syncthing.
        .safeAreaInset(edge: .top, spacing: 0) {
            if wiki.imEingang {
                HinweisLeiste(symbol: "tray", text: wiki.gewaehlt != nil && wiki.eingangInArbeit == wiki.gewaehlt
                              ? String(localized: "Die KI arbeitet diese Quelle ins Wiki ein; das Ergebnis kommt als Vorschlag.")
                              : String(localized: "Seiten im Eingang sind Quellen und bleiben unverändert.")) {
                    // S-085: eine neue Quelle übernehmen. S-090: oder von der KI einarbeiten lassen.
                    if wiki.gewaehlteIstNeueQuelle {
                        if let gewaehlt = wiki.gewaehlt, wiki.eingangInArbeit == gewaehlt {
                            ProgressView().controlSize(.small)
                            Button("Abbrechen") { wiki.verarbeitenAbbrechen() }
                        } else {
                            Button("Jetzt verarbeiten") { wiki.quelleVerarbeiten() }
                                .disabled(!wiki.darfVerarbeiten)
                                .help("Die KI arbeitet die Quelle ins Wiki ein; das Ergebnis kommt als Vorschlag")
                        }
                        Button("Quellseite anlegen …") { wiki.quellseiteAnlegen() }
                    }
                }
            } else if let fassung = wiki.konfliktfassungen.first {
                let anzahl = wiki.konfliktfassungen.count
                HinweisLeiste(symbol: "arrow.triangle.branch",
                              text: anzahl == 1
                                ? String(localized: "Syncthing hat eine zweite Fassung dieser Seite angelegt: \((fassung as NSString).lastPathComponent)")
                                : String(localized: "Syncthing hat \(anzahl) weitere Fassungen dieser Seite angelegt.")) {
                    Button("Im Finder zeigen") { wiki.dateiImFinderZeigen(fassung) }
                }
            }
        }
        // S-069: eine fremde Fassung, während geschrieben wird: fragen, nie still überschreiben.
        .sheet(isPresented: Binding(get: { wiki.konflikt != nil && wiki.bearbeitet }, set: { _ in })) {
            WikiKonfliktBlatt()
        }
    }
}

/// S-069: die Rückfrage, wenn die Seite woanders geändert oder gelöscht wurde, während im Editor geschrieben wird.
struct WikiKonfliktBlatt: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let wiki = model.wiki
        let geloescht = wiki.konflikt == .geloescht
        VStack(alignment: .leading, spacing: Space.lg) {
            Label(geloescht ? "Diese Seite wurde gelöscht oder umbenannt" : "Diese Seite wurde woanders geändert",
                  systemImage: "exclamationmark.triangle")
                .font(.headline)
            Text(geloescht
                 ? "Während du geschrieben hast, ist die Datei verschwunden. Legst du sie nicht wieder an, kommt dein Text als Kopie in den Papierkorb."
                 : "Claude Code, Syncthing oder neXt hat sie geändert, während du geschrieben hast. Die Fassung, die du nicht nimmst, kommt als Kopie in den Papierkorb.")
                .fixedSize(horizontal: false, vertical: true)
            if let fehler = wiki.schreibfehler {
                Text(fehler).font(.callout).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                if geloescht {
                    Button("Nicht wieder anlegen") { wiki.geloeschtLassen() }
                    Button("Wieder anlegen") { wiki.meineBehalten() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Andere Fassung übernehmen") { wiki.andereFassungUebernehmen() }
                    Button("Meine behalten") { wiki.meineBehalten() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(Space.xl)
        .frame(width: 440)
        .noInitialFocus()
        .fitsContent()
    }
}

/// S-069: unten im Editor: „Gesichert“ ein paar Sekunden nach dem Sichern, oder warum Sichern nicht ging.
struct GesichertZeile: View {
    let um: Date?
    let fehler: String?
    @State private var zeigen = false

    var body: some View {
        Group {
            if let fehler {
                Label(fehler, systemImage: "exclamationmark.triangle").foregroundStyle(.red).lineLimit(1)
            } else if zeigen, let um {
                Label("Gesichert", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                    .help(um.formatted(Date.FormatStyle(date: .omitted, time: .standard, locale: .tagwerk)))
            }
        }
        .task(id: um) {
            guard um != nil else { return }
            zeigen = true
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            zeigen = false
        }
    }
}

/// S-075: die schmale Zeile unter der Seite: in der Mitte Wörter und Zeichen, beim Bearbeiten links „Gesichert“ (S-069).
struct WikiStatusLeiste: View {
    let menge: Textmenge
    let bearbeitet: Bool
    let um: Date?
    let fehler: String?

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            // Drei Teile nebeneinander: links „Gesichert“ (oder ein Fehler), in der Mitte die Zahlen; nichts überdeckt etwas.
            HStack(spacing: Space.md) {
                HStack { if bearbeitet { GesichertZeile(um: um, fehler: fehler) } }
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(Self.text(menge))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
                Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
            }
                .font(.callout)
                .padding(.horizontal, Space.lg)
                .padding(.vertical, Space.xs)
        }
        .background(.bar)
    }

    static func text(_ menge: Textmenge) -> String {
        let woerter = menge.woerter == 1 ? String(localized: "1 Wort") : String(localized: "\(menge.woerter) Wörter")
        let zeichen = menge.zeichen == 1 ? String(localized: "1 Zeichen") : String(localized: "\(menge.zeichen) Zeichen")
        return "\(woerter) · \(zeichen)"
    }
}

/// Eine Hinweisleiste oben (etwa „Seiten im Eingang …“), wahlweise mit einem Knopf rechts.
struct HinweisLeiste<Knopf: View>: View {
    let symbol: String
    let text: String
    @ViewBuilder var knopf: () -> Knopf

    init(symbol: String, text: String, @ViewBuilder knopf: @escaping () -> Knopf = { EmptyView() }) {
        self.symbol = symbol
        self.text = text
        self.knopf = knopf
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.sm) {
                Image(systemName: symbol).foregroundStyle(.secondary).accessibilityHidden(true)
                Text(text)
                Spacer()
                knopf()
            }
            .font(.callout)
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.sm)
            Divider()
        }
        .background(.bar)
    }
}

/// Die Leiste nach einem Klick auf einen toten Link, mit „Seite anlegen …“ (S-071).
struct ToterLinkLeiste: View {
    let name: String
    let anlegen: () -> Void
    let schliessen: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: Space.md) {
                Image(systemName: "link.badge.plus")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text("Die Seite „\(name)“ gibt es noch nicht.")
                Spacer()
                Button("Seite anlegen …", action: anlegen)
                Button("Schließen", systemImage: "xmark", action: schliessen)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Schließen")
            }
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.sm)
        }
        .background(.bar)
    }
}

/// Die Blöcke einer Seite untereinander, mit Sprung zu einem Abschnitt.
struct WikiLeser: View {
    @Environment(AppModel.self) private var model
    let pfad: String
    let titel: String
    let bloecke: [MarkdownBlock]

    var body: some View {
        let wiki = model.wiki
        ScrollViewReader { leser in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.md) {
                    // Beginnt die Seite nicht mit einer Überschrift, steht ihr Titel oben.
                    if case .ueberschrift = bloecke.first {} else {
                        Text(titel).font(.title.bold()).padding(.bottom, Space.xs)
                    }
                    ForEach(Array(bloecke.enumerated()), id: \.offset) { nummer, block in
                        WikiBlock(block: block)
                            .id(nummer)
                    }
                }
                .padding(Space.xl)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
            .id(pfad)
            .onAppear { springen(leser) }
            .onChange(of: wiki.sprungziel) { springen(leser) }
            .onChange(of: wiki.sprungBlock, initial: true) {
                guard let block = wiki.sprungBlock else { return }
                wiki.sprungBlock = nil
                withAnimation { leser.scrollTo(block, anchor: .top) }
                // Eine eben geöffnete Seite ist beim ersten Mal noch nicht ausgelegt: kurz danach noch einmal.
                Task {
                    try? await Task.sleep(for: .milliseconds(150))
                    withAnimation { leser.scrollTo(block, anchor: .top) }
                }
            }
        }
        // Wikilinks öffnen die Seite im Wiki, Links ins Internet den Browser des Mac.
        .environment(\.openURL, OpenURLAction { url in
            if let link = Markdown.wikilink(aus: url) {
                wiki.linkOeffnen(link.ziel, abschnitt: link.abschnitt)
            } else if ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                Webseite.oeffnen(url)
            }
            return .handled
        })
    }

    private func springen(_ leser: ScrollViewProxy) {
        guard let ziel = model.wiki.sprungziel else { return }
        model.wiki.sprungziel = nil
        let gesucht = ziel.lowercased()
        if let nummer = bloecke.firstIndex(where: {
            if case .ueberschrift(_, let text) = $0 { return text.lowercased() == gesucht } else { return false }
        }) {
            withAnimation { leser.scrollTo(nummer, anchor: .top) }
        }
    }
}

/// Ein Block der Seite.
struct WikiBlock: View {
    @Environment(AppModel.self) private var model
    let block: MarkdownBlock

    var body: some View {
        switch block {
        case .ueberschrift(let ebene, let text):
            satz(text)
                .font(Self.schrift(ebene))
                .padding(.top, ebene <= 2 ? Space.sm : Space.xs)
                .accessibilityAddTraits(.isHeader)
        case .absatz(let text):
            satz(text)
        case .liste(let geordnet, let punkte):
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(Array(punkte.enumerated()), id: \.offset) { nummer, punkt in
                    HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                        zeichen(punkt, nummer: nummer, geordnet: geordnet, punkte: punkte)
                        satz(punkt.text)
                            .foregroundStyle(punkt.erledigt == true ? .secondary : .primary)
                    }
                    .padding(.leading, CGFloat(punkt.ebene) * Space.xl)
                }
            }
        case .zitat(let text):
            HStack(spacing: Space.md) {
                RoundedRectangle(cornerRadius: 2).fill(.tertiary).frame(width: 4)
                satz(text).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .tabelle(let kopf, let ausrichtung, let zeilen):
            WikiTabelle(kopf: kopf, ausrichtung: ausrichtung, zeilen: zeilen) { satz($0) }
        case .code(_, let text):
            codeKasten(text)
        case .diagramm(let text):
            if let diagramm = try? Mermaid.lesen(text) {
                ScrollView(.horizontal) { DiagrammBild(diagramm: diagramm).padding(Space.md) }
                    .accessibilityLabel(Text("Diagramm"))
            } else {
                // Sequenz, Kreis und anderes zeichnet Mothership (noch) nicht: der Text des Diagramms.
                codeKasten(text)
            }
        case .formel(let text):
            codeKasten(text)
                .help("Formeln zeigt Mothership vorerst als Text.")
        case .trennlinie:
            Divider().padding(.vertical, Space.xs)
        case .bild(let name):
            WikiBild(name: name)
        }
    }

    static func schrift(_ ebene: Int) -> Font {
        switch ebene {
        case 1: .title.bold()
        case 2: .title2.bold()
        case 3: .title3.bold()
        default: .headline
        }
    }

    @ViewBuilder
    private func zeichen(_ punkt: Listenpunkt, nummer: Int, geordnet: Bool, punkte: [Listenpunkt]) -> some View {
        if let erledigt = punkt.erledigt {
            Image(systemName: erledigt ? "checkmark.square" : "square")
                .foregroundStyle(.secondary)
                .accessibilityLabel(erledigt ? Text("erledigt") : Text("offen"))
        } else if geordnet {
            Text(verbatim: "\(Self.zahl(nummer, in: punkte)).").monospacedDigit().foregroundStyle(.secondary)
        } else {
            Text("•").foregroundStyle(.secondary)
        }
    }

    /// Die Zahl eines nummerierten Punkts wie in Markdown: ab der Zahl des ersten Punkts seiner Reihe, je Reihe neu
    /// (eine Reihe endet bei einem Punkt mit kleinerer Einrückung).
    static func zahl(_ nummer: Int, in punkte: [Listenpunkt]) -> Int {
        let ebene = punkte[nummer].ebene
        var anfang = nummer
        while anfang > 0, punkte[anfang - 1].ebene >= ebene { anfang -= 1 }
        let reihe = punkte[anfang...nummer].filter { $0.ebene == ebene }
        return (reihe.first?.nummer ?? 1) + reihe.count - 1
    }

    private func codeKasten(_ text: String) -> some View {
        ScrollView(.horizontal) {
            Text(text)
                .font(.system(.callout, design: .monospaced))
                .padding(Space.md)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quinary, in: RoundedRectangle(cornerRadius: 8))
    }

    /// Ein Satz mit Formatierung; Wikilinks lebendig (Akzentfarbe) oder tot (rot, gestrichelt unterstrichen).
    private func satz(_ text: String) -> Text {
        let wiki = model.wiki
        return Text(Self.gesetzt(text) { link in
            wiki.ziel(von: link).map { ziel in .lebt(titel: wiki.titel(von: ziel)) } ?? .tot
        })
    }

    /// Wohin ein Wikilink führt: zu einer Seite (mit ihrem Titel, wenn sie einen hat) oder nirgends.
    enum Linkziel { case lebt(titel: String?), tot }

    static func gesetzt(_ text: String, ziel: (String) -> Linkziel) -> AttributedString {
        let optionen = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace,
                                                               failurePolicy: .returnPartiallyParsedIfPossible)
        var gesetzt = (try? AttributedString(markdown: Markdown.imSatz(text), options: optionen)) ?? AttributedString(text)
        // Titel statt Dateiname: erst am Ende und von hinten einsetzen, damit die Stellen davor nicht verrutschen.
        var ersetzen: [(Range<AttributedString.Index>, AttributedString)] = []
        for lauf in gesetzt.runs {
            // `Code im Satz` in fester Schrift (SwiftUI setzt nur Fett, Kursiv und Durchgestrichen von selbst).
            if lauf.inlinePresentationIntent?.contains(.code) == true {
                gesetzt[lauf.range].font = .system(.body, design: .monospaced)
                gesetzt[lauf.range].backgroundColor = Color.secondary.opacity(0.12)
            }
            guard let url = lauf.link, let link = Markdown.wikilink(aus: url) else { continue }
            if case .lebt(let titel) = ziel(link.ziel) {
                gesetzt[lauf.range].foregroundColor = .accentColor
                // Ein Link ohne eigenen Text zeigt den Titel der Seite statt ihres Dateinamens (auch für VoiceOver).
                let sichtbar = String(gesetzt[lauf.range].characters)
                let mitAbschnitt = link.abschnitt.map { "\(link.ziel)#\($0)" }
                if let titel, sichtbar == link.ziel || sichtbar == mitAbschnitt {
                    var ersatz = AttributedString(link.abschnitt.map { "\(titel) › \($0)" } ?? titel)
                    ersatz.mergeAttributes(gesetzt[lauf.range].runs.first?.attributes ?? lauf.attributes)
                    ersetzen.append((lauf.range, ersatz))
                }
            } else {
                gesetzt[lauf.range].foregroundColor = .red
                gesetzt[lauf.range].underlineStyle = Text.LineStyle(pattern: .dash, color: .red)
            }
        }
        for (bereich, ersatz) in ersetzen.reversed() { gesetzt.replaceSubrange(bereich, with: ersatz) }
        return gesetzt
    }
}

/// Eine Tabelle mit Kopfzeile und Ausrichtung je Spalte.
struct WikiTabelle: View {
    let kopf: [String]
    let ausrichtung: [Ausrichtung]
    let zeilen: [[String]]
    let satz: (String) -> Text

    var body: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: Space.lg, verticalSpacing: Space.sm) {
                GridRow {
                    ForEach(Array(kopf.enumerated()), id: \.offset) { spalte, text in
                        satz(text).bold().gridColumnAlignment(Self.lage(ausrichtung, spalte))
                    }
                }
                Divider()
                ForEach(Array(zeilen.enumerated()), id: \.offset) { _, zeile in
                    GridRow {
                        ForEach(0..<max(kopf.count, zeile.count), id: \.self) { spalte in
                            satz(spalte < zeile.count ? zeile[spalte] : "")
                        }
                    }
                }
            }
            .padding(Space.md)
            .background(.quinary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    static func lage(_ ausrichtung: [Ausrichtung], _ spalte: Int) -> HorizontalAlignment {
        switch spalte < ausrichtung.count ? ausrichtung[spalte] : .links {
        case .links: .leading
        case .mitte: .center
        case .rechts: .trailing
        }
    }
}

/// Ein eingebettetes Bild aus dem Wiki (`![[name.png]]`, meist aus `raw/assets`); fehlt es, ein Platzhalter mit dem Namen.
struct WikiBild: View {
    @Environment(AppModel.self) private var model
    let name: String

    var body: some View {
        let wiki = model.wiki
        if let pfad = wiki.ziel(von: name), let bild = wiki.bild(pfad) {
            Image(nsImage: bild)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: min(bild.size.width, 680), alignment: .leading)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel(Text(name))
        } else {
            Label(name, systemImage: "photo")
                .foregroundStyle(.secondary)
                .padding(Space.md)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .help("Das Bild „\(name)“ fehlt im Wiki.")
        }
    }
}
