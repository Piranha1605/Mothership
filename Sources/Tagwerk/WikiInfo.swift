import SwiftUI
import TagwerkKit

/// S-068: Info zur gewählten Wiki-Seite: Thema, Art, Daten, Tags, Quellen und die Backlinks; alles Klickbare öffnet.
struct WikiInfoAnsicht: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let wiki = model.wiki
        if let seite = wiki.gewaehlteSeite {
            Form {
                Section {
                    LabeledContent("Thema", value: seite.thema?.titel ?? String(localized: "Ohne Thema"))
                    if seite.text == nil {
                        Text("Diese Seite lässt sich nicht öffnen.").foregroundStyle(.secondary)
                    } else if let kopf = seite.kopf {
                        if let art = kopf.art { LabeledContent("Art", value: Self.name(art)) }
                        if let erstellt = kopf.erstellt { LabeledContent("Erstellt", value: Self.datum(erstellt)) }
                        if let geaendert = kopf.geaendert { LabeledContent("Geändert", value: Self.datum(geaendert)) }
                        // S-076: Tags klickbar: die Liste zeigt dann alle Seiten mit diesem Tag.
                        if !kopf.tags.isEmpty {
                            LabeledContent("Tags") {
                                // Viele Tags brechen um, statt abgeschnitten zu werden; doppelte stehen einmal.
                                Zeilenfluss(abstand: Space.sm) {
                                    ForEach(Array(NSOrderedSet(array: kopf.tags)) as? [String] ?? kopf.tags, id: \.self) { tag in
                                        Button(tag) { wiki.tagFilter = tag }
                                            .buttonStyle(.link)
                                            .help(String(localized: "Seiten mit dem Tag „\(tag)“ zeigen"))
                                    }
                                }
                            }
                        }
                    } else {
                        Text("Diese Seite hat keine Angaben").foregroundStyle(.secondary)
                    }
                } header: {
                    Text(seite.titel).accessibilityAddTraits(.isHeader)
                }
                // S-075: die Gliederung; ein Klick springt zur Überschrift (beim Lesen und beim Bearbeiten).
                if seite.text != nil {
                    Section {
                        let punkte = wiki.gliederung
                        if punkte.isEmpty {
                            Text("Diese Seite hat keine Überschriften").foregroundStyle(.secondary)
                        } else {
                            let oben = punkte.map(\.ebene).min() ?? 1
                            ForEach(punkte) { punkt in
                                Button { wiki.springen(zu: punkt) } label: {
                                    Text(punkt.text)
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .padding(.leading, CGFloat(punkt.ebene - oben) * Space.md)
                                .help(String(localized: "Zu „\(punkt.text)“ springen"))
                            }
                        }
                    } header: {
                        Text("Gliederung").accessibilityAddTraits(.isHeader)
                    }
                }
                if let quellen = seite.kopf?.quellen, !quellen.isEmpty {
                    Section {
                        ForEach(quellen, id: \.self) { eintrag in
                            WikiQuellenZeile(quelle: WikiQuelle.lesen(eintrag), roh: eintrag)
                        }
                    } header: {
                        Text("Quellen").accessibilityAddTraits(.isHeader)
                    }
                }
                Section {
                    if seite.backlinks.isEmpty {
                        Text("Noch keine Seite verweist hierher").foregroundStyle(.secondary)
                    } else {
                        ForEach(seite.backlinks) { eintrag in
                            Button(eintrag.titel) { wiki.gewaehlt = eintrag.pfad }
                                .buttonStyle(.link)
                                .help(eintrag.titel)
                                .accessibilityLabel(Text("Link zu \(eintrag.titel)"))
                        }
                    }
                } header: {
                    Text("Backlinks").accessibilityAddTraits(.isHeader)
                }
                // S-093: ähnliche Seiten, noch nicht verlinkt; „Verlinken“ setzt einen Link unter „Verwandt“.
                if seite.text != nil {
                    Section {
                        if wiki.aehnliche.isEmpty || wiki.aehnlichFuer != wiki.gewaehlt {
                            Text("Keine ähnlichen Seiten ohne Link").foregroundStyle(.secondary)
                        } else {
                            ForEach(wiki.aehnliche, id: \.self) { pfad in
                                let titel = wiki.alleEintraege[pfad]?.titel ?? Wikipruefung.stamm(pfad)
                                HStack {
                                    Button { wiki.gewaehlt = pfad } label: {
                                        Text(titel).multilineTextAlignment(.leading)
                                    }
                                        .buttonStyle(.link)
                                        .help(pfad)
                                    Spacer()
                                    Button("Verlinken") { wiki.aehnlicheVerlinken(pfad, undo: Hauptfenster.undo) }
                                        .controlSize(.small)
                                        .disabled(wiki.bearbeitet)
                                        .help(String(localized: "Einen Link auf „\(titel)“ unter „Verwandt“ setzen; ⌘Z nimmt ihn zurück"))
                                }
                            }
                        }
                    } header: {
                        Text("Ähnliche Seiten").accessibilityAddTraits(.isHeader)
                    }
                    .task(id: "\(wiki.gewaehlt ?? "")|\(wiki.aehnlichStand)") { await wiki.aehnlicheRechnen() }
                }
                // Feintuning 12: der Überblick eines Projekts: sein Ordner und Claude Code darin.
                if let ordner = wiki.projektOrdner {
                    Section {
                        LabeledContent("Ordner") { Text(ordner).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
                        Button("In Claude Code öffnen", systemImage: "terminal") { model.projektInClaudeCode() }
                            .help("Terminal im Ordner des Projekts öffnen und dort Claude Code starten")
                        Button("Ordner im Finder zeigen", systemImage: "folder") { wiki.dateiImFinderZeigen(ordner) }
                    } header: {
                        Text("Projekt").accessibilityAddTraits(.isHeader)
                    }
                }
                Section {
                    Button("Im Finder zeigen", systemImage: "folder") { wiki.imFinderZeigen() }
                }
            }
            .formStyle(.grouped)
        } else {
            ContentUnavailableView("Keine Seite gewählt", systemImage: "info.circle")
                .frame(maxHeight: .infinity)
        }
    }

    static func name(_ art: WikiArt) -> String {
        switch art {
        case .source: String(localized: "Quelle")
        case .entity: String(localized: "Entität")
        case .concept: String(localized: "Konzept")
        case .analysis: String(localized: "Analyse")
        }
    }

    /// „2026-11-20“ in der Schreibweise des Mac; was kein Datum ist, bleibt, wie es ist.
    private static let leser: DateFormatter = {
        let leser = DateFormatter()
        leser.locale = Locale(identifier: "en_US_POSIX")
        leser.dateFormat = "yyyy-MM-dd"
        return leser
    }()

    static func datum(_ text: String) -> String {
        guard let datum = leser.date(from: text) else { return text }
        return datum.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: .tagwerk))
    }
}

/// Eine Quelle: klickbar, wenn Mothership sie öffnen kann.
struct WikiQuellenZeile: View {
    @Environment(AppModel.self) private var model
    let quelle: WikiQuelle
    let roh: String

    var body: some View {
        switch quelle {
        case .text(let text):
            Text(text)
        case .wikilink(let ziel):
            let pfad = model.wiki.ziel(von: ziel)
            Button(pfad.flatMap { model.wiki.titel(von: $0) } ?? ziel) { model.wiki.quelleOeffnen(quelle) }
                .buttonStyle(.link)
                .foregroundStyle(pfad == nil ? AnyShapeStyle(.red) : AnyShapeStyle(.tint))
                .help(pfad == nil ? String(localized: "Diese Seite gibt es noch nicht") : roh)
        case .adresse(let url):
            Button(url.host() ?? url.absoluteString) { model.wiki.quelleOeffnen(quelle) }
                .buttonStyle(.link)
                .help(url.absoluteString)
        case .pfad(let pfad):
            let da = model.wiki.gibtEs(pfad)
            Button((pfad as NSString).lastPathComponent) { model.wiki.quelleOeffnen(quelle) }
                .buttonStyle(.link)
                .foregroundStyle(da ? AnyShapeStyle(.tint) : AnyShapeStyle(.red))
                .disabled(!da)
                .help(da ? pfad : String(localized: "Diese Datei gibt es im Wiki nicht: \(pfad)"))
        }
    }
}

/// Kinder nebeneinander, rechtsbündig, mit Umbruch in die nächste Zeile, wenn die Breite nicht reicht (S-076: Tags in Info).
struct Zeilenfluss: Layout {
    var abstand: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let zeilen = zeilen(subviews, breite: proposal.width ?? .infinity)
        let breite = zeilen.map { $0.breite }.max() ?? 0
        let hoehe = zeilen.reduce(0) { $0 + $1.hoehe } + abstand / 2 * CGFloat(max(zeilen.count - 1, 0))
        return CGSize(width: breite, height: hoehe)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for zeile in zeilen(subviews, breite: bounds.width) {
            var x = bounds.maxX - zeile.breite
            for index in zeile.indizes {
                let groesse = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(groesse))
                x += groesse.width + abstand
            }
            y += zeile.hoehe + abstand / 2
        }
    }

    private func zeilen(_ subviews: Subviews, breite: CGFloat) -> [(indizes: [Int], breite: CGFloat, hoehe: CGFloat)] {
        var ergebnis: [(indizes: [Int], breite: CGFloat, hoehe: CGFloat)] = []
        var jetzt: (indizes: [Int], breite: CGFloat, hoehe: CGFloat) = ([], 0, 0)
        for index in subviews.indices {
            let groesse = subviews[index].sizeThatFits(.unspecified)
            let neu = jetzt.indizes.isEmpty ? groesse.width : jetzt.breite + abstand + groesse.width
            if neu > breite, !jetzt.indizes.isEmpty {
                ergebnis.append(jetzt)
                jetzt = ([index], groesse.width, groesse.height)
            } else {
                jetzt = (jetzt.indizes + [index], neu, max(jetzt.hoehe, groesse.height))
            }
        }
        if !jetzt.indizes.isEmpty { ergebnis.append(jetzt) }
        return ergebnis
    }
}
