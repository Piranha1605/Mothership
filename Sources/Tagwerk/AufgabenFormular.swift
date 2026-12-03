import SwiftUI
import TagwerkKit

/// Das Blatt „Neue Aufgabe“ / „Aufgabe“: Titel, Datum, Dringlichkeit, Liste.
/// Return sichert, Escape bricht ab; beim Bearbeiten auch „Aufgabe löschen“.
struct AufgabenFormular: View {
    @Environment(AppModel.self) private var model
    @FocusState private var titelFokus: Bool

    var body: some View {
        if let entwurf = model.aufgabenEntwurf {
            let aufgabe = Binding(get: { model.aufgabenEntwurf ?? entwurf }, set: { model.aufgabenEntwurf = $0 })
            let neu = model.aufgabenOriginal == nil
            Form {
                Section(neu ? "Neue Aufgabe" : "Aufgabe") {
                    TextField("Titel", text: aufgabe.titel)
                        .focused($titelFokus)
                        .accessibilityLabel(neu ? "Titel der neuen Aufgabe" : "Titel der Aufgabe")
                        .onChange(of: aufgabe.wrappedValue.titel) { model.aufgabenFehler = nil }
                    if model.aufgabenFehler == .titelFehlt {
                        Text("Gib der Aufgabe einen Titel.").font(.callout).foregroundStyle(.red)
                    }
                    Toggle("Mit Datum", isOn: Binding(
                        get: { aufgabe.wrappedValue.faellig != nil },
                        set: { an in aufgabe.wrappedValue.faellig = an ? model.kalender.startOfDay(for: .now) : nil }))
                    if aufgabe.wrappedValue.faellig != nil {
                        DatePicker("Datum", selection: Binding(
                            get: { aufgabe.wrappedValue.faellig ?? .now },
                            set: { aufgabe.wrappedValue.faellig = $0 }), displayedComponents: [.date])
                    }
                    Picker("Dringlichkeit", selection: aufgabe.dringlichkeit) {
                        ForEach(Dringlichkeit.allCases, id: \.self) { Text($0.wort.capitalized).tag($0) }
                    }
                    if model.erinnerungsListen.contains(where: { $0.id == aufgabe.wrappedValue.listeID }) {
                        Picker("Liste", selection: aufgabe.listeID) {
                            ForEach(model.erinnerungsListen) { Text($0.titel).tag($0.id) }
                        }
                    } else if !aufgabe.wrappedValue.liste.isEmpty {
                        // Eine Liste, in die Mothership nicht schreiben darf: nur zeigen.
                        LabeledContent("Liste", value: aufgabe.wrappedValue.liste)
                    }
                    if !neu {
                        Toggle("Erledigt", isOn: aufgabe.erledigt)
                    }
                }
            }
            .formStyle(.grouped)
            .fitsContent()
            .safeAreaInset(edge: .bottom) {
                HStack {
                    if !neu {
                        Button("Aufgabe löschen", role: .destructive) {
                            model.aufgabeLoeschen(entwurf.id, undo: Hauptfenster.undo)
                        }
                    }
                    Spacer()
                    Button("Abbrechen", role: .cancel) { model.aufgabeAbbrechen() }
                        .keyboardShortcut(.cancelAction)
                    Button(neu ? "Anlegen" : "Sichern") { model.aufgabeSichern(undo: Hauptfenster.undo) }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                }
                .padding([.horizontal, .bottom], Space.lg)
            }
            .frame(width: 420)
            .onAppear { titelFokus = neu }
        }
    }
}
