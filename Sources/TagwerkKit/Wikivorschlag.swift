import Foundation

// S-088: ein Vorschlag ist eine Gruppe von Änderungen am Wiki (neue Seiten, geänderte Seiten, Inhaltsverzeichnis,
// eine Zeile im Log) mit einem Satz, warum. Er liegt in Motherships Datenordner, nie im Wiki, bis die Person ihn
// übernimmt oder verwirft. Ingest, Fragen und Prüfen (S-089 bis S-092) legen ihre Änderungen als Vorschlag ab.

public struct Wikivorschlag: Codable, Equatable, Identifiable, Sendable {
    public struct Aenderung: Codable, Equatable, Identifiable, Sendable {
        /// Pfad relativ zum Wiki-Ordner.
        public var pfad: String
        /// Der Text, als der Vorschlag entstand; nil: die Datei gab es nicht (eine neue Seite).
        public var vorher: String?
        /// Der neue Text der Datei.
        public var nachher: String
        public var id: String { pfad }
        public var istNeu: Bool { vorher == nil }

        public init(pfad: String, vorher: String?, nachher: String) {
            self.pfad = pfad
            self.vorher = vorher
            self.nachher = nachher
        }
    }

    public var id: UUID
    public var datum: Date
    /// Kurz, für die Liste („Quelle „Router“ eingearbeitet“).
    public var titel: String
    /// Ein Satz, warum.
    public var warum: String
    public var aenderungen: [Aenderung]
    /// Was ins Log kommt (angehängt, nie ersetzt); nil ohne Log-Zeile.
    public var log: String?
    /// S-090: die Rohquelle, aus der der Vorschlag entstand (sie bleibt im Eingang, bis er übernommen ist).
    public var quelle: String?
    /// S-090: was die Prüfung nach dem Richten noch findet (die Person sieht es vor dem Übernehmen).
    public var hinweise: [String]
    /// S-091: was die KI beim Prüfen fand (ein Satz je Befund).
    public var befunde: [String]

    public init(id: UUID = UUID(), datum: Date = .now, titel: String, warum: String, aenderungen: [Aenderung], log: String? = nil,
                quelle: String? = nil, hinweise: [String] = [], befunde: [String] = []) {
        self.id = id
        // Auf ganze Sekunden: so übersteht der Vorschlag das Speichern unverändert (ISO 8601 ohne Bruchteile).
        self.datum = Date(timeIntervalSince1970: datum.timeIntervalSince1970.rounded(.down))
        self.titel = titel
        self.warum = warum
        // Nur erlaubte Pfade, jeder höchstens einmal (der erste zählt): eine KI kann sich verzählen.
        var gesehen = Set<String>()
        self.aenderungen = aenderungen.filter { Self.erlaubt($0.pfad) && gesehen.insert($0.pfad).inserted }
        self.log = log
        self.quelle = quelle
        self.hinweise = hinweise
        self.befunde = befunde
    }

    private enum CodingKeys: String, CodingKey { case id, datum, titel, warum, aenderungen, log, quelle, hinweise, befunde }

    /// Auch ein gespeicherter Vorschlag geht durch dieselbe Prüfung wie ein neuer.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), datum: try c.decode(Date.self, forKey: .datum),
                  titel: try c.decode(String.self, forKey: .titel), warum: try c.decode(String.self, forKey: .warum),
                  aenderungen: try c.decode([Aenderung].self, forKey: .aenderungen), log: try c.decodeIfPresent(String.self, forKey: .log),
                  quelle: try c.decodeIfPresent(String.self, forKey: .quelle),
                  hinweise: try c.decodeIfPresent([String].self, forKey: .hinweise) ?? [],
                  befunde: try c.decodeIfPresent([String].self, forKey: .befunde) ?? [])
    }

    /// Was ein Vorschlag anfassen darf: Seiten unter `wiki/` und das Inhaltsverzeichnis. Nie Quellen (`raw/`), Dateien
    /// (`files/`), das Log (nur über `log`), die Regeln des Wikis (`AGENTS.md`), versteckte Ordner oder etwas außerhalb.
    public static func erlaubt(_ pfad: String) -> Bool {
        let teile = pfad.split(separator: "/", omittingEmptySubsequences: false)
        guard !pfad.hasPrefix("/"), !teile.contains(where: { $0.isEmpty || $0.hasPrefix(".") || $0 == ".." }),
              Wikischutz.erlaubt(pfad) else { return false }
        if pfad == "index.md" { return true }
        return teile.count >= 2 && teile[0] == "wiki" && pfad.lowercased().hasSuffix(".md")
    }

    /// Welche Änderungen nicht mehr passen: die Datei steht inzwischen anders auf der Platte als beim Vorschlag.
    /// `jetzt`: der Text jeder betroffenen Datei auf der Platte (fehlt der Schlüssel, gibt es die Datei nicht).
    public func konflikte(jetzt: [String: String]) -> Set<String> {
        Set(aenderungen.filter { jetzt[$0.pfad] != $0.vorher && jetzt[$0.pfad] != $0.nachher }.map(\.pfad))
    }

    /// Änderungen, die schon so auf der Platte stehen (nichts zu tun).
    public func schonDa(jetzt: [String: String]) -> Set<String> {
        Set(aenderungen.filter { jetzt[$0.pfad] == $0.nachher }.map(\.pfad))
    }

    /// Der Plan für die gewählten Änderungen (ohne Konflikte und ohne, was schon da ist).
    public func plan(auswahl: Set<String>, jetzt: [String: String]) -> Wikiplan {
        let ausgeschlossen = konflikte(jetzt: jetzt).union(schonDa(jetzt: jetzt))
        var plan = Wikiplan()
        for aenderung in aenderungen where auswahl.contains(aenderung.pfad) && !ausgeschlossen.contains(aenderung.pfad) {
            plan.schreiben[aenderung.pfad] = aenderung.nachher
        }
        return plan
    }

    /// Hängt die Log-Zeile an den bisherigen Text des Logs (mit Leerzeile davor, wie im Vault üblich).
    public static func logAngehaengt(_ log: String, an alt: String) -> String {
        guard !alt.isEmpty else { return log.hasSuffix("\n") ? log : log + "\n" }
        let basis = alt.hasSuffix("\n") ? alt : alt + "\n"
        return basis + "\n" + (log.hasSuffix("\n") ? log : log + "\n")
    }
}

/// S-088: die Ablage der offenen Vorschläge in Motherships Datenordner, ein JSON je Vorschlag. Übersteht einen Neustart.
public struct Vorschlagsablage: Sendable {
    public let ordner: URL

    public init(ordner: URL) { self.ordner = ordner }

    private static let kodierer: JSONEncoder = {
        let k = JSONEncoder()
        k.dateEncodingStrategy = .iso8601
        k.outputFormatting = [.prettyPrinted, .sortedKeys]
        return k
    }()

    private func datei(_ id: UUID) -> URL { ordner.appendingPathComponent(id.uuidString + ".json") }

    /// Alle Vorschläge, der neueste zuerst. Unlesbare Dateien werden übergangen.
    public func liste() -> [Wikivorschlag] {
        let dekodierer = JSONDecoder()
        dekodierer.dateDecodingStrategy = .iso8601
        let urls = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "json" }
            .compactMap { try? dekodierer.decode(Wikivorschlag.self, from: Data(contentsOf: $0)) }
            .sorted { $0.datum > $1.datum }
    }

    public func speichern(_ vorschlag: Wikivorschlag) throws {
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        try Self.kodierer.encode(vorschlag).write(to: datei(vorschlag.id), options: .atomic)
    }

    public func entfernen(_ id: UUID) {
        try? FileManager.default.removeItem(at: datei(id))
    }
}

extension Zeilendiff {
    /// Was ein Unterschied zeigt: geänderte Zeilen mit etwas Umfeld; lange gleiche Strecken dazwischen als Zahl.
    public enum Ausschnitt: Equatable, Sendable {
        case zeile(Zeile)
        case ausgelassen(Int)
    }

    public static func ausschnitte(_ zeilen: [Zeile], umfeld: Int = 2) -> [Ausschnitt] {
        let geaendert = zeilen.indices.filter { if case .gleich = zeilen[$0] { false } else { true } }
        guard !geaendert.isEmpty else { return [] }
        var zeigen = Set<Int>()
        for i in geaendert { for j in max(0, i - umfeld)...min(zeilen.count - 1, i + umfeld) { zeigen.insert(j) } }
        var ergebnis: [Ausschnitt] = []
        var luecke = 0
        for i in zeilen.indices {
            if zeigen.contains(i) {
                if luecke > 0 { ergebnis.append(.ausgelassen(luecke)); luecke = 0 }
                ergebnis.append(.zeile(zeilen[i]))
            } else {
                luecke += 1
            }
        }
        if luecke > 0 { ergebnis.append(.ausgelassen(luecke)) }
        return ergebnis
    }
}
