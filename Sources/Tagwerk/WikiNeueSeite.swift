import SwiftUI
import TagwerkKit

/// S-071: das Fenster „Neue Wiki-Seite“: Titel, Thema, Art, ein Satz für das Inhaltsverzeichnis. Return legt an,
/// Escape bricht ab. Neue Themen legt Mothership nicht an; sie kommen aus der Wiki-Anweisung.
struct WikiNeueSeiteBlatt: View {
    @Environment(AppModel.self) private var model
    @FocusState private var titelFokus: Bool
    /// Was zuletzt im Fenster stand: beim Schließen ändert sich der Inhalt nicht mehr (sonst ändert sich die Größe des
    /// Fensters, während es zugeht, und es bleibt stehen; S-085, mit der Zeile „Quelle“).
    @State private var zuletzt: WikiModell.NeueSeite?

    var body: some View {
        let wiki = model.wiki
        let neu = Binding(get: { wiki.neueSeite ?? zuletzt ?? .init() }, set: { if wiki.neueSeite != nil { wiki.neueSeite = $0 } })
        let stand = wiki.neueSeite ?? zuletzt
        let plan = wiki.neueSeitePlan
        VStack(alignment: .leading, spacing: Space.lg) {
            Text(stand?.quelle == nil ? "Neue Wiki-Seite" : "Quellseite anlegen").font(.headline)
            Form {
                TextField("Titel", text: neu.titel)
                    .focused($titelFokus)
                if case .vergeben(let da)? = plan {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("Eine Seite mit diesem Namen gibt es schon.").foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Seite öffnen") {
                            wiki.neueSeite = nil
                            wiki.gewaehlt = da
                        }
                        .buttonStyle(.link)
                    }
                    .font(.callout)
                }
                // Ein toter Link, dessen Name kein Dateiname sein kann, bleibt tot (Dateinamen sind klein und mit Bindestrichen).
                if let link = stand?.ausLink, stand?.name == nil {
                    Text("Der Link „\(link)“ findet die neue Seite nicht: Dateinamen im Wiki sind klein und mit Bindestrichen.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Picker("Thema", selection: neu.thema) {
                    ForEach(wiki.wiki?.themen ?? [], id: \.self) { Text($0.titel).tag($0 as WikiThema?) }
                }
                Picker("Art", selection: neu.art) {
                    ForEach([WikiArt.source, .entity, .concept, .analysis], id: \.self) { Text(WikiInfoAnsicht.name($0)).tag($0) }
                }
                TextField("Für das Inhaltsverzeichnis", text: neu.satz, prompt: Text("Ein Satz, worum es geht"))
                // S-085: welche Datei aus dem Eingang die Seite übernimmt (steht in der Kopfzeile und im Text).
                if let quelle = stand?.quelle {
                    LabeledContent("Quelle") {
                        Text(quelle).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                }
            }
            .formStyle(.columns)
            if let fehler = wiki.schreibfehler {
                Text(fehler).font(.callout).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Abbrechen") { wiki.neueSeite = nil }
                    .keyboardShortcut(.cancelAction)
                Button("Anlegen") { wiki.neueSeiteAnlegen(undo: Hauptfenster.undo) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled({ if case .anlegen? = plan { false } else { true } }())
            }
        }
        .padding(Space.xl)
        .frame(width: 460)
        .fitsContent()
        // Der Titel hat gleich den Fokus: sofort tippen.
        .onAppear {
            zuletzt = wiki.neueSeite
            titelFokus = true
        }
        .onChange(of: wiki.neueSeite) { _, neu in if let neu { zuletzt = neu } }
    }
}
