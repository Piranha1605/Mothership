import SwiftUI
import TagwerkKit

/// S-088: ein Vorschlag rechts statt einer Seite: warum, jede Änderung mit markierten Unterschieden und einem Häkchen,
/// unten „Verwerfen“ und „Übernehmen“. Ohne Vorschlag sagt die Ansicht, woher Vorschläge kommen.
struct WikiVorschlagAnsicht: View {
    @Environment(AppModel.self) private var model
    /// Die Unterschiede je Datei, einmal je Vorschlag und Stand der Platte gerechnet.
    @State private var unterschiede: [String: [Zeilendiff.Ausschnitt]] = [:]

    var body: some View {
        let wiki = model.wiki
        if let vorschlag = wiki.gezeigterVorschlag {
            let konflikte = vorschlag.konflikte(jetzt: wiki.vorschlagJetzt)
            let schonDa = vorschlag.schonDa(jetzt: wiki.vorschlagJetzt)
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.lg) {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(vorschlag.titel).font(.title2.bold())
                            Text(vorschlag.warum).fixedSize(horizontal: false, vertical: true)
                            Text(Self.unterzeile(vorschlag))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            // S-091: was die KI beim Prüfen fand (auch Lücken, die nur eine neue Quelle füllt).
                            if !vorschlag.befunde.isEmpty {
                                Label {
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text("Die KI meldet:")
                                        ForEach(vorschlag.befunde, id: \.self) { Text("– \($0)") }
                                    }
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                                } icon: {
                                    Image(systemName: "sparkles")
                                }
                                .font(.callout)
                                .padding(.top, Space.xs)
                            }
                            // S-090: was die Prüfung nach dem Richten noch findet.
                            if !vorschlag.hinweise.isEmpty {
                                Label {
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text("Die Prüfung findet danach noch:")
                                        ForEach(vorschlag.hinweise, id: \.self) { Text("– \($0)") }
                                    }
                                    .fixedSize(horizontal: false, vertical: true)
                                } icon: {
                                    Image(systemName: "exclamationmark.triangle")
                                }
                                .font(.callout)
                                .foregroundStyle(.orange)
                                .padding(.top, Space.xs)
                            }
                        }
                        ForEach(vorschlag.aenderungen) { aenderung in
                            WikiAenderungKarte(aenderung: aenderung, ausschnitte: unterschiede[aenderung.pfad],
                                               gewaehlt: !wiki.vorschlagAbgewaehlt.contains(aenderung.pfad),
                                               konflikt: konflikte.contains(aenderung.pfad), schonDa: schonDa.contains(aenderung.pfad)) {
                                wiki.vorschlagAenderungUmschalten(aenderung.pfad)
                            }
                        }
                        if let log = vorschlag.log {
                            GroupBox {
                                Text(log)
                                    .font(.system(.callout, design: .monospaced))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(Space.xs)
                            } label: {
                                Label("Zeile im Log", systemImage: "list.bullet.rectangle")
                            }
                            .help("Kommt ans Ende von log.md, wenn du alle Änderungen übernimmst.")
                        }
                    }
                    .padding(Space.xl)
                    .frame(maxWidth: 760, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider()
                HStack(spacing: Space.md) {
                    Text(Self.auswahlSatz(vorschlag, abgewaehlt: wiki.vorschlagAbgewaehlt, konflikte: konflikte.union(schonDa)))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Verwerfen") { wiki.vorschlagVerwerfen(undo: Hauptfenster.undo) }
                        .help("Den Vorschlag verwerfen; am Wiki ändert sich nichts")
                    Button(wiki.vorschlagAbgewaehlt.isEmpty ? String(localized: "Alles übernehmen") : String(localized: "Auswahl übernehmen")) {
                        wiki.vorschlagUebernehmen(undo: Hauptfenster.undo)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!wiki.vorschlagUebernehmbar)
                    .help("Die gewählten Änderungen ins Wiki schreiben (⌘↩); ⌘Z nimmt sie zurück")
                }
                .padding(Space.lg)
            }
            .task(id: Schluessel(id: vorschlag.id, jetzt: wiki.vorschlagJetzt)) {
                let aenderungen = vorschlag.aenderungen
                unterschiede = await Task.detached {
                    Dictionary(uniqueKeysWithValues: aenderungen.map { a in
                        (a.pfad, Zeilendiff.ausschnitte(Zeilendiff.vergleichen(a.vorher ?? "", a.nachher), umfeld: 2))
                    })
                }.value
            }
            .onAppear { wiki.vorschlagJetztLesen() }
        } else {
            ContentUnavailableView {
                Label("Keine Vorschläge", systemImage: "tray")
            } description: {
                Text("Wenn die KI eine Quelle einarbeitet, eine Frage beantwortet oder das Wiki prüft, legt sie ihre Änderungen hier als Vorschlag ab. Du entscheidest, was ins Wiki kommt.")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private struct Schluessel: Equatable {
        let id: UUID
        let jetzt: [String: String]
    }

    static func unterzeile(_ vorschlag: Wikivorschlag) -> String {
        let datum = vorschlag.datum.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Locale.tagwerk))
        let zahl = vorschlag.aenderungen.count
        return zahl == 1 ? String(localized: "\(datum) · 1 Änderung") : String(localized: "\(datum) · \(zahl) Änderungen")
    }

    static func auswahlSatz(_ vorschlag: Wikivorschlag, abgewaehlt: Set<String>, konflikte: Set<String>) -> String {
        let alle = vorschlag.aenderungen.count
        let gewaehlt = vorschlag.aenderungen.filter { !abgewaehlt.contains($0.pfad) && !konflikte.contains($0.pfad) }.count
        return String(localized: "\(gewaehlt) von \(alle) Änderungen gewählt")
    }
}

/// Eine Änderung eines Vorschlags: Häkchen, Titel, Art, Pfad, Hinweis bei einem Konflikt und die Unterschiede.
struct WikiAenderungKarte: View {
    let aenderung: Wikivorschlag.Aenderung
    let ausschnitte: [Zeilendiff.Ausschnitt]?
    let gewaehlt: Bool
    let konflikt: Bool
    let schonDa: Bool
    let umschalten: () -> Void
    /// Mehr Zeilen zeigt die Karte nicht (eine ganze neue Seite wäre sonst sehr lang).
    static let hoechstens = 80

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: Space.sm) {
                if konflikt {
                    Label("Die Seite wurde seit dem Vorschlag geändert. Mothership überschreibt sie nicht.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.callout)
                } else if schonDa {
                    Label("Steht schon so im Wiki.", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                        .font(.callout)
                }
                if let ausschnitte {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(ausschnitte.prefix(Self.hoechstens).enumerated()), id: \.offset) { _, teil in
                            WikiDiffZeile(teil: teil)
                        }
                        if ausschnitte.count > Self.hoechstens {
                            Text("… \(ausschnitte.count - Self.hoechstens) weitere Zeilen")
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, Space.sm)
                        }
                    }
                    .font(.system(.callout, design: .monospaced))
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.xs)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Toggle(isOn: Binding(get: { gewaehlt && !konflikt && !schonDa }, set: { _ in umschalten() })) {
                    Text(Wikieingang.titel(pfad: aenderung.pfad, text: aenderung.nachher)).fontWeight(.semibold)
                }
                .toggleStyle(.checkbox)
                .disabled(konflikt || schonDa)
                Text(aenderung.istNeu ? String(localized: "Neu") : String(localized: "Geändert"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(aenderung.pfad)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }
}

/// Eine Zeile des Unterschieds: + grün, − rot (nicht nur über die Farbe), ausgelassene gleiche Zeilen als Zahl.
struct WikiDiffZeile: View {
    let teil: Zeilendiff.Ausschnitt

    var body: some View {
        switch teil {
        case .ausgelassen(let zahl):
            Text(zahl == 1 ? String(localized: "⋯ 1 gleiche Zeile") : String(localized: "⋯ \(zahl) gleiche Zeilen"))
                .foregroundStyle(.secondary)
                .padding(.horizontal, Space.sm)
        case .zeile(let zeile):
            let (text, zeichen, farbe, art): (String, String, Color?, String) = switch zeile {
            case .gleich(let t): (t, " ", nil, "")
            case .weg(let t): (t, "−", .red, String(localized: "Weg"))
            case .neu(let t): (t, "+", .green, String(localized: "Neu"))
            }
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text(zeichen).foregroundStyle(.secondary)
                Text(text.isEmpty ? " " : text)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.sm)
            .background(farbe?.opacity(0.15) ?? .clear)
            .textSelection(.enabled)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(art.isEmpty ? Text(text) : Text("\(art): \(text)"))
        }
    }
}
