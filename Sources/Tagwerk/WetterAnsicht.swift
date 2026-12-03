import SwiftUI
import TagwerkKit

/// Das Wetter der Startseite: Ort, letztes bekanntes Wetter, Laden über die Internetpforte (S-015).
@Observable
final class WetterModell {
    enum Stand: Error, Equatable { case ruhe, laedt, keineVerbindung, nichtErlaubt, fehler }

    let pforte: Internetpforte
    private(set) var ort: Ort? = Preferences.json(.wetterOrt)
    /// Das zuletzt geholte Wetter; bleibt ohne Internet stehen.
    private(set) var wetter: Wetter? = Preferences.json(.wetterLetztes)
    /// Wie das letzte Holen des Wetters ausging; nur das Holen, nicht die Ortssuche, setzt ihn.
    private(set) var stand: Stand = .ruhe

    /// Beim Öffnen der Startseite neu holen, wenn das Wetter älter als 10 Minuten ist; sonst alle 30 Minuten.
    static let frischBeimOeffnen: TimeInterval = 10 * 60
    static let takt: Duration = .seconds(30 * 60)

    init(pforte: Internetpforte) {
        self.pforte = pforte
    }

    var veraltet: Bool { Wetterdienst.veraltet(wetter, jetzt: .now, nach: Self.frischBeimOeffnen) }

    /// Holt das Wetter für den gewählten Ort; ohne Ort passiert nichts.
    func aktualisieren() async {
        guard let ort, stand != .laedt else { return }
        stand = .laedt
        let ergebnis: Result<Wetter, Error>
        do {
            let daten = try await pforte.anfrage(Wetterdienst.vorhersage(ort), zweck: .wetter, was: ort.gesendet)
            ergebnis = .success(try Wetterdienst.wetter(aus: daten, abgerufen: .now))
        } catch {
            ergebnis = .failure(error)
        }
        // Hat die Person inzwischen einen anderen Ort gewählt, gilt diese Antwort nicht mehr.
        guard self.ort == ort else { return }
        switch ergebnis {
        case .success(let neu):
            wetter = neu
            Preferences.saveJSON(neu, for: .wetterLetztes)
            stand = .ruhe
        case .failure(let fehler):
            stand = Self.stand(nach: fehler)
        }
    }

    /// Sucht Orte per Namen; bei einem Fehler der Stand für die Einstellungen.
    func suchen(_ name: String) async -> Result<[Ort], Stand> {
        guard let url = Wetterdienst.suche(name) else { return .success([]) }
        do {
            let daten = try await pforte.anfrage(url, zweck: .wetter,
                                                 was: String(localized: "Suche nach „\(name.trimmingCharacters(in: .whitespaces))“"))
            return .success(try Wetterdienst.orte(aus: daten))
        } catch {
            return .failure(Self.stand(nach: error))
        }
    }

    /// Wählt einen Ort, vergisst das Wetter des alten und holt das neue.
    func waehlen(_ neu: Ort) async {
        ort = neu
        wetter = nil
        stand = .ruhe
        Preferences.saveJSON(neu, for: .wetterOrt)
        Preferences.entfernen(.wetterLetztes)
        await aktualisieren()
    }

    /// Nur für Bilder und Selbsttest: wie vor der ersten Wahl.
    func zuruecksetzen() {
        guard Store.isOverridden else { return }
        ort = nil
        wetter = nil
        stand = .ruhe
    }

    /// Ein Abbruch (Seite verlassen, anderer Ort) ist kein Fehler: der Stand bleibt ruhig.
    private static func stand(nach fehler: Error) -> Stand {
        switch fehler as? InternetFehler {
        case .nichtErlaubt: .nichtErlaubt
        case .keineVerbindung: .keineVerbindung
        case .abgebrochen: .ruhe
        default: fehler is CancellationError ? .ruhe : .fehler
        }
    }
}

extension Wetterlage {
    /// Die Wolke grau (hell und dunkel lesbar), Sonne, Regen und Blitz farbig.
    var wolke: Color { self == .klar ? .yellow : .secondary }

    var akzent: Color {
        switch self {
        case .klar, .heiter, .gewitter: .yellow
        case .niesel, .regen, .schauer: .blue
        case .schnee: .cyan
        case .bewoelkt, .nebel, .unbekannt: .secondary
        }
    }
}

/// Das Widget „Wetter“.
struct WetterWidget: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    let wetterModell: WetterModell

    var body: some View {
        inhalt
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // Holt beim Öffnen, wenn das Wetter alt ist, und dann alle 30 Minuten, solange die Startseite zu sehen ist.
            .task(id: wetterModell.ort) {
                if wetterModell.veraltet { await wetterModell.aktualisieren() }
                while !Task.isCancelled {
                    try? await Task.sleep(for: WetterModell.takt)
                    if Task.isCancelled { break }
                    await wetterModell.aktualisieren()
                }
            }
    }

    @ViewBuilder
    private var inhalt: some View {
        if wetterModell.ort == nil {
            ContentUnavailableView {
                Label("Kein Ort gewählt", systemImage: "location")
            } actions: {
                Button("Ort wählen…", action: ortWaehlen)
            }
        } else if let wetter = wetterModell.wetter, let ort = wetterModell.ort {
            anzeige(wetter, ort)
        } else {
            switch wetterModell.stand {
            case .nichtErlaubt:
                ContentUnavailableView {
                    Label("Wetter ist ausgeschaltet", systemImage: "network.slash")
                } actions: {
                    Button("Erlauben…", action: erlauben)
                }
            case .keineVerbindung, .fehler:
                ContentUnavailableView {
                    Label(wetterModell.stand == .fehler ? String(localized: "Wetter gerade nicht abrufbar") : String(localized: "Keine Verbindung"), systemImage: "wifi.slash")
                } actions: {
                    Button("Erneut versuchen") { Task { await wetterModell.aktualisieren() } }
                }
            case .ruhe, .laedt:
                ContentUnavailableView("Wetter wird geladen…", systemImage: "cloud")
            }
        }
    }

    private func anzeige(_ wetter: Wetter, _ ort: Ort) -> some View {
        let stand: String = switch wetterModell.stand {
        case .keineVerbindung: String(localized: "Stand \(wetter.abgerufen.uhrzeit), keine Verbindung")
        case .nichtErlaubt: String(localized: "Stand \(wetter.abgerufen.uhrzeit), Wetter ist ausgeschaltet")
        default: String(localized: "Stand \(wetter.abgerufen.uhrzeit) · Wetterdaten: Open-Meteo")
        }
        return VStack(alignment: .leading, spacing: Space.sm) {
            Text(ort.name).font(.callout).foregroundStyle(.secondary).lineLimit(1).help(ort.beschreibung)
            HStack(alignment: .center, spacing: Space.md) {
                Image(systemName: wetter.lage.symbol)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(wetter.lage.wolke, wetter.lage.akzent)
                    .font(.largeTitle)
                    .imageScale(.large)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(Wetterdienst.grad(wetter.temperatur)).font(.largeTitle.weight(.light)).monospacedDigit()
                    Text(wetter.lage.wort).font(.callout)
                }
            }
            HStack(spacing: Space.md) {
                Text("Höchst \(Wetterdienst.grad(wetter.hoechst))")
                Text("Tiefst \(Wetterdienst.grad(wetter.tiefst))")
            }
            .font(.callout)
            .monospacedDigit()
            Spacer(minLength: 0)
            HStack(spacing: Space.sm) {
                Text(stand).font(.caption).foregroundStyle(.secondary)
                if wetterModell.stand == .nichtErlaubt {
                    Button("Erlauben…", action: erlauben).buttonStyle(.link).font(.caption)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Wetterdienst.vorlesen(wetter, in: ort) + ". " + stand)
    }

    private func ortWaehlen() {
        model.settingsTab = .wetter
        openSettings()
    }

    private func erlauben() { model.internet.protokollOffen = true }
}

/// Einstellungen > Wetter: den Ort per Namen wählen.
struct WetterSettings: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var treffer: [Ort]?
    @State private var problem: WetterModell.Stand?
    @State private var sucht = false

    var body: some View {
        let wetter = model.startseite.wetter
        Section {
            LabeledContent("Gewählt", value: wetter.ort?.beschreibung ?? String(localized: "Kein Ort"))
            HStack {
                TextField("Ort", text: $name, prompt: Text("Name einer Stadt oder eines Ortes"))
                    .onSubmit(suchen)
                Button("Suchen", action: suchen)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || sucht)
            }
            if let treffer {
                if treffer.isEmpty {
                    Text("Kein Ort mit diesem Namen gefunden.").foregroundStyle(.secondary)
                }
                ForEach(treffer) { ort in
                    Button(ort.beschreibung) {
                        Task { await wetter.waehlen(ort) }
                        self.treffer = nil
                        name = ""
                    }
                    .buttonStyle(.link)
                }
            } else if problem == .nichtErlaubt {
                Text("Wetter ist ausgeschaltet. Erlaube es im Tab „Internet“.").foregroundStyle(.secondary)
            } else if problem == .keineVerbindung {
                Text("Keine Verbindung. Versuch es gleich noch einmal.").foregroundStyle(.secondary)
            } else if problem == .fehler {
                Text("Die Suche ging gerade nicht. Versuch es gleich noch einmal.").foregroundStyle(.secondary)
            }
        } header: {
            Text("Ort für das Wetter")
        } footer: {
            Text("Wetterdaten: Open-Meteo. Gesendet wird nur der Ort.").foregroundStyle(.secondary)
        }
    }

    private func suchen() {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty, !sucht else { return }
        sucht = true
        Task {
            switch await model.startseite.wetter.suchen(name) {
            case .success(let orte): treffer = orte; problem = nil
            case .failure(let stand): treffer = nil; problem = stand == .ruhe ? nil : stand
            }
            sucht = false
        }
    }
}
