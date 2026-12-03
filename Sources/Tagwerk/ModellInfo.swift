import KIFinderKit
import SwiftUI

/// Info in der rechten Spalte auf den Modelle-Seiten (S-044, KIFinders Inspektor): die Details des gewählten Modells,
/// darunter „Im Finder zeigen“ und „In den Papierkorb legen…“ (S-045).
struct ModellInfoAnsicht: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let modelle = model.modelle
        if let gewaehlt = modelle.selectedModel {
            ModellDetails(modell: gewaehlt, details: ModelDetails(model: gewaehlt, in: modelle.result))
        } else {
            ContentUnavailableView {
                Label("Kein Modell gewählt", systemImage: "info.circle")
            } description: {
                Text("Wähle ein Modell in der Liste, um seine Details zu sehen.")
            }
            .frame(maxHeight: .infinity)
        }
    }
}

/// Ein gruppiertes Formular; fehlende Werte heißen „unbekannt“ (Regel in `ModelDetails`).
private struct ModellDetails: View {
    @Environment(AppModel.self) private var model
    let modell: Model
    let details: ModelDetails

    var body: some View {
        let modelle = model.modelle
        Form {
            Section {
                ForEach(details.rows) { zeile in
                    if let ganz = zeile.fullText {
                        // Immer untereinander: ein Pfad passt nie neben seine Beschriftung.
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(ModellTexte.beschriftung(zeile))
                            Text(zeile.value)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .help(ganz)
                                .textSelection(.enabled)
                        }
                        .accessibilityElement(children: .combine)
                    } else {
                        LabeledContent(ModellTexte.beschriftung(zeile)) {
                            Text(ModellTexte.wert(zeile, modell: modell))
                                .foregroundStyle(zeile.isKnown ? .primary : .secondary)
                        }
                    }
                }
            } header: {
                Text(details.name)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .accessibilityLabel(Text("Name: \(details.name)"))
            } footer: {
                // Apple Intelligence: warum „In den Papierkorb legen…“ ausgegraut ist, lesbar ohne Tooltip.
                if let hinweis = ModellTexte.papierkorbHinweis(modell) {
                    Label(hinweis, systemImage: "lock")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                // Untereinander: nebeneinander passen beide nicht in die schmale rechte Spalte.
                VStack(alignment: .leading, spacing: Space.sm) {
                    // S-050: ein Text-Modell von Ollama oder LM Studio gleich im Chat ausprobieren.
                    if AppModel.ausprobierbar(modell) {
                        Button("Im Chat ausprobieren", systemImage: "bubble.left.and.text.bubble.right") { model.imChatAusprobieren() }
                            .disabled(model.probiertAus)
                            .help(String(localized: "Den Chat auf dieses Modell stellen; Mothership verbindet sich dafür mit \(ModellTexte.programm(modell.program)) (⌃⌥⌘K)"))
                    }
                    Button("Im Finder zeigen", systemImage: "folder") { modelle.showInFinder() }
                        .help("Die Modelldatei im Finder zeigen (⌥⌘F)")
                    Button("In den Papierkorb legen…", systemImage: "trash") { modelle.askToTrash() }
                        .disabled(modelle.trashRefusal() != nil)
                        .help(modelle.trashRefusal() ?? String(localized: "Das Modell nach einer Rückfrage in den Papierkorb legen (⌥⌘P)"))
                }
                .labelStyle(.titleAndIcon)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                ForEach(details.files) { datei in
                    LabeledContent {
                        HStack(spacing: Space.xs) {
                            if !datei.sharedWith.isEmpty {
                                Image(systemName: "link")
                                    .foregroundStyle(.secondary)
                                    .help(Text("Wird auch benutzt von: \(datei.sharedWith.joined(separator: ", "))"))
                                    .accessibilityLabel(Text("Wird auch benutzt von \(datei.sharedWith.joined(separator: ", "))"))
                            }
                            Text(datei.size)
                                .monospacedDigit()
                        }
                    } label: {
                        Text(datei.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(datei.path)
                    }
                }
            } header: {
                Text("Dateien")
            } footer: {
                if let geteilt = ModellTexte.geteilt(details.sharedWith.count) {
                    Label(geteilt, systemImage: "link")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .help(details.sharedWith.joined(separator: ", "))
                }
            }
        }
        .formStyle(.grouped)
    }
}
