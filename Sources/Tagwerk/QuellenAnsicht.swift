import SwiftUI
import TagwerkKit

// MARK: - Freigeben und Ablehnen

/// Was „Freigeben“ getan hat.
enum QuellenFreigabe: Equatable {
    /// So viele Aufgaben angelegt (0: nichts gewählt oder nichts ging).
    case angelegt(Int)
    /// Die Liste gibt es nicht: erst die Person fragen, ob Mothership sie anlegen soll (nie still anlegen).
    case listeFehlt(String)
}

extension AgentenModell {
    /// Ein Agent bekommt „Quellen beobachten“: beim ersten Mal die Vorlage, täglich um 7:30 (wenn er nur von Hand lief) und
    /// einen Auftrag in Worten, falls er noch keinen hat. Eine vorhandene Beobachtung bleibt, wie sie ist.
    static func mitQuellen(_ agent: Agent) -> Agent {
        var a = agent
        a.rechte.insert(.quellen)
        guard a.beobachtung == nil else { return a }
        a.beobachtung = .vorlage
        if a.start == .vonHand { a.start = .taeglich(stunde: 7, minute: 30) }
        if a.auftrag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            a.auftrag = String(localized: "Hol die Neuigkeiten der Quellen und prüf, was mein Projekt betrifft.")
        }
        return a
    }

    /// Nimmt Befunde aus dem Ergebnis und merkt ihre ids als erledigt: sie kommen in keinem Lauf wieder.
    func befundeErledigen(_ ids: Set<String>, fuer id: UUID) {
        // Ein gelöschter Agent bekommt keinen Stand zurück (sein ⌘Z „Agent löschen“ bringt den alten mit).
        guard agent(id) != nil else { return }
        quellenStand[id, default: QuellenStand()].erledigt.formUnion(ids)
        quellenAuswahl[id]?.subtract(ids)
        guard var w = wachergebnisse[id] else { return }
        w.befunde.removeAll { ids.contains($0.id) }
        wachergebnisMerken(w, fuer: id)
    }

    /// ⌘Z: die Befunde sind nicht mehr erledigt und stehen wieder im Ergebnis, an ihrem Platz in `reihenfolge`, angehakt.
    func befundeZurueck(_ befunde: [Befund], reihenfolge: [Befund], fuer id: UUID) {
        guard agent(id) != nil else { return }
        let ids = Set(befunde.map(\.id))
        quellenStand[id, default: QuellenStand()].erledigt.subtract(ids)
        guard var w = wachergebnisse[id] else { return }
        var nachId = Dictionary(w.befunde.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for b in befunde { nachId[b.id] = b }
        // Erst in der alten Reihenfolge (was jetzt da ist und was zurückkommt), dann, was ein späterer Lauf brachte.
        let alt = Set(reihenfolge.map(\.id))
        var neu = reihenfolge.compactMap { nachId.removeValue(forKey: $0.id) }
        neu += (w.befunde + befunde).compactMap { alt.contains($0.id) ? nil : nachId.removeValue(forKey: $0.id) }
        w.befunde = neu
        wachergebnisMerken(w, fuer: id)
        quellenAuswahl[id, default: []].formUnion(ids)
    }
}

extension AppModel {
    /// „Freigeben“: je angehaktem Befund eine Aufgabe in der Liste des Agenten. Fehlt die Liste, legt Mothership nichts an
    /// und sagt es (`.listeFehlt`); die Ansicht fragt dann. ⌘Z löscht die Aufgaben und holt die Befunde zurück.
    @discardableResult
    func quellenFreigeben(_ agentID: UUID, undo: UndoManager? = Hauptfenster.undo) -> QuellenFreigabe {
        guard let b = agenten.agent(agentID)?.beobachtung, let w = agenten.wachergebnisse[agentID] else { return .angelegt(0) }
        let auswahl = agenten.quellenAuswahl[agentID] ?? []
        let gewaehlt = w.befunde.filter { auswahl.contains($0.id) }
        guard !gewaehlt.isEmpty else { return .angelegt(0) }
        guard speicher.zugriff(auf: .erinnerungen) == .erlaubt else {
            hinweis = String(localized: "Mothership darf nicht in deine Erinnerungen eintragen. Erlauben kannst du es in den Systemeinstellungen unter „Datenschutz & Sicherheit“.")
            return .angelegt(0)
        }
        let name = b.liste.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            hinweis = String(localized: "Wähle beim Agenten eine Aufgabenliste.")
            return .angelegt(0)
        }
        guard let liste = speicher.erinnerungsListen().first(where: { $0.titel == name }) else { return .listeFehlt(name) }
        return .angelegt(befundeAnlegen(agentID, gewaehlt, liste: liste, reihenfolge: w.befunde, undo: undo))
    }

    /// „Ablehnen“: die angehakten Befunde verschwinden und kommen nicht wieder; ⌘Z holt sie zurück.
    @discardableResult
    func quellenAblehnen(_ agentID: UUID, undo: UndoManager? = Hauptfenster.undo) -> Int {
        guard let w = agenten.wachergebnisse[agentID] else { return 0 }
        let auswahl = agenten.quellenAuswahl[agentID] ?? []
        let gewaehlt = w.befunde.filter { auswahl.contains($0.id) }
        guard !gewaehlt.isEmpty else { return 0 }
        befundeAblehnen(agentID, gewaehlt, reihenfolge: w.befunde, undo: undo)
        return gewaehlt.count
    }

    /// Legt nach Rückfrage eine Liste in den Erinnerungen an (gibt es sie schon, kommt diese zurück); nil mit Hinweis.
    @discardableResult
    func quellenListeAnlegen(_ name: String) -> KalenderInfo? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        do {
            let liste = try speicher.listeAnlegen(name)
            erinnerungsListenNeu()
            return liste
        } catch {
            hinweis = String(localized: "Die Liste „\(name)“ ließ sich nicht anlegen. Prüf, ob Mothership deine Erinnerungen ändern darf.")
            return nil
        }
    }

    /// Legt je Befund die Aufgabe an; was nicht ging, bleibt zum Freigeben stehen. Gibt zurück, wie viele angelegt sind.
    @discardableResult
    private func befundeAnlegen(_ agentID: UUID, _ befunde: [Befund], liste: KalenderInfo, reihenfolge: [Befund],
                                undo: UndoManager?) -> Int {
        let jetzt = Date.now
        var paare: [(befund: Befund, aufgabe: Aufgabe)] = []
        for b in befunde {
            guard let a = try? speicher.sichern(Quellenwache.aufgabe(b, liste: liste.titel, listeID: liste.id, am: jetzt), neu: true)
            else { continue }
            aufgaben.append(a)
            paare.append((b, a))
        }
        guard !paare.isEmpty else {
            hinweis = String(localized: "Die Aufgaben ließen sich nicht sichern. Versuch es noch einmal.")
            return 0
        }
        agenten.befundeErledigen(Set(paare.map(\.befund.id)), fuer: agentID)
        let n = paare.count
        hinweis = paare.count < befunde.count
            ? String(localized: "\(n) von \(befunde.count) Aufgaben angelegt; die übrigen ließen sich nicht sichern und bleiben zum Freigeben stehen.")
            : n == 1 ? String(localized: "1 Aufgabe in „\(liste.titel)“ angelegt. ⌘Z nimmt sie zurück.")
            : String(localized: "\(n) Aufgaben in „\(liste.titel)“ angelegt. ⌘Z nimmt sie zurück.")
        AccessibilityNotification.Announcement(n == 1 ? String(localized: "1 Aufgabe angelegt") : String(localized: "\(n) Aufgaben angelegt")).post()
        freigabeMerken(agentID, paare, reihenfolge: reihenfolge, undo: undo)
        return n
    }

    /// ⌘Z nach „Freigeben“: löscht die angelegten Aufgaben, holt die Befunde zurück; ⌘⇧Z gibt sie wieder frei.
    private func freigabeMerken(_ agentID: UUID, _ paare: [(befund: Befund, aufgabe: Aufgabe)], reihenfolge: [Befund],
                                undo: UndoManager?) {
        let name = String(localized: "Punkte freigeben")
        undo?.registerUndo(withTarget: self) { [weak undo] model in
            var zurueck: [Befund] = []
            for (b, a) in paare {
                do { try model.speicher.loeschen(a) } catch SpeicherFehler.nichtGefunden {} catch { continue }
                model.aufgaben.removeAll { $0.id == a.id }
                zurueck.append(b)
            }
            model.agenten.befundeZurueck(zurueck, reihenfolge: reihenfolge, fuer: agentID)
            if zurueck.count < paare.count {
                model.hinweis = String(localized: "Rückgängig ging nicht ganz: Einige Aufgaben ließen sich nicht löschen und bleiben.")
            }
            let listeID = paare[0].aufgabe.listeID
            undo?.registerUndo(withTarget: model) { [weak undo] m in
                guard let liste = m.speicher.erinnerungsListen().first(where: { $0.id == listeID }) else {
                    m.hinweis = String(localized: "Die Liste gibt es nicht mehr; nichts angelegt.")
                    return
                }
                m.befundeAnlegen(agentID, zurueck, liste: liste, reihenfolge: reihenfolge, undo: undo)
            }
            undo?.setActionName(name)
        }
        undo?.setActionName(name)
    }

    private func befundeAblehnen(_ agentID: UUID, _ befunde: [Befund], reihenfolge: [Befund], undo: UndoManager?) {
        agenten.befundeErledigen(Set(befunde.map(\.id)), fuer: agentID)
        AccessibilityNotification.Announcement(befunde.count == 1 ? String(localized: "1 Punkt abgelehnt")
                                               : String(localized: "\(befunde.count) Punkte abgelehnt")).post()
        let name = String(localized: "Punkte ablehnen")
        undo?.registerUndo(withTarget: self) { [weak undo] model in
            model.agenten.befundeZurueck(befunde, reihenfolge: reihenfolge, fuer: agentID)
            undo?.registerUndo(withTarget: model) { [weak undo] m in m.befundeAblehnen(agentID, befunde, reihenfolge: reihenfolge, undo: undo) }
            undo?.setActionName(name)
        }
        undo?.setActionName(name)
    }
}

// MARK: - Einstellung

/// Beim Agenten „Quellen beobachten“: die Quellen, das eigene Projekt und die Liste für freigegebene Punkte.
/// Apple-Vorbild: Formulare der Systemeinstellungen (Liste mit Hinzufügen und Entfernen, Einblendmenü mit „Neue Liste …“
/// wie in Erinnerungen). Ungültige Repo-Namen stehen rot da und werden nicht gesichert.
struct QuellenEinstellung: View {
    @Environment(AppModel.self) private var model
    let bindung: Binding<Agent>
    @State private var neueQuelle = ""
    /// Was im Feld „Projekt“ steht; gesichert wird es erst, wenn es ein gültiger Name ist.
    @State private var projekt: String
    @State private var neueListeOffen = false
    @State private var neueListe = ""

    /// Der Eintrag „Neue Liste …“ im Einblendmenü; nie ein Listenname.
    private static let neuMarke = "\u{1}neu"

    init(bindung: Binding<Agent>) {
        self.bindung = bindung
        _projekt = State(initialValue: bindung.wrappedValue.beobachtung?.projekt ?? "")
    }

    private var beobachtung: Binding<Beobachtung> {
        Binding(get: { bindung.wrappedValue.beobachtung ?? Beobachtung(quellen: [], projekt: "", schwerpunkt: "", liste: "") },
                set: { bindung.wrappedValue.beobachtung = $0 })
    }

    var body: some View {
        hinweise
        quellen
        projektAbschnitt
        listeAbschnitt
    }

    // Claude aus: der Agent liefert nur die Liste. GitHub aus: er läuft nicht.
    @ViewBuilder private var hinweise: some View {
        let pforte = model.internet.pforte
        let githubAus = pforte.erlaubnis(.github) != .erlaubt
        let claudeAus = !(model.ki.verwaltung.claudeAn && pforte.erlaubnis(.claude) == .erlaubt)
        if githubAus || claudeAus {
            Section {
                if githubAus {
                    Label(AgentenFehler.githubAus.satz, systemImage: "network").fixedSize(horizontal: false, vertical: true)
                    Button("Internet-Einstellungen…") { model.einstellungenZeigen(.internet) }
                }
                if claudeAus {
                    Label("Claude über dein Abo ist aus: Der Agent liefert nur die Liste der Neuigkeiten, ohne Prüfung gegen dein Projekt. Einschalten kannst du es unter Einstellungen > KI.",
                          systemImage: "info.circle")
                        .fixedSize(horizontal: false, vertical: true)
                    Button("KI-Einstellungen…") { model.einstellungenZeigen(.ki) }
                }
            }
        }
    }

    @ViewBuilder private var quellen: some View {
        let liste = beobachtung.wrappedValue.quellen
        Section {
            ForEach(Array(liste.enumerated()), id: \.offset) { i, q in
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(spacing: Space.sm) {
                        Image(systemName: "shippingbox").foregroundStyle(.secondary).accessibilityHidden(true)
                        Text(q.name)
                        Spacer()
                        Toggle("Pull Requests", isOn: Binding(get: { beobachtung.wrappedValue.quellen.indices.contains(i) && beobachtung.wrappedValue.quellen[i].pullRequests },
                                                               set: { an in if beobachtung.wrappedValue.quellen.indices.contains(i) { beobachtung.wrappedValue.quellen[i].pullRequests = an } }))
                            .toggleStyle(.checkbox)
                            .accessibilityLabel(Text("Pull Requests von \(q.name)"))
                            .help("Neben den Releases auch die gemischten Pull Requests holen")
                        Button("„\(q.name)“ entfernen", systemImage: "minus.circle") {
                            if beobachtung.wrappedValue.quellen.indices.contains(i) { beobachtung.wrappedValue.quellen.remove(at: i) }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("„\(q.name)“ nicht mehr beobachten")
                    }
                    if !GitHubQuelle.gueltig(q.name) {
                        Text(Self.keinRepo(q.name)).font(.callout).foregroundStyle(.red)
                    }
                }
            }
            HStack(spacing: Space.sm) {
                TextField("Neue Quelle", text: $neueQuelle, prompt: Text("besitzer/name"))
                    .onSubmit(hinzufuegen)
                Button("Hinzufügen", action: hinzufuegen)
                    .disabled(neueQuelle.trimmingCharacters(in: .whitespaces).isEmpty || quellenSatz != nil)
                    .help("Diese Quelle beobachten")
            }
            if let satz = quellenSatz {
                Text(satz).font(.callout).foregroundStyle(.red)
            }
        } header: {
            Text("Quellen auf GitHub")
        } footer: {
            Text("Von jeder Quelle holt der Agent die Releases, auch Vorabversionen; mit „Pull Requests“ auch die gemischten Pull Requests.")
                .foregroundStyle(.secondary)
        }
    }

    /// Warum die neue Quelle nicht dazukommt; nil, wenn sie gültig und neu ist (oder das Feld leer).
    private var quellenSatz: String? {
        let name = neueQuelle.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        guard GitHubQuelle.gueltig(name) else { return Self.keinRepo(name) }
        if beobachtung.wrappedValue.quellen.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            return String(localized: "„\(name)“ steht schon in der Liste.")
        }
        return nil
    }

    private static func keinRepo(_ name: String) -> String {
        String(localized: "„\(name)“ ist kein Repo auf GitHub. Schreib es als besitzer/name, zum Beispiel home-assistant/core.")
    }

    private func hinzufuegen() {
        let name = neueQuelle.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, quellenSatz == nil else { return }
        beobachtung.wrappedValue.quellen.append(Quellrepo(name: name, pullRequests: true))
        neueQuelle = ""
    }

    @ViewBuilder private var projektAbschnitt: some View {
        let eingabe = projekt.trimmingCharacters(in: .whitespaces)
        Section {
            TextField("Projekt", text: Binding(get: { projekt }, set: { neu in
                projekt = neu
                let name = neu.trimmingCharacters(in: .whitespaces)
                if GitHubQuelle.gueltig(name) { beobachtung.wrappedValue.projekt = name }
            }), prompt: Text("besitzer/name"))
            if !GitHubQuelle.gueltig(eingabe) {
                Text(eingabe.isEmpty ? String(localized: "Trag dein Projekt als besitzer/name ein; vorher prüft Claude nichts.")
                     : String(localized: "„\(eingabe)“ ist kein Repo auf GitHub (besitzer/name). Gesichert wird erst ein gültiger Name."))
                    .font(.callout).foregroundStyle(.red)
            }
            TextField("Schwerpunkt", text: beobachtung.schwerpunkt, prompt: Text("Ordner im Projekt, leer: das ganze Projekt"))
        } header: {
            Text("Eigenes Projekt")
        } footer: {
            Text("Ein öffentliches Repo auf GitHub. Mothership holt davon eine Kopie (nur Textdateien), und Claude liest nur darin. Der Schwerpunkt sagt Claude, worauf es ankommt.")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var listeAbschnitt: some View {
        var gesehen = Set<String>()
        let titel = model.erinnerungsListen.map(\.titel).filter { gesehen.insert($0).inserted }
        let name = beobachtung.wrappedValue.liste
        let fehlt = !name.isEmpty && !titel.contains(name)
        Section {
            Picker("Aufgabenliste", selection: Binding(get: { name }, set: { neu in
                if neu == Self.neuMarke {
                    neueListe = ""
                    neueListeOffen = true
                } else {
                    beobachtung.wrappedValue.liste = neu
                }
            })) {
                if name.isEmpty { Text("Keine gewählt").tag("") }
                ForEach(titel, id: \.self) { Text($0).tag($0) }
                if fehlt { Text("\(name) (noch nicht angelegt)").tag(name) }
                Divider()
                Text("Neue Liste …").tag(Self.neuMarke)
            }
            if fehlt {
                Text("Die Liste „\(name)“ gibt es in deinen Erinnerungen noch nicht. Beim Freigeben fragt Mothership, ob sie angelegt werden soll.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        } footer: {
            Text("Freigegebene Punkte werden Aufgaben in dieser Liste. Claude Code liest sie über den Connector.")
                .foregroundStyle(.secondary)
        }
        .alert("Neue Liste", isPresented: $neueListeOffen) {
            TextField("Name", text: $neueListe)
            Button("Anlegen") {
                if let liste = model.quellenListeAnlegen(neueListe) { beobachtung.wrappedValue.liste = liste.titel }
            }
            .disabled(neueListe.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Mothership legt die Liste in deinen Erinnerungen an.")
        }
    }
}

// MARK: - Ergebnis

/// Das Ergebnis eines Laufs „Quellen beobachten“ zum Abhaken. Apple-Vorbild: Erinnerungen (Zeile mit Häkchen, Einzelheiten
/// zum Aufklappen) und die Vorschläge des E-Mail-Agenten (S-032): erst ein Häkchen, dann „Freigeben“.
struct QuellenErgebnis: View {
    @Environment(AppModel.self) private var model
    let agentID: UUID
    /// Die Liste, nach der „Freigeben“ fragt, weil es sie noch nicht gibt.
    @State private var listeFrage: String?
    /// Ungeprüfte Neuigkeiten stehen offen da; sie sind das Ergebnis.
    @State private var neuigkeitenOffen = true

    var body: some View {
        let agenten = model.agenten
        if let w = agenten.wachergebnisse[agentID] {
            let projekt = agenten.agent(agentID)?.beobachtung?.projekt ?? ""
            let auswahl = agenten.quellenAuswahl[agentID] ?? []
            let n = w.befunde.filter { auswahl.contains($0.id) }.count
            VStack(alignment: .leading, spacing: Space.sm) {
                Text(Self.kopf(w, projekt: projekt)).font(.headline).accessibilityAddTraits(.isHeader)
                ForEach(Array(w.hinweise.enumerated()), id: \.offset) { _, h in
                    Label(h, systemImage: "info.circle").font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(w.befunde) { b in
                    BefundZeile(befund: b, gewaehlt: Binding(get: { agenten.quellenAuswahl[agentID]?.contains(b.id) ?? false }, set: { an in
                        if an { agenten.quellenAuswahl[agentID, default: []].insert(b.id) } else { agenten.quellenAuswahl[agentID]?.remove(b.id) }
                    }))
                }
                if !w.befunde.isEmpty {
                    HStack(spacing: Space.sm) {
                        // Eigener Schlüssel: „Freigeben“ heißt anderswo „Share“, hier „Approve“.
                        Button(String(localized: "quellen.freigeben", defaultValue: "Freigeben")) {
                            if case .listeFehlt(let name) = model.quellenFreigeben(agentID) { listeFrage = name }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(n == 0)
                        .help("Legt je angehaktem Punkt eine Aufgabe an; ⌘Z nimmt sie zurück")
                        Button("Ablehnen") { model.quellenAblehnen(agentID) }
                            .disabled(n == 0)
                            .help("Blendet die angehakten Punkte aus; sie kommen nicht wieder. ⌘Z holt sie zurück")
                    }
                }
                if !w.geprueft, !w.ohneBezug.isEmpty {
                    // Ohne Prüfung durch Claude heißt die Liste neutral „Neuigkeiten“, nicht „Ohne Bezug“.
                    DisclosureGroup("Neuigkeiten (\(w.ohneBezug.count))", isExpanded: $neuigkeitenOffen) {
                        NeuigkeitenListe(neuigkeiten: w.ohneBezug)
                    }
                } else if !w.ohneBezug.isEmpty {
                    DisclosureGroup("Ohne Bezug (\(w.ohneBezug.count))") { NeuigkeitenListe(neuigkeiten: w.ohneBezug) }
                }
                if !w.ungeprueft.isEmpty {
                    DisclosureGroup("Noch nicht geprüft (\(w.ungeprueft.count))") {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text("Diese Neuigkeiten hat Claude noch nicht gegen dein Projekt geprüft (höchstens 10 Pull Requests je Lauf, oder Claude ging nicht). Der nächste Lauf bietet sie wieder an.")
                                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            NeuigkeitenListe(neuigkeiten: w.ungeprueft)
                        }
                    }
                }
                if !w.nichtGeschickt.isEmpty {
                    DisclosureGroup("Nicht an Claude geschickt (\(w.nichtGeschickt.count))") {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text("Diese Neuigkeiten sahen aus, als enthielten sie einen Schlüssel; Mothership hat sie nicht an Claude geschickt.")
                                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            NeuigkeitenListe(neuigkeiten: w.nichtGeschickt)
                        }
                    }
                }
            }
            .padding(.top, Space.xs)
            .alert(Text("Liste „\(listeFrage ?? "")“ anlegen?"), isPresented: Binding(get: { listeFrage != nil }, set: { if !$0 { listeFrage = nil } }),
                   presenting: listeFrage) { name in
                Button("Anlegen und freigeben") {
                    if model.quellenListeAnlegen(name) != nil { model.quellenFreigeben(agentID) }
                }
                Button("Abbrechen", role: .cancel) {}
            } message: { name in
                Text("Die Liste „\(name)“ gibt es in deinen Erinnerungen noch nicht. Mothership legt sie an und trägt die freigegebenen Punkte dort ein.")
            }
        }
    }

    /// Die Überschrift des Ergebnisses. Geprüft: „2 Punkte betreffen besitzer/name“, ohne offene Punkte ein ruhiger Satz.
    /// Nicht geprüft (Claude aus oder gescheitert): „7 Neuigkeiten, nicht gegen besitzer/name geprüft“, dazu offene Punkte
    /// aus früheren Läufen, falls noch welche warten. Warten Neuigkeiten auf die nächste Prüfung, sagt ein Zusatz das.
    /// Einzahl und Mehrzahl kommen aus dem Katalog (Varianten je Sprache).
    static func kopf(_ w: Wachergebnis, projekt: String) -> String {
        let p = name(projekt)
        let n = w.befunde.count
        var teile: [String]
        if w.geprueft {
            teile = [n == 0 ? String(localized: "Keine offenen Punkte für \(p)") : String(localized: "\(n) Punkte betreffen \(p)")]
        } else {
            teile = [String(localized: "\(w.ohneBezug.count) Neuigkeiten, nicht gegen \(p) geprüft")]
            if n > 0 { teile.append(String(localized: "\(n) offene Punkte aus früheren Läufen")) }
        }
        return (teile + wartet(w)).joined(separator: "; ")
    }

    /// Die Antwort eines Laufs (steht beim Agenten als Ergebnis), nach derselben Logik wie `kopf`: geprüft „1 Punkt
    /// betrifft besitzer/name, 5 Neuigkeiten ohne Bezug“; nicht geprüft wie die Überschrift, nie „ohne Bezug“.
    static func zusammenfassung(_ w: Wachergebnis, projekt: String) -> String {
        guard w.geprueft else { return kopf(w, projekt: projekt) }
        let erst = String(localized: "\(w.befunde.count) Punkte betreffen \(name(projekt))") + ", "
            + String(localized: "\(w.ohneBezug.count) Neuigkeiten ohne Bezug")
        return ([erst] + wartet(w)).joined(separator: "; ")
    }

    private static func name(_ projekt: String) -> String {
        projekt.trimmingCharacters(in: .whitespaces).isEmpty ? String(localized: "dein Projekt") : projekt
    }

    private static func wartet(_ w: Wachergebnis) -> [String] {
        w.ungeprueft.isEmpty ? [] : [String(localized: "\(w.ungeprueft.count) Neuigkeiten prüft der nächste Lauf")]
    }
}

/// Ein Befund: Häkchen mit der Zusammenfassung, Stufe und „Vermutung“ als Etikett, aufklappbar mit Lösung, Fundstellen, Link.
private struct BefundZeile: View {
    let befund: Befund
    let gewaehlt: Binding<Bool>

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: Space.xs) {
                if !befund.loesung.isEmpty {
                    Text("Lösung").font(.callout.weight(.semibold))
                    Text(befund.loesung).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                Text("Fundstellen").font(.callout.weight(.semibold))
                if befund.fundstellen.isEmpty {
                    Text("Claude hat keine Stelle im Projekt genannt.").font(.callout).foregroundStyle(.secondary)
                } else {
                    ForEach(Array(befund.fundstellen.enumerated()), id: \.offset) { _, s in
                        Text(s.zeile.map { "\(s.pfad):\($0)" } ?? s.pfad).font(.callout.monospaced()).textSelection(.enabled)
                    }
                }
                Link(destination: befund.link) {
                    Label(befund.neuigkeit, systemImage: "arrow.up.right.square")
                }
                .help(befund.link.absoluteString)
            }
            .padding(.vertical, Space.xs)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Toggle(isOn: gewaehlt) {
                    Text(befund.zusammenfassung).fixedSize(horizontal: false, vertical: true)
                }
                .toggleStyle(.checkbox)
                .accessibilityLabel(befund.belegt ? "\(befund.zusammenfassung), \(befund.stufe.name)"
                                    : String(localized: "\(befund.zusammenfassung), \(befund.stufe.name), Vermutung"))
                Spacer(minLength: Space.sm)
                Etikett(text: befund.stufe.name, farbe: befund.stufe.farbe)
                if !befund.belegt {
                    Etikett(text: String(localized: "Vermutung"), farbe: .secondary)
                        .help("Claude hat keine Datei mit einer Zeile genannt, die es im Projekt gibt")
                }
            }
        }
    }
}

/// Ein kleines Etikett in Systemfarbe.
private struct Etikett: View {
    let text: String
    let farbe: Color

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(farbe)
            .padding(.horizontal, Space.sm)
            .padding(.vertical, 2)
            .background(farbe.opacity(0.15), in: Capsule())
            .accessibilityHidden(true)
    }
}

/// Neuigkeiten als Links mit ihrer Kennung („besitzer/name#12“).
private struct NeuigkeitenListe: View {
    let neuigkeiten: [Neuigkeit]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(neuigkeiten) { n in
                HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                    Link(n.titel, destination: n.link).help(n.link.absoluteString)
                    Text(n.id).font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, Space.xs)
    }
}

extension Dringlichkeitsstufe {
    var name: String {
        switch self {
        case .brichtJetzt: String(localized: "Bricht jetzt")
        case .brichtBald: String(localized: "Bricht mit nächster Version")
        case .textVeraltet: String(localized: "Text veraltet")
        case .hinweis: String(localized: "Hinweis")
        }
    }

    var farbe: Color {
        switch self {
        case .brichtJetzt: .red
        case .brichtBald: .orange
        case .textVeraltet: .blue
        case .hinweis: .secondary
        }
    }
}
