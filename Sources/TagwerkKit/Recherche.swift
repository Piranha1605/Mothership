import Foundation

/// Eine Quelle einer Recherche: Titel und Adresse.
public struct Quelle: Sendable, Equatable, Codable, Identifiable {
    public var titel: String
    public var adresse: URL
    public var id: URL { adresse }
    public init(titel: String, adresse: URL) { self.titel = titel; self.adresse = adresse }
}

/// Was die Wikipedia-Suche liefert: je Artikel Titel, Anfang und Adresse.
public struct Fundstelle: Sendable, Equatable {
    public var titel: String
    public var auszug: String
    public var quelle: Quelle
}

/// Im Internet recherchieren (S-034): über die Wikipedia, ohne Konto, ohne Schlüssel, mit Quellen. Auf Deutsch die
/// deutsche, auf Englisch (S-037) die englische.
public enum Recherche {
    public static let deutscherHost = "de.wikipedia.org"
    public static let englischerHost = "en.wikipedia.org"
    /// Alle Rechner, an die die Recherche senden darf.
    public static let hosts: Set<String> = [deutscherHost, englischerHost]
    /// Die Wikipedia in der Sprache, in der Mothership läuft.
    public static var host: String { Textsprache.englisch ? englischerHost : deutscherHost }
    /// So viele Artikel liest die KI höchstens, je so viele Zeichen.
    public static let artikel = 3
    public static let auszugGrenze = 1200

    /// Wörter, die nur fragen und die Suche verwässern.
    static let fuellwoerter: Set<String> = ["was", "wer", "wie", "wo", "wann", "warum", "wieso", "welche", "welcher", "welches",
                                            "ist", "sind", "war", "waren", "der", "die", "das", "den", "dem", "des", "ein", "eine",
                                            "einen", "einem", "einer", "und", "oder", "von", "zu", "zum", "zur", "im", "in", "am",
                                            "an", "auf", "für", "mit", "über", "mir", "mich", "ich", "du", "bitte", "sag", "erkläre",
                                            "erklär", "kannst", "suche", "such", "recherchiere", "internet", "es", "gibt", "man",
                                            "wurde", "wird", "werden", "hat", "haben", "kann", "könnte", "nach", "bei", "dazu",
                                            // S-037: englische Fragen
                                            "what", "when", "who", "whom", "whose", "how", "where", "why", "which", "the", "a",
                                            "an", "is", "are", "was", "were", "be", "been", "did", "does", "do", "of", "to",
                                            "for", "on", "at", "by", "with", "about", "and", "or", "me", "i", "you", "please",
                                            "tell", "explain", "can", "could", "search", "find", "look", "up", "there", "it",
                                            "has", "have", "had"]
    /// So viele Suchwörter höchstens: lange Fragen findet die Suche sonst nicht (und sie hat eine Grenze).
    public static let woerterGrenze = 8

    public enum Fehler: Error, Equatable { case suche }

    /// „Wann wurde der Kölner Dom gebaut?“ wird „wurde Kölner Dom gebaut“.
    public static func suchbegriffe(_ frage: String) -> String {
        // Bindestriche nur innerhalb eines Wortes: ein „-“ vorn hieße für die Suche „ohne“.
        let woerter = frage.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" })
            .map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "-")) }
            .filter { !$0.isEmpty }
        let kern = woerter.filter { !fuellwoerter.contains($0.lowercased()) }
        return (kern.isEmpty ? woerter : kern).prefix(woerterGrenze).joined(separator: " ")
    }

    /// Eine Anfrage, die zu den Suchbegriffen die Anfänge der passendsten Artikel liefert (nur https, nur Wikipedia).
    public static func adresse(_ suchbegriffe: String) -> URL? {
        var t = URLComponents()
        t.scheme = "https"
        t.host = host
        t.path = "/w/api.php"
        t.queryItems = [
            .init(name: "action", value: "query"), .init(name: "format", value: "json"), .init(name: "formatversion", value: "2"),
            .init(name: "generator", value: "search"), .init(name: "gsrsearch", value: suchbegriffe),
            .init(name: "gsrlimit", value: String(artikel)), .init(name: "prop", value: "extracts|info"),
            .init(name: "exintro", value: "1"), .init(name: "explaintext", value: "1"), .init(name: "inprop", value: "url"),
        ]
        return suchbegriffe.trimmingCharacters(in: .whitespaces).isEmpty ? nil : t.url
    }

    private struct Antwort: Decodable {
        struct Problem: Decodable { let code: String? }
        let error: Problem?
        struct Abfrage: Decodable {
            struct Seite: Decodable { let title: String; let extract: String?; let fullurl: String?; let index: Int? }
            let pages: [Seite]
        }
        let query: Abfrage?
    }

    /// Die Fundstellen aus der Antwort, in der Reihenfolge der Suche; leere Auszüge fallen weg.
    public static func fundstellen(aus data: Data) throws -> [Fundstelle] {
        let a = try JSONDecoder().decode(Antwort.self, from: data)
        // Die Wikipedia meldet ein Problem (etwa eine zu lange Suche): das ist kein „nichts gefunden“.
        if a.error != nil { throw Fehler.suche }
        return (a.query?.pages ?? []).sorted { ($0.index ?? 0) < ($1.index ?? 0) }.compactMap { s in
            guard let text = s.extract?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
                  let url = s.fullurl.flatMap(URL.init(string:)), hosts.contains(url.host() ?? "") else { return nil }
            return Fundstelle(titel: s.title, auszug: String(text.prefix(auszugGrenze)), quelle: Quelle(titel: s.title, adresse: url))
        }
    }

    /// Der Rahmen für die KI: antworten nur aus den Fundstellen, mit Nummern als Quellen.
    public static func anweisungen(_ fundstellen: [Fundstelle]) -> String {
        var zeilen = [
            "Beantworte die Frage nur mit den folgenden Auszügen aus der Wikipedia. Antworte kurz und klar.",
            "Steht die Antwort nicht darin, sag das ehrlich. Nenne am Ende die Nummern der Auszüge, die du benutzt hast, etwa [1].",
            Textsprache.antwortSprache,
        ]
        for (i, f) in fundstellen.enumerated() { zeilen.append("\n[\(i + 1)] \(f.titel):\n\(f.auszug)") }
        return zeilen.joined(separator: "\n")
    }

    /// Für Agenten: die Auszüge als Wissen neben Terminen, Aufgaben und Notizen (nicht „nur daraus“).
    public static func fuerAgenten(_ fundstellen: [Fundstelle], fehlgeschlagen: Bool) -> String {
        if fehlgeschlagen { return "Die Wikipedia war gerade nicht erreichbar; sag das, wenn der Auftrag Wissen aus dem Internet braucht." }
        guard !fundstellen.isEmpty else { return "In der Wikipedia stand dazu nichts." }
        var zeilen = ["Aus der Wikipedia (für Wissensfragen; nenne die Nummern, die du benutzt, etwa [1]):"]
        for (i, f) in fundstellen.enumerated() { zeilen.append("[\(i + 1)] \(f.titel):\n\(f.auszug)") }
        return zeilen.joined(separator: "\n")
    }

    /// Ohne KI: die Anfänge der Artikel selbst, mit Titel.
    public static func ohneKI(_ fundstellen: [Fundstelle]) -> String {
        guard !fundstellen.isEmpty else { return String(localized: "In der Wikipedia steht dazu nichts.") }
        return fundstellen.map { "\($0.titel): " + ($0.auszug.split(separator: "\n").first.map(String.init) ?? $0.auszug) }
            .joined(separator: "\n\n")
    }
}
