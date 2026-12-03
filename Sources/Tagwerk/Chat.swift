import AppKit
import FoundationModels
import SwiftUI
import TagwerkKit

/// Der KI-Chat in der rechten Spalte (S-024).
@Observable
final class ChatModell {
    private(set) var nachrichten: [Nachricht] = []
    /// Die KI arbeitet gerade (bis zum ersten Wort: „Denkt nach“).
    private(set) var denkt = false
    /// Die KI schreibt gerade ihre Antwort.
    private(set) var schreibt = false
    private(set) var fehler: String?
    var eingabe = ""
    /// ⌥⌘K: der Wunsch, ins Eingabefeld zu springen; das Feld meldet in `imFeld`, dass es den Fokus hat.
    var fokusWunsch = false
    var imFeld = false

    /// Wer antwortet; wechselt mit dem Modell für den Chat (S-028), dann beginnt ein neuer Chat.
    @ObservationIgnored var anbieter: KIAnbieter {
        didSet {
            guard anbieter !== oldValue else { return }
            // Ein anderes Modell beginnt einen neuen Chat; was die Person gerade tippt, bleibt.
            let entwurf = eingabe
            let hatteVerlauf = !nachrichten.isEmpty
            neuerChat()
            eingabe = entwurf
            if hatteVerlauf { AccessibilityNotification.Announcement(String(localized: "Anderes Modell, neuer Chat")).post() }
        }
    }
    @ObservationIgnored private var laufend: Task<Void, Never>?
    /// Zählt die Anfragen; nur die jüngste darf den Zustand am Ende zurücksetzen (nicht eine abgebrochene).
    @ObservationIgnored private var lauf = 0

    init(anbieter: KIAnbieter) { self.anbieter = anbieter }

    var beschaeftigt: Bool { denkt || schreibt }

    static func bereinigt(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Schickt die Eingabe ab. `rahmen` (Termine, Aufgaben, Sprache) wird nur zu Beginn eines Chats gebraucht.
    func senden(_ text: String? = nil, rahmen: () -> String) {
        let frage = Self.bereinigt(text ?? eingabe)
        guard !frage.isEmpty, !beschaeftigt else { return }
        // Nachrichten von Agenten (mit Überschrift) zählen nicht: der Rahmen kommt mit der ersten eigenen Frage.
        let neuerChat = !nachrichten.contains { $0.ueberschrift == nil }
        eingabe = ""
        fehler = nil
        nachrichten.append(Nachricht(rolle: .person, text: frage))
        let anweisungen = neuerChat ? rahmen() : ""
        // Einmal gelesen: so meint „morgen“ denselben Tag, auch kurz vor Mitternacht.
        let jetzt = Date.now
        lauf += 1
        let meinLauf = lauf
        denkt = true
        AccessibilityNotification.Announcement(String(localized: "KI denkt nach")).post()
        laufend = Task { [weak self] in
            guard let anbieter = self?.anbieter else { return }
            // Erst schauen, ob die Person etwas anlegen möchte; dann eine Karte statt einer Antwort (S-025).
            // Fragen gehen gleich an den Chat, ohne auf die Erkennung zu warten.
            if Satzerkennung.koennteEintragSein(frage),
               let erkennung = try? await anbieter.erkennen(frage, jetzt: jetzt),
               let vorschlag = Satzerkennung.vorschlag(aus: erkennung, jetzt: jetzt) {
                guard let self, meinLauf == lauf else { return }
                nachrichten.append(Nachricht(rolle: .ki, text: vorschlag.frage, vorschlag: vorschlag))
                denkt = false
                AccessibilityNotification.Announcement(String(localized: "Vorschlag bereit")).post()
                return
            }
            guard !Task.isCancelled else { return }
            let strom = anbieter.antworten(frage: frage, anweisungen: anweisungen, neuerChat: neuerChat)
            var antwortID: UUID?
            var fertig = false
            do {
                for try await text in strom {
                    guard let self else { return }
                    if let id = antwortID, let i = nachrichten.firstIndex(where: { $0.id == id }) {
                        nachrichten[i].text = text
                    } else {
                        let neu = Nachricht(rolle: .ki, text: text)
                        antwortID = neu.id
                        nachrichten.append(neu)
                        denkt = false
                        schreibt = true
                    }
                }
                fertig = !Task.isCancelled
            } catch let fehler as KIFehler {
                self?.fehler = fehler.satz
            } catch {
                if !Task.isCancelled { self?.fehler = KIFehler.anderer.satz }
            }
            guard let self, meinLauf == lauf else { return }
            if fertig, antwortID == nil { self.fehler = KIFehler.anderer.satz }
            denkt = false
            schreibt = false
            if fertig, antwortID != nil { AccessibilityNotification.Announcement(String(localized: "Antwort fertig")).post() }
        }
    }

    /// Recherche (S-034): erst die Wikipedia (über die Internet-Pforte), dann antwortet die KI nur daraus, mit Quellen.
    /// Ohne KI stehen die Anfänge der Artikel da. Eine eigene Sitzung: der Chat-Verlauf bleibt, wie er ist.
    var rechercheModus = false { didSet { if rechercheModus { wikiModus = false } } }
    /// S-092: „Wiki fragen“: die nächste Frage geht ans Wiki (schließt die Recherche aus und umgekehrt).
    var wikiModus = false { didSet { if wikiModus { rechercheModus = false } } }

    /// `imModusBleiben`: ohne KI gibt es nur die Recherche; dann bleibt der Modus an.
    func recherchieren(_ text: String? = nil, suchen: @escaping (String) async throws -> [Fundstelle], anbieter: KIAnbieter?,
                       imModusBleiben: Bool = false) {
        let frage = Self.bereinigt(text ?? eingabe)
        guard !frage.isEmpty, !beschaeftigt else { return }
        eingabe = ""
        fehler = nil
        rechercheModus = imModusBleiben
        nachrichten.append(Nachricht(rolle: .person, text: frage, ueberschrift: "Recherche"))
        lauf += 1
        let meinLauf = lauf
        denkt = true
        AccessibilityNotification.Announcement(String(localized: "Sucht in der Wikipedia")).post()
        laufend = Task { [weak self] in
            let funde: [Fundstelle]
            do {
                funde = try await suchen(Recherche.suchbegriffe(frage))
            } catch {
                guard let self, meinLauf == lauf else { return }
                self.fehler = switch error as? InternetFehler {
                case .nichtErlaubt: String(localized: "Die Recherche ist nicht erlaubt. Erlauben kannst du sie in den Einstellungen unter Internet.")
                case .keineVerbindung: String(localized: "Keine Verbindung zum Internet. Versuch es gleich noch einmal.")
                case .abgebrochen: nil
                default: String(localized: "Die Wikipedia hat nicht geantwortet. Versuch es noch einmal.")
                }
                denkt = false
                return
            }
            guard let self, meinLauf == lauf, !Task.isCancelled else { return }
            var antwort = Nachricht(rolle: .ki, text: Recherche.ohneKI(funde), ueberschrift: "Recherche")
            antwort.quellen = funde.map(\.quelle)
            if let anbieter, !funde.isEmpty {
                do {
                    for try await teil in anbieter.antworten(frage: frage, anweisungen: Recherche.anweisungen(funde), neuerChat: true) {
                        guard meinLauf == lauf else { return }
                        antwort.text = teil
                        if let i = nachrichten.firstIndex(where: { $0.id == antwort.id }) {
                            nachrichten[i].text = teil
                        } else {
                            nachrichten.append(antwort)
                            denkt = false
                            schreibt = true
                        }
                    }
                } catch {
                    // Die KI ging nicht: dann die Anfänge der Artikel selbst, mit einem Satz dazu.
                    antwort.text = Recherche.ohneKI(funde)
                    if !Task.isCancelled { self.fehler = String(localized: "Die KI konnte nicht antworten; hier stehen die Anfänge der Artikel.") }
                }
            }
            guard meinLauf == lauf else { return }
            if let i = nachrichten.firstIndex(where: { $0.id == antwort.id }) { nachrichten[i] = antwort } else { nachrichten.append(antwort) }
            denkt = false
            schreibt = false
            AccessibilityNotification.Announcement(funde.count == 1 ? String(localized: "Recherche fertig, 1 Quelle")
                                                                    : String(localized: "Recherche fertig, \(funde.count) Quellen")).post()
        }
    }

    /// S-092: „Wiki fragen“: die KI bekommt das Inhaltsverzeichnis und die passenden Seiten und antwortet nur daraus.
    /// Ohne KI (oder wenn die Seiten nicht zu Claude dürfen) stehen die passenden Seiten da. Eine eigene Sitzung.
    func wikiFragen(_ text: String? = nil, kontext: (String) -> WikiFrageKontext?, anbieter: KIAnbieter?, claude: Bool) {
        let frage = Self.bereinigt(text ?? eingabe)
        guard !frage.isEmpty, !beschaeftigt else { return }
        eingabe = ""
        fehler = nil
        nachrichten.append(Nachricht(rolle: .person, text: frage, ueberschrift: "Wiki"))
        guard let k = kontext(frage) else {
            fehler = String(localized: "Das Wiki ist nicht bereit. Wähle den Wiki-Ordner auf der Seite Wiki.")
            return
        }
        var antwort = Nachricht(rolle: .ki, text: k.ohneKI, ueberschrift: "Wiki")
        antwort.belege = k.treffer
        var anbieter = anbieter
        // S-087: Seiten mit „cloud: false“, aus dem privaten Ordner oder mit Schlüsseln gehen nie zu Claude.
        if claude, let grund = Cloudsperre.pruefen(frage, quellen: k.quellen) {
            fehler = grund.satz
            anbieter = nil
        }
        guard let anbieter else {
            nachrichten.append(antwort)
            AccessibilityNotification.Announcement(String(localized: "Passende Seiten im Wiki")).post()
            return
        }
        lauf += 1
        let meinLauf = lauf
        denkt = true
        AccessibilityNotification.Announcement(String(localized: "Sucht im Wiki")).post()
        laufend = Task { [weak self] in
            do {
                for try await teil in anbieter.antworten(frage: frage, anweisungen: k.anweisungen, neuerChat: true) {
                    guard let self, meinLauf == lauf else { return }
                    antwort.text = teil
                    if let i = nachrichten.firstIndex(where: { $0.id == antwort.id }) {
                        nachrichten[i].text = teil
                    } else {
                        nachrichten.append(antwort)
                        denkt = false
                        schreibt = true
                    }
                }
                guard !Task.isCancelled else { return }
                antwort.belege = Wikifrage.belege(antwort.text, dateien: k.dateien)
                antwort.wikiFrage = frage
            } catch {
                guard let self, meinLauf == lauf, !Task.isCancelled else { return }
                antwort.text = k.ohneKI
                antwort.belege = k.treffer
                self.fehler = (error as? KIFehler).map { $0.satz }
                    ?? String(localized: "Die KI konnte nicht antworten; hier stehen die passenden Seiten.")
            }
            guard let self, meinLauf == lauf else { return }
            if let i = nachrichten.firstIndex(where: { $0.id == antwort.id }) { nachrichten[i] = antwort } else { nachrichten.append(antwort) }
            denkt = false
            schreibt = false
            AccessibilityNotification.Announcement(String(localized: "Antwort aus dem Wiki fertig")).post()
        }
    }

    /// S-107: die Dateien, zu denen die nächste Frage geht („KI fragen“ auf der Seite Dateien).
    var dateien: [URL] = []
    /// S-107: das Lesen der Dateien vor der Frage (der Selbsttest wartet darauf).
    @ObservationIgnored var dateienLesen: Task<Void, Never>?

    /// S-107: eine Frage zu Dateien. `gelesen`: was die KI bekommt (Namen); `hinweis`: was sie nicht bekommt und warum.
    /// Ohne Anbieter oder ohne lesbare Datei bleibt es beim Hinweis. Eine eigene Sitzung, wie „Wiki fragen“.
    func zuDateienFragen(_ frage: String, anweisungen: String, gelesen: [String], hinweis: String?, anbieter: KIAnbieter?) {
        guard !frage.isEmpty, !beschaeftigt else { return }
        eingabe = ""
        var person = Nachricht(rolle: .person, text: frage)
        person.gelesen = gelesen
        nachrichten.append(person)
        fehler = hinweis
        guard let anbieter, !gelesen.isEmpty else {
            if fehler == nil { fehler = String(localized: "Die KI kann gerade keine Dateien lesen.") }
            return
        }
        lauf += 1
        let meinLauf = lauf
        denkt = true
        AccessibilityNotification.Announcement(String(localized: "KI liest die Dateien")).post()
        laufend = Task { [weak self] in
            var antwort = Nachricht(rolle: .ki, text: "")
            antwort.gelesen = gelesen
            do {
                for try await teil in anbieter.antworten(frage: frage, anweisungen: anweisungen, neuerChat: true) {
                    guard let self, meinLauf == lauf else { return }
                    antwort.text = teil
                    if let i = nachrichten.firstIndex(where: { $0.id == antwort.id }) {
                        nachrichten[i].text = teil
                    } else {
                        nachrichten.append(antwort)
                        denkt = false
                        schreibt = true
                    }
                }
            } catch {
                guard let self, meinLauf == lauf, !Task.isCancelled else { return }
                self.fehler = (error as? KIFehler).map { $0.satz } ?? KIFehler.anderer.satz
            }
            guard let self, meinLauf == lauf else { return }
            denkt = false
            schreibt = false
            AccessibilityNotification.Announcement(String(localized: "Antwort fertig")).post()
        }
    }

    /// Eine Nachricht eines Agenten (Morgenüberblick, S-031): mit Überschrift, ohne den Chat zu stören.
    /// Eine frühere Nachricht mit derselben Überschrift von heute wird ersetzt (kein doppelter Morgenüberblick). Läuft
    /// gerade eine Antwort oder wartet ein Vorschlag, kommt sie davor, damit Antwort und Vorschlag unten bleiben.
    func agentNachricht(_ text: String, ueberschrift: String, quellen: [Quelle] = []) {
        nachrichten.removeAll { $0.ueberschrift == ueberschrift && Calendar.current.isDateInToday($0.zeit) }
        var neu = Nachricht(rolle: .ki, text: text, ueberschrift: ueberschrift)
        neu.quellen = quellen
        if beschaeftigt, let i = nachrichten.lastIndex(where: { $0.rolle == .person }) {
            nachrichten.insert(neu, at: i)
        } else if offenerVorschlag != nil {
            nachrichten.insert(neu, at: nachrichten.count - 1)
        } else {
            nachrichten.append(neu)
        }
    }

    /// „Stopp“: die Antwort bleibt, so weit sie war.
    func stoppen() {
        laufend?.cancel()
        laufend = nil
        lauf += 1
        denkt = false
        schreibt = false
    }

    /// Die jüngste Nachricht, wenn sie ein offener Vorschlag ist: nur für sie gelten Return und das Menü.
    var offenerVorschlag: Nachricht? {
        guard let letzte = nachrichten.last, letzte.vorschlag != nil, letzte.stand == .offen else { return nil }
        return letzte
    }

    /// Was aus einem Vorschlag wurde. Mit `undo` stellt ⌘Z den vorigen Stand wieder her, zusammen mit dem Anlegen.
    func stand(_ neu: Nachricht.Stand, fuer id: UUID, undo: UndoManager? = nil) {
        guard let i = nachrichten.firstIndex(where: { $0.id == id }), nachrichten[i].stand != neu else { return }
        let alt = nachrichten[i].stand
        nachrichten[i].stand = neu
        undo?.registerUndo(withTarget: self) { [weak undo] chat in chat.stand(alt, fuer: id, undo: undo) }
    }

    func neuerChat() {
        stoppen()
        rechercheModus = false
        wikiModus = false
        dateien = []
        nachrichten = []
        fehler = nil
        eingabe = ""
    }
}

extension AppModel {
    /// Der Rahmen für die KI zu Beginn eines Chats: Termine der nächsten sieben Tage (eigens geholt, auch über das
    /// Monatsende), offene Aufgaben, die gewählte Sprache.
    func chatRahmen() -> String {
        let bereich = Chatkontext.zeitraum(jetzt: .now, kalender: kalender)
        let woche = zugriff[.kalender] == .erlaubt ? ((try? speicher.termine(von: bereich.start, bis: bereich.end)) ?? []) : []
        return Chatkontext.anweisungen(jetzt: .now, termine: woche, aufgaben: zugriff[.erinnerungen] == .erlaubt ? aufgaben : [],
                                       sprache: ki.einstellungen.sprache, kalender: kalender)
    }

    /// „Anlegen“ auf einer Karte im Chat: über dieselben Wege wie von Hand, mit Rückgängig. Ein offenes Formular
    /// der Person bleibt dabei unberührt. Gibt den neuen Stand der Karte zurück: angelegt oder warum nicht.
    func vorschlagAnlegen(_ vorschlag: EintragVorschlag, undo: UndoManager?) -> Nachricht.Stand {
        switch vorschlag {
        case .termin(var termin):
            if let fehler = eintragsFehler(.kalender) { return .fehlgeschlagen(fehler) }
            guard let erster = kalenderListe.first else { return .fehlgeschlagen(String(localized: "Es gibt keinen Kalender, in den Mothership eintragen darf.")) }
            termin.kalenderID = erster.id
            termin.kalender = erster.titel
            guard let neu = try? terminEintragen(termin, undo: undo) else {
                return .fehlgeschlagen(String(localized: "Der Termin konnte nicht angelegt werden. Versuch es noch einmal."))
            }
            return .angelegt(neu.id)
        case .aufgabe(var aufgabe):
            if let fehler = eintragsFehler(.erinnerungen) { return .fehlgeschlagen(fehler) }
            guard let erste = erinnerungsListen.first else { return .fehlgeschlagen(String(localized: "Es gibt keine Liste in den Erinnerungen, in die Mothership eintragen darf.")) }
            aufgabe.listeID = erste.id
            aufgabe.liste = erste.titel
            guard let neu = try? aufgabeEintragen(aufgabe, undo: undo) else {
                return .fehlgeschlagen(String(localized: "Die Aufgabe konnte nicht angelegt werden. Versuch es noch einmal."))
            }
            return .angelegt(neu.id)
        }
    }

    /// „Anlegen“ (Knopf, Return im leeren Feld, Menü): legt an und merkt sich den Stand auf der Karte.
    func vorschlagBestaetigen(_ nachricht: Nachricht? = nil, undo: UndoManager? = Hauptfenster.undo) {
        guard let karte = nachricht ?? chat.offenerVorschlag, let vorschlag = karte.vorschlag else {
            hinweis = String(localized: "Im Chat wartet kein Vorschlag.")
            return
        }
        let neu = vorschlagAnlegen(vorschlag, undo: undo)
        if case .angelegt = neu {
            chat.stand(neu, fuer: karte.id, undo: undo)
            AccessibilityNotification.Announcement(vorschlag.istTermin ? String(localized: "Termin angelegt")
                                                                       : String(localized: "Aufgabe angelegt")).post()
        } else {
            chat.stand(neu, fuer: karte.id)
        }
    }

    /// „Verwerfen“: nichts wird angelegt; ⌘Z holt die Karte zurück.
    func vorschlagVerwerfen(_ nachricht: Nachricht? = nil, undo: UndoManager? = Hauptfenster.undo) {
        guard let karte = nachricht ?? chat.offenerVorschlag else {
            hinweis = String(localized: "Im Chat wartet kein Vorschlag.")
            return
        }
        chat.stand(.verworfen, fuer: karte.id, undo: undo)
        undo?.setActionName(String(localized: "Vorschlag verwerfen"))
    }

    /// „Im Kalender zeigen“ und „In den Aufgaben zeigen“: der angelegte Eintrag, gewählt.
    func vorschlagZeigen(_ vorschlag: EintragVorschlag, id: String) {
        switch vorschlag {
        case .termin(let t):
            zeige(t.beginn)
            sidebar = .kalender
            if termine.contains(where: { $0.id == id }) { ausgewaehlterTermin = id }
        case .aufgabe(let a):
            sidebar = .aufgaben
            // Nach ⌘Z und Wiederholen hat die Aufgabe eine neue Kennung; dann hilft der Titel.
            ausgewaehlteAufgabe = aufgaben.first(where: { $0.id == id })?.id ?? aufgaben.first(where: { $0.titel == a.titel })?.id
        }
    }

    /// Darstellung > KI fragen (⌥⌘K).
    func kiFragen() {
        rechteSpalteZeigen(.chat)
        chat.fokusWunsch = true
    }
}

/// Die rechte Spalte: der KI-Chat.
struct ChatAnsicht: View {
    @Environment(AppModel.self) private var model
    @FocusState private var eingabeFokus: Bool
    /// In der rechten Spalte steht der Kopf mit dem Umschalter darüber (S-041).
    var mitKopf = true

    static let beispiele = [String(localized: "Was steht heute an?"), String(localized: "Was ist diese Woche dringend?"),
                            String(localized: "Wann habe ich morgen Zeit?")]

    var body: some View {
        let chat = model.chat
        // Ohne KI geht nur die Recherche (die Anfänge der Artikel); dann bleibt der Chat dafür offen.
        let nurRecherche = model.ki.zustand != .bereit
        VStack(spacing: 0) {
            if mitKopf {
                HStack {
                    Label("KI-Chat", systemImage: "sparkles").font(.headline)
                    Spacer()
                    NeuerChatKnopf()
                }
                .padding(Space.lg)
                Divider()
            }
            // Feintuning 12: Neue Notiz, Neue Aufgabe, Neues Projekt, immer oben.
            ChatAnlegenLeiste()
            Divider()
            if nurRecherche && !chat.rechercheModus && !chat.wikiModus && chat.nachrichten.isEmpty {
                ContentUnavailableView {
                    Label("KI nicht bereit", systemImage: "sparkles")
                } description: {
                    Text(KIPruefung.satz(model.ki.zustand))
                } actions: {
                    Button("KI-Einstellungen…") {
                        model.einstellungenZeigen(.ki)
                    }
                    Button("Ohne KI in der Wikipedia nachschlagen") { model.rechercheBeginnen() }
                    Button("Ohne KI im Wiki nachschlagen") { model.wikiFragenBeginnen() }
                        .disabled(model.wiki.zustand != .bereit)
                }
                .frame(maxHeight: .infinity)
            } else {
                verlauf(chat)
                Divider()
                eingabe(chat)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Escape bricht eine Antwort ab, wo immer der Fokus im Chat ist.
        .onExitCommand { chat.stoppen() }
        // ⌥⌘K: der Wunsch kann kommen, bevor die Spalte zu sehen ist; dann gilt er, sobald sie da ist.
        .task(id: chat.fokusWunsch) {
            guard chat.fokusWunsch else { return }
            try? await Task.sleep(for: .milliseconds(150))
            eingabeFokus = true
            chat.fokusWunsch = false
        }
        .onChange(of: eingabeFokus) { _, neu in chat.imFeld = neu }
    }

    private func verlauf(_ chat: ChatModell) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.md) {
                if chat.nachrichten.isEmpty {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        Text("Frag mich nach deinen Terminen und Aufgaben.").foregroundStyle(.secondary)
                        // Feintuning 12: die Schnellauswahl lässt sich ändern (Rechtsklick oder „Bearbeiten …“).
                        ForEach(Array(model.schnellauswahl.enumerated()), id: \.offset) { index, beispiel in
                            Button(beispiel) {
                                model.chatSenden(beispiel)
                            }
                            .buttonStyle(.bordered)
                            .contextMenu {
                                Button("Schnellauswahl bearbeiten …") { model.schnellauswahlBearbeiten = true }
                                Button("Löschen", role: .destructive) { model.schnellauswahl.remove(at: index) }
                            }
                        }
                        Button("Bearbeiten …", systemImage: "pencil") { model.schnellauswahlBearbeiten = true }
                            .buttonStyle(.borderless)
                            .font(.callout)
                            .help("Die Fragen der Schnellauswahl ändern, hinzufügen oder löschen")
                    }
                }
                ForEach(chat.nachrichten) { nachricht in
                    Sprechblase(nachricht: nachricht)
                    if let vorschlag = nachricht.vorschlag {
                        VorschlagKarte(nachricht: nachricht, vorschlag: vorschlag)
                    }
                }
                if chat.denkt { DenkAnzeige() }
                if let fehler = chat.fehler {
                    Text(fehler).font(.callout).foregroundStyle(.red)
                }
            }
            .padding(Space.lg)
            .gridArea("chat", inset: Space.lg)
        }
        // Wächst der Text, bleibt das Ende im Blick, außer die Person hat nach oben gescrollt.
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
    }

    private func eingabe(_ chat: ChatModell) -> some View {
        @Bindable var chat = chat
        let leer = ChatModell.bereinigt(chat.eingabe).isEmpty
        let sprechen = model.sprechen
        let hoertHier = sprechen.ziel == .chat
        let nurRecherche = model.ki.zustand != .bereit
        return VStack(spacing: 0) {
        if hoertHier {
            HoertZuAnzeige(vorlaeufig: sprechen.vorlaeufig) { model.sprechenUmschalten(.chat) }
            Divider()
        } else if let fortschritt = sprechen.ladeFortschritt {
            ProgressView("Sprachpaket wird geladen …", value: fortschritt)
                .padding(.horizontal, Space.lg)
                .padding(.vertical, Space.sm)
            Divider()
        }
        // S-107: die Dateien, zu denen die nächste Frage geht.
        ChatDateienLeiste()
        HStack(alignment: .bottom, spacing: Space.sm) {
            TextField(chat.wikiModus ? "Was möchtest du im Wiki nachschlagen?"
                      : chat.rechercheModus ? "Was soll Mothership in der Wikipedia nachschlagen?" : "Frag die KI …",
                      text: $chat.eingabe, axis: .vertical)
                .lineLimit(1...5)
                .textFieldStyle(.roundedBorder)
                .focused($eingabeFokus)
                // Return im leeren Feld legt den offenen Vorschlag an; mit Text geht der Text an die KI
                // (so schickt eine Korrektur wie „nein, um 11“ nichts in den Kalender).
                .onSubmit {
                    if model.sprechen.ziel == .chat {
                        // Erst aufhören zuzuhören (mit dem halb Erkannten), dann senden.
                        Task {
                            await model.sprechen.stoppen()
                            model.chatSenden()
                        }
                    } else if ChatModell.bereinigt(chat.eingabe).isEmpty, chat.offenerVorschlag != nil {
                        model.vorschlagBestaetigen()
                    } else {
                        model.chatSenden()
                    }
                }
            WikiFragenKnopf()
            Button(chat.rechercheModus ? "Nicht im Internet suchen" : "Im Internet suchen",
                   systemImage: chat.rechercheModus ? "globe.badge.chevron.backward" : "globe") {
                // Ohne KI gibt es nur Recherche oder Wiki: dann schaltet der Knopf zurück zur Recherche.
                if nurRecherche { chat.rechercheModus = true } else { chat.rechercheModus.toggle() }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .font(.title2)
            .foregroundStyle(chat.rechercheModus ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .help(chat.rechercheModus ? "Die nächste Frage geht an die Wikipedia; noch einmal klicken: normal fragen (⇧⌘R)"
                                       : "Im Internet suchen: die nächste Frage in der Wikipedia nachschlagen, mit Quellen (⇧⌘R)")
            .accessibilityAddTraits(chat.rechercheModus ? .isSelected : [])
            // Ohne KI gibt es nur die Recherche (oder das Wiki): der Knopf bleibt an.
            .disabled(nurRecherche && chat.rechercheModus)
            Button(hoertHier ? "Nicht mehr zuhören" : "Sprechen", systemImage: hoertHier ? "mic.fill" : "mic") {
                model.sprechenUmschalten(.chat)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .font(.title2)
            .foregroundStyle(hoertHier ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
            .help(hoertHier ? "Nicht mehr zuhören (⌃⌥⌘S)" : "Sprechen statt tippen (⌃⌥⌘S)")
            Group {
                if chat.beschaeftigt {
                    Button("Stopp", systemImage: "stop.circle.fill") { chat.stoppen() }
                        .help("Antwort stoppen (⌘. oder Escape)")
                } else {
                    Button("Senden", systemImage: "arrow.up.circle.fill") {
                        model.chatSenden()
                    }
                        .disabled(leer)
                        .help("Senden (Return)")
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .font(.title2)
        }
        .padding(Space.lg)
        }
        // Geht der Chat weg, hört Mothership auch nicht mehr für ihn zu.
        .onDisappear { if sprechen.ziel == .chat { Task { await sprechen.stoppen() } } }
    }
}

/// Eine Nachricht: die eigene rechts in der Akzentfarbe, die der KI links.
private struct Sprechblase: View {
    let nachricht: Nachricht

    var body: some View {
        let eigene = nachricht.rolle == .person
        HStack {
            if eigene { Spacer(minLength: Space.section) }
            VStack(alignment: .leading, spacing: Space.xs) {
                if let ueberschrift = nachricht.ueberschrift {
                    Label(Self.titel(ueberschrift), systemImage: ueberschrift == "Recherche" ? "globe"
                          : ueberschrift == "Wiki" ? "books.vertical" : "sun.horizon").font(.headline)
                }
                if ueberWiki && !eigene {
                    WikiAntwortText(text: nachricht.text)
                } else {
                    Text(nachricht.text)
                }
                QuellenListe(quellen: nachricht.quellen)
                // S-107: welche Dateien die KI gelesen hat (unter der Frage und unter der Antwort).
                if !nachricht.gelesen.isEmpty { GeleseneDateien(namen: nachricht.gelesen, eigene: eigene) }
                if ueberWiki && !eigene { WikiBelegListe(nachricht: nachricht) }
            }
                .textSelection(.enabled)
                .padding(.horizontal, Space.md)
                .padding(.vertical, Space.sm)
                .foregroundStyle(eigene ? AnyShapeStyle(Color(nsColor: .alternateSelectedControlTextColor)) : AnyShapeStyle(.primary))
                .background(eigene ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: RoundedRectangle(cornerRadius: 12))
            if !eigene { Spacer(minLength: Space.section) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(vorlesen)
    }

    private var ueberWiki: Bool { nachricht.ueberschrift == "Wiki" }

    /// „Recherche“ und „Wiki“ sind die festen Kennungen der Recherche- und Wiki-Nachrichten; gezeigt werden sie in der
    /// Sprache der App. Andere Überschriften (die Namen der Agenten) bleiben, wie sie sind.
    static func titel(_ ueberschrift: String) -> String {
        switch ueberschrift {
        case "Recherche": String(localized: "Recherche")
        case "Wiki": String(localized: "Wiki")
        default: ueberschrift
        }
    }

    private var vorlesen: String {
        if nachricht.rolle == .person { return String(localized: "Du: \(nachricht.text)") }
        if let ueberschrift = nachricht.ueberschrift { return "\(Self.titel(ueberschrift)): \(nachricht.text)" }
        return String(localized: "KI: \(nachricht.text)")
    }
}

/// „Denkt nach“: groß und in der Akzentfarbe, damit man es nicht übersieht (der Person war das wichtig). Funken, die
/// aufleuchten und hüpfen, dazu drei Punkte, die nacheinander wachsen. Mit „Bewegung reduzieren“ ruhig.
struct DenkAnzeige: View {
    @Environment(\.accessibilityReduceMotion) private var wenigBewegung
    /// Wie schnell die Punkte weiterspringen.
    static let takt = 0.35

    var body: some View {
        HStack(spacing: Space.md) {
            Image(systemName: "sparkles")
                .font(.largeTitle)
                .foregroundStyle(.tint)
                .symbolEffect(.variableColor.iterative.reversing, options: .repeating, isActive: !wenigBewegung)
                .symbolEffect(.bounce, options: .repeating.speed(0.5), isActive: !wenigBewegung)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Denkt nach").font(.title3.weight(.semibold)).foregroundStyle(.tint)
                if !wenigBewegung {
                    TimelineView(.animation(minimumInterval: Self.takt)) { zeit in
                        let schritt = Int(zeit.date.timeIntervalSinceReferenceDate / Self.takt) % 3
                        HStack(spacing: Space.xs) {
                            ForEach(0..<3) { i in
                                Circle().fill(.tint).frame(width: Space.sm, height: Space.sm)
                                    .scaleEffect(i == schritt ? 1.3 : 0.8)
                                    .opacity(i == schritt ? 1 : 0.35)
                            }
                        }
                        .animation(.easeInOut(duration: Self.takt), value: schritt)
                    }
                }
            }
        }
        .padding(Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor.opacity(0.35)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("KI denkt nach")
    }
}

/// „Neuer Chat“ im Kopf der rechten Spalte.
struct NeuerChatKnopf: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button("Neuer Chat", systemImage: "square.and.pencil") { model.chat.neuerChat() }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Neuer Chat (⌥⇧⌘K)")
            .disabled(model.chat.nachrichten.isEmpty)
    }
}
