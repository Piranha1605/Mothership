import SwiftUI
import TagwerkKit

/// S-080: das Fenster „Mit Seite zusammenführen“: Zielseite suchen und wählen, Vorschau, was passiert, „Zusammenführen“.
struct WikiZusammenfuehrenBlatt: View {
    @Environment(AppModel.self) private var model
    @State private var eingabe = ""
    @State private var markiert: String?
    @FocusState private var fokus: Bool
    /// Die Vorschau zum markierten Ziel, einmal je Ziel gerechnet (nicht bei jeder Taste).
    @State private var vorschau: (ziel: String, seiten: Int, links: Int)?

    var body: some View {
        let wiki = model.wiki
        let ziele = wiki.zusammenfuehrenZiele(eingabe)
        let ziel = WikiSchnellOeffnenBlatt.auswahl(markiert, in: ziele)
        let titel = wiki.gewaehlteSeite?.titel ?? ""
        VStack(alignment: .leading, spacing: Space.md) {
            Text("„\(titel)“ mit einer anderen Seite zusammenführen").font(.headline)
            TextField("Zielseite", text: $eingabe, prompt: Text("Titel der Seite, die bleibt"))
                .textFieldStyle(.roundedBorder)
                .focused($fokus)
                .onSubmit { zusammenfuehren() }
                .onKeyPress(.downArrow) { weiter(1); return .handled }
                .onKeyPress(.upArrow) { weiter(-1); return .handled }
            Group {
                if ziele.isEmpty {
                    if eingabe.isEmpty {
                        ContentUnavailableView("Keine andere Seite im Wiki", systemImage: "doc.text")
                    } else {
                        ContentUnavailableView.search(text: eingabe)
                    }
                } else {
                    List(ziele, selection: Binding(get: { ziel }, set: { markiert = $0 })) { eintrag in
                        HStack {
                            Text(eintrag.titel).lineLimit(1)
                            Spacer()
                            Text(WikiSchnellOeffnenBlatt.thema(eintrag.pfad, wiki: wiki)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .listStyle(.bordered)
                }
            }
            .frame(height: 200)
            vorschauText(ziel: ziele.first { $0.pfad == ziel })
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Abbrechen") { wiki.zusammenfuehrenOffen = false }
                    .keyboardShortcut(.cancelAction)
                Button("Zusammenführen") { zusammenfuehren() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(ziel == nil || vorschau?.ziel != ziel)
            }
        }
        .task(id: ziel) {
            vorschau = ziel.flatMap { pfad in model.wiki.zusammenfuehrenVorschau(in: pfad).map { (pfad, $0.seiten, $0.links) } }
        }
        .padding(Space.lg)
        .frame(width: 480)
        // Feste Höhe, kein .fitsContent(): das misst die Liste darin, nicht das Blatt (Feintuning 16).
        .onAppear { fokus = true }
        .onExitCommand { model.wiki.zusammenfuehrenOffen = false }
    }

    @ViewBuilder
    private func vorschauText(ziel: WikiEintrag?) -> some View {
        let wiki = model.wiki
        if let ziel, let vorschau, vorschau.ziel == ziel.pfad {
            let titel = wiki.gewaehlteSeite?.titel ?? ""
            let seiten = vorschau.seiten
            let links = vorschau.links
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("„\(titel)“ kommt unter einer eigenen Überschrift ans Ende von „\(ziel.titel)“ und geht danach in den Papierkorb.")
                Text(links == 1 ? String(localized: "\(seiten) Seiten werden geändert, 1 Link zeigt danach auf „\(ziel.titel)“.")
                     : String(localized: "\(seiten) Seiten werden geändert, \(links) Links zeigen danach auf „\(ziel.titel)“."))
            }
        } else {
            Text("Wähle die Seite, die bleiben soll.")
        }
    }

    // Wie bei „Schnell öffnen“: die Treffer jedes Mal neu, nicht die beim Zeichnen gemerkten.
    private func weiter(_ schritt: Int) {
        let ziele = model.wiki.zusammenfuehrenZiele(eingabe)
        guard !ziele.isEmpty else { return }
        let jetzt = ziele.firstIndex { $0.pfad == WikiSchnellOeffnenBlatt.auswahl(markiert, in: ziele) } ?? 0
        markiert = ziele[min(max(jetzt + schritt, 0), ziele.count - 1)].pfad
    }

    private func zusammenfuehren() {
        let wiki = model.wiki
        guard let ziel = WikiSchnellOeffnenBlatt.auswahl(markiert, in: wiki.zusammenfuehrenZiele(eingabe)) else { return }
        wiki.zusammenfuehren(in: ziel, undo: Hauptfenster.undo)
    }
}
