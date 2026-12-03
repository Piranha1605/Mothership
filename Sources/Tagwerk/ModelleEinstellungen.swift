import KIFinderKit
import SwiftUI

/// Einstellungen > Modelle (S-046, KIFinders Einstellungen > Ordner): jeder **Suchordner** mit Programm, Pfad und Zustand,
/// und ob er durchsucht wird. Eigene Ordner lassen sich hinzufügen und entfernen, der Ordner eines Programms verlegen
/// oder ausschalten. Jede Änderung wird gesichert und gleich durchsucht.
struct ModelleEinstellungen: View {
    @Environment(AppModel.self) private var model
    @State private var auswahl: SearchFolder.ID?

    var body: some View {
        let modelle = model.modelle
        let ordner = modelle.searchFolders
        let gewaehlt = ordner.first { $0.id == auswahl }
        Section {
            Table(ordner, selection: $auswahl) {
                TableColumn("Durchsuchen") { eintrag in
                    // Aus den Einstellungen gelesen, damit das Häkchen sofort folgt.
                    Toggle("Durchsuchen", isOn: Binding(
                        get: { !modelle.folderSettings.off.contains(eintrag.key) },
                        set: { modelle.setFolder(key: eintrag.key, on: $0) }
                    ))
                    .labelsHidden()
                    .accessibilityLabel(Text("\(eintrag.path(home: modelle.searchHome)) durchsuchen"))
                }
                .width(min: 80, ideal: 80, max: 88)
                TableColumn("Programm") { eintrag in
                    Text(ModellTexte.programm(eintrag.program))
                }
                .width(min: 88, ideal: 104, max: 128)
                TableColumn("Pfad") { eintrag in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(eintrag.path(home: modelle.searchHome))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if let herkunft = ModellTexte.herkunft(eintrag, heim: modelle.searchHome) {
                            Text(herkunft)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .help(eintrag.url.path)
                }
                .width(min: 200, ideal: 248)
                TableColumn("Status") { eintrag in
                    if eintrag.exists {
                        Text("Vorhanden")
                    } else {
                        Text("Nicht vorhanden")
                            .foregroundStyle(.secondary)
                            .help("Diesen Ordner gibt es auf diesem Mac nicht. Mothership durchsucht ihn, sobald es ihn gibt.")
                    }
                }
                .width(min: 96, ideal: 112, max: 128)
            }
            .contextMenu(forSelectionType: SearchFolder.ID.self) { ids in
                if let eintrag = ordner.first(where: { $0.id == ids.first }) { aktionen(fuer: eintrag) }
            }
            // Leertaste setzt oder nimmt das Häkchen der gewählten Zeile, Entf entfernt einen eigenen Ordner wie „−“.
            .onKeyPress(phases: .down) { druck in
                guard let gewaehlt, druck.modifiers.subtracting([.numericPad]).isEmpty else { return .ignored }
                if druck.characters == " " {
                    modelle.setFolder(key: gewaehlt.key, on: !gewaehlt.isOn)
                    return .handled
                }
                guard druck.characters == "\u{7f}" || druck.key == .deleteForward, gewaehlt.isAdded else { return .ignored }
                entfernen(gewaehlt)
                return .handled
            }
            // Die Standardordner und ein paar eigene ohne Rollen; mehr rollen.
            .frame(height: 392)
        } header: {
            Text("Suchordner")
        } footer: {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack(spacing: Space.sm) {
                    Button("Ordner hinzufügen…", systemImage: "plus") { Task { await hinzufuegen() } }
                        .labelStyle(.iconOnly)
                        // Ohne ⌘N: das ist im Menü „Neuer Termin“.
                        .help("Ordner hinzufügen…")
                    Button("Entfernen", systemImage: "minus") { if let gewaehlt { entfernen(gewaehlt) } }
                        .labelStyle(.iconOnly)
                        .disabled(gewaehlt?.isAdded != true)
                        .help("Den gewählten eigenen Ordner entfernen (Entf)")
                    Spacer()
                    if let gewaehlt, gewaehlt.isMoved {
                        Button("Standardordner verwenden") { modelle.resetFolder(key: gewaehlt.key) }
                    }
                    Button("Pfad ändern…") { if let gewaehlt { Task { await verlegen(gewaehlt) } } }
                        .disabled(gewaehlt == nil || gewaehlt?.isAdded == true)
                        .help("Einen anderen Ordner für dieses Programm wählen")
                }
                if let problem = modelle.folderProblem {
                    Text(problem)
                        .foregroundStyle(.red)
                } else {
                    Text("Mothership durchsucht jeden Ordner mit Häkchen bei jedem Start und mit „Modelle neu durchsuchen“ (⌥⇧⌘R).")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.callout)
        }
    }

    @ViewBuilder
    private func aktionen(fuer eintrag: SearchFolder) -> some View {
        if eintrag.isAdded {
            Button("Entfernen") { entfernen(eintrag) }
        } else {
            Button("Pfad ändern…") { Task { await verlegen(eintrag) } }
            if eintrag.isMoved {
                Button("Standardordner verwenden") { model.modelle.resetFolder(key: eintrag.key) }
            }
        }
    }

    private func hinzufuegen() async {
        guard let url = await SuchordnerWahl.waehlen(knopf: String(localized: "Hinzufügen"),
                                                    nachricht: String(localized: "Wähle einen Ordner, den Mothership nach Modellen durchsucht."))
        else { return }
        model.modelle.addFolder(url)
    }

    private func entfernen(_ eintrag: SearchFolder) {
        model.modelle.removeFolder(key: eintrag.key)
        if auswahl == eintrag.id { auswahl = nil }
    }

    private func verlegen(_ eintrag: SearchFolder) async {
        guard let url = await SuchordnerWahl.waehlen(knopf: String(localized: "Auswählen"),
                                                    nachricht: String(localized: "Wähle den Ordner, in dem \(eintrag.program.name) seine Modelle ablegt."))
        else { return }
        model.modelle.moveFolder(key: eintrag.key, to: url)
    }
}
