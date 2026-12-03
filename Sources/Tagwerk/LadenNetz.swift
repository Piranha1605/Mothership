import Foundation
import KIFinderKit
import TagwerkKit

/// S-048: der Weg der Seite „Laden“ ins Netz. KIFinderKit spricht über `HTTPTransport`; in Mothership geht jede Anfrage
/// erst durch die Internetpforte (Zweck „Modelle laden“): Ziel prüfen (`Pfortenweg`), beim ersten Mal um Erlaubnis
/// fragen, ins Internet-Protokoll schreiben, die Leuchte zählen lassen. Erst dann geht sie an `netz`: das echte Netz
/// (`URLSessionTransport`, das nur Weiterleitungen zu den Zielen des Zwecks folgt) oder im Prüflauf das Schein-Netz.
/// Ollama auf diesem Mac ist kein Internet und geht ohne Pforte; nur sein Laden (`/api/pull`) braucht die Erlaubnis.
nonisolated struct PfortenTransport: HTTPTransport {
    let pforte: Internetpforte
    let netz: any HTTPTransport
    /// Für Anfragen an diesem Mac (Ollama): folgt keiner Weiterleitung, damit nichts ohne Pforte ins Internet geht.
    var lokal: (any HTTPTransport)? = nil

    /// Das Netz von Mothership: im Prüflauf (APP_STORE) immer das Schein-Netz, nie ollama.com, huggingface.co oder das
    /// Ollama der Person.
    @MainActor
    static func mothership(pforte: Internetpforte) -> PfortenTransport {
        let netz: any HTTPTransport = Store.isOverridden ? ScheinNetz.transport : URLSessionTransport(follows: { url in
            if case .internet = Pfortenweg.fuer(url, zweck: .modelleLaden) { true } else { false }
        })
        let lokal: any HTTPTransport = Store.isOverridden ? ScheinNetz.transport : URLSessionTransport(follows: { _ in false })
        return PfortenTransport(pforte: pforte, netz: netz, lokal: lokal)
    }

    func send(_ request: URLRequest) async throws -> HTTPReply {
        let eintrag = try await oeffnen(request)
        do {
            let antwort = try await weg(request).send(request)
            await schliessen(eintrag, (200..<300).contains(antwort.status) ? .fertig : .fehlgeschlagen)
            return antwort
        } catch {
            await schliessen(eintrag, Internetpforte.einordnen(error).0)
            throw error
        }
    }

    func lines(_ request: URLRequest) async throws -> (status: Int, lines: AsyncThrowingStream<String, any Error>) {
        let eintrag = try await oeffnen(request)
        do {
            let (status, zeilen) = try await weg(request).lines(request)
            return (status, begleiten(zeilen, eintrag: eintrag, ok: status == 200))
        } catch {
            await schliessen(eintrag, Internetpforte.einordnen(error).0)
            throw error
        }
    }

    func chunks(_ request: URLRequest) async throws -> HTTPStream {
        let eintrag = try await oeffnen(request)
        do {
            let antwort = try await weg(request).chunks(request)
            return HTTPStream(status: antwort.status, headers: antwort.headers,
                              chunks: begleiten(antwort.chunks, eintrag: eintrag, ok: (200..<300).contains(antwort.status)))
        } catch {
            await schliessen(eintrag, Internetpforte.einordnen(error).0)
            throw error
        }
    }

    /// Anfragen an diesem Mac (auch Ollamas Laden) nehmen den Weg ohne Weiterleitungen; alles andere das Netz des Zwecks.
    private func weg(_ request: URLRequest) -> any HTTPTransport {
        guard let url = request.url, let lokal else { return netz }
        switch Pfortenweg.fuer(url, zweck: .modelleLaden) {
        case .lokal, .ueberProgramm: return lokal
        default: return netz
        }
    }

    /// Nil für eine Anfrage an diesem Mac; sonst der Eintrag im Protokoll. Ohne Erlaubnis: `LoadProblem.notAllowed`, das
    /// KIFinderKit unverändert durchreicht (die Seite sagt dann, wo man es erlaubt).
    private func oeffnen(_ request: URLRequest) async throws -> UUID? {
        guard let url = request.url else { throw URLError(.badURL) }
        switch Pfortenweg.fuer(url, zweck: .modelleLaden) {
        case .lokal:
            return nil
        case .internet(let ziel), .ueberProgramm(let ziel):
            do {
                return try await pforte.verbindungBeginnen(.modelleLaden, ziel: ziel, adresse: url.absoluteString,
                                                           was: LadenNetz.was(request), fragen: true)
            } catch InternetFehler.nichtErlaubt {
                throw LoadProblem.notAllowed
            }
        case .abgelehnt(let ziel):
            throw InternetFehler.falschesZiel(ziel)
        }
    }

    private func schliessen(_ eintrag: UUID?, _ ausgang: Ausgang) async {
        guard let eintrag else { return }
        await pforte.verbindungBeenden(eintrag, ausgang)
    }

    /// Reicht die Stücke weiter und schließt den Eintrag, wenn der Strom endet, scheitert oder abgebrochen wird.
    private func begleiten<Stueck: Sendable>(_ strom: AsyncThrowingStream<Stueck, any Error>, eintrag: UUID?,
                                             ok: Bool) -> AsyncThrowingStream<Stueck, any Error> {
        guard let eintrag else { return strom }
        let pforte = pforte
        let erfolg = Erfolgsmerker()
        return AsyncThrowingStream { fortsetzung in
            let arbeit = Task {
                do {
                    for try await stueck in strom {
                        // Ollama meldet am Ende {"status":"success"}; danach hört KIFinderKit auf zu lesen.
                        if let zeile = stueck as? String, zeile.contains("\"success\"") { erfolg.setzen() }
                        fortsetzung.yield(stueck)
                    }
                    let ausgang: Ausgang = erfolg.gesehen ? .fertig : Task.isCancelled ? .abgebrochen : ok ? .fertig : .fehlgeschlagen
                    await pforte.verbindungBeenden(eintrag, ausgang)
                    fortsetzung.finish()
                } catch {
                    await pforte.verbindungBeenden(eintrag, erfolg.gesehen ? .fertig
                                                   : Task.isCancelled ? .abgebrochen : Internetpforte.einordnen(error).0)
                    fortsetzung.finish(throwing: error)
                }
            }
            fortsetzung.onTermination = { _ in arbeit.cancel() }
        }
    }
}

/// Ob ein Strom sein Erfolgszeichen schon gezeigt hat (zwischen Lese- und Abbruch-Faden geteilt).
nonisolated final class Erfolgsmerker: @unchecked Sendable {
    private let schloss = NSLock()
    private var wert = false
    var gesehen: Bool { schloss.withLock { wert } }
    func setzen() { schloss.withLock { wert = true } }
}

/// Was eine Anfrage der Seite „Laden“ sendet, in Worten, für das Internet-Protokoll.
nonisolated enum LadenNetz {
    static func was(_ request: URLRequest) -> String {
        guard let url = request.url else { return "" }
        let teile = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let wert = { (name: String) in teile?.queryItems?.first { $0.name == name }?.value ?? "" }
        let pfad = url.pathComponents.filter { $0 != "/" }
        switch url.host()?.lowercased() ?? "" {
        case "ollama.com":
            if pfad == ["search"] {
                let worte = wert("q")
                return worte.isEmpty ? String(localized: "Beliebte Modelle der Ollama-Bibliothek")
                    : String(localized: "Suche „\(worte)“ in der Ollama-Bibliothek")
            }
            if pfad.count == 3, pfad[0] == "library", pfad[2] == "tags" { return String(localized: "Varianten von \(pfad[1])") }
            return String(localized: "Seite \(url.path)")
        case "registry.ollama.ai":
            return String(localized: "Größe einer Variante von \(pfad.dropFirst(2).first ?? "")")
        case "huggingface.co":
            if pfad == ["api", "models"] {
                let worte = wert("search")
                return worte.isEmpty ? String(localized: "Beliebte Modelle auf Hugging Face")
                    : String(localized: "Suche „\(worte)“ auf Hugging Face")
            }
            if pfad.count >= 5, pfad[0] == "api", pfad[1] == "models" { return String(localized: "Dateien von \(pfad[2])/\(pfad[3])") }
            if pfad.count >= 5, pfad[2] == "resolve" {
                let datei = pfad.dropFirst(4).joined(separator: "/")
                if let ab = request.value(forHTTPHeaderField: "Range")?.replacingOccurrences(of: "bytes=", with: "")
                    .replacingOccurrences(of: "-", with: ""), let byte = Int64(ab), byte > 0 {
                    return String(localized: "Datei \(datei) ab \(SizeText.format(byte))")
                }
                return String(localized: "Datei \(datei)")
            }
            return String(localized: "Seite \(url.path)")
        case "127.0.0.1", "localhost", "::1":
            let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let name = body?["model"] as? String ?? ""
            return String(localized: "Ollama auf diesem Mac lädt „\(name)“")
        default:
            return url.host() ?? ""
        }
    }
}
