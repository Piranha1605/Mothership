import Foundation
import Observation

/// Wofür Mothership ins Internet geht. Jeder Zweck hat seine eigene Erlaubnis und darf nur an seine Ziele senden.
public enum Zweck: String, CaseIterable, Sendable, Identifiable {
    case wetter
    /// Im Internet recherchieren (S-034): nur die Wikipedia, die deutsche oder (Mothership auf Englisch, S-037) die englische.
    case recherche
    /// Claude Code über den Connector (S-039): Claude fragt auf diesem Mac an, arbeitet aber im Internet.
    /// Mothership selbst schickt dafür nichts hinaus; jede Anfrage steht trotzdem im Protokoll.
    case claudeCode
    /// E-Mails (S-032, S-054 bis S-058): nur an die Server der eingetragenen Postfächer (`Internetpforte.mailServer`);
    /// Bilder einer Mail nur nach „Bilder laden“ und nur von deren Rechnern (`mailBildZiele`).
    case mail
    /// Neue Modelle suchen und laden (S-048, S-049): die Ollama-Bibliothek, ihre Registry und Hugging Face mit den
    /// Rechnern, auf denen Hugging Face die Dateien liegen hat (`*.hf.co`, `*.huggingface.co`).
    case modelleLaden
    /// S-086: einen Artikel holen, den die Person aus dem Browser in den Eingang des Wikis schickt: jeder Rechner im
    /// Internet über https, nie dieser Mac oder das eigene Netz (`Artikel.darfHolen`), auch nicht nach einer Weiterleitung.
    case artikel
    /// S-087: Claude über das Abo der Person. Mothership ruft Claude Code auf diesem Mac auf; das schickt die Anfrage an
    /// Anthropic. Aus, bis die Person es unter Einstellungen > KI einschaltet (mit Zustimmung); jede Anfrage im Protokoll.
    case claude
    /// Quellen beobachten: Neuigkeiten von GitHub (Releases, Commits, Archive) für den Agenten „Quellen beobachten“;
    /// nur `api.github.com` und `codeload.github.com`, nur über https, ohne Weiterleitung.
    case github

    public var id: String { rawValue }

    /// Die einzigen Rechner, an die dieser Zweck senden darf.
    public var ziele: Set<String> {
        switch self {
        case .wetter: ["api.open-meteo.com", "geocoding-api.open-meteo.com"]
        case .recherche: Recherche.hosts
        case .claudeCode, .mail, .artikel: []
        case .modelleLaden: ["ollama.com", "registry.ollama.ai", "huggingface.co"]
        case .claude: [ClaudeAbo.ziel]
        case .github: ["api.github.com", "codeload.github.com"]
        }
    }

    /// Rechner, deren Unterrechner dieser Zweck auch erreichen darf: Hugging Face leitet jede Datei auf seine
    /// Dateiserver weiter (heute etwa „cas-bridge.xethub.hf.co“, „us.aws.cdn.hf.co“, früher „cdn-lfs.huggingface.co“).
    public var zielBereiche: [String] {
        self == .modelleLaden ? ["hf.co", "huggingface.co"] : []
    }

    /// Darf dieser Zweck an `rechner` senden? Groß/klein egal; ein Unterrechner nur unter einem `zielBereich`
    /// („x.hf.co“ ja, „hf.co.example.com“ und „evilhf.co“ nein).
    public func erlaubt(_ rechner: String) -> Bool {
        let host = rechner.lowercased()
        guard !host.isEmpty else { return false }
        if self == .artikel { return Artikel.rechnerErlaubt(host) }
        return ziele.contains(host) || zielBereiche.contains { host.hasSuffix("." + $0) }
    }
}

/// S-048: Welchen Weg eine Anfrage der Seite „Laden“ nimmt. Das Ollama auf diesem Mac ist kein Internet (wie beim
/// eigenen KI-Programm, `Programmadresse`); lädt es aber ein Modell, holt es das aus dem Internet: das geht nur mit
/// Erlaubnis und steht im Protokoll, mit der Registry von Ollama als Ziel. Alles andere geht nur über https an die
/// Ziele des Zwecks.
public enum Pfortenweg: Equatable, Sendable {
    /// Auf diesem Mac, nicht durch die Pforte.
    case lokal
    /// Ins Internet an `ziel`, durch die Pforte.
    case internet(ziel: String)
    /// Ein Programm auf diesem Mac geht für Mothership ins Internet (Ollama lädt ein Modell): durch die Pforte.
    case ueberProgramm(ziel: String)
    /// Darf nicht raus.
    case abgelehnt(ziel: String)

    /// Wohin Ollama ein Modell lädt.
    public static let ollamaRegistry = "registry.ollama.ai"

    public static func fuer(_ url: URL, zweck: Zweck) -> Pfortenweg {
        let host = (url.host() ?? "").lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        let schema = url.scheme?.lowercased() ?? ""
        if ["localhost", "127.0.0.1", "::1"].contains(host) {
            guard schema == "http" || schema == "https" else { return .abgelehnt(ziel: host) }
            return url.path == "/api/pull" ? .ueberProgramm(ziel: ollamaRegistry) : .lokal
        }
        guard schema == "https", zweck.erlaubt(host) else { return .abgelehnt(ziel: host) }
        return .internet(ziel: host)
    }
}

/// Ob ein Zweck ins Internet darf.
public enum Erlaubnis: String, Sendable {
    case nieGefragt, erlaubt, verboten
}

/// Wie eine Anfrage ausging.
public enum Ausgang: Sendable, Equatable {
    case laeuft, fertig, keineVerbindung, fehlgeschlagen, abgebrochen
}

/// Ein Mal, das Daten den Mac verlassen (haben).
public struct Protokolleintrag: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let zweck: Zweck
    /// Der Rechner, an den die Daten gehen: „api.open-meteo.com“.
    public let ziel: String
    /// Die ganze Adresse mit allem, was darin mitgeht.
    public let adresse: String
    /// Was gesendet wird, in Worten: „Ort Hamburg“.
    public let was: String
    /// Wann die Anfrage begann.
    public let wann: Date
    public var ausgang: Ausgang
}

public enum InternetFehler: Error, Equatable {
    case nichtErlaubt(Zweck)
    case falschesZiel(String)
    case keineVerbindung
    case fehlgeschlagen
    case abgebrochen
}

/// Holt Daten aus dem Internet. Echt: URLSession; im Test ein Ersatz.
public protocol Transport: Sendable {
    func laden(_ url: URL) async throws -> Data
    /// Wie `laden`, folgt aber keiner Weiterleitung (eine Weiterleitung ist ein Fehler). Für Bilder in Mails:
    /// sonst ginge die Anfrage an einen Rechner, den niemand geprüft hat.
    func ladenOhneWeiterleitung(_ url: URL) async throws -> Data
    /// Wie `ladenOhneWeiterleitung(_:)` mit eigener Grenze: bricht ab, sobald mehr als `hoechstens` Bytes kommen
    /// (Archive für die Projektkopie sind größer als Bilder in Mails).
    func ladenOhneWeiterleitung(_ url: URL, hoechstens: Int) async throws -> Data
    /// S-086: folgt einer Weiterleitung nur, wenn `weiter` das neue Ziel erlaubt (sonst Fehler).
    func laden(_ url: URL, weiter: @escaping @Sendable (URL) -> Bool) async throws -> Data
}

extension Transport {
    /// Ersatz-Netze in Prüfungen leiten nicht weiter.
    public func ladenOhneWeiterleitung(_ url: URL) async throws -> Data { try await laden(url) }
    /// Ersatz-Netze prüfen die Grenze nicht selbst.
    public func ladenOhneWeiterleitung(_ url: URL, hoechstens: Int) async throws -> Data { try await ladenOhneWeiterleitung(url) }
    /// Ohne eigene Prüfung der Weiterleitungen holt ein Netz keinen Artikel (lieber nichts als an ungeprüfte Rechner).
    public func laden(_ url: URL, weiter: @escaping @Sendable (URL) -> Bool) async throws -> Data { throw URLError(.unsupportedURL) }
}

/// Die einzige Stelle, durch die Mothership ins Internet geht: fragt um Erlaubnis, lässt nur die Ziele des Zwecks zu
/// und schreibt jede Anfrage ab ihrem Start ins Protokoll.
@MainActor
@Observable
public final class Internetpforte {
    /// Neueste zuerst, höchstens `protokollGrenze` Einträge.
    public private(set) var protokoll: [Protokolleintrag] = []
    public private(set) var erlaubnisse: [Zweck: Erlaubnis]
    /// Wie viele Anfragen gerade laufen.
    public private(set) var laufend = 0
    /// Zählt jede Anfrage, die rausging; die Leuchte merkt daran auch ganz kurze.
    public private(set) var gesendet = 0

    public static let protokollGrenze = 200

    /// Fragt die Person beim ersten Mal; true heißt erlaubt.
    @ObservationIgnored public var fragen: @MainActor (Zweck) async -> Bool = { _ in false }
    /// Merkt sich die Erlaubnisse über einen Neustart hinaus.
    @ObservationIgnored public var merken: @MainActor ([Zweck: Erlaubnis]) -> Void = { _ in }

    @ObservationIgnored private let transport: Transport
    @ObservationIgnored private let uhr: () -> Date
    /// Läuft für einen Zweck schon eine Frage, warten weitere Anfragen auf dieselbe Antwort.
    @ObservationIgnored private var offeneFragen: [Zweck: Task<Bool, Never>] = [:]

    public init(transport: Transport, erlaubnisse: [Zweck: Erlaubnis] = [:], uhr: @escaping () -> Date = Date.init) {
        self.transport = transport
        self.erlaubnisse = erlaubnisse
        self.uhr = uhr
    }

    public func erlaubnis(_ zweck: Zweck) -> Erlaubnis { erlaubnisse[zweck] ?? .nieGefragt }

    /// Die Person hat die Erlaubnis umgestellt (Schalter oder Antwort auf die Frage).
    public func setzen(_ zweck: Zweck, _ erlaubnis: Erlaubnis) {
        erlaubnisse[zweck] = erlaubnis
        merken(erlaubnisse)
    }

    /// Lädt `url` für `zweck`. Ohne Erlaubnis oder an ein fremdes Ziel geht nichts raus.
    public func anfrage(_ url: URL, zweck: Zweck, was: String) async throws -> Data {
        let ziel = url.host() ?? ""
        // S-057: Bilder einer Mail nur von freigegebenen Rechnern, nur https mit Namen (keine IP-Adressen, nichts im lokalen Netz).
        let erlaubt = zweck == .mail ? mailBildZiele.contains(ziel.lowercased()) && Mailanzeige.bildAdresseErlaubt(url) : zweck.erlaubt(ziel)
        guard url.scheme == "https", erlaubt else { throw InternetFehler.falschesZiel(ziel) }
        if erlaubnis(zweck) == .nieGefragt {
            let frage = offeneFragen[zweck] ?? Task { await fragen(zweck) }
            offeneFragen[zweck] = frage
            let ja = await frage.value
            offeneFragen[zweck] = nil
            // Hat die Person inzwischen den Schalter umgelegt, gilt der Schalter.
            if erlaubnis(zweck) == .nieGefragt { setzen(zweck, ja ? .erlaubt : .verboten) }
        }
        guard erlaubnis(zweck) == .erlaubt else { throw InternetFehler.nichtErlaubt(zweck) }

        let id = UUID()
        protokoll.insert(Protokolleintrag(id: id, zweck: zweck, ziel: ziel, adresse: url.absoluteString, was: was,
                                          wann: uhr(), ausgang: .laeuft), at: 0)
        if protokoll.count > Self.protokollGrenze { protokoll.removeLast(protokoll.count - Self.protokollGrenze) }
        laufend += 1
        gesendet += 1
        defer { laufend -= 1 }
        do {
            let daten: Data
            switch zweck {
            case .mail, .github: daten = try await transport.ladenOhneWeiterleitung(url, hoechstens: Self.grenze(zweck, url))
            case .artikel:
                // Jede Weiterleitung, der das Netz folgt, steht danach im Protokoll (der Rechner bekam ja eine Anfrage).
                let wege = Weiterleitungen()
                defer {
                    for weg in wege.alle {
                        protokoll.insert(Protokolleintrag(id: UUID(), zweck: zweck, ziel: weg.host() ?? "", adresse: weg.absoluteString,
                                                          was: was, wann: uhr(), ausgang: .fertig), at: 0)
                    }
                    if protokoll.count > Self.protokollGrenze { protokoll.removeLast(protokoll.count - Self.protokollGrenze) }
                }
                daten = try await transport.laden(url) { neu in
                    guard Artikel.darfHolen(neu) else { return false }
                    wege.dazu(neu)
                    return true
                }
            default: daten = try await transport.laden(url)
            }
            ausgang(id, .fertig)
            return daten
        } catch {
            let (art, fehler) = Self.einordnen(error)
            ausgang(id, art)
            throw fehler
        }
    }

    /// Höchstens so viele Bytes holt eine Anfrage ohne Weiterleitung: 10 MB (Bilder in Mails, Antworten von
    /// api.github.com), Archive von codeload.github.com bis `Projektkopie.archivGrenze`.
    public static func grenze(_ zweck: Zweck, _ url: URL) -> Int {
        zweck == .github && url.host()?.lowercased() == "codeload.github.com" ? Projektkopie.archivGrenze : 10_000_000
    }

    /// Die Server (IMAP und SMTP) der Postfächer, die die Person eingetragen hat; nur dorthin darf der Zweck „E-Mail“
    /// eine Verbindung öffnen. Klein geschrieben.
    public var mailServer: Set<String> = []
    /// S-057: Rechner, von denen „Bilder laden“ gerade die Bilder einer Mail holt (nur über `anfrage`, nur https).
    public var mailBildZiele: Set<String> = []

    /// Eine Verbindung, die kein Web-Abruf ist (E-Mail über IMAP): nur mit Erlaubnis, nur zum erlaubten Ziel,
    /// mit Eintrag im Protokoll ab dem Start. `fragen`: falsch für Läufe, die von selbst kommen (Agenten),
    /// damit niemand eine Frage beantworten muss, der nicht da ist.
    public func verbindungBeginnen(_ zweck: Zweck, ziel: String, adresse: String, was: String, fragen darfFragen: Bool) async throws -> UUID {
        let erlaubt = zweck == .mail ? mailServer.contains(ziel.lowercased()) : zweck.erlaubt(ziel)
        guard erlaubt else { throw InternetFehler.falschesZiel(ziel) }
        if erlaubnis(zweck) == .nieGefragt, darfFragen {
            let frage = offeneFragen[zweck] ?? Task { await fragen(zweck) }
            offeneFragen[zweck] = frage
            let ja = await frage.value
            offeneFragen[zweck] = nil
            if erlaubnis(zweck) == .nieGefragt { setzen(zweck, ja ? .erlaubt : .verboten) }
        }
        guard erlaubnis(zweck) == .erlaubt else { throw InternetFehler.nichtErlaubt(zweck) }
        let id = UUID()
        protokoll.insert(Protokolleintrag(id: id, zweck: zweck, ziel: ziel, adresse: adresse, was: was, wann: uhr(), ausgang: .laeuft), at: 0)
        if protokoll.count > Self.protokollGrenze { protokoll.removeLast(protokoll.count - Self.protokollGrenze) }
        laufend += 1
        gesendet += 1
        return id
    }

    /// Schließt eine mit `verbindungBeginnen` begonnene Verbindung im Protokoll ab.
    public func verbindungBeenden(_ id: UUID, _ wie: Ausgang) {
        ausgang(id, wie)
        laufend = Swift.max(0, laufend - 1)
    }

    /// Eine Anfrage, die von außen kommt (Claude Code über den Connector): steht im Protokoll wie eine ausgehende
    /// und lässt die Leuchte kurz aufleuchten. Nur mit Erlaubnis des Zwecks; sonst nichts.
    @discardableResult
    public func eingang(_ zweck: Zweck, von: String, adresse: String = "", was: String) -> Bool {
        guard erlaubnis(zweck) == .erlaubt else { return false }
        protokoll.insert(Protokolleintrag(id: UUID(), zweck: zweck, ziel: von, adresse: adresse, was: was,
                                          wann: uhr(), ausgang: .fertig), at: 0)
        if protokoll.count > Self.protokollGrenze { protokoll.removeLast(protokoll.count - Self.protokollGrenze) }
        gesendet += 1
        return true
    }

    private func ausgang(_ id: UUID, _ ausgang: Ausgang) {
        if let i = protokoll.firstIndex(where: { $0.id == id }) { protokoll[i].ausgang = ausgang }
    }

    /// Nur ein fehlendes Netz heißt „keine Verbindung“; ein Abbruch ist ein Abbruch; alles andere ist fehlgeschlagen.
    public static func einordnen(_ error: Error) -> (Ausgang, InternetFehler) {
        if error is CancellationError { return (.abgebrochen, .abgebrochen) }
        if let url = error as? URLError {
            switch url.code {
            case .cancelled: return (.abgebrochen, .abgebrochen)
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
                 .dnsLookupFailed, .timedOut, .dataNotAllowed, .internationalRoamingOff:
                return (.keineVerbindung, .keineVerbindung)
            default: break
            }
        }
        return (.fehlgeschlagen, .fehlgeschlagen)
    }

    // MARK: Speichern

    /// „wetter=erlaubt“, durch Kommas getrennt, sortiert.
    public static func text(_ erlaubnisse: [Zweck: Erlaubnis]) -> String {
        erlaubnisse.map { "\($0.key.rawValue)=\($0.value.rawValue)" }.sorted().joined(separator: ",")
    }

    /// Unbekannte Zwecke und Werte fallen weg.
    public static func erlaubnisse(_ text: String?) -> [Zweck: Erlaubnis] {
        var ergebnis: [Zweck: Erlaubnis] = [:]
        for paar in (text ?? "").split(separator: ",") {
            let teile = paar.split(separator: "=").map(String.init)
            if teile.count == 2, let zweck = Zweck(rawValue: teile[0]), let wert = Erlaubnis(rawValue: teile[1]) {
                ergebnis[zweck] = wert
            }
        }
        return ergebnis
    }
}

/// S-086: die Ziele der Weiterleitungen einer Anfrage (das Netz meldet sie aus seinem eigenen Faden).
final class Weiterleitungen: @unchecked Sendable {
    private let schloss = NSLock()
    private var liste: [URL] = []
    func dazu(_ url: URL) { schloss.withLock { liste.append(url) } }
    var alle: [URL] { schloss.withLock { liste } }
}

/// Sammelt einen Strom von Bytes mit Grenze: wirft `URLError(.dataLengthExceedsMaximum)`, sobald mehr als `grenze`
/// Bytes kommen oder angekündigt sind (`erwartet`, -1: unbekannt), ohne den Rest zu laden.
@inlinable
public func gesammelt<S: AsyncSequence>(_ strom: S, erwartet: Int64, grenze: Int) async throws -> Data where S.Element == UInt8 {
    guard erwartet <= Int64(grenze) else { throw URLError(.dataLengthExceedsMaximum) }
    var daten = Data()
    daten.reserveCapacity(min(Int(max(erwartet, 0)), grenze))
    for try await byte in strom {
        guard daten.count < grenze else { throw URLError(.dataLengthExceedsMaximum) }
        daten.append(byte)
    }
    return daten
}
