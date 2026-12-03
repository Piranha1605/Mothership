import Foundation
import TagwerkKit

/// Wie Mothership mit dem eigenen KI-Programm spricht; im Prüfmodus eine Attrappe ohne Netz.
protocol ProgrammLeitung: AnyObject {
    func holen(_ url: URL) async throws -> Data
    func senden(_ url: URL, _ body: Data) async throws -> Data
    /// Die Antwort Zeile für Zeile, wie sie kommt.
    func zeilen(_ url: URL, _ body: Data) -> AsyncThrowingStream<String, Error>
}

/// Folgt keiner Weiterleitung weg von diesem Mac: sonst könnte ein Programm den Chat anderswohin schicken.
private final class NurDieserMac: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let host = request.url?.host?.lowercased(), Programmadresse.erlaubt.contains(host) else { return nil }
        return request
    }
}

/// Über das Netz, aber nur zu diesem Mac (die Adresse ist geprüft, Weiterleitungen und Proxys aus): nichts geht ins Internet.
final class NetzLeitung: ProgrammLeitung {
    private let sitzung: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 120
        c.connectionProxyDictionary = [:]
        return URLSession(configuration: c, delegate: NurDieserMac(), delegateQueue: nil)
    }()

    private func anfrage(_ url: URL, _ body: Data?) -> URLRequest {
        // Ein großes Modell lädt beim ersten Mal eine Weile: Fragen dürfen bis zu fünf Minuten dauern.
        var r = URLRequest(url: url, timeoutInterval: body == nil ? 5 : 300)
        if let body {
            r.httpMethod = "POST"
            r.httpBody = body
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return r
    }

    private static func pruefen(_ antwort: URLResponse) throws {
        guard let http = antwort as? HTTPURLResponse else { throw KIFehler.programmAntwortetNicht }
        // 404: das Programm läuft, kennt das Modell aber nicht (mehr).
        if http.statusCode == 404 { throw KIFehler.modellFehlt }
        guard (200..<300).contains(http.statusCode) else { throw KIFehler.programmAntwortetNicht }
    }

    /// Nur Adressen auf diesem Mac, bei jeder Anfrage; abgebrochen heißt abgebrochen (nicht „antwortet nicht“).
    private static func nurHier(_ url: URL) throws {
        guard let host = url.host?.lowercased(), Programmadresse.erlaubt.contains(host) else { throw KIFehler.programmAntwortetNicht }
    }

    private static func abbruch(_ fehler: Error) -> Error {
        (fehler as? URLError)?.code == .cancelled ? CancellationError() : fehler
    }

    func holen(_ url: URL) async throws -> Data {
        try Self.nurHier(url)
        let (data, antwort): (Data, URLResponse)
        do { (data, antwort) = try await sitzung.data(for: anfrage(url, nil)) } catch { throw Self.abbruch(error) }
        try Self.pruefen(antwort)
        return data
    }

    func senden(_ url: URL, _ body: Data) async throws -> Data {
        try Self.nurHier(url)
        let (data, antwort): (Data, URLResponse)
        do { (data, antwort) = try await sitzung.data(for: anfrage(url, body)) } catch { throw Self.abbruch(error) }
        try Self.pruefen(antwort)
        return data
    }

    func zeilen(_ url: URL, _ body: Data) -> AsyncThrowingStream<String, Error> {
        let r = anfrage(url, body)
        let sitzung = sitzung
        return AsyncThrowingStream { fortsetzung in
            let arbeit = Task {
                do {
                    if let url = r.url { try Self.nurHier(url) }
                    let (bytes, antwort) = try await sitzung.bytes(for: r)
                    try Self.pruefen(antwort)
                    for try await zeile in bytes.lines { fortsetzung.yield(zeile) }
                    fortsetzung.finish()
                } catch {
                    fortsetzung.finish(throwing: Self.abbruch(error))
                }
            }
            fortsetzung.onTermination = { _ in arbeit.cancel() }
        }
    }
}

/// Im Prüfmodus: ein „KI-Programm“ mit zwei Modellen, ohne Netz.
final class TestLeitung: ProgrammLeitung {
    /// Ob das Programm „läuft“.
    var laeuft = true
    var modelle = #"{"models":[{"name":"llama3.2:latest","size":2019393189},{"name":"qwen2.5:32b","size":19851336960}]}"#
    var antwort = "Hallo aus dem KI-Programm."
    /// Kennt das gewählte Modell nicht mehr (wie Ollama mit 404).
    var ohneModell = false

    /// Was gerade geladen ist (Ollamas `/api/ps`, S-035).
    var geladen = #"{"models":[{"name":"llama3.2:latest","size":3221225472}]}"#

    func holen(_ url: URL) async throws -> Data {
        guard laeuft else { throw KIFehler.programmAntwortetNicht }
        if url.path == "/api/ps" { return Data(geladen.utf8) }
        guard url.path == Programmart.ollama.modellPfad else { throw KIFehler.programmAntwortetNicht }
        return Data(modelle.utf8)
    }

    func senden(_ url: URL, _ body: Data) async throws -> Data {
        guard laeuft else { throw KIFehler.programmAntwortetNicht }
        if ohneModell { throw KIFehler.modellFehlt }
        return Self.json(["message": ["content": antwort]])
    }

    static func json(_ wert: [String: Any]) -> Data { (try? JSONSerialization.data(withJSONObject: wert)) ?? Data() }

    func zeilen(_ url: URL, _ body: Data) -> AsyncThrowingStream<String, Error> {
        let laeuft = laeuft, ohneModell = ohneModell, woerter = antwort.split(separator: " ")
        return AsyncThrowingStream { f in
            guard laeuft else { return f.finish(throwing: KIFehler.programmAntwortetNicht) }
            if ohneModell { return f.finish(throwing: KIFehler.modellFehlt) }
            for (i, w) in woerter.enumerated() {
                f.yield(String(decoding: TestLeitung.json(["message": ["content": (i == 0 ? "" : " ") + w]]), as: UTF8.self))
            }
            f.finish()
        }
    }
}

/// Ein Modell aus dem eigenen KI-Programm (Ollama, LM Studio) als Anbieter für Chat, Erkennen, Notiz und Diagramm.
final class ProgrammKI: KIAnbieter {
    let adresse: URL
    let modell: String
    let art: Programmart
    private let leitung: ProgrammLeitung
    /// Der bisherige Chat, damit das Programm sich an das Gesagte erinnert: Rahmen und die letzten Nachrichten.
    private var verlauf: [[String: String]] = []
    static let verlaufGrenze = 20

    init(adresse: URL, modell: String, art: Programmart, leitung: ProgrammLeitung) {
        self.adresse = adresse
        self.modell = modell
        self.art = art
        self.leitung = leitung
    }

    private var chatURL: URL { adresse.appending(path: String(art.chatPfad.dropFirst())) }

    private func body(_ nachrichten: [[String: String]], strom: Bool) -> Data {
        (try? JSONSerialization.data(withJSONObject: ["model": modell, "messages": nachrichten, "stream": strom] as [String: Any])) ?? Data()
    }

    /// Eine Frage ohne Strom, mit eigenen Anweisungen; die ganze Antwort als Text.
    private func fragen(_ text: String, anweisungen: String) async throws -> String {
        let data: Data
        do {
            data = try await leitung.senden(chatURL, body([["role": "system", "content": anweisungen], ["role": "user", "content": text]], strom: false))
        } catch is CancellationError {
            throw CancellationError()
        } catch let fehler as KIFehler {
            throw fehler
        } catch {
            throw KIFehler.programmAntwortetNicht
        }
        guard let antwort = Programmantwort.ganz(data, art: art) else { throw KIFehler.anderer }
        return antwort
    }

    func antworten(frage: String, anweisungen: String, neuerChat: Bool) -> AsyncThrowingStream<String, Error> {
        if neuerChat || verlauf.isEmpty { verlauf = [["role": "system", "content": anweisungen]] }
        verlauf.append(["role": "user", "content": frage])
        if verlauf.count > Self.verlaufGrenze + 1 { verlauf.removeSubrange(1...(verlauf.count - Self.verlaufGrenze - 1)) }
        let zeilen = leitung.zeilen(chatURL, body(verlauf, strom: true))
        let art = art
        return antwortStrom { [weak self] fortsetzung in
            var bisher = ""
            do {
                for try await zeile in zeilen {
                    guard let stueck = Programmantwort.stueck(zeile, art: art), !stueck.isEmpty else { continue }
                    bisher += stueck
                    fortsetzung.yield(bisher)
                }
            } catch is CancellationError {
                // Nach „Stopp“ zählt, was schon da war, wie im Chat zu sehen.
                self?.verlauf.append(["role": "assistant", "content": bisher])
                throw CancellationError()
            } catch {
                // Ohne Antwort fällt die Frage aus dem Verlauf, sonst stünden zwei Fragen hintereinander.
                if self?.verlauf.last?["role"] == "user" { self?.verlauf.removeLast() }
                throw (error as? KIFehler) ?? KIFehler.programmAntwortetNicht
            }
            self?.verlauf.append(["role": "assistant", "content": bisher])
        }
    }

    func erkennen(_ satz: String, jetzt: Date) async throws -> Erkennung {
        let anweisungen = Erkennungsrahmen.anweisungen(jetzt: jetzt) + """

        Antworte nur mit einem JSON-Objekt mit den Feldern art („termin“, „aufgabe“ oder „keins“), titel, datum, uhrzeit,
        dauerMinuten und dringlichkeit („keine“, „niedrig“, „mittel“ oder „hoch“).
        """
        return Programmantwort.erkennungen(try await fragen(satz, anweisungen: anweisungen)).first ?? Erkennung(art: "keins", titel: "")
    }

    func aufgabenLesen(_ notiz: String, jetzt: Date) async throws -> [Erkennung] {
        let anweisungen = Notizaufgaben.anweisungen(jetzt: jetzt) + """

        Antworte nur mit einer JSON-Liste von Objekten mit den Feldern titel, datum und dringlichkeit.
        """
        return Programmantwort.erkennungen(try await fragen(notiz, anweisungen: anweisungen), art: "aufgabe")
    }

    func diagrammZeichnen(_ anfrage: String) async throws -> String {
        try await fragen(anfrage, anweisungen: DiagrammKI.anweisungen)
    }
}
