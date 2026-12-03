import SwiftUI
import TagwerkKit

/// Feintuning 12: das Fenster „Neues Projekt“: Name und Ziel. Zeigt vorab, wo Ordner und Seite entstehen.
struct ProjektBlatt: View {
    @Environment(AppModel.self) private var model
    @FocusState private var nameFokus: Bool
    /// Was zuletzt im Fenster stand: beim Schließen ändert sich der Inhalt nicht mehr (wie bei „Neue Wiki-Seite“).
    @State private var zuletzt = ProjektEntwurf()

    var body: some View {
        let entwurf = Binding(get: { model.projektEntwurf ?? zuletzt }, set: { if model.projektEntwurf != nil { model.projektEntwurf = $0 } })
        let plan = model.wiki.projektPlan(name: entwurf.wrappedValue.name, ziel: entwurf.wrappedValue.ziel)
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("Neues Projekt").font(.headline)
            Form {
                TextField("Name", text: entwurf.name, prompt: Text("Zum Beispiel Gartenhaus bauen"))
                    .focused($nameFokus)
                TextField("Ziel", text: entwurf.ziel, prompt: Text("Was am Ende erreicht ist"), axis: .vertical)
                    .lineLimit(1...3)
                if let plan {
                    if case .vergeben = plan.seite {
                        Text("Ein Projekt oder eine Seite mit diesem Namen gibt es schon.")
                            .font(.callout).foregroundStyle(.red)
                    } else {
                        LabeledContent("Ordner") { Text(plan.ordner).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
                        LabeledContent("Seite") {
                            Text("Wiki > Projekte").foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .formStyle(.columns)
            Text("Der Ordner liegt in deinem Wiki-Ordner, die Seite hält Ziel, nächste Schritte und Notizen. Claude Code kannst du danach im Ordner starten.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let fehler = model.wiki.schreibfehler {
                Text(fehler).font(.callout).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Abbrechen") { model.projektEntwurf = nil }
                    .keyboardShortcut(.cancelAction)
                Button("Anlegen") { model.projektAnlegen() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled({ if case .anlegen? = plan?.seite { false } else { true } }())
            }
        }
        .padding(Space.xl)
        .frame(width: 460)
        .fitsContent()
        .onAppear {
            zuletzt = model.projektEntwurf ?? ProjektEntwurf()
            model.wiki.schreibfehler = nil
            nameFokus = true
        }
        .onChange(of: model.projektEntwurf) { _, neu in if let neu { zuletzt = neu } }
    }
}

/// Feintuning 12: oben im Chat drei Felder zum schnellen Anlegen.
struct ChatAnlegenLeiste: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Space.sm) {
            feld("Neue Notiz", symbol: "note.text.badge.plus", hilfe: "Eine leere Notiz anlegen und öffnen (⌥⌘N)") { model.neueNotiz() }
            feld("Neue Aufgabe", symbol: "checklist", hilfe: "Eine Aufgabe in den Erinnerungen anlegen (⇧⌘N)") { model.neueAufgabe() }
            feld("Neues Projekt", symbol: "folder.badge.plus", hilfe: "Ein Projekt mit Ordner und Wiki-Seite anlegen (⌥⇧⌘N)") {
                model.neuesProjekt()
            }
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.sm)
    }

    private func feld(_ titel: LocalizedStringKey, symbol: String, hilfe: LocalizedStringKey, aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            VStack(spacing: Space.xs) {
                Image(systemName: symbol).font(.title3)
                Text(titel).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.xs)
        }
        .buttonStyle(.bordered)
        .help(hilfe)
    }
}

/// Feintuning 12: die Schnellauswahl des Chats bearbeiten: ändern, hinzufügen, löschen, umsortieren.
struct SchnellauswahlBlatt: View {
    @Environment(AppModel.self) private var model
    @State private var liste: [Eintrag] = []
    @State private var auswahl: Eintrag.ID?

    struct Eintrag: Identifiable, Equatable {
        let id = UUID()
        var text: String
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("Schnellauswahl bearbeiten").font(.headline)
            Text("Diese Fragen stehen im leeren Chat zum Anklicken. Ziehen ändert die Reihenfolge.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            List(selection: $auswahl) {
                ForEach($liste) { $eintrag in
                    TextField("Frage", text: $eintrag.text, prompt: Text("Eine Frage an die KI"))
                        .textFieldStyle(.plain)
                        .tag(eintrag.id)
                }
                .onMove { liste.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { liste.remove(atOffsets: $0) }
            }
            .listStyle(.bordered)
            .alternatingRowBackgrounds()
            .frame(height: 200)
            .onDeleteCommand { loeschen() }
            HStack(spacing: 0) {
                Button("Hinzufügen", systemImage: "plus") {
                    let neu = Eintrag(text: "")
                    liste.append(neu)
                    auswahl = neu.id
                }
                .help("Eine Frage hinzufügen")
                Button("Löschen", systemImage: "minus") { loeschen() }
                    .disabled(auswahl == nil)
                    .help("Die gewählte Frage löschen")
                Spacer()
                Button("Standard") { liste = ChatAnsicht.beispiele.map { Eintrag(text: $0) } }
                    .help("Die drei Fragen, mit denen Mothership kommt")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            HStack {
                Spacer()
                Button("Abbrechen") { model.schnellauswahlBearbeiten = false }
                    .keyboardShortcut(.cancelAction)
                Button("Sichern") {
                    model.schnellauswahl = Self.bereinigt(liste.map(\.text))
                    model.schnellauswahlBearbeiten = false
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Space.xl)
        .frame(width: 420)
        .fitsContent()
        .noInitialFocus()
        .onAppear { liste = model.schnellauswahl.map { Eintrag(text: $0) } }
    }

    private func loeschen() {
        guard let id = auswahl, let i = liste.firstIndex(where: { $0.id == id }) else { return }
        liste.remove(at: i)
        auswahl = liste.indices.contains(i) ? liste[i].id : liste.last?.id
    }

    /// Leere Zeilen fallen weg, doppelte auch; Leerzeichen am Rand ebenso.
    static func bereinigt(_ texte: [String]) -> [String] {
        var gesehen = Set<String>()
        return texte.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && gesehen.insert($0.lowercased()).inserted }
    }
}
