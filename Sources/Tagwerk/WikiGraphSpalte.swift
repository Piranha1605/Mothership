import SwiftUI
import TagwerkKit

/// Feintuning 2, wie in neXt: die Schalter des Graphen. In der rechten Spalte untereinander, sonst in der Fußzeile nebeneinander.
/// Bekommt den Zustand direkt: im Menü gibt es kein Modell in der Umgebung.
struct WikiGraphSchalter: View {
    @Bindable var zustand: WikiGraphZustand

    var body: some View {
        Toggle("Nur Wiki", isOn: $zustand.einstellung.nurWiki)
            .help("Nur die Wiki-Seiten, den Eingang, Index und Log zeigen; sonst jede Markdown-Datei im Wiki-Ordner")
        Toggle("Anhänge", isOn: $zustand.einstellung.anhaenge)
            .help("Bilder und andere Dateien zeigen, auf die Seiten verlinken")
        Toggle("Seiten ohne Links", isOn: $zustand.einstellung.waisen)
            .help("Auch Seiten zeigen, die mit keiner anderen verbunden sind")
        Toggle("Links ohne Ziel", isOn: $zustand.einstellung.toteLinks)
            .help("Links zeigen, deren Seite es nicht gibt (rot umrandet)")
        Toggle("Namen", isOn: $zustand.einstellung.namen)
            .help("Die Namen der Seiten an die Punkte schreiben")
        Toggle("Brücken", isOn: $zustand.einstellung.bruecken)
            .help("Pfade in Backticks, die auf eine Datei oder einen Ordner im Graphen zeigen, gestrichelt verbinden")
    }
}

/// Unter dem Graphen: die Schalter und Farben, wenn die rechte Spalte nicht Info zeigt; immer die Zahl der Punkte und Linien.
struct WikiGraphFusszeile: View {
    @Environment(AppModel.self) private var model

    /// Feintuning 17: nichts wird abgekürzt. Passt nicht alles in eine Zeile, fällt zuerst die Farblegende weg,
    /// dann wandern die Schalter in ein Menü „Anzeigen“; die Zahl der Punkte steht immer ganz da.
    var body: some View {
        let zustand = model.wiki.graph
        let mitSchaltern = !(model.showsRightColumn && model.rechteSpalte == .info)
        Group {
            if mitSchaltern {
                ViewThatFits(in: .horizontal) {
                    zeile { WikiGraphSchalter(zustand: zustand) } legende: { legende(zustand) }
                    zeile { WikiGraphSchalter(zustand: zustand) } legende: { EmptyView() }
                    zeile { menue(zustand) } legende: { legende(zustand) }
                    zeile { menue(zustand) } legende: { EmptyView() }
                }
            } else {
                HStack { Spacer(minLength: 0); zahl(zustand) }
            }
        }
        .toggleStyle(.checkbox)
        .font(.callout)
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.sm)
    }

    private func zeile(@ViewBuilder schalter: () -> some View, @ViewBuilder legende: () -> some View) -> some View {
        HStack(spacing: Space.lg) {
            schalter()
            Spacer(minLength: Space.md)
            legende()
            zahl(model.wiki.graph)
        }
        .lineLimit(1)
    }

    private func legende(_ zustand: WikiGraphZustand) -> some View {
        ForEach(WikiGraphLegende.bereiche(zustand), id: \.self) { bereich in
            Label { Text(WikiGraphZustand.titel(bereich)) } icon: {
                Image(systemName: "circle.fill").foregroundStyle(WikiGraphZustand.farbe(bereich))
            }
            .font(.caption)
        }
    }

    private func menue(_ zustand: WikiGraphZustand) -> some View {
        Menu("Anzeigen") { WikiGraphSchalter(zustand: zustand) }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .fixedSize()
            .help("Was der Graph zeigt: Nur Wiki, Anhänge, Seiten ohne Links, Links ohne Ziel, Namen, Brücken")
    }

    private func zahl(_ zustand: WikiGraphZustand) -> some View {
        Text("\(zustand.graph.knoten.count) Punkte, \(zustand.graph.kanten.count) Linien")
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .fixedSize()
    }
}

enum WikiGraphLegende {
    /// Die Bereiche, die im Graphen vorkommen, in fester Reihenfolge.
    static func bereiche(_ zustand: WikiGraphZustand) -> [Wikigraph.Bereich] {
        let da = Set(zustand.graph.knoten.filter { $0.istSeite }.map(\.bereich))
        return Wikigraph.Bereich.allCases.filter { da.contains($0) }
    }
}

/// Feintuning 2, wie in neXt: die rechte Spalte, solange der Graph offen ist. Erklärung, Schalter, Farben, Inseln und
/// ausgeblendete Ordner.
struct WikiGraphSpalte: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let wiki = model.wiki
        let zustand = wiki.graph
        Form {
            Section {
                VStack(spacing: Space.xs) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("Graph").font(.title2.bold())
                    Text("Seiten und ihre Links").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
            Section {
                WikiGraphSchalter(zustand: model.wiki.graph)
            } header: {
                Text("Zeigen")
            } footer: {
                Text("„Nur Wiki“ zeigt die Wiki-Seiten, den Eingang, Index und Log. Der Ordner „files“ gehört nie dazu.")
            }
            Section {
                ForEach(Wikigraph.Bereich.allCases, id: \.self) { bereich in
                    Label { Text(WikiGraphZustand.titel(bereich)) } icon: {
                        Image(systemName: "circle.fill").foregroundStyle(WikiGraphZustand.farbe(bereich))
                    }
                }
                if zustand.einstellung.toteLinks {
                    Label { Text("Link ohne Ziel") } icon: { Image(systemName: "circle").foregroundStyle(.red) }
                }
            } header: {
                Text("Farben")
            } footer: {
                Text("Ziehen verschiebt, Zwei-Finger-Zoom vergrößert, ein Klick öffnet eine Seite. Gestrichelt: eine Brücke über einen Pfad in Backticks.")
            }
            WikiGraphInseln()
        }
        .formStyle(.grouped)
    }
}

/// Inseln: Teile, die über Links nicht mit dem Rest verbunden sind, je Ordner. Anbinden, lösen, ausblenden.
struct WikiGraphInseln: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let wiki = model.wiki
        let zustand = wiki.graph
        let inseln = zustand.inseln.filter { !$0.ordner.isEmpty }
        Section {
            if inseln.isEmpty {
                Text("Keine Inseln: alles hängt zusammen.").foregroundStyle(.secondary)
            }
            ForEach(inseln.prefix(30)) { insel in
                let angebunden = zustand.einstellung.angebunden.contains(insel.ordner)
                HStack {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text((insel.ordner as NSString).lastPathComponent).lineLimit(1)
                        Text(Self.zusatz(insel, angebunden: angebunden))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .help(insel.ordner)
                    Spacer()
                    Menu {
                        if angebunden {
                            Button("Anbindung lösen") { wiki.anbindungAendern(insel.ordner, an: false) }
                        } else {
                            Button("Ans Wiki anbinden") { wiki.anbindungAendern(insel.ordner, an: true) }
                                .disabled(!Wikieingang.anbindbar(insel.ordner))
                        }
                        Button("Im Graphen ausblenden") { zustand.einstellung.ausgeblendet.append(insel.ordner) }
                    } label: {
                        Image(systemName: angebunden ? "link.circle.fill" : "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(String(localized: "Aktionen für „\(insel.ordner)“"))
                }
            }
        } header: {
            Text("Inseln")
        } footer: {
            Text("Anbinden: Die Dateien des Ordners kommen in den Eingang. Die KI arbeitet sie als Vorschläge ins Wiki ein, ohne KI legst du Quellseiten von Hand an.")
        }
        if !zustand.einstellung.ausgeblendet.isEmpty {
            Section {
                ForEach(zustand.einstellung.ausgeblendet, id: \.self) { ordner in
                    HStack {
                        Text(ordner).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Einblenden") { zustand.einstellung.ausgeblendet.removeAll { $0 == ordner } }
                            .buttonStyle(.borderless)
                    }
                }
            } header: {
                Text("Ausgeblendet")
            }
        }
    }

    static func zusatz(_ insel: Wikigraph.Insel, angebunden: Bool) -> String {
        let anzahl = insel.pfade.count == 1 ? String(localized: "1 Datei") : String(localized: "\(insel.pfade.count) Dateien")
        if angebunden { return anzahl + " · " + String(localized: "angebunden") }
        if insel.ueberbrueckt { return anzahl + " · " + String(localized: "über eine Brücke verbunden") }
        return anzahl
    }
}
