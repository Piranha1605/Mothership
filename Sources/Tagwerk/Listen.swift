import SwiftUI
import TagwerkKit

/// Die Aufgaben-Seite: Gruppen Überfällig, Heute, Demnächst, Ohne Datum (und Erledigt), mit Kreis zum Abhaken.
struct AufgabenListe: View {
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        @Bindable var model = model
        let gruppen = model.aufgabenGruppen
        List(selection: $model.ausgewaehlteAufgabe) {
            ForEach(gruppen, id: \.0) { gruppe, aufgaben in
                Section(gruppe.titel) {
                    ForEach(aufgaben) { aufgabe in
                        AufgabenZeile(aufgabe: aufgabe, gruppe: gruppe,
                                      erledigt: model.istErledigt(aufgabe.id)) {
                            model.abhaken(aufgabe.id, undo: undoManager)
                        }
                        .tag(aufgabe.id)
                    }
                }
            }
        }
        // Rechtsklick: auf eine Aufgabe bearbeiten oder löschen, daneben „Neue Aufgabe“; Doppelklick bearbeitet.
        .contextMenu(forSelectionType: String.self) { ids in
            if let id = ids.first {
                Button("Aufgabe bearbeiten …") { model.aufgabeBearbeiten(id) }
                Button("Aufgabe löschen", role: .destructive) { model.aufgabeLoeschen(id, undo: undoManager) }
                Divider()
            }
            NeuBefehle()
        } primaryAction: { ids in
            if let id = ids.first { model.aufgabeBearbeiten(id) }
        }
        .onDeleteCommand { if let id = model.ausgewaehlteAufgabe { model.aufgabeLoeschen(id, undo: undoManager) } }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Neue Aufgabe", systemImage: "plus") { model.neueAufgabe() }
                    .help("Neue Aufgabe (⇧⌘N)")
            }
        }
        .onKeyPress(.space) {
            guard let id = model.ausgewaehlteAufgabe else { return .ignored }
            model.abhaken(id, undo: undoManager)
            return .handled
        }
        .overlay {
            if gruppen.isEmpty {
                ContentUnavailableView {
                    Label("Keine offenen Aufgaben", systemImage: "checkmark.circle")
                } description: {
                    Text("Alles erledigt. Neue Aufgaben aus deinen Erinnerungen erscheinen hier.")
                } actions: {
                    Button("Neue Aufgabe") { model.neueAufgabe() }
                }
            }
        }
    }
}

/// Eine Aufgabe: Kreis zum Abhaken, Titel, Datum, Dringlichkeit und Liste.
private struct AufgabenZeile: View {
    let aufgabe: Aufgabe
    let gruppe: AufgabenGruppe
    let erledigt: Bool
    let abhaken: () -> Void

    private var ueberfaellig: Bool { gruppe == .ueberfaellig }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
            Button(action: abhaken) {
                Image(systemName: erledigt ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(erledigt ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .help(erledigt ? String(localized: "Wieder öffnen (Leertaste)") : String(localized: "Erledigt (Leertaste)"))
            .accessibilityLabel(erledigt ? String(localized: "Wieder öffnen") : String(localized: "Erledigt"))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.xs) {
                    if aufgabe.dringlichkeit != .keine {
                        Text(aufgabe.dringlichkeit.zeichen)
                            .fontWeight(.semibold)
                            .foregroundStyle(.orange)
                            .help("Dringlichkeit: \(aufgabe.dringlichkeit.wort)")
                            .accessibilityHidden(true)
                    }
                    Text(aufgabe.titel)
                        .lineLimit(1)
                        .strikethrough(erledigt)
                        .foregroundStyle(erledigt ? .secondary : .primary)
                        .help(aufgabe.titel)
                }
                HStack(spacing: Space.xs) {
                    if ueberfaellig {
                        Text("Überfällig").foregroundStyle(.red).fontWeight(.medium)
                    }
                    if let faellig = aufgabe.faellig {
                        Text(faellig.formatted(Date.FormatStyle(date: .abbreviated, time: zeitZeigen(faellig) ? .shortened : .omitted, locale: .tagwerk)))
                            .foregroundStyle(ueberfaellig ? .red : .secondary)
                    }
                    if !aufgabe.liste.isEmpty {
                        Text(aufgabe.liste).foregroundStyle(.secondary)
                    }
                }
                .font(.callout)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(vorlesen)
        .accessibilityAction(named: erledigt ? String(localized: "Wieder öffnen") : String(localized: "Erledigt"), abhaken)
    }

    /// Uhrzeit nur, wenn die Erinnerung eine hat (nicht 0:00).
    private func zeitZeigen(_ datum: Date) -> Bool {
        let teile = Calendar.current.dateComponents([.hour, .minute], from: datum)
        return (teile.hour ?? 0) != 0 || (teile.minute ?? 0) != 0
    }

    /// „Angebot schicken, überfällig, hoch“
    private var vorlesen: String {
        var teile = [aufgabe.titel]
        if ueberfaellig { teile.append(String(localized: "überfällig")) }
        if let faellig = aufgabe.faellig, !ueberfaellig { teile.append(faellig.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: .tagwerk))) }
        if aufgabe.dringlichkeit != .keine { teile.append(aufgabe.dringlichkeit.wort) }
        if erledigt { teile.append(String(localized: "erledigt")) }
        return teile.joined(separator: ", ")
    }
}

extension AufgabenGruppe {
    var titel: String {
        switch self {
        case .ueberfaellig: String(localized: "Überfällig")
        case .heute: String(localized: "Heute")
        case .demnaechst: String(localized: "Demnächst")
        case .ohneDatum: String(localized: "Ohne Datum")
        case .erledigt: String(localized: "Erledigt")
        }
    }
}

extension Dringlichkeit {
    /// Ein bis drei Ausrufezeichen, wie in Apples Erinnerungen.
    var zeichen: String {
        switch self {
        case .keine: ""
        case .niedrig: "!"
        case .mittel: "!!"
        case .hoch: "!!!"
        }
    }
}
