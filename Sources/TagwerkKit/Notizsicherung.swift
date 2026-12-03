import Foundation

/// Was ein Wiederherstellen tun würde (oder getan hat).
public struct Wiederherstellung: Equatable, Sendable {
    public var neu: Int
    public var ersetzt: Int
    public var gleich: Int
    /// Notizen, die sich nicht übernehmen ließen; die übrigen kamen trotzdem.
    public var fehlgeschlagen: Int = 0

    public init(neu: Int, ersetzt: Int, gleich: Int, fehlgeschlagen: Int = 0) {
        self.neu = neu
        self.ersetzt = ersetzt
        self.gleich = gleich
        self.fehlgeschlagen = fehlgeschlagen
    }

    /// Die Frage vor dem Wiederherstellen: „Aus der Sicherung kommen 3 Notizen dazu, 1 wird durch eine neuere Fassung
    /// ersetzt. Deine übrigen Notizen bleiben.“
    public var frage: String {
        // Je Fall ein ganzer Satz (Einzahl und Mehrzahl getrennt), damit jede Sprache ihn richtig bauen kann.
        let satz: String = switch (neu, ersetzt) {
        case (0, 0): String(localized: "Aus der Sicherung kommt nichts Neues.")
        case (1, 0): String(localized: "Aus der Sicherung kommt 1 Notiz dazu.")
        case (_, 0): String(localized: "Aus der Sicherung kommen \(neu) Notizen dazu.")
        case (0, 1): String(localized: "Aus der Sicherung wird 1 Notiz durch eine neuere Fassung ersetzt.")
        case (0, _): String(localized: "Aus der Sicherung \(ersetzt) werden durch neuere Fassungen ersetzt.")
        case (1, 1): String(localized: "Aus der Sicherung kommt 1 Notiz dazu, 1 wird durch eine neuere Fassung ersetzt.")
        case (1, _): String(localized: "Aus der Sicherung kommt 1 Notiz dazu, \(ersetzt) werden durch neuere Fassungen ersetzt.")
        case (_, 1): String(localized: "Aus der Sicherung kommen \(neu) Notizen dazu, 1 wird durch eine neuere Fassung ersetzt.")
        default: String(localized: "Aus der Sicherung kommen \(neu) Notizen dazu, \(ersetzt) werden durch neuere Fassungen ersetzt.")
        }
        return satz + " " + String(localized: "Deine übrigen Notizen bleiben.")
    }

    /// Nach dem Wiederherstellen: „3 Notizen hinzugefügt, 1 ersetzt.“
    public var ergebnis: String {
        var teile: [String] = []
        if neu > 0 { teile.append(neu == 1 ? String(localized: "1 Notiz hinzugefügt") : String(localized: "\(neu) Notizen hinzugefügt")) }
        if ersetzt > 0 { teile.append(String(localized: "\(ersetzt) ersetzt")) }
        if fehlgeschlagen > 0 {
            teile.append(fehlgeschlagen == 1 ? String(localized: "1 ließ sich nicht übernehmen")
                                             : String(localized: "\(fehlgeschlagen) ließen sich nicht übernehmen"))
        }
        return teile.isEmpty ? String(localized: "Alle Notizen aus der Sicherung sind schon da.") : teile.joined(separator: ", ") + "."
    }
}

public enum SicherungsFehler: Error, Equatable {
    case keineSicherung
}

/// Sichert alle Notizen in ein Paket „….tagwerknotizen“ und holt sie daraus zurück.
@MainActor
public enum Notizsicherung {
    public static let endung = "tagwerknotizen"

    /// Ein Eintrag im Verzeichnis der Sicherung: die Notiz und der Name ihrer Datei im Paket.
    struct Eintrag: Codable {
        let notiz: NotizInfo
        let datei: String
    }

    private static let verzeichnis = "notizen.json"

    /// Schreibt das Paket nach `ziel`: je Notiz eine RTFD-Datei unter ihrem Titel, dazu das Verzeichnis.
    /// Gebaut wird es in Motherships eigenem Zwischenordner und erst fertig ans Ziel gelegt: in der Sandbox darf Mothership
    /// nur die gewählte Datei selbst schreiben, nichts daneben.
    public static func sichern(_ ablage: Notizablage, nach ziel: URL) throws {
        let neu = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(endung)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: neu) }
        try FileManager.default.createDirectory(at: neu, withIntermediateDirectories: true)
        var vergeben: Set<String> = []
        var eintraege: [Eintrag] = []
        for info in ablage.liste {
            let name = dateiname(info.titel, vergeben: &vergeben)
            try FileManager.default.copyItem(at: ablage.dateiURL(info.id), to: neu.appendingPathComponent(name, isDirectory: true))
            eintraege.append(Eintrag(notiz: info, datei: name))
        }
        let enkoder = JSONEncoder()
        enkoder.dateEncodingStrategy = .iso8601
        enkoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enkoder.encode(eintraege).write(to: neu.appendingPathComponent(verzeichnis))
        try Dateiablage.einsetzen(neu, nach: ziel)
    }

    /// „Einkauf.rtfd“; Zeichen, die der Finder nicht mag, werden zu „-“; höchstens 200 Bytes; gleiche Titel (auch
    /// in anderer Schreibweise desselben Zeichens oder anderer Groß-/Kleinschreibung) bekommen „ 2“, „ 3“ …
    static func dateiname(_ titel: String, vergeben: inout Set<String>) -> String {
        var basis = titel.precomposedStringWithCanonicalMapping.map { "/:\\".contains($0) || $0.isNewline ? "-" : $0 }
            .reduce(into: "") { if ($0 + String($1)).utf8.count <= 200 { $0.append($1) } }
            .trimmingCharacters(in: .whitespaces)
        if basis.isEmpty || basis.hasPrefix(".") { basis = String(localized: "Notiz") + basis }
        func schluessel(_ name: String) -> String { name.precomposedStringWithCanonicalMapping.lowercased() }
        var name = "\(basis).rtfd", n = 2
        while vergeben.contains(schluessel(name)) { name = "\(basis) \(n).rtfd"; n += 1 }
        vergeben.insert(schluessel(name))
        return name
    }

    /// Ein Dateiname aus einer Sicherung: nur ein Name im Paket, nie ein Weg hinaus.
    static func gueltig(_ name: String) -> Bool {
        name.hasSuffix(".rtfd") && !name.contains("/") && !name.hasPrefix(".") && name != ".." && !name.isEmpty
    }

    private static func lesen(_ quelle: URL) throws -> [Eintrag] {
        let dekoder = JSONDecoder()
        dekoder.dateDecodingStrategy = .iso8601
        guard let daten = try? Data(contentsOf: quelle.appendingPathComponent(verzeichnis)),
              let eintraege = try? dekoder.decode([Eintrag].self, from: daten) else { throw SicherungsFehler.keineSicherung }
        return eintraege
    }

    /// Was mit einem Eintrag der Sicherung geschieht.
    private enum Schritt { case neu, ersetzen, gleich }

    private static func plan(_ eintrag: Eintrag, _ ablage: Notizablage) -> Schritt {
        guard let vorhanden = ablage.info(eintrag.notiz.id) else { return .neu }
        return vorhanden.geaendert < eintrag.notiz.geaendert ? .ersetzen : .gleich
    }

    /// Was `wiederherstellen` tun würde, ohne etwas zu ändern.
    public static func vorschau(_ quelle: URL, fuer ablage: Notizablage) throws -> Wiederherstellung {
        let schritte = try lesen(quelle).map { plan($0, ablage) }
        return Wiederherstellung(neu: schritte.filter { $0 == .neu }.count, ersetzt: schritte.filter { $0 == .ersetzen }.count,
                                 gleich: schritte.filter { $0 == .gleich }.count)
    }

    /// Fügt fehlende Notizen hinzu und ersetzt ältere durch neuere aus der Sicherung; löscht nie. Lässt sich eine
    /// Notiz nicht übernehmen, kommen die übrigen trotzdem; das Ergebnis zählt sie.
    @discardableResult
    public static func wiederherstellen(_ quelle: URL, in ablage: Notizablage) throws -> Wiederherstellung {
        var ergebnis = Wiederherstellung(neu: 0, ersetzt: 0, gleich: 0)
        for eintrag in try lesen(quelle) {
            let schritt = plan(eintrag, ablage)
            if schritt == .gleich { ergebnis.gleich += 1; continue }
            guard gueltig(eintrag.datei),
                  (try? ablage.uebernehmen(eintrag.notiz, datei: quelle.appendingPathComponent(eintrag.datei, isDirectory: true))) != nil
            else { ergebnis.fehlgeschlagen += 1; continue }
            if schritt == .neu { ergebnis.neu += 1 } else { ergebnis.ersetzt += 1 }
        }
        return ergebnis
    }
}

/// Eine fertige Datei oder ein Paket an den Ort legen, den die Person gewählt hat. In der Sandbox darf Mothership nur
/// genau diesen Ort schreiben: Ein vorhandenes Ziel wird erst entfernt, wenn die neue Fassung fertig bereitliegt.
public enum Dateiablage {
    public static func einsetzen(_ fertig: URL, nach ziel: URL) throws {
        if FileManager.default.fileExists(atPath: ziel.path) { try FileManager.default.removeItem(at: ziel) }
        try FileManager.default.copyItem(at: fertig, to: ziel)
    }
}
