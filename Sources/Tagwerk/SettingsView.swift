import AppKit
import SwiftUI
import TagwerkKit

/// Das Einstellungsfenster (⌘,). Feintuning 6, wie in neXt und den Einstellungen von iOS: links die Bereiche mit farbigen
/// Kacheln, in Gruppen und durchsuchbar, oben die Karte von Mothership; rechts eine Kopfzeile und das Formular des Bereichs.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var suche = ""

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            EinstellungsLeiste(auswahl: Binding(get: { model.settingsTab }, set: { if let neu = $0 { model.settingsTab = neu } }),
                               suche: suche)
                // Ohne Mindestbreite macht SwiftUI die Leiste im Einstellungsfenster zu schmal (Namen abgeschnitten).
                .frame(minWidth: 220)
                .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 280)
                .toolbar(removing: .sidebarToggle)
                .searchable(text: $suche, placement: .sidebar, prompt: Text("Suchen"))
        } detail: {
            page(model.settingsTab)
                .navigationTitle(model.settingsTab.title)
        }
        .toolbar(removing: .sidebarToggle)
        // S-046: die Tabelle der Suchordner braucht rechts Platz für Programm, Pfad und Zustand nebeneinander.
        .frame(minWidth: 900, idealWidth: 960, minHeight: 560, idealHeight: 660)
        .noInitialFocus()
        .internetFrage(model.internet, in: .einstellungen)
        .onDisappear { model.internet.einstellungenGeschlossen() }
        // Escape schließt die Einstellungen wie ⌘W.
        .onExitCommand { NSApp.keyWindow?.performClose(nil) }
    }

    @ViewBuilder
    private func page(_ tab: SettingsTab) -> some View {
        Form {
            EinstellungsKopf(tab: tab)
            switch tab {
            case .general: GeneralSettings()
            case .darstellung: DarstellungEinstellungen()
            case .internet: InternetSettings()
            case .wetter: WetterSettings()
            case .ki: KISettings()
            case .mail: EmailSettings()
            case .wiki: WikiEinstellungen()
            case .claudeCode: ClaudeCodeSettings()
            case .modelle: ModelleEinstellungen()
            }
        }
        .formStyle(.grouped)
    }
}

/// Die Bereiche der Einstellungen. Der Bildermodus geht durch jeden Fall.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, darstellung, wetter, internet, ki, mail, wiki, claudeCode, modelle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: String(localized: "Allgemein")
        // Eigener Schlüssel: „Darstellung“ heißt als Menü „View“, in den Einstellungen „Appearance“.
        case .darstellung: String(localized: "einstellungen.tab.darstellung", defaultValue: "Darstellung")
        case .wetter: String(localized: "Wetter")
        case .internet: String(localized: "Internet")
        case .ki: String(localized: "KI")
        case .mail: String(localized: "E-Mail")
        case .wiki: String(localized: "Wiki")
        case .claudeCode: "Claude Code"
        case .modelle: String(localized: "Modelle")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .darstellung: "paintbrush.fill"
        case .wetter: "cloud.sun.fill"
        case .internet: "network"
        case .ki: "sparkles"
        case .mail: "envelope.fill"
        case .wiki: "books.vertical.fill"
        case .claudeCode: "terminal.fill"
        case .modelle: "square.stack.3d.up.fill"
        }
    }

    /// Kachelfarben wie in den Einstellungen von iOS.
    var farbe: Color {
        switch self {
        case .general: .gray
        case .darstellung: .blue
        case .wetter: .cyan
        case .internet: .blue
        case .ki: .indigo
        case .mail: .blue
        case .wiki: .brown
        case .claudeCode: .orange
        case .modelle: .teal
        }
    }

    /// Ein Satz unter dem Titel in der Kopfzeile.
    var beschreibung: String {
        switch self {
        case .general: String(localized: "Was Mothership beim Start zeigt und wie du von überall schnell etwas anlegst.")
        case .darstellung: String(localized: "Stil und Erscheinungsbild von Mothership, für alle Fenster.")
        case .wetter: String(localized: "Der Ort für das Wetter auf der Startseite.")
        case .internet: String(localized: "Wofür Mothership ins Internet darf. Ohne dein Ja geht nichts hinaus.")
        case .ki: String(localized: "Welche KI Mothership nutzt, auf dem Mac oder Claude über dein Abo, und was sie lesen darf.")
        case .mail: String(localized: "Deine Postfächer, ihre Passwörter im Schlüsselbund und wie Mothership mit Mails umgeht.")
        case .wiki: String(localized: "Der Ordner deines Wikis, die Suche in seinen Dateien und Spotlight.")
        case .claudeCode: String(localized: "Wie Claude Code auf diesem Mac mit Mothership spricht und was es darf.")
        case .modelle: String(localized: "Wo Mothership nach KI-Modellen sucht.")
        }
    }

    /// Suchbegriffe zusätzlich zu Titel und Beschreibung, durch Kommas getrennt.
    var begriffe: [String] {
        let liste = switch self {
        case .general: String(localized: "Start, Beim Öffnen, Anmelden, Schnell anlegen, Tastenkürzel, Umzug")
        case .darstellung: String(localized: "Stil, Standard, Flach, Hell, Dunkel, Erscheinungsbild, Transparenz, Theme")
        case .wetter: String(localized: "Ort, Stadt, Temperatur, Vorhersage")
        case .internet: String(localized: "Netz, Erlaubnis, Protokoll, Datenschutz")
        case .ki: String(localized: "Ollama, LM Studio, Apple Intelligence, Claude, Abo, Modell, Dateien, privat, Datenschutz")
        case .mail: String(localized: "Postfach, Gmail, IONOS, Passwort, App-Passwort, Schlüsselbund, Signatur, Server, IMAP, SMTP, Mitteilung")
        case .wiki: String(localized: "Ordner, Spotlight, Dateisuche, Artikel, Eingang, Lesezeichen, Browser")
        case .claudeCode: String(localized: "Connector, Schlüssel, MCP, Rechte, Terminal")
        case .modelle: String(localized: "Suchordner, Programme, Festplattenzugriff, Ordner")
        }
        return liste.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// Passt der Bereich zur Suche? Leere Suche passt immer; Groß- und Kleinschreibung und Akzente egal.
    func passt(_ suche: String) -> Bool {
        let s = suche.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return true }
        return ([title, beschreibung] + begriffe).contains { $0.range(of: s, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// Die Gruppen der Seitenleiste, wie in iOS durch Abstände getrennt.
    static let gruppen: [[SettingsTab]] = [[.general, .darstellung], [.mail, .wiki, .wetter, .internet], [.ki, .claudeCode, .modelle]]
}

/// Die Seitenleiste der Einstellungen: oben die Karte von Mothership, darunter die Gruppen.
struct EinstellungsLeiste: View {
    @Binding var auswahl: SettingsTab?
    let suche: String

    var body: some View {
        List(selection: $auswahl) {
            if suche.isEmpty {
                MothershipKarte()
            }
            ForEach(SettingsTab.gruppen.indices, id: \.self) { index in
                let treffer = SettingsTab.gruppen[index].filter { $0.passt(suche) }
                if !treffer.isEmpty {
                    Section {
                        ForEach(treffer) { tab in
                            Label { Text(tab.title) } icon: { Kachel(symbol: tab.symbol, farbe: tab.farbe) }
                                .tag(tab)
                        }
                    }
                }
            }
            if !SettingsTab.allCases.contains(where: { $0.passt(suche) }) {
                Text("Keine Treffer für „\(suche)“").foregroundStyle(.secondary)
            }
        }
        .spaltengrund()
    }
}

/// Oben in der Seitenleiste, wie das Konto in den Einstellungen von iOS: Mothership mit Symbol und Version.
struct MothershipKarte: View {
    var body: some View {
        HStack(spacing: Space.md) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 0) {
                Text("Mothership").font(.headline)
                Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .combine)
    }
}

/// Oben im Bereich: große Kachel, Titel und ein Satz, wie in den Einstellungen von iOS.
struct EinstellungsKopf: View {
    let tab: SettingsTab

    var body: some View {
        Section {
            VStack(spacing: Space.sm) {
                Kachel(symbol: tab.symbol, farbe: tab.farbe, groesse: 56)
                Text(tab.title).font(.title2.bold())
                Text(tab.beschreibung)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.sm)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Farbige Symbolkachel wie in den Einstellungen von iOS. Weißes Symbol auf der Farbe, wie Apple es zeichnet.
struct Kachel: View {
    let symbol: String
    let farbe: Color
    var groesse: CGFloat = 24

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: groesse * 0.55, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: groesse, height: groesse)
            .background(RoundedRectangle(cornerRadius: groesse * 0.25, style: .continuous).fill(farbe.gradient))
            .accessibilityHidden(true)
    }
}

struct GeneralSettings: View {
    @AppStorage(Preferences.Key.startPage.rawValue) private var startPage = SidebarItem.startseite.rawValue
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var schnell = model.schnell
        UmzugAbschnitt()
        Section("Start") {
            Picker("Beim Öffnen zeigen", selection: $startPage) {
                ForEach(SidebarItem.allCases) { page in
                    Text(page.title).tag(page.rawValue)
                }
            }
            Toggle("Beim Anmelden öffnen", isOn: $schnell.beimAnmelden)
            if let fehler = schnell.anmeldenFehler {
                Text(fehler).font(.callout).foregroundStyle(.red)
            }
        }
        // S-038
        Section {
            Toggle("Von überall schnell anlegen", isOn: $schnell.an)
            LabeledContent("Tastenkürzel") {
                HStack(spacing: Space.sm) {
                    Text(schnell.nimmtAuf ? String(localized: "Drück das neue Kürzel …") : schnell.kuerzel.anzeige)
                        .monospacedDigit()
                        .foregroundStyle(schnell.nimmtAuf ? .secondary : .primary)
                    if schnell.nimmtAuf {
                        Button("Abbrechen") { schnell.aufnahmeBeenden() }
                    } else {
                        Button("Ändern…") { schnell.aufnehmen() }
                        if schnell.kuerzel != .standard {
                            Button("Standard") { schnell.kuerzel = .standard }
                                .help("Zurück zu \(Tastenkuerzel.standard.anzeige)")
                        }
                    }
                }
            }
            .disabled(!schnell.an)
            if let fehler = schnell.kuerzelFehler, schnell.an {
                Text(fehler).font(.callout).foregroundStyle(.red)
            }
        } header: {
            Text("Schnell anlegen")
        } footer: {
            Text("Öffnet ein kleines Fenster für Termin oder Aufgabe, auch wenn ein anderes Programm vorne ist. Mothership bleibt dafür nach dem Schließen im Hintergrund offen.")
                .foregroundStyle(.secondary)
        }
        // Schließt jemand die Einstellungen während der Aufnahme, endet sie (sonst fingen sie weiter Tasten ab).
        .onDisappear { schnell.aufnahmeBeenden() }
    }
}

/// S-014: dieselben Schalter wie im Internet-Protokoll, damit sie auch über ⌘, erreichbar sind.
struct InternetSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            ZweckSchalter(pforte: model.internet.pforte)
        } header: {
            Text("Darf ins Internet")
        } footer: {
            Text("Was Mothership ins Internet schickt, zeigt das Internet-Protokoll (⇧⌘I). Kalender und Erinnerungen gleicht macOS selbst ab.")
                .foregroundStyle(.secondary)
        }
    }
}
