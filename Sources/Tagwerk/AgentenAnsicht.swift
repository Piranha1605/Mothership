import SwiftUI
import TagwerkKit

/// Die Seite Agenten: links die Liste, rechts der gewählte Agent (wie Notizen).
struct AgentenSeite: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let agenten = model.agenten
        Group {
            if agenten.agenten.isEmpty {
                ContentUnavailableView {
                    Label("Keine Agenten", systemImage: "person.2.wave.2")
                } description: {
                    Text(model.ki.zustand == .bereit
                         ? String(localized: "Ein Agent erledigt einen Auftrag in Worten mit der KI, von Hand oder zu einer Zeit. Er sieht nur, was du ihm erlaubst.")
                         : String(localized: "Ein Agent erledigt einen Auftrag in Worten mit der KI, von Hand oder zu einer Zeit. Er sieht nur, was du ihm erlaubst. Gerade ist die KI nicht bereit: Agenten laufen erst, wenn sie es ist."))
                } actions: {
                    Button("Neuer Agent") { agenten.neu() }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                ListeUndInhalt {
                    AgentenListe()
                    // Senkrecht nur in einer HStack.
                    HStack(spacing: 0) { Divider() }
                    if let id = agenten.gewaehlt, let agent = agenten.agent(id) {
                        AgentDetail(agent: agent).id(id)
                            .toolbar {
                                ToolbarItem {
                                    if agenten.laeuft.contains(id) {
                                        Button("Stoppen", systemImage: "stop.circle") { agenten.stoppen(id) }
                                            .help("Den Agenten stoppen")
                                    } else {
                                        Button("Jetzt laufen lassen", systemImage: "play") { Task { await agenten.laufen(id) } }
                                            .help("Den Agenten jetzt laufen lassen (⌃⌘R)")
                                            .disabled(Agentenpruefung.fehlt(agent) != nil)
                                    }
                                }
                            }
                    } else {
                        ContentUnavailableView("Wähle einen Agenten", systemImage: "person.2.wave.2")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
    }
}

private struct AgentenListe: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let agenten = model.agenten
        VStack(spacing: 0) {
            HStack {
                Text(agenten.agenten.count == 1 ? String(localized: "\(agenten.agenten.count) Agent") : String(localized: "\(agenten.agenten.count) Agenten"))
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Neuer Agent", systemImage: "plus") { agenten.neu() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Neuer Agent (⌃⌘N)")
            }
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.sm)
            List(selection: Binding(get: { agenten.gewaehlt }, set: { agenten.gewaehlt = $0 })) {
                ForEach(agenten.agenten) { agent in
                    VStack(alignment: .leading, spacing: Space.xs) {
                        HStack(spacing: Space.xs) {
                            Text(agent.name.trimmingCharacters(in: .whitespaces).isEmpty ? String(localized: "Ohne Namen") : agent.name)
                                .fontWeight(.semibold).lineLimit(1)
                            if agenten.laeuft.contains(agent.id) {
                                Image(systemName: "sparkles").foregroundStyle(.tint).accessibilityLabel("arbeitet")
                            }
                        }
                        Text(agent.an ? agent.start.beschreibung : String(localized: "Nur von Hand (ausgeschaltet)"))
                            .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .padding(.vertical, Space.xs)
                    .accessibilityElement(children: .combine)
                    .tag(agent.id as UUID?)
                }
            }
            .contextMenu(forSelectionType: UUID?.self) { auswahl in
                if let id = auswahl.first ?? nil {
                    Button("Jetzt laufen lassen") { Task { await agenten.laufen(id) } }
                    Divider()
                    Button("Agent löschen") { agenten.loeschen(id, undo: Hauptfenster.undo) }
                }
            }
            .onDeleteCommand { if let id = agenten.gewaehlt { agenten.loeschen(id, undo: Hauptfenster.undo) } }
        }
    }
}

/// Ein Agent zum Ändern: Name, Auftrag, seine Antwort, Modell, Wann, Erlaubnisse.
private struct AgentDetail: View {
    @Environment(AppModel.self) private var model
    let agent: Agent

    /// Die Erlaubnisse, die es in dieser Version gibt, mit dem, was sie zeigen.
    static let rechte: [(Agentenrecht, String)] = [
        (.termine, String(localized: "Termine der nächsten sieben Tage")),
        (.aufgaben, String(localized: "Offene Aufgaben, die dringendsten zuerst")),
        (.notizen, String(localized: "Die \(Agentenkontext.notizGrenze) neuesten Notizen, je der Anfang")),
        (.internet, String(localized: "Sucht den Auftrag in der Wikipedia und nennt Quellen (nur die Suchwörter gehen ins Internet)")),
        (.dateien, String(localized: "Ordnet Dateien in Ordnern, die du freigibst; verschiebt erst, wenn du bestätigst")),
        (.mails, String(localized: "Liest neue E-Mails aus deinem Postfach und schlägt Aufgaben vor; angelegt wird erst, wenn du bestätigst")),
        (.quellen, String(localized: "Holt Neuigkeiten aus Repos auf GitHub und lässt Claude prüfen, was dein Projekt betrifft; Aufgaben entstehen erst, wenn du freigibst")),
    ]

    var body: some View {
        let agenten = model.agenten
        let bindung = Binding(get: { agenten.agent(agent.id) ?? agent }, set: { agenten.aendern($0) })
        let laeuft = agenten.laeuft.contains(agent.id)
        let fehlt = Agentenpruefung.fehlt(bindung.wrappedValue)
        Form {
            if model.ki.zustand != .bereit {
                Section {
                    Label(String(localized: "\(KIPruefung.satz(model.ki.zustand)) Agenten brauchen die KI."), systemImage: "info.circle")
                        .fixedSize(horizontal: false, vertical: true)
                    Button("KI-Einstellungen…") { model.einstellungenZeigen(.ki) }
                }
            }
            Section {
                TextField("Name", text: bindung.name)
                if fehlt == String(localized: "Gib dem Agenten einen Namen.") {
                    Text("Gib dem Agenten einen Namen.").font(.callout).foregroundStyle(.secondary)
                }
            }
            Section {
                TextField("Auftrag", text: bindung.auftrag, prompt: Text("Was soll er tun? Zum Beispiel: „Sag mir, welche Aufgaben heute wichtig sind.“"),
                          axis: .vertical)
                    .labelsHidden()
                    .multilineTextAlignment(.leading)
                    .lineLimit(3...8)
            } header: {
                Text("Auftrag in Worten")
            }
            antwort(agenten, laeuft: laeuft, fehlt: fehlt)
            Section {
                let modelle = model.ki.verwaltung.modelle.filter { $0.kann.contains(.chat) }
                let weg = bindung.wrappedValue.modell.map { id in !modelle.contains { $0.id == id } } ?? false
                Picker("Modell", selection: Binding(get: { weg ? nil : bindung.wrappedValue.modell }, set: { bindung.wrappedValue.modell = $0 })) {
                    Text("Wie der Chat").tag(String?.none)
                    ForEach(modelle) { m in Text(m.name).tag(Optional(m.id)) }
                }
                if weg {
                    Text("Das gewählte Modell gibt es nicht mehr; der Agent nimmt jetzt das Modell des Chats.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Picker("Wann", selection: Binding(get: { Wann(bindung.wrappedValue.start) }, set: { neu in
                    bindung.wrappedValue.start = neu.start(bisher: bindung.wrappedValue.start)
                })) {
                    ForEach(Wann.allCases) { Text($0.name).tag($0) }
                }
                if case .taeglich(let h, let m) = bindung.wrappedValue.start {
                    DatePicker("Uhrzeit", selection: Binding(get: {
                        model.kalender.date(bySettingHour: h, minute: m, second: 0, of: .now) ?? .now
                    }, set: { d in
                        let t = model.kalender.dateComponents([.hour, .minute], from: d)
                        bindung.wrappedValue.start = .taeglich(stunde: t.hour ?? 7, minute: t.minute ?? 0)
                    }), displayedComponents: .hourAndMinute)
                }
                if bindung.wrappedValue.start != .vonHand {
                    Toggle("Von selbst laufen", isOn: bindung.an)
                }
            } footer: {
                Text("Agenten laufen nur, solange Mothership offen ist. Ging ein Lauf nicht, versucht Mothership es zehn Minuten später noch einmal.")
                    .foregroundStyle(.secondary)
            }
            Section {
                ForEach(Self.rechte.filter { Agentenpruefung.angeboten(bindung.wrappedValue).contains($0.0) }, id: \.0) { recht, was in
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Toggle(isOn: Binding(get: { bindung.wrappedValue.rechte.contains(recht) }, set: { an in
                            var neu = bindung.wrappedValue
                            if an { neu.rechte.insert(recht) } else { neu.rechte.remove(recht) }
                            // „Quellen beobachten“ zum ersten Mal: die Vorlage und täglich um 7:30.
                            if an, recht == .quellen { neu = AgentenModell.mitQuellen(neu) }
                            bindung.wrappedValue = neu
                        })) {
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text(recht.name)
                                Text(was).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                        if bindung.wrappedValue.rechte.contains(recht), let satz = model.agentenZugriffssatz(recht) {
                            Text(satz).font(.callout).foregroundStyle(.orange)
                        }
                    }
                }
                if bindung.wrappedValue.rechte.contains(.dateien) {
                    FreigabenListe(bindung: bindung)
                }
            } header: {
                Text("Erlaubnisse")
            } footer: {
                Text(bindung.wrappedValue.rechte.contains(.quellen)
                     ? String(localized: "Der Agent holt nur Neuigkeiten von GitHub und eine Kopie deines Projekts; Claude liest nur in dieser Kopie. Er ändert nichts und legt Aufgaben erst an, wenn du Punkte freigibst.")
                     : bindung.wrappedValue.rechte.contains(.dateien)
                     ? String(localized: "Der Agent sieht nur, was du hier erlaubst, und alles bleibt auf diesem Mac. Er legt nichts an und ändert nichts, außer er verschiebt Dateien in freigegebenen Ordnern, wenn du es bestätigst.")
                     : String(localized: "Der Agent sieht nur, was du hier erlaubst, und alles bleibt auf diesem Mac. Er legt nichts an und ändert nichts; er antwortet nur."))
                    .foregroundStyle(.secondary)
            }
            if bindung.wrappedValue.rechte.contains(.quellen) {
                QuellenEinstellung(bindung: bindung)
            }
        }
        .formStyle(.grouped)
    }

    /// Die Antwort, gleich unter dem Auftrag: Denk-Anzeige beim Laufen, sonst die letzte Antwort und ein Fehler.
    @ViewBuilder
    private func antwort(_ agenten: AgentenModell, laeuft: Bool, fehlt: String?) -> some View {
        Section {
            if laeuft {
                DenkAnzeige()
            } else {
                if let f = agenten.fehler[agent.id] {
                    Label(f, systemImage: "exclamationmark.triangle").foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                }
                if Agentenpruefung.arbeit(agenten.agent(agent.id) ?? agent) == .quellenBeobachten, agenten.wachergebnisse[agent.id] != nil {
                    QuellenErgebnis(agentID: agent.id)
                } else if let e = agenten.ergebnisse[agent.id] {
                    Text(e.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    QuellenListe(quellen: e.quellen)
                    if let plan = agenten.plaene[agent.id], !plan.isEmpty { PlanAnsicht(agentID: agent.id) }
                    if let vorschlaege = model.mail.vorschlaege[agent.id], !vorschlaege.isEmpty { MailVorschlagAnsicht(agentID: agent.id) }
                } else if agenten.fehler[agent.id] == nil {
                    Text(fehlt ?? String(localized: "Noch nicht gelaufen.")).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: Space.sm) {
                if laeuft {
                    Button("Stoppen") { agenten.stoppen(agent.id) }
                        .help("Den Agenten stoppen; seine letzte Antwort bleibt")
                } else {
                    Button("Jetzt laufen lassen") { Task { await agenten.laufen(agent.id) } }
                        .buttonStyle(.borderedProminent)
                        .disabled(fehlt != nil)
                        .help("Den Agenten jetzt laufen lassen (⌃⌘R)")
                }
            }
        } header: {
            Text((agenten.ergebnisse[agent.id]?.zeit ?? agenten.wachergebnisse[agent.id]?.zeit)
                .map { String(localized: "Letzte Antwort, \($0.formatted(.dateTime.weekday(.wide).hour().minute().locale(.tagwerk)))") }
                 ?? String(localized: "Antwort"))
        }
    }
}

/// Die Wahl „Wann“ ohne die Uhrzeit.
private enum Wann: String, CaseIterable, Identifiable {
    case vonHand, taeglich, beimStart
    var id: String { rawValue }

    init(_ start: Agentenstart) {
        switch start {
        case .vonHand: self = .vonHand
        case .taeglich: self = .taeglich
        case .beimStart: self = .beimStart
        }
    }

    var name: String {
        switch self {
        case .vonHand: String(localized: "Von Hand")
        case .taeglich: String(localized: "Täglich um")
        case .beimStart: String(localized: "Wenn Mothership startet")
        }
    }

    func start(bisher: Agentenstart) -> Agentenstart {
        switch self {
        case .vonHand: .vonHand
        case .taeglich: if case .taeglich = bisher { bisher } else { .taeglich(stunde: 7, minute: 30) }
        case .beimStart: .beimStart
        }
    }
}

/// Die Kachel „Morgenüberblick“ auf der Startseite: der Überblick von heute, sonst „Jetzt erstellen“.
struct MorgenWidget: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let id = Morgenueberblick.kennung
        let agenten = model.agenten
        let heute = agenten.ergebnisse[id].flatMap { model.kalender.isDateInToday($0.zeit) ? $0 : nil }
        if agenten.laeuft.contains(id) {
            DenkAnzeige()
        } else if let heute {
            // Kein eigenes Rollen in der Kachel (es finge das Rollen der Startseite ab); der ganze Text steht im Chat.
            VStack(alignment: .leading, spacing: Space.sm) {
                Text(heute.text).lineLimit(8).truncationMode(.tail).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
                Button("Neu erstellen") { model.morgenueberblickJetzt() }
                    .help("Den Morgenüberblick jetzt neu erstellen")
            }
        } else {
            ContentUnavailableView {
                Label("Noch kein Überblick heute", systemImage: "sun.horizon")
            } description: {
                if let f = agenten.fehler[id] {
                    Text(f)
                } else {
                    Text(agenten.agent(id).map { $0.an ? $0.start.beschreibung : String(localized: "Nur von Hand (ausgeschaltet)") } ?? String(localized: "Der Morgenüberblick ist gelöscht."))
                }
            } actions: {
                Button("Jetzt erstellen") { model.morgenueberblickJetzt() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
