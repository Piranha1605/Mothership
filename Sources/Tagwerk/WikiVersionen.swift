import SwiftUI
import TagwerkKit

/// S-079: das Fenster „Versionen“: links die aufgehobenen Versionen der Seite, rechts die gewählte neben der jetzigen,
/// Unterschiede markiert. „Diese Version wiederherstellen“ lässt sich mit ⌘Z zurücknehmen.
struct WikiVersionenBlatt: View {
    @Environment(AppModel.self) private var model
    /// Die Auswahl der Liste ist der Dateiname (die id der Zeilen; SwiftUI wählt über sie).
    @State private var auswahl: String?
    @State private var versionen: [Wikiversion] = []
    /// Der Vergleich der gewählten Version mit jetzt: einmal je Auswahl gerechnet, im Hintergrund.
    @State private var vergleich: [Zeilendiff.Zeile] = []
    @State private var gleichJetzt = true

    var body: some View {
        let wiki = model.wiki
        let gewaehlt = versionen.first { $0.id == auswahl }
        VStack(spacing: 0) {
            HStack {
                Text("Versionen von „\(wiki.gewaehlteSeite?.titel ?? "")“").font(.headline)
                Spacer()
            }
            .padding(Space.lg)
            Divider()
            if versionen.isEmpty {
                ContentUnavailableView {
                    Label("Noch keine Versionen", systemImage: "clock.arrow.circlepath")
                } description: {
                    Text("Mothership hebt eine Version auf, wenn du die Seite änderst, umbenennst oder löschst, und wenn sie sich von außen ändert. Versionen bleiben 30 Tage.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    List(versionen, selection: $auswahl) { version in
                        WikiVersionZeile(version: version)
                    }
                    .frame(width: 240)
                    Divider()
                    WikiVersionVergleich(zeilen: vergleich)
                }
            }
            Divider()
            HStack {
                Spacer()
                Button("Fertig") { wiki.versionenOffen = false }
                    .keyboardShortcut(.cancelAction)
                Button("Diese Version wiederherstellen") {
                    if let gewaehlt { wiki.versionWiederherstellen(gewaehlt, undo: Hauptfenster.undo) }
                }
                .buttonStyle(.borderedProminent)
                // Kein Return: Wiederherstellen ersetzt den Text der Seite (⌘Z nimmt es zurück).
                .disabled(gewaehlt == nil || gleichJetzt)
            }
            .padding(Space.lg)
        }
        .frame(width: versionen.isEmpty ? 480 : 880, height: versionen.isEmpty ? 320 : 560)
        .noInitialFocus()
        .onAppear {
            versionen = wiki.versionenDerSeite
            auswahl = versionen.first?.id
        }
        // Neu rechnen, wenn eine andere Version gewählt wird oder sich die Seite inzwischen geändert hat.
        .task(id: VergleichSchluessel(auswahl: auswahl, jetzt: wiki.gewaehlteSeite?.text?.hashValue ?? 0)) {
            versionen = wiki.versionenDerSeite
            let alt = gewaehlt.flatMap(wiki.versionText) ?? ""
            let jetzt = wiki.gewaehlteAufPlatte ?? ""
            gleichJetzt = gewaehlt == nil || alt == jetzt
            vergleich = await Task.detached { Zeilendiff.vergleichen(alt, jetzt) }.value
        }
    }
}

/// Eine Zeile der Liste: wann, und wer geändert hat.
struct WikiVersionZeile: View {
    let version: Wikiversion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(version.datum.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Locale.tagwerk)))
            Text(Self.anlass(version.anlass))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .combine)
    }

    static func anlass(_ anlass: Wikiversion.Anlass) -> String {
        switch anlass {
        case .tippen: String(localized: "Mothership, beim Sichern")
        case .umbenennen: String(localized: "Mothership, vor dem Umbenennen oder Verschieben")
        case .zusammenfuehren: String(localized: "Mothership, vor dem Zusammenführen")
        case .loeschen: String(localized: "Mothership, vor dem Löschen")
        case .andereFassung: String(localized: "Deine Fassung vor „Andere Fassung übernehmen“")
        case .vonAussen: String(localized: "Vor einer Änderung von außen")
        case .wiederherstellen: String(localized: "Mothership, vor dem Wiederherstellen")
        case .vorschlag: String(localized: "Mothership, vor dem Übernehmen eines Vorschlags")
        case .beheben: String(localized: "Mothership, vor dem Beheben eines Funds der Prüfung")
        }
    }
}

private struct VergleichSchluessel: Equatable {
    let auswahl: String?
    let jetzt: Int
}

/// Die Version neben der jetzigen Fassung, Zeile für Zeile: was nur in der Version steht rot mit −, was nur jetzt steht
/// grün mit + (nicht nur über die Farbe).
struct WikiVersionVergleich: View {
    let zeilen: [Zeilendiff.Zeile]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("Diese Version").frame(maxWidth: .infinity, alignment: .leading)
                Text("Jetzt").frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(zeilen.enumerated()), id: \.offset) { _, zeile in
                        HStack(alignment: .top, spacing: 0) {
                            spalte(zeile, links: true)
                            spalte(zeile, links: false)
                        }
                    }
                }
                .padding(.vertical, Space.sm)
            }
        }
        .font(.system(.callout, design: .monospaced))
    }

    @ViewBuilder
    private func spalte(_ zeile: Zeilendiff.Zeile, links: Bool) -> some View {
        let (text, farbe, art, zeichen): (String?, Color?, String, String) = switch zeile {
        case .gleich(let t): (t, nil, "", " ")
        case .weg(let t): links ? (t, Color.red, String(localized: "Nur in dieser Version"), "−") : (nil, nil, "", " ")
        case .neu(let t): links ? (nil, nil, "", " ") : (t, Color.green, String(localized: "Nur jetzt"), "+")
        }
        // Gleiche Zeilen liest VoiceOver nur einmal (links).
        let stumm = text == nil || (!links && art.isEmpty)
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            Text(zeichen).foregroundStyle(.secondary)
            Text(text.map { $0.isEmpty ? " " : $0 } ?? " ")
        }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.md)
            .background(farbe?.opacity(0.15) ?? .clear)
            .textSelection(.enabled)
            .accessibilityLabel(art.isEmpty ? Text(text ?? "") : Text("\(art): \(text ?? "")"))
            .accessibilityElement(children: .ignore)
            .accessibilityHidden(stumm)
    }
}
