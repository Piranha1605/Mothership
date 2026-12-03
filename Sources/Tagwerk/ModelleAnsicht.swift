import SwiftUI
import TagwerkKit

/// Wie es um das eigene KI-Programm steht (S-028).
enum ProgrammStand: Equatable {
    case ohne
    case prueft
    case verbunden(anzahl: Int)
    case fehler(String)
}

extension KIModell {
    /// „Verbindung prüfen“: fragt das Programm unter der Adresse nach seinen Modellen (erst wie Ollama, dann wie
    /// LM Studio). Nur Adressen auf diesem Mac.
    func verbindungPruefen(_ text: String) async {
        guard let adresse = Programmadresse.pruefen(text) else {
            programmStand = .fehler(String(localized: "Mothership spricht nur mit einem KI-Programm auf diesem Mac, zum Beispiel „localhost:11434“."))
            return
        }
        programmStand = .prueft
        for art in [Programmart.ollama, .openAI] {
            guard let data = try? await leitung.holen(adresse.appending(path: String(art.modellPfad.dropFirst()))),
                  let (gelesen, modelle) = try? Programmantwort.modelle(aus: data) else { continue }
            let vorher = verwaltung
            var v = verwaltung
            v.adresse = adresse.absoluteString
            v.programmArt = gelesen
            v.programmModelle(modelle)
            verwaltung = v
            verloren(seit: vorher)
            programmStand = .verbunden(anzahl: modelle.count)
            AccessibilityNotification.Announcement(modelle.count == 1 ? String(localized: "Verbunden, 1 Modell")
                                                   : String(localized: "Verbunden, \(modelle.count) Modelle")).post()
            return
        }
        programmStand = .fehler(String(localized: "Unter dieser Adresse antwortet kein KI-Programm. Läuft es, und stimmt die Adresse?"))
    }

    /// „Trennen“: das Programm und seine Modelle gehen aus Mothership; im Programm selbst bleibt alles.
    func programmTrennen() {
        let vorher = verwaltung
        verwaltung.programmTrennen()
        programmStand = .ohne
        verloren(seit: vorher)
    }

    /// „Aus Mothership entfernen“ in der Liste.
    func modellEntfernen(_ id: String) {
        let vorher = verwaltung
        verwaltung.entfernen(id)
        verloren(seit: vorher)
    }

    /// Sagt, welche Aufgaben seit `vorher` ihr Modell verloren haben (vor allem der Chat: dann ruhen auch
    /// Vorschläge, Aufgaben aus Notizen und Diagramme).
    private func verloren(seit vorher: Modellverwaltung) {
        let weg = Modellaufgabe.allCases.filter { vorher.modell(fuer: $0) != nil && verwaltung.modell(fuer: $0) == nil }
        guard !weg.isEmpty else { return }
        let satz = weg.contains(.chat)
            ? String(localized: "Der Chat hat jetzt kein Modell. Wähle oben eins, zum Beispiel die Apple-KI.")
            : String(localized: "Jetzt ohne Modell: \(weg.map(\.name).joined(separator: ", ")). Wähle oben ein anderes.")
        modellHinweis = satz
        AccessibilityNotification.Announcement(satz).post()
    }

    /// Gibt einer Aufgabe ein Modell (oder keins, mit nil); geht es nicht, steht der Grund in `modellHinweis`.
    func zuordnen(_ aufgabe: Modellaufgabe, _ id: String?) {
        modellHinweis = nil
        guard let id else { return verwaltung.leeren(aufgabe) }
        do {
            try verwaltung.zuordnen(aufgabe, id, grenzeGB: einstellungen.speichergrenzeGB)
        } catch {
            modellHinweis = error.satz
            AccessibilityNotification.Announcement(error.satz).post()
        }
    }

    /// Das Modell für den Chat als Anbieter, wenn es aus dem eigenen Programm kommt; sonst nil (dann die Apple-KI).
    func programmAnbieter(bisher: KIAnbieter?) -> ProgrammKI? {
        guard let m = verwaltung.modell(fuer: .chat), m.herkunft == .programm,
              let adresse = Programmadresse.pruefen(verwaltung.adresse) else { return nil }
        // „localhost“ und „127.0.0.1“ sind dasselbe Programm: gleicher Anschluss, gleiches Modell, gleiche Art.
        if let alt = bisher as? ProgrammKI, alt.adresse.port == adresse.port, alt.modell == m.name, alt.art == verwaltung.programmArt { return alt }
        return ProgrammKI(adresse: adresse, modell: m.name, art: verwaltung.programmArt, leitung: leitung)
    }
}

extension AppModel {
    /// Wie viel Arbeitsspeicher die KI gerade braucht (S-035): Ollama sagt es mit `/api/ps`, LM Studio nicht, die
    /// Apple-KI verwaltet der Mac selbst.
    func kiAnteil() async -> KIAnteil {
        guard ki.einstellungen.an else { return .aus }
        let v = ki.verwaltung
        // Entscheidend ist, wer den Chat übernimmt.
        guard let chat = v.modell(fuer: .chat) else { return .keinModell }
        guard chat.herkunft == .programm, let adresse = Programmadresse.pruefen(v.adresse) else { return .apple }
        guard v.programmArt == .ollama, let daten = try? await ki.leitung.holen(adresse.appending(path: "api/ps")),
              let anteil = try? KIAnteil.programm(aus: daten) else { return .unbekannt }
        return anteil
    }

    /// Setzt den Anbieter des Chats nach dem Modell der Aufgabe „Chat“.
    func anbieterWaehlen() {
        guard let standard = standardKI else { return }
        // S-087: Claude bleibt derselbe Anbieter, solange der Chat bei Claude bleibt (sonst begänne jedes Mal ein neuer Chat).
        let claude: KIAnbieter? = ki.verwaltung.modell(fuer: .chat)?.herkunft == .claude
            ? ((chat.anbieter as? ClaudeKI) ?? claudeAnbieter(fuer: .chat)) : nil
        let neu: KIAnbieter = claude ?? ki.programmAnbieter(bisher: chat.anbieter) ?? standard
        if neu !== chat.anbieter { chat.anbieter = neu }
    }
}

extension Modelleintrag {
    /// „Von Apple, im Mac eingebaut“ oder „Aus deinem KI-Programm · 2,0 GB · braucht etwa 3 GB Arbeitsspeicher“.
    func beschreibung(grenzeGB: Int) -> String {
        if herkunft == .claude { return String(localized: "Über dein Claude-Abo · antwortet aus dem Internet") }
        guard herkunft == .programm else { return String(localized: "Von Apple, im Mac eingebaut") }
        var teile = [String(localized: "Aus deinem KI-Programm")]
        if let g = groesseGB {
            let groesse = g.formatted(.number.precision(.fractionLength(1)).locale(.tagwerk))
            teile.append(String(localized: "\(groesse) GB groß"))
        }
        if let s = speicherGB {
            teile.append(s > grenzeGB ? String(localized: "braucht etwa \(s) GB Arbeitsspeicher, mehr als die Grenze")
                                      : String(localized: "braucht etwa \(s) GB Arbeitsspeicher"))
        } else {
            teile.append(String(localized: "Größe unbekannt, die Speichergrenze lässt sich nicht prüfen"))
        }
        return teile.joined(separator: " · ")
    }
}

/// Einstellungen > KI > Aufgaben, Modelle, eigenes KI-Programm (S-028).
struct ModelleSettings: View {
    @Environment(AppModel.self) private var model
    @State private var adresse = ""

    var body: some View {
        let ki = model.ki
        let v = ki.verwaltung
        Section {
            ForEach(Modellaufgabe.allCases) { aufgabe in
                Picker(aufgabe.name, selection: Binding(get: { v.eigenesModell(fuer: aufgabe)?.id }, set: { ki.zuordnen(aufgabe, $0) })) {
                    // S-090: das Wiki ohne eigenes Modell arbeitet mit dem des Chats.
                    if aufgabe == .wiki {
                        Text(v.modell(fuer: .chat).map { String(localized: "Wie Chat (\($0.name))") } ?? String(localized: "Wie Chat")).tag(String?.none)
                    } else {
                        Text("Keins").tag(String?.none)
                    }
                    ForEach(v.modelle.filter { $0.kann.contains(aufgabe) }) { m in
                        let zuGross = m.speicherGB.map { $0 > ki.einstellungen.speichergrenzeGB } == true
                        Text(zuGross ? String(localized: "\(m.name) – zu groß für die Grenze") : m.speicherGB.map { String(localized: "\(m.name) (braucht \($0) GB)") } ?? m.name)
                            .tag(Optional(m.id))
                            .disabled(zuGross)
                    }
                }
            }
            if let hinweis = ki.modellHinweis {
                Text(hinweis).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("Aufgaben")
        } footer: {
            Text("Ein Modell ist das „Wissen“, mit dem die KI antwortet: größere antworten oft besser, brauchen aber mehr Arbeitsspeicher. Jede Aufgabe hat höchstens ein Modell. Chat gilt auch für Vorschläge, Aufgaben aus Notizen und Diagramme; Recherche für das Suchen im Internet; Wiki für das Einarbeiten von Quellen aus dem Eingang.")
                .foregroundStyle(.secondary)
        }
        Section("Modelle") {
            ForEach(v.modelle) { m in
                HStack(spacing: Space.sm) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(m.name)
                        Text(m.beschreibung(grenzeGB: ki.einstellungen.speichergrenzeGB)).font(.callout).foregroundStyle(.secondary)
                        let aufgaben = v.aufgaben(von: m.id)
                        if !aufgaben.isEmpty {
                            Text(String(localized: "Für: \(aufgaben.map(\.name).joined(separator: ", "))")).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    Spacer()
                    if m.herkunft == .programm {
                        Button("„\(m.name)“ aus Mothership entfernen", systemImage: "minus.circle") { ki.modellEntfernen(m.id) }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .help("Aus Mothership entfernen: im KI-Programm bleibt das Modell, seine Aufgaben haben danach keins. „Verbindung prüfen“ holt es wieder.")
                    }
                }
            }
        }
        Section {
            HStack(spacing: Space.sm) {
                Button("Ollama") { adresse = "localhost:11434" }
                    .help("Die Adresse von Ollama auf diesem Mac eintragen")
                Button("LM Studio") { adresse = "localhost:1234" }
                    .help("Die Adresse von LM Studio auf diesem Mac eintragen")
            }
            HStack(spacing: Space.sm) {
                TextField("Adresse", text: $adresse, prompt: Text("localhost:11434"))
                    .onSubmit { Task { await ki.verbindungPruefen(adresse) } }
                Button("Verbindung prüfen") { Task { await ki.verbindungPruefen(adresse) } }
                    .disabled(adresse.trimmingCharacters(in: .whitespaces).isEmpty || ki.programmStand == .prueft)
            }
            switch ki.programmStand {
            case .ohne: EmptyView()
            case .prueft:
                HStack(spacing: Space.sm) { ProgressView().controlSize(.small); Text("Prüfe die Verbindung …").foregroundStyle(.secondary) }
            case .verbunden(let anzahl):
                Label(anzahl == 1 ? String(localized: "Verbunden: \(anzahl) Modell gefunden. Gib ihnen oben eine Aufgabe.")
                                  : String(localized: "Verbunden: \(anzahl) Modelle gefunden. Gib ihnen oben eine Aufgabe."),
                      systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            case .fehler(let satz):
                Label(satz, systemImage: "exclamationmark.triangle").foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            if !v.adresse.isEmpty {
                Button("Trennen") { ki.programmTrennen(); adresse = "" }
                    .help("Das KI-Programm und seine Modelle aus Mothership nehmen; im Programm selbst bleibt alles")
            }
        } header: {
            Text("Eigenes KI-Programm")
        } footer: {
            Text("Hast du ein KI-Programm wie Ollama oder LM Studio auf diesem Mac, kann Mothership seine Modelle nutzen: Knopf drücken, dann „Verbindung prüfen“. Die Adresse ist der Weg zum Programm; „localhost“ heißt „dieser Mac“. Mothership spricht nur mit Programmen auf diesem Mac, nichts geht ins Internet.")
                .foregroundStyle(.secondary)
        }
        .onAppear { if adresse.isEmpty { adresse = v.adresse } }
        // Beim Öffnen leise nachsehen, ob das Programm noch läuft und welche Modelle es hat.
        .task { if !v.adresse.isEmpty, ki.programmStand == .ohne { await ki.verbindungPruefen(v.adresse) } }
        .onChange(of: v.adresse) { _, neu in if !neu.isEmpty { adresse = neu } }
    }
}
