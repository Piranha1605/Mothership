import SwiftUI
import TagwerkKit

/// S-073: die Aktionen einer Wiki-Seite: Umbenennen …, Verschieben nach (Themen), In den Papierkorb legen …;
/// in der Werkzeugleiste, im Rechtsklick der Liste und im Menü Bearbeiten.
struct WikiSeitenAktionen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let wiki = model.wiki
        Button("Umbenennen …") { wiki.umbenennenOffen = true }
        Menu("Verschieben nach") {
            ForEach(wiki.wiki?.themen ?? [], id: \.self) { thema in
                Button(thema.titel) { wiki.verschieben(nach: thema, undo: Hauptfenster.undo) }
                    .disabled(wiki.gewaehlteSeite?.thema == thema)
            }
        }
        // S-080
        Button("Mit Seite zusammenführen …") { wiki.zusammenfuehrenOffen = true }
        // S-079
        Button("Versionen …") { wiki.versionenOffen = true }
            .disabled(!wiki.darfVersionen)
        // S-077
        Button(wiki.gewaehlteAngeheftet ? "Lesezeichen entfernen" : "Als Lesezeichen anheften") { wiki.lesezeichenUmschalten() }
        Divider()
        Button("In den Papierkorb legen …") { wiki.loeschenFrage = true }
    }
}

/// S-073: das Fenster „Seite umbenennen“: neuer Titel; Dateiname und Links ziehen mit.
struct WikiUmbenennenBlatt: View {
    @Environment(AppModel.self) private var model
    @State private var titel = ""
    @FocusState private var fokus: Bool

    var body: some View {
        let wiki = model.wiki
        let plan = wiki.umbenennenPlan(titel)
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("Seite umbenennen").font(.headline)
            TextField("Titel", text: $titel)
                .focused($fokus)
                .onSubmit { wiki.umbenennen(titel, undo: Hauptfenster.undo) }
            Group {
                switch plan {
                case .failure(.nameVergeben)?:
                    Text("Eine Seite mit diesem Namen gibt es schon.").foregroundStyle(.red)
                case .success(let p)?:
                    let links = p.schreiben.keys.filter { $0 != "index.md" && !p.umziehen.values.contains($0) }.count
                    if links > 0 {
                        Text(links == 1 ? String(localized: "Der Link in 1 Seite zieht mit.") : String(localized: "Die Links in \(links) Seiten ziehen mit."))
                            .foregroundStyle(.secondary)
                    }
                default:
                    EmptyView()
                }
            }
            .font(.callout)
            HStack {
                Spacer()
                Button("Abbrechen") { wiki.umbenennenOffen = false }
                    .keyboardShortcut(.cancelAction)
                Button("Umbenennen") { wiki.umbenennen(titel, undo: Hauptfenster.undo) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled({ if case .success? = plan { false } else { true } }())
            }
        }
        .padding(Space.xl)
        .frame(width: 420)
        .fitsContent()
        .onAppear {
            titel = wiki.gewaehlteSeite?.titel ?? ""
            fokus = true
        }
    }
}

/// S-073: die Rückfrage vor dem Löschen: nennt die Seiten, die darauf verweisen (ihre Links werden rot).
struct WikiLoeschenBlatt: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let wiki = model.wiki
        let anzahl = wiki.verweiseAufGewaehlte
        VStack(alignment: .leading, spacing: Space.lg) {
            Label(String(localized: "„\(wiki.gewaehlteSeite?.titel ?? "")“ in den Papierkorb legen?"), systemImage: "trash")
                .font(.headline)
            Text(anzahl == 0 ? String(localized: "Keine Seite verweist darauf.")
                 : anzahl == 1 ? String(localized: "1 Seite verweist darauf; ihr Link wird rot.")
                 : String(localized: "\(anzahl) Seiten verweisen darauf; ihre Links werden rot."))
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Abbrechen") { wiki.loeschenFrage = false }
                    .keyboardShortcut(.cancelAction)
                Button("In den Papierkorb legen", role: .destructive) { wiki.loeschen(undo: Hauptfenster.undo) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Space.xl)
        .frame(width: 420)
        .noInitialFocus()
        .fitsContent()
    }
}
