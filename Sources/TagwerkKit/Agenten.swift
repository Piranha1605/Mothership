import Foundation

/// Was ein Agent darf (S-030). Ohne Erlaubnis sieht und tut er nichts davon.
public enum Agentenrecht: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Termine der nächsten sieben Tage lesen.
    case termine
    /// Offene Aufgaben lesen.
    case aufgaben
    /// Notizen lesen (Titel und Text).
    case notizen
    /// Im Internet suchen (über die Internet-Pforte, S-034).
    case internet
    /// Ordner, die die Person ihm zeigt (S-033).
    case dateien
    /// Neue E-Mails aus dem eingetragenen Postfach lesen und Aufgaben vorschlagen (S-032).
    case mails
    /// Quellen auf GitHub beobachten und für das Projekt auswerten.
    case quellen
    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .termine: String(localized: "Termine lesen")
        case .aufgaben: String(localized: "Aufgaben lesen")
        case .notizen: String(localized: "Notizen lesen")
        case .internet: String(localized: "Im Internet suchen")
        case .dateien: String(localized: "Dateien ordnen")
        case .mails: String(localized: "E-Mails lesen")
        case .quellen: String(localized: "Quellen beobachten")
        }
    }
}

/// Was ein Quellen-Agent beobachtet: GitHub-Repos, das eigene Projekt, der Schwerpunkt und die Liste für Vorschläge.
public struct Beobachtung: Codable, Equatable, Sendable {
    public var quellen: [Quellrepo]
    /// Das eigene Projekt ("besitzer/name").
    public var projekt: String
    /// Der Ordner im Projekt, auf den es ankommt.
    public var schwerpunkt: String
    /// Die Liste in Erinnerungen, in die Vorschläge kommen.
    public var liste: String

    public init(quellen: [Quellrepo], projekt: String, schwerpunkt: String, liste: String) {
        self.quellen = quellen; self.projekt = projekt; self.schwerpunkt = schwerpunkt; self.liste = liste
    }

    /// Vorbelegung eines neuen Agenten dieser Art; alles änderbar.
    public static let vorlage = Beobachtung(
        quellen: [Quellrepo(name: "Lint-Free-Technology/uix", pullRequests: true),
                  Quellrepo(name: "home-assistant/frontend", pullRequests: true),
                  Quellrepo(name: "home-assistant/core", pullRequests: false)],
        projekt: "Piranha1605/glaswerk-styler", schwerpunkt: "custom_components/glaswerk", liste: "HATS")
}

/// Wann ein Agent von selbst läuft.
public enum Agentenstart: Codable, Equatable, Sendable {
    case vonHand
    case taeglich(stunde: Int, minute: Int)
    case beimStart
}

/// Ein Agent: ein Auftrag in Worten, ein Modell, eine Zeit und Erlaubnisse.
public struct Agent: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var auftrag: String
    /// Kennung des Modells (S-028); nil heißt: das Modell für den Chat.
    public var modell: String?
    public var start: Agentenstart
    public var rechte: Set<Agentenrecht>
    /// Ausgeschaltet läuft er nur von Hand.
    public var an: Bool
    /// Ein mitgelieferter Agent (Morgenüberblick, S-031).
    public var mitgeliefert: Bool
    /// Die Ordner, die die Person ihm freigegeben hat (S-033), als Lesezeichen des Mac.
    public var ordner: [Data] = []
    /// Was der Agent beobachtet, nur mit der Erlaubnis „Quellen beobachten“.
    public var beobachtung: Beobachtung?

    public init(id: UUID = UUID(), name: String, auftrag: String, modell: String? = nil, start: Agentenstart = .vonHand,
                rechte: Set<Agentenrecht> = [], an: Bool = true, mitgeliefert: Bool = false) {
        self.id = id; self.name = name; self.auftrag = auftrag; self.modell = modell; self.start = start
        self.rechte = rechte; self.an = an; self.mitgeliefert = mitgeliefert
    }

    private enum CodingKeys: String, CodingKey { case id, name, auftrag, modell, start, rechte, an, mitgeliefert, ordner, beobachtung }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        auftrag = try c.decode(String.self, forKey: .auftrag)
        modell = try? c.decodeIfPresent(String.self, forKey: .modell)
        start = (try? c.decodeIfPresent(Agentenstart.self, forKey: .start)) ?? .vonHand
        rechte = Set(((try? c.decodeIfPresent([String].self, forKey: .rechte)) ?? []).compactMap(Agentenrecht.init(rawValue:)))
        an = (try? c.decodeIfPresent(Bool.self, forKey: .an)) ?? true
        mitgeliefert = (try? c.decodeIfPresent(Bool.self, forKey: .mitgeliefert)) ?? false
        ordner = (try? c.decodeIfPresent([Data].self, forKey: .ordner)) ?? []
        beobachtung = try? c.decodeIfPresent(Beobachtung.self, forKey: .beobachtung)
    }
}

/// Die gespeicherten Agenten; ein unlesbarer Eintrag kostet nur sich selbst.
public struct Agentenliste: Codable, Equatable, Sendable {
    public var agenten: [Agent]
    public init(_ agenten: [Agent] = []) { self.agenten = agenten }

    private struct Vielleicht: Decodable {
        let agent: Agent?
        init(from decoder: any Decoder) throws { agent = try? Agent(from: decoder) }
    }

    public init(from decoder: any Decoder) throws {
        agenten = ((try? decoder.singleValueContainer().decode([Vielleicht].self)) ?? []).compactMap(\.agent)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(agenten)
    }
}

/// Was die Person hat; ein Agent bekommt davon nur, was er darf.
public struct Agentendaten: Sendable {
    public var termine: [Termin]
    public var aufgaben: [Aufgabe]
    /// Titel und Text jeder Notiz.
    public var notizen: [(titel: String, text: String)]
    /// Erlaubt, aber der Mac lässt Mothership nicht daran (kein Zugriff auf Kalender oder Erinnerungen, Internet aus).
    public var ohneZugriff: Set<Agentenrecht> = []
    /// Was die Recherche gefunden hat (S-034), nur mit der Erlaubnis „Im Internet suchen“.
    public var fundstellen: [Fundstelle] = []
    /// Die Suche ging nicht (offline, Fehler der Wikipedia).
    public var rechercheFehlgeschlagen = false

    public init(termine: [Termin] = [], aufgaben: [Aufgabe] = [], notizen: [(String, String)] = []) {
        self.termine = termine; self.aufgaben = aufgaben; self.notizen = notizen.map { (titel: $0.0, text: $0.1) }
    }
}

/// Was ein Lauf tut. Der Morgenüberblick fasst immer den Tag zusammen, gleich welche Erlaubnisse gespeichert sind.
public enum Agentenarbeit: Sendable, Equatable {
    case morgenueberblick
    case dateienOrdnen
    case mailsDurchsehen
    case antworten
    case quellenBeobachten
}

public enum Agentenpruefung {
    public static func darf(_ agent: Agent, _ recht: Agentenrecht) -> Bool { agent.rechte.contains(recht) }

    /// Was der Agent bei einem Lauf tut. „Dateien ordnen“ und „E-Mails“ sind eigene Arbeiten, keine Datenquellen.
    public static func arbeit(_ agent: Agent) -> Agentenarbeit {
        if Morgenueberblick.istMorgenueberblick(agent) { return .morgenueberblick }
        if agent.rechte.contains(.quellen) { return .quellenBeobachten }
        if agent.rechte.contains(.dateien) { return .dateienOrdnen }
        if agent.rechte.contains(.mails) { return .mailsDurchsehen }
        return .antworten
    }

    /// Welche Erlaubnisse die Seite Agenten anbietet: dem Morgenüberblick nur die zum Lesen.
    public static func angeboten(_ agent: Agent) -> [Agentenrecht] {
        Morgenueberblick.istMorgenueberblick(agent) ? Agentenrecht.allCases.filter { ![.dateien, .mails, .quellen].contains($0) } : Agentenrecht.allCases
    }

    /// Der Agent ohne gespeicherte Erlaubnisse, die er nicht (mehr) haben kann; beim Morgenüberblick auch ohne Ordner.
    public static func bereinigt(_ agent: Agent) -> Agent {
        var a = agent
        a.rechte = a.rechte.intersection(angeboten(agent))
        if Morgenueberblick.istMorgenueberblick(agent) { a.ordner = [] }
        return a
    }

    /// Läuft der Agent jetzt von selbst? Täglich: einmal am Tag, sobald die Uhrzeit erreicht ist.
    /// `zuletzt`: der letzte gelungene Lauf. `geplantAb`: seit wann die Zeit so eingestellt ist (danach zählt erst der
    /// nächste Termin).
    public static func faellig(_ agent: Agent, zuletzt: Date?, geplantAb: Date? = nil, jetzt: Date,
                               kalender: Calendar = Monatsraster.kalender()) -> Bool {
        // .nextTime: gibt es die Uhrzeit wegen der Sommerzeit nicht, gilt die nächste (02:30 wird 03:00).
        guard agent.an, case .taeglich(let stunde, let minute) = agent.start,
              let heuteUm = kalender.date(bySettingHour: stunde, minute: minute, second: 0, of: jetzt, matchingPolicy: .nextTime)
        else { return false }
        guard !(jetzt < heuteUm) else { return false }
        if let geplantAb, !(geplantAb < heuteUm), !(jetzt < geplantAb) { return false }
        // Ein Lauf „in der Zukunft“ (die Uhr wurde zurückgestellt) zählt nicht.
        guard let zuletzt, !(jetzt < zuletzt) else { return true }
        return zuletzt < heuteUm
    }

    /// Läuft der Agent, wenn Mothership startet?
    public static func beimStart(_ agent: Agent) -> Bool { agent.an && agent.start == .beimStart }

    /// Was zum Speichern fehlt, als Satz; nil, wenn nichts fehlt.
    public static func fehlt(_ agent: Agent) -> String? {
        if agent.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return String(localized: "Gib dem Agenten einen Namen.") }
        if agent.auftrag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return String(localized: "Sag dem Agenten in Worten, was er tun soll.") }
        return nil
    }
}

/// Der Rahmen für die KI: der Auftrag und nur die Daten, die der Agent sehen darf.
public enum Agentenkontext {
    public static let notizGrenze = 20
    public static let notizText = 400

    public static func anweisungen(_ agent: Agent, daten: Agentendaten, jetzt: Date, kalender: Calendar = Monatsraster.kalender()) -> String {
        var zeilen = [
            "Du bist „\(agent.name)“, ein Agent in Mothership auf dem Mac der Person. Antworte kurz und klar, ohne Fachwörter.",
            Textsprache.antwortSprache,
            "Erfinde nichts. Du kannst nichts anlegen, ändern oder löschen; du schlägst nur vor.",
        ]
        let gesperrt = Agentenrecht.allCases.filter { [.termine, .aufgaben, .notizen].contains($0) && !agent.rechte.contains($0) }
        if !gesperrt.isEmpty {
            zeilen.append("Du hast keinen Zugriff auf: " + gesperrt.map { $0 == .termine ? "Termine" : $0 == .aufgaben ? "Aufgaben" : "Notizen" }
                .joined(separator: ", ") + ". Sag das, wenn der Auftrag sie braucht.")
        }
        zeilen.append(Erkennungsrahmen.datumszeilen(jetzt: jetzt, kalender: kalender))
        let termine = agent.rechte.contains(.termine) && !daten.ohneZugriff.contains(.termine)
        let aufgaben = agent.rechte.contains(.aufgaben) && !daten.ohneZugriff.contains(.aufgaben)
        if agent.rechte.contains(.termine), !termine {
            zeilen.append("Der Agent dürfte Termine lesen, aber auf diesem Mac darf Mothership den Kalender gerade nicht lesen. Sag das, statt „keine Termine“ zu antworten.")
        }
        if agent.rechte.contains(.aufgaben), !aufgaben {
            zeilen.append("Der Agent dürfte Aufgaben lesen, aber auf diesem Mac darf Mothership die Erinnerungen gerade nicht lesen. Sag das, statt „keine Aufgaben“ zu antworten.")
        }
        if termine || aufgaben {
            // Termine und Aufgaben im selben Format wie der Chat (S-024); die Teile, die er nicht darf oder nicht hat, weg.
            let ganz = Chatkontext.anweisungen(jetzt: jetzt, termine: termine ? daten.termine : [], aufgaben: aufgaben ? daten.aufgaben : [],
                                               sprache: .deutsch, kalender: kalender)
            var teile = ganz.components(separatedBy: "\n\n")
            if !termine { teile.removeAll { $0.hasPrefix("Termine") } }
            if !aufgaben { teile.removeAll { $0.hasPrefix("Offene Aufgaben") } }
            zeilen += teile.dropFirst().map { "\n" + $0 }
        }
        if agent.rechte.contains(.internet) {
            if daten.ohneZugriff.contains(.internet) {
                zeilen.append("Der Agent dürfte im Internet suchen, aber die Recherche ist in Mothership nicht erlaubt (Einstellungen > Internet). Sag das.")
            } else {
                zeilen.append("\n" + Recherche.fuerAgenten(daten.fundstellen, fehlgeschlagen: daten.rechercheFehlgeschlagen))
            }
        }
        if agent.rechte.contains(.notizen) {
            zeilen.append("\nNotizen:")
            for n in daten.notizen.prefix(notizGrenze) { zeilen.append("- \(n.titel): \(n.text.prefix(notizText))") }
            if daten.notizen.isEmpty { zeilen.append("- keine") }
        }
        return zeilen.joined(separator: "\n")
    }
}
