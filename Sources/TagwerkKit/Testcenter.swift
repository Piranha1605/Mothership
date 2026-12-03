import Foundation

/// Feintuning 20: was ein Modell kann. Jede Prüfaufgabe gehört zu einer Fähigkeit.
public enum Faehigkeit: String, Codable, Sendable, CaseIterable, Identifiable {
    case rechnen, anweisungen, zusammenfassen, strukturiert, werkzeuge, uebersetzen
    public var id: String { rawValue }

    public var titel: String {
        switch self {
        case .rechnen: String(localized: "Rechnen")
        case .anweisungen: String(localized: "Anweisungen")
        case .zusammenfassen: String(localized: "Zusammenfassen")
        case .strukturiert: String(localized: "Daten lesen")
        case .werkzeuge: String(localized: "Werkzeuge")
        case .uebersetzen: String(localized: "Übersetzen")
        }
    }

    /// Was die Fähigkeit im Alltag von Mothership bedeutet.
    public var wofuer: String {
        switch self {
        case .rechnen: String(localized: "Zahlen in Mails und Rechnungen")
        case .anweisungen: String(localized: "kurze, genaue Antworten im Chat")
        case .zusammenfassen: String(localized: "Morgenüberblick, Mails, Wiki-Seiten")
        case .strukturiert: String(localized: "Termine und Aufgaben aus Text")
        case .werkzeuge: String(localized: "Agenten, die Werkzeuge benutzen")
        case .uebersetzen: String(localized: "Texte in eine andere Sprache")
        }
    }
}

/// Eine Prüfaufgabe des Testcenters: eine Frage, eine feste Anweisung und eine Bewertung ohne KI.
public struct Pruefaufgabe: Sendable, Identifiable {
    public let id: String
    public let faehigkeit: Faehigkeit
    public let frage: String
    public let anweisungen: String
    let bewertung: @Sendable (String) -> Bool

    public func bestanden(_ antwort: String) -> Bool { bewertung(antwort) }

    /// Die sechs Aufgaben, je Fähigkeit eine. Deutsch, wie die meisten Texte der Person.
    public static let alle: [Pruefaufgabe] = [
        Pruefaufgabe(id: "rechnen", faehigkeit: .rechnen,
                     frage: "Was ist 17 mal 23? Antworte nur mit der Zahl.",
                     anweisungen: "Du bist ein genauer Rechner.") { antwort in
            Testcenter.zahlen(antwort).contains(391)
        },
        Pruefaufgabe(id: "anweisungen", faehigkeit: .anweisungen,
                     frage: "Antworte mit genau einem Wort: Welche Farbe hat der Himmel an einem klaren Tag?",
                     anweisungen: "Halte dich genau an die Anweisung.") { antwort in
            let woerter = Testcenter.woerter(antwort)
            return woerter.count == 1 && ["blau", "blue", "hellblau"].contains(woerter[0].lowercased())
        },
        Pruefaufgabe(id: "zusammenfassen", faehigkeit: .zusammenfassen,
                     frage: """
                     Fasse in einem Satz zusammen: „Am Dienstag hat sich das Team mit Kunde Meier getroffen. Herr Meier \
                     möchte das Angebot für das neue Lager bis Freitag haben. Der Preis soll unter 40 000 Euro bleiben. \
                     Frau Schulz schreibt das Angebot. Danach gab es Kuchen.“
                     """,
                     anweisungen: "Du fasst Texte knapp und genau zusammen.") { antwort in
            let klein = antwort.lowercased()
            return Testcenter.woerter(antwort).count <= 40 && klein.contains("meier") && klein.contains("angebot") && klein.contains("freitag")
        },
        Pruefaufgabe(id: "strukturiert", faehigkeit: .strukturiert,
                     frage: """
                     Lies den Termin aus diesem Satz: „Zahnarzt am 12. März um 9:30 Uhr“. Antworte nur mit JSON in der Form \
                     {"titel": "…", "monat": 3, "tag": 12, "uhrzeit": "HH:MM"}.
                     """,
                     anweisungen: "Du antwortest nur mit gültigem JSON, ohne Erklärung.") { antwort in
            guard let objekt = Testcenter.json(antwort) else { return false }
            let titel = (objekt["titel"] as? String)?.lowercased() ?? ""
            let uhrzeit = (objekt["uhrzeit"] as? String) ?? ""
            return titel.contains("zahnarzt") && Testcenter.zahl(objekt["monat"]) == 3 && Testcenter.zahl(objekt["tag"]) == 12
                && ["09:30", "9:30"].contains(uhrzeit)
        },
        Pruefaufgabe(id: "werkzeuge", faehigkeit: .werkzeuge,
                     frage: """
                     Du hast drei Werkzeuge: „wetter“ (Argument „ort“), „kalender“ (Argument „datum“) und „rechner“ \
                     (Argument „ausdruck“). Die Frage lautet: „Wie wird das Wetter morgen in Hamburg?“ Wähle das passende \
                     Werkzeug und antworte nur mit JSON in der Form {"werkzeug": "…", "argumente": {…}}.
                     """,
                     anweisungen: "Du wählst Werkzeuge und antwortest nur mit gültigem JSON.") { antwort in
            guard let objekt = Testcenter.json(antwort), (objekt["werkzeug"] as? String)?.lowercased() == "wetter",
                  let argumente = objekt["argumente"] as? [String: Any] else { return false }
            return ((argumente["ort"] as? String) ?? "").lowercased().contains("hamburg")
        },
        Pruefaufgabe(id: "uebersetzen", faehigkeit: .uebersetzen,
                     frage: "Übersetze ins Englische und antworte nur mit der Übersetzung: „Der Hund schläft im Garten.“",
                     anweisungen: "Du bist ein genauer Übersetzer.") { antwort in
            let klein = antwort.lowercased()
            return klein.contains("dog") && klein.contains("garden") && klein.contains("sleep")
        },
    ]
}

/// Das Ergebnis einer Aufgabe in einem Testlauf.
public struct Einzelergebnis: Codable, Sendable, Equatable {
    public var bestanden: Bool
    public var sekunden: Double
    public var antwort: String
    /// Warum es keine Antwort gab (Fehler, zu lange); nil, wenn das Modell antwortete.
    public var fehler: String?

    public init(bestanden: Bool, sekunden: Double, antwort: String, fehler: String? = nil) {
        self.bestanden = bestanden; self.sekunden = sekunden; self.antwort = antwort; self.fehler = fehler
    }
}

/// Ein Testlauf eines Modells: wann, und je Aufgabe das Ergebnis.
public struct Testergebnis: Codable, Sendable, Equatable, Identifiable {
    public var id: String { modellID }
    public var modellID: String
    public var name: String
    public var datum: Date
    public var einzeln: [String: Einzelergebnis]

    public init(modellID: String, name: String, datum: Date, einzeln: [String: Einzelergebnis] = [:]) {
        self.modellID = modellID; self.name = name; self.datum = datum; self.einzeln = einzeln
    }

    public func ergebnis(_ faehigkeit: Faehigkeit) -> Einzelergebnis? {
        Pruefaufgabe.alle.first { $0.faehigkeit == faehigkeit }.flatMap { einzeln[$0.id] }
    }

    public var bestanden: Int { einzeln.values.filter(\.bestanden).count }

    /// Was das Modell kann, in der Reihenfolge der Fähigkeiten.
    public var staerken: [Faehigkeit] { Faehigkeit.allCases.filter { ergebnis($0)?.bestanden == true } }
    public var schwaechen: [Faehigkeit] { Faehigkeit.allCases.filter { ergebnis($0)?.bestanden == false } }

    /// Die mittlere Zeit je Antwort in Sekunden; nil ohne Antworten.
    public var mittlereSekunden: Double? {
        let zeiten = einzeln.values.filter { $0.fehler == nil }.map(\.sekunden)
        return zeiten.isEmpty ? nil : zeiten.reduce(0, +) / Double(zeiten.count)
    }

    /// „Gut für Rechnen, Übersetzen“, „Bestand alles“ oder „Bestand nichts“.
    public var urteil: String {
        let gut = staerken
        if gut.count == Faehigkeit.allCases.count { return String(localized: "Bestand alles") }
        if gut.isEmpty { return String(localized: "Bestand nichts") }
        return String(localized: "Gut für \(gut.map(\.titel).formatted(.list(type: .and)))")
    }
}

/// Hilfen zum Bewerten: Zahlen, Wörter und JSON aus einer Antwort, auch wenn das Modell drumherum redet.
public enum Testcenter {
    /// Die ganzen Zahlen der Antwort („391“, „391.“, „ 3 9 1“ nicht).
    static func zahlen(_ text: String) -> [Int] {
        text.split { !$0.isNumber }.compactMap { Int($0) }
    }

    /// Die Wörter ohne Satzzeichen.
    static func woerter(_ text: String) -> [String] {
        text.split { $0.isWhitespace || $0.isNewline }.map { $0.trimmingCharacters(in: .punctuationCharacters) }.filter { !$0.isEmpty }
    }

    static func zahl(_ wert: Any?) -> Int? {
        if let n = wert as? Int { return n }
        if let d = wert as? Double { return Int(d) }
        if let s = wert as? String { return Int(s) }
        return nil
    }

    /// Das erste JSON-Objekt der Antwort, auch in einem Codeblock oder mit Text davor.
    static func json(_ text: String) -> [String: Any]? {
        guard let anfang = text.firstIndex(of: "{"), let ende = text.lastIndex(of: "}"), anfang < ende else { return nil }
        let stueck = String(text[anfang...ende])
        return (try? JSONSerialization.jsonObject(with: Data(stueck.utf8))) as? [String: Any]
    }
}
