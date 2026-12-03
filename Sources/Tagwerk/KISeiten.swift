import SwiftUI
import TagwerkKit

/// Feintuning 20: „KI-Übersicht“ sammelt an einer Stelle, was sonst verteilt ist: ob die KI an ist, welches Modell
/// welche Aufgabe übernimmt, was angebunden ist, die Agenten, die Modelle auf diesem Mac und das Testcenter.
struct KIUebersicht: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var ki = model.ki
        let v = ki.verwaltung
        Form {
            Section {
                Toggle("KI verwenden", isOn: $ki.einstellungen.an)
                Text(KISettings.satz(ki.zustand, chat: v.modell(fuer: .chat)))
                    .foregroundStyle(.secondary)
            } header: {
                Text("KI")
            } footer: {
                Text("Ohne KI geht alles andere in Mothership wie immer.")
            }
            Section {
                ForEach(Modellaufgabe.allCases) { aufgabe in
                    LabeledContent(aufgabe.name, value: v.modell(fuer: aufgabe)?.name ?? String(localized: "Keins"))
                }
            } header: {
                Text("Welches Modell was übernimmt")
            } footer: {
                HStack {
                    Spacer()
                    Button("In den Einstellungen ändern …") { model.einstellungenZeigen(.ki) }
                        .help("Einstellungen > KI öffnen")
                }
            }
            Section("Angebunden") {
                LabeledContent("Apple-KI", value: appleText(ki.appleStand))
                LabeledContent("Eigenes KI-Programm", value: programmText(ki))
                LabeledContent("Claude über dein Abo", value: v.modelle.contains { $0.herkunft == .claude }
                               ? String(localized: "Eingeschaltet") : String(localized: "Aus"))
            }
            Section {
                let agenten = model.agenten.agenten
                LabeledContent("Agenten", value: String(localized: "\(agenten.count), davon \(agenten.filter(\.an).count) eingeschaltet"))
            } header: {
                Text("Agenten")
            } footer: {
                HStack {
                    Spacer()
                    Button("Agenten zeigen") { model.sidebar = .agenten }
                        .help("Die Seite Agenten öffnen (⌥⌘5)")
                }
            }
            Section {
                LabeledContent("Gefunden", value: String(localized: "\(model.modelle.result.models.count) Modelle"))
            } header: {
                Text("Modelle auf diesem Mac")
            } footer: {
                HStack {
                    Spacer()
                    Button("Alle Modelle") { model.modelle.seite = .alle }
                        .help("Alle Modelle auf diesem Mac zeigen (⌥⌘6)")
                    Button("Modelle laden") { model.modelle.seite = .laden }
                        .help("Neue Modelle für Ollama und LM Studio laden (⌥⌘7)")
                }
            }
            Section {
                let ergebnisse = model.testcenter.ergebnisse
                if ergebnisse.isEmpty {
                    Text("Noch kein Testlauf.").foregroundStyle(.secondary)
                }
                ForEach(ergebnisse.prefix(4)) { ergebnis in
                    LabeledContent(ergebnis.name, value: ergebnis.urteil)
                }
            } header: {
                Text("Testcenter")
            } footer: {
                HStack {
                    Spacer()
                    Button("Testcenter öffnen") { model.sidebar = .testcenter }
                        .help("Modelle prüfen: was kann welches Modell? (⌃⌘9)")
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
    }

    private func appleText(_ stand: AppleKIStand) -> String {
        switch stand {
        case .verfuegbar: String(localized: "Bereit")
        case .geraetUngeeignet: String(localized: "Auf diesem Mac nicht möglich")
        case .appleIntelligenceAus: String(localized: "Apple Intelligence ist aus")
        case .modellNichtBereit: String(localized: "Wird vorbereitet")
        case .anderer: String(localized: "Nicht verfügbar")
        }
    }

    private func programmText(_ ki: KIModell) -> String {
        switch ki.programmStand {
        case .ohne: String(localized: "Keins")
        case .prueft: String(localized: "Wird geprüft …")
        case .verbunden(let anzahl): String(localized: "Verbunden, \(anzahl) Modelle")
        case .fehler: String(localized: "Antwortet nicht")
        }
    }
}

/// Feintuning 20: das Testcenter. Modelle wählen, Testlauf starten, sehen, was welches Modell kann.
struct TestcenterSeite: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let tc = model.testcenter
        let modelle = TestcenterModell.pruefbar(model.ki.verwaltung)
        if !model.ki.einstellungen.an {
            ContentUnavailableView {
                Label("Die KI ist ausgeschaltet", systemImage: "sparkles")
            } description: {
                Text("Das Testcenter prüft Modelle mit kleinen Aufgaben. Dafür muss die KI an sein.")
            } actions: {
                Button("KI einschalten") { model.ki.einstellungen.an = true }
                    .buttonStyle(.borderedProminent)
            }
        } else {
            Form {
                Section {
                    ForEach(modelle) { modell in
                        Toggle(isOn: Binding(get: { tc.auswahl.contains(modell.id) },
                                             set: { if $0 { tc.auswahl.insert(modell.id) } else { tc.auswahl.remove(modell.id) } })) {
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text(modell.name)
                                Text(herkunft(modell)).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                        .disabled(tc.laeuftGerade)
                    }
                } header: {
                    Text("Modelle")
                } footer: {
                    Text("Jedes gewählte Modell bekommt dieselben acht Aufgaben: Rechnen, eine Anweisung befolgen, zusammenfassen, einen Termin als Daten lesen, ein Werkzeug wählen, übersetzen, eine Webseite über Mothership bauen und ein Labyrinth-Spiel programmieren. Mothership bewertet die Antworten selbst, ohne KI. Weitere Modelle bindest du unter Einstellungen > KI an.")
                }
                Section {
                    HStack(spacing: Space.md) {
                        if let laeuft = tc.laeuft {
                            ProgressView(value: laeuft.anteil)
                                .frame(maxWidth: 160)
                            Text("\(laeuft.modell): \(laeuft.aufgabe)")
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            Button("Abbrechen") { tc.abbrechen() }
                                .help("Den Testlauf abbrechen (⌃⌘.)")
                        } else {
                            Text(tc.auswahl.isEmpty ? String(localized: "Wähle oben die Modelle.")
                                 : tc.auswahl.count == 1 ? String(localized: "Ein Modell gewählt")
                                 : String(localized: "\(tc.auswahl.count) Modelle gewählt"))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Testlauf starten") { model.testlaufStarten() }
                                .buttonStyle(.borderedProminent)
                                .disabled(tc.auswahl.isEmpty)
                                .help("Die gewählten Modelle prüfen (⌃⌘L)")
                        }
                    }
                }
                if !tc.ergebnisse.isEmpty {
                    Section("Wofür welches Modell gut ist") {
                        ForEach(Faehigkeit.allCases) { faehigkeit in
                            LabeledContent {
                                Text(bestes(faehigkeit, tc.ergebnisse))
                            } label: {
                                Text(faehigkeit.titel)
                                Text(faehigkeit.wofuer)
                            }
                        }
                    }
                    Section("Ergebnisse") {
                        ForEach(tc.ergebnisse) { ergebnis in
                            TestergebnisZeile(ergebnis: ergebnis)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .sheet(item: Binding(get: { tc.vorschau }, set: { tc.vorschau = $0 })) { vorschau in
                ProgrammvorschauBlatt(vorschau: vorschau)
            }
            .onAppear {
                // Beim ersten Mal die Modelle auf diesem Mac vorwählen (Claude nur, wenn die Person es wählt).
                if tc.auswahl.isEmpty { tc.auswahl = Set(modelle.filter { $0.herkunft != .claude }.map(\.id)) }
            }
        }
    }

    private func herkunft(_ modell: Modelleintrag) -> String {
        switch modell.herkunft {
        case .apple: String(localized: "Auf diesem Mac")
        case .programm: String(localized: "Aus deinem KI-Programm auf diesem Mac")
        case .claude: String(localized: "Über dein Claude-Abo, die Fragen gehen ins Internet")
        }
    }

    /// Wer die Aufgabe bestand, der Schnellste zuerst.
    private func bestes(_ faehigkeit: Faehigkeit, _ ergebnisse: [Testergebnis]) -> String {
        let gut = ergebnisse.compactMap { e -> (String, Double)? in
            guard let einzel = e.ergebnis(faehigkeit), einzel.bestanden else { return nil }
            return (e.name, einzel.sekunden)
        }.sorted { $0.1 < $1.1 }
        if gut.isEmpty { return String(localized: "Keins bestand") }
        return gut.prefix(3).map(\.0).formatted(.list(type: .and))
    }
}

/// Ein Modell im Testcenter: je Fähigkeit ein Haken oder Kreuz, aufgeklappt die Antworten.
struct TestergebnisZeile: View {
    let ergebnis: Testergebnis
    @Environment(AppModel.self) private var model

    var body: some View {
        DisclosureGroup {
            ForEach(Pruefaufgabe.alle) { aufgabe in
                if let einzel = ergebnis.einzeln[aufgabe.id] {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        HStack {
                            zeichen(einzel.bestanden)
                            Text(aufgabe.faehigkeit.titel).fontWeight(.medium)
                            Spacer()
                            Text(Duration.seconds(einzel.sekunden).formatted(.units(allowed: [.seconds], width: .abbreviated, fractionalPart: .show(length: 1))))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        if aufgabe.istProgramm, einzel.fehler == nil, Testcenter.html(einzel.antwort) != nil {
                            // Feintuning 22: die Seite oder das Spiel ansehen, statt HTML zu lesen.
                            HStack {
                                Text("HTML, \(einzel.antwort.count) Zeichen")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button(aufgabe.faehigkeit == .spiel ? String(localized: "Spielen") : String(localized: "Ansehen")) {
                                    model.testcenter.ansehen(ergebnis.modellID, aufgabe: aufgabe)
                                }
                                .help("In einer Vorschau ohne Internet öffnen")
                            }
                        } else {
                            Text(einzel.fehler ?? einzel.antwort)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            HStack {
                Text("Geprüft \(ergebnis.datum.formatted(date: .abbreviated, time: .shortened))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Ergebnis löschen") { model.testcenter.vergessen(ergebnis.modellID) }
                    .help("Das Ergebnis dieses Modells löschen")
            }
        } label: {
            HStack(spacing: Space.sm) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(ergebnis.name).lineLimit(1)
                    Text(ergebnis.urteil).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                ForEach(Faehigkeit.allCases) { faehigkeit in
                    zeichen(ergebnis.ergebnis(faehigkeit)?.bestanden)
                        .help(faehigkeit.titel)
                }
                Text("\(ergebnis.bestanden)/\(Faehigkeit.allCases.count)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(minWidth: Space.xl, alignment: .trailing)
            }
        }
    }

    @ViewBuilder private func zeichen(_ bestanden: Bool?) -> some View {
        switch bestanden {
        case true?: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Bestanden")
        case false?: Image(systemName: "xmark.circle.fill").foregroundStyle(.red).accessibilityLabel("Nicht bestanden")
        case nil: Image(systemName: "minus.circle").foregroundStyle(.secondary).accessibilityLabel("Nicht geprüft")
        }
    }
}

extension AppModel {
    /// Testlauf starten (⌃⌘L): die gewählten Modelle mit frischen Sitzungen, wie ein Agenten-Lauf.
    func testlaufStarten() {
        let gewaehlt = TestcenterModell.pruefbar(ki.verwaltung).filter { testcenter.auswahl.contains($0.id) }
        guard ki.einstellungen.an else { return hinweis = String(localized: "Die KI ist ausgeschaltet. Schalte sie in der KI-Übersicht ein.") }
        guard !gewaehlt.isEmpty else { return hinweis = String(localized: "Wähle zuerst die Modelle.") }
        testcenter.starten(gewaehlt) { [weak self] modell in
            guard let self else { throw AgentenFehler.keinModell }
            return try self.agentenAnbieter(modell)
        }
    }
}
