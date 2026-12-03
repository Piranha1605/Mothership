import SwiftUI
import TagwerkKit

/// S-074: „Schnell öffnen“: Namen tippen, passende Seiten erscheinen sofort; Pfeiltasten wählen, Return öffnet,
/// Escape schließt. Bei leerem Feld die zuletzt geöffneten Seiten.
struct WikiSchnellOeffnenBlatt: View {
    @Environment(AppModel.self) private var model
    @State private var eingabe = ""
    @State private var markiert: String?
    @FocusState private var fokus: Bool

    var body: some View {
        let wiki = model.wiki
        let treffer = wiki.schnellTreffer(eingabe)
        let auswahl = Self.auswahl(markiert, in: treffer)
        VStack(alignment: .leading, spacing: Space.sm) {
            TextField("Seite öffnen", text: $eingabe, prompt: Text("Titel einer Seite"))
                .textFieldStyle(.roundedBorder)
                .font(.title3)
                .focused($fokus)
                .onSubmit { oeffnen() }
                .onKeyPress(.downArrow) { weiter(1); return .handled }
                .onKeyPress(.upArrow) { weiter(-1); return .handled }
            Group {
                if treffer.isEmpty {
                    if eingabe.isEmpty {
                        ContentUnavailableView("Das Wiki hat noch keine Seiten", systemImage: "doc.text")
                    } else {
                        ContentUnavailableView.search(text: eingabe)
                    }
                } else {
                    List(treffer, selection: Binding(get: { auswahl }, set: { markiert = $0 })) { eintrag in
                        HStack {
                            Text(eintrag.titel).lineLimit(1)
                            Spacer()
                            Text(Self.thema(eintrag.pfad, wiki: wiki)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .tag(eintrag.pfad)
                    }
                    .listStyle(.plain)
                    .contextMenu(forSelectionType: String.self, menu: { _ in }) { pfade in
                        markiert = pfade.first
                        oeffnen()
                    }
                }
            }
            .frame(height: 264)
        }
        .padding(Space.lg)
        .frame(width: 480)
        // Feste Höhe, kein .fitsContent(): das misst die Liste darin (eine Scroll-Ansicht) und schnitt das Blatt
        // bei wenigen Treffern oben ab (Feintuning 16).
        // Escape schließt, wo auch immer der Fokus im Blatt steht.
        .onExitCommand { wiki.schnellOeffnenOffen = false }
        .onAppear { fokus = true }
    }

    // Die Handler rechnen die Treffer jedes Mal neu: zwischen zwei Tasten muss das Blatt nicht neu gezeichnet sein.
    /// Ändert sich die Liste (Eingabe, Wiki neu gelesen), bleibt eine Zeile markiert: die bisherige oder die erste.
    static func auswahl(_ markiert: String?, in treffer: [WikiEintrag]) -> String? {
        treffer.first { $0.pfad == markiert }?.pfad ?? treffer.first?.pfad
    }

    private func weiter(_ schritt: Int) {
        let treffer = model.wiki.schnellTreffer(eingabe)
        guard !treffer.isEmpty else { return }
        let jetzt = treffer.firstIndex { $0.pfad == Self.auswahl(markiert, in: treffer) } ?? 0
        markiert = treffer[min(max(jetzt + schritt, 0), treffer.count - 1)].pfad
    }

    private func oeffnen() {
        let treffer = model.wiki.schnellTreffer(eingabe)
        guard let pfad = Self.auswahl(markiert, in: treffer), let eintrag = treffer.first(where: { $0.pfad == pfad }) else { return }
        model.wiki.schnellOeffnen(eintrag)
    }

    static func thema(_ pfad: String, wiki: WikiModell) -> String {
        let teile = pfad.split(separator: "/")
        guard teile.count >= 3 else { return "" }
        return wiki.wiki?.themen.first { $0.ordner == teile[1] }?.titel ?? ""
    }
}
