import Foundation

/// Wofür ein Modell da ist (S-028).
public enum Modellaufgabe: String, Codable, CaseIterable, Sendable, Identifiable {
    case chat, sprache, recherche
    /// S-090: das Wiki pflegen (Quellen einarbeiten, prüfen, fragen); ohne eigenes Modell wie der Chat.
    case wiki
    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .chat: String(localized: "Chat")
        case .sprache: String(localized: "Sprache")
        case .recherche: String(localized: "Recherche")
        case .wiki: String(localized: "Wiki")
        }
    }
}

public enum Modellherkunft: String, Codable, Sendable {
    /// Von Apple, im Mac eingebaut.
    case apple
    /// Aus einem eigenen KI-Programm auf diesem Mac (Ollama, LM Studio).
    case programm
    /// S-087: Claude über das Abo der Person (Claude Code auf diesem Mac, die Antwort kommt aus dem Internet).
    case claude
}

/// Ein Modell, das Mothership kennt.
public struct Modelleintrag: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var herkunft: Modellherkunft
    /// Größe der Modelldatei in GB; nil, wenn das Programm sie nicht sagt.
    public var groesseGB: Double?

    public init(id: String, name: String, herkunft: Modellherkunft, groesseGB: Double? = nil) {
        self.id = id; self.name = name; self.herkunft = herkunft; self.groesseGB = groesseGB
    }

    public static let appleKI = Modelleintrag(id: "apple:ki", name: String(localized: "Apple-KI"), herkunft: .apple)
    public static let appleSprache = Modelleintrag(id: "apple:sprache", name: String(localized: "Apple-Spracherkennung"), herkunft: .apple)
    /// S-087: nur da, solange die Person „Claude über dein Abo“ eingeschaltet hat.
    public static let claude = Modelleintrag(id: "claude:abo", name: String(localized: "Claude (Abo)"), herkunft: .claude)

    /// Welche Aufgaben dieses Modell übernehmen kann.
    public var kann: Set<Modellaufgabe> {
        if id == Self.appleSprache.id { return [.sprache] }
        return [.chat, .recherche, .wiki]
    }

    /// Etwa so viel Arbeitsspeicher braucht das Modell beim Antworten (etwas mehr als die Datei); nil ohne Größe.
    public var speicherGB: Int? { groesseGB.map { Int(($0 * 1.2).rounded(.up)) } }

    private enum CodingKeys: String, CodingKey { case id, name, herkunft, groesseGB }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? id
        herkunft = (try? c.decodeIfPresent(Modellherkunft.self, forKey: .herkunft)) ?? .programm
        groesseGB = try? c.decodeIfPresent(Double.self, forKey: .groesseGB)
    }
}

public enum ModellFehler: Error, Equatable, Sendable {
    /// Das Modell kann diese Aufgabe nicht (eine Sprachmodell für den Chat, ein Chatmodell fürs Sprechen).
    case kannNicht
    /// Das Modell braucht mehr Arbeitsspeicher, als die Grenze in den Einstellungen erlaubt.
    case zuGross(braucht: Int, grenze: Int)
    case unbekannt

    public var satz: String {
        switch self {
        case .kannNicht: String(localized: "Dieses Modell kann diese Aufgabe nicht übernehmen.")
        case .zuGross(let braucht, let grenze):
            String(localized: "Dieses Modell braucht etwa \(braucht) GB Arbeitsspeicher, mehr als die Grenze von \(grenze) GB. Die Grenze kannst du unten ändern.")
        case .unbekannt: String(localized: "Dieses Modell kennt Mothership nicht mehr.")
        }
    }
}

/// Die Modelle und welche Aufgabe welches hat: jede Aufgabe höchstens eins. Apples Modelle sind immer da.
public struct Modellverwaltung: Codable, Equatable, Sendable {
    public private(set) var modelle: [Modelleintrag] = [.appleKI, .appleSprache]
    /// Aufgabe -> Kennung des Modells. Fehlt eine Aufgabe, hat sie kein Modell.
    private var zuordnung: [String: String] = [Modellaufgabe.chat.rawValue: Modelleintrag.appleKI.id,
                                               Modellaufgabe.recherche.rawValue: Modelleintrag.appleKI.id,
                                               Modellaufgabe.sprache.rawValue: Modelleintrag.appleSprache.id]
    /// Die Adresse des eigenen KI-Programms; leer ohne.
    public var adresse: String = ""
    /// Wie das Programm spricht; beim „Verbindung prüfen“ erkannt.
    public var programmArt: Programmart = .ollama

    public init() {}

    public func modell(fuer aufgabe: Modellaufgabe) -> Modelleintrag? {
        // S-090: das Wiki ohne eigenes Modell nimmt das des Chats.
        if aufgabe == .wiki, zuordnung[aufgabe.rawValue] == nil { return modell(fuer: .chat) }
        return zuordnung[aufgabe.rawValue].flatMap { id in modelle.first { $0.id == id } }
    }

    /// Das Modell, das die Aufgabe selbst hat (ohne den Rückfall des Wikis auf den Chat).
    public func eigenesModell(fuer aufgabe: Modellaufgabe) -> Modelleintrag? {
        zuordnung[aufgabe.rawValue].flatMap { id in modelle.first { $0.id == id } }
    }

    public func aufgaben(von id: String) -> [Modellaufgabe] {
        Modellaufgabe.allCases.filter { zuordnung[$0.rawValue] == id }
    }

    /// Nimmt Modelle auf (gleiche Kennung: ersetzt, die Reihenfolge bleibt).
    public mutating func hinzufuegen(_ neue: [Modelleintrag]) {
        for m in neue where m.herkunft != .apple {
            if let i = modelle.firstIndex(where: { $0.id == m.id }) { modelle[i] = m } else { modelle.append(m) }
        }
    }

    /// Gibt der Aufgabe dieses Modell; das bisherige verliert sie. Nur was das Modell kann und was in die Grenze passt.
    public mutating func zuordnen(_ aufgabe: Modellaufgabe, _ id: String, grenzeGB: Int) throws(ModellFehler) {
        guard let m = modelle.first(where: { $0.id == id }) else { throw .unbekannt }
        guard m.kann.contains(aufgabe) else { throw .kannNicht }
        if let braucht = m.speicherGB, braucht > grenzeGB { throw .zuGross(braucht: braucht, grenze: grenzeGB) }
        zuordnung[aufgabe.rawValue] = id
    }

    /// Nach einer kleineren Speichergrenze: Aufgaben, deren Modell nicht mehr hineinpasst, haben keins mehr.
    /// Gibt die betroffenen Aufgaben zurück.
    @discardableResult
    public mutating func grenzeAnwenden(_ grenzeGB: Int) -> [Modellaufgabe] {
        // Nur eigene Zuordnungen (das Wiki ohne eigenes Modell folgt dem Chat von selbst).
        let zuGross = Modellaufgabe.allCases.filter { a in
            zuordnung[a.rawValue] != nil && modell(fuer: a)?.speicherGB.map { $0 > grenzeGB } == true
        }
        for a in zuGross { leeren(a) }
        return zuGross
    }

    /// Übernimmt die Modelle, die das Programm gerade hat: neue kommen dazu, verschwundene gehen mit ihren Aufgaben.
    public mutating func programmModelle(_ neue: [Modelleintrag]) {
        for alt in modelle where alt.herkunft == .programm && !neue.contains(where: { $0.id == alt.id }) { entfernen(alt.id) }
        hinzufuegen(neue)
    }

    /// Die Aufgabe hat kein Modell mehr.
    public mutating func leeren(_ aufgabe: Modellaufgabe) {
        zuordnung[aufgabe.rawValue] = nil
    }

    /// Nimmt ein Modell aus Mothership (im KI-Programm bleibt es); seine Aufgaben haben danach keins. Apples bleiben.
    public mutating func entfernen(_ id: String) {
        guard let m = modelle.first(where: { $0.id == id }), m.herkunft != .apple else { return }
        modelle.removeAll { $0.id == id }
        zuordnung = zuordnung.filter { $0.value != id }
    }

    /// S-087: Claude ist da oder nicht. Aus: Claude geht, seine Aufgaben übernimmt wieder die Apple-KI (die Voreinstellung).
    public var claudeAn: Bool { modelle.contains { $0.id == Modelleintrag.claude.id } }

    public mutating func claude(_ an: Bool) {
        if an {
            hinzufuegen([.claude])
        } else {
            let aufgaben = aufgaben(von: Modelleintrag.claude.id)
            entfernen(Modelleintrag.claude.id)
            for a in aufgaben where Modelleintrag.appleKI.kann.contains(a) { zuordnung[a.rawValue] = Modelleintrag.appleKI.id }
        }
    }

    /// Trennt das KI-Programm: alle seine Modelle gehen, ihre Aufgaben haben danach keins.
    public mutating func programmTrennen() {
        for m in modelle where m.herkunft == .programm { entfernen(m.id) }
        adresse = ""
    }

    private enum CodingKeys: String, CodingKey { case modelle, zuordnung, adresse, programmArt }

    private struct Vielleicht: Decodable {
        let eintrag: Modelleintrag?
        init(from decoder: any Decoder) throws { eintrag = try? Modelleintrag(from: decoder) }
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let vorgabe = Modellverwaltung()
        // Ein unlesbarer Eintrag kostet nur sich selbst, nicht die ganze Liste.
        let gelesen = (try? c.decodeIfPresent([Vielleicht].self, forKey: .modelle)) ?? []
        hinzufuegen(gelesen.compactMap(\.eintrag))
        let z = (try? c.decodeIfPresent([String: String].self, forKey: .zuordnung)) ?? vorgabe.zuordnung
        zuordnung = z.filter { eintrag in Modellaufgabe(rawValue: eintrag.key) != nil && modelle.contains { $0.id == eintrag.value } }
        adresse = (try? c.decodeIfPresent(String.self, forKey: .adresse)) ?? ""
        programmArt = (try? c.decodeIfPresent(Programmart.self, forKey: .programmArt)) ?? .ollama
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(modelle.filter { $0.herkunft != .apple }, forKey: .modelle)
        try c.encode(zuordnung, forKey: .zuordnung)
        try c.encode(adresse, forKey: .adresse)
        try c.encode(programmArt, forKey: .programmArt)
    }
}

/// Wie ein KI-Programm spricht: Ollama hat eine eigene Schnittstelle, LM Studio und andere die von OpenAI.
public enum Programmart: String, Codable, Sendable {
    case ollama, openAI

    public var modellPfad: String { self == .ollama ? "/api/tags" : "/v1/models" }
    public var chatPfad: String { self == .ollama ? "/api/chat" : "/v1/chat/completions" }
}

/// Die Adresse eines eigenen KI-Programms: nur auf diesem Mac, damit nichts den Mac verlässt.
public enum Programmadresse {
    public static let erlaubt: Set<String> = ["localhost", "127.0.0.1", "::1", "[::1]"]

    /// „localhost:11434“ wird „http://localhost:11434“; alles außerhalb dieses Mac: nil.
    public static func pruefen(_ text: String) -> URL? {
        var roh = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !roh.isEmpty else { return nil }
        if !roh.contains("://") { roh = "http://" + roh }
        guard let teile = URLComponents(string: roh), let schema = teile.scheme?.lowercased(), ["http", "https"].contains(schema),
              let host = teile.host?.lowercased(), erlaubt.contains(host) else { return nil }
        let hostText = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        return URL(string: "\(schema)://\(hostText)" + (teile.port.map { ":\($0)" } ?? ""))
    }
}

/// Was ein KI-Programm antwortet, gelesen ohne Netz (geprüft in Tests).
public enum Programmantwort {
    private struct OllamaListe: Decodable { struct M: Decodable { let name: String; let size: Double? }; let models: [M] }
    private struct OpenAIListe: Decodable { struct M: Decodable { let id: String }; let data: [M] }

    /// Die Modelle aus `/api/tags` (Ollama) oder `/v1/models` (LM Studio und andere).
    public static func modelle(aus data: Data) throws -> (Programmart, [Modelleintrag]) {
        if let o = try? JSONDecoder().decode(OllamaListe.self, from: data) {
            return (.ollama, o.models.map {
                Modelleintrag(id: "programm:\($0.name)", name: $0.name, herkunft: .programm,
                              groesseGB: $0.size.map { ($0 / 1e8).rounded() / 10 })
            })
        }
        let l = try JSONDecoder().decode(OpenAIListe.self, from: data)
        return (.openAI, l.data.map { Modelleintrag(id: "programm:\($0.id)", name: $0.id, herkunft: .programm) })
    }

    private struct OllamaStueck: Decodable { struct M: Decodable { let content: String? }; let message: M? }
    private struct OpenAIStueck: Decodable {
        struct C: Decodable { struct D: Decodable { let content: String? }; let delta: D?; let message: D? }
        let choices: [C]
    }

    /// Ein Stück der Antwort aus einer Zeile des Stroms; nil, wenn die Zeile keins enthält.
    public static func stueck(_ zeile: String, art: Programmart) -> String? {
        var z = zeile.trimmingCharacters(in: .whitespaces)
        if art == .openAI {
            guard z.hasPrefix("data:") else { return nil }
            z = String(z.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            guard z != "[DONE]" else { return nil }
        }
        guard !z.isEmpty, let data = z.data(using: .utf8) else { return nil }
        switch art {
        case .ollama: return (try? JSONDecoder().decode(OllamaStueck.self, from: data))?.message?.content
        case .openAI: return (try? JSONDecoder().decode(OpenAIStueck.self, from: data))?.choices.first?.delta?.content
        }
    }

    /// Die ganze Antwort einer Anfrage ohne Strom.
    public static func ganz(_ data: Data, art: Programmart) -> String? {
        switch art {
        case .ollama: (try? JSONDecoder().decode(OllamaStueck.self, from: data))?.message?.content
        case .openAI: (try? JSONDecoder().decode(OpenAIStueck.self, from: data))?.choices.first?.message?.content
        }
    }

    private struct ErkennungJSON: Decodable {
        let art: String?, titel: String?, datum: String?, uhrzeit: String?, dauerMinuten: Int?, dringlichkeit: String?
    }

    /// Ein JSON-Objekt oder eine Liste davon irgendwo im Text, als Erkennungen; `art` gilt, wo keine steht.
    public static func erkennungen(_ text: String, art vorgabe: String = "keins") -> [Erkennung] {
        func lesen(_ teil: Substring) -> [ErkennungJSON]? {
            guard let data = String(teil).data(using: .utf8) else { return nil }
            if let liste = try? JSONDecoder().decode([ErkennungJSON].self, from: data) { return liste }
            return (try? JSONDecoder().decode(ErkennungJSON.self, from: data)).map { [$0] }
        }
        let anfang = text.firstIndex { $0 == "[" || $0 == "{" }
        let ende = text.lastIndex { $0 == "]" || $0 == "}" }
        guard let anfang, let ende, anfang < ende, let gelesen = lesen(text[anfang...ende]) else { return [] }
        return gelesen.map {
            Erkennung(art: $0.art ?? vorgabe, titel: $0.titel ?? "", datum: $0.datum ?? "", uhrzeit: $0.uhrzeit ?? "",
                      dauerMinuten: $0.dauerMinuten ?? 0, dringlichkeit: $0.dringlichkeit ?? "keine")
        }
    }
}
