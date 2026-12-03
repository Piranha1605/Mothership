import Foundation

/// S-014: what went wrong on the Laden page, as one clear German sentence with the way out.
public enum LoadProblem: Error, Equatable, Sendable {
    /// Nobody answers on Ollama's port.
    case ollamaNotRunning
    /// Ollama is not on the Mac at all.
    case ollamaNotInstalled
    /// ollama.com is out of reach.
    case offline
    /// Ollama could not reach its registry.
    case ollamaOffline
    /// Ollama does not know this variant.
    case unknownVariant(String)
    case diskFull
    /// ollama.com answers, but its page no longer reads as KIFinder expects.
    case libraryUnreadable
    /// Any other message Ollama sends.
    case ollama(String)
    /// An HTTP status other than 200 from ollama.com.
    case http(Int)
    /// The stream ended before the download was done.
    case unfinished
    /// S-015: huggingface.co answers with something KIFinder cannot read.
    case hubUnreadable
    /// S-015: huggingface.co is out of reach.
    case hubOffline
    /// S-015: the repo is gated: only people logged in at Hugging Face who agreed may load it.
    case needsLogin(String)
    /// S-015: Hugging Face does not have this file (or this repo).
    case hubNotFound(String)
    /// S-015: an HTTP status other than 200 or 206 from huggingface.co.
    case hubHTTP(Int)
    /// S-015: LM Studio's models folder is not there.
    case lmStudioNotInstalled
    /// S-015: the loaded file does not have the SHA-256 Hugging Face names.
    case checksumMismatch(String)
    /// S-015: writing into LM Studio's folder failed.
    case writeFailed(String)
    /// Mothership (S-048): the person has not allowed „Modelle laden“ to go to the internet.
    case notAllowed

    /// Who KIFinder was talking to when a connection failed.
    public enum Peer: Sendable {
        /// The Ollama-Bibliothek on the internet.
        case library
        /// Ollama on this Mac.
        case ollama
        /// S-015: huggingface.co.
        case huggingFace
    }

    public var message: String {
        switch self {
        case .ollamaNotRunning: "Ollama läuft nicht. Öffne Ollama aus dem Ordner Programme oder starte im Terminal „ollama serve“."
        case .ollamaNotInstalled: "Ollama ist nicht installiert. Lade es von ollama.com, öffne es und klicke dann auf „Erneut prüfen“."
        case .offline: "Keine Verbindung zu ollama.com. Prüfe die Internetverbindung und versuche es erneut."
        case .ollamaOffline: "Ollama erreicht das Internet nicht. Prüfe die Verbindung und versuche es erneut."
        case .unknownVariant(let variant): "„\(variant)“ gibt es bei Ollama nicht."
        case .diskFull: "Auf dem Mac ist nicht genug Platz für dieses Modell. Lege Modelle, die du nicht brauchst, in den Papierkorb."
        case .libraryUnreadable: "ollama.com hat seine Seite geändert; KIFinder kann sie nicht lesen. Ein Update von KIFinder behebt das."
        case .ollama(let text): "Ollama meldet: \(text)"
        case .http(let status): "ollama.com antwortet mit Fehler \(status). Versuche es später noch einmal."
        case .unfinished: "Der Download endete ohne Abschluss. Versuche es noch einmal."
        case .hubUnreadable: "huggingface.co antwortet anders als erwartet; KIFinder kann die Antwort nicht lesen. Ein Update von KIFinder behebt das."
        case .hubOffline: "Keine Verbindung zu huggingface.co. Prüfe die Internetverbindung und versuche es erneut."
        case .needsLogin: "Dieses Modell braucht eine Anmeldung bei Hugging Face. KIFinder lädt es in dieser Version nicht; öffne seine Seite auf Hugging Face."
        case .hubNotFound(let file): "„\(file)“ gibt es auf Hugging Face nicht (mehr)."
        case .hubHTTP(let status): "huggingface.co antwortet mit Fehler \(status). Versuche es später noch einmal."
        case .lmStudioNotInstalled: "LM Studio ist nicht installiert. Lade es von lmstudio.ai, öffne es einmal und klicke dann auf „Erneut prüfen“."
        case .checksumMismatch(let file): "„\(file)“ kam beschädigt an (die Prüfsumme stimmt nicht). Lade die Variante noch einmal."
        case .writeFailed(let file): "KIFinder konnte „\(file)“ nicht in den Ordner von LM Studio schreiben."
        case .notAllowed: "Mothership darf zum Laden von Modellen nicht ins Internet. Erlaube es in der Internet-Leuchte."
        }
    }

    /// Turns any error from the network or from Ollama into a problem. A connection that fails on this Mac
    /// means Ollama does not listen; one that fails toward ollama.com means the internet is out of reach.
    public static func from(_ error: any Error, peer: Peer) -> LoadProblem {
        if let problem = error as? LoadProblem { return problem }
        switch peer {
        case .ollama:
            return .ollamaNotRunning
        case .library:
            return .offline
        case .huggingFace:
            return .hubOffline
        }
    }

    /// Ollama's own error text („pull model manifest: file does not exist“) for a variant.
    public static func fromOllama(_ text: String, variant: String) -> LoadProblem {
        let lower = text.lowercased()
        if lower.contains("file does not exist") || lower.contains("manifest unknown") || lower.contains("not found") {
            return .unknownVariant(variant)
        }
        if lower.contains("no space left") || lower.contains("not enough space") || lower.contains("insufficient") {
            return .diskFull
        }
        // Ollama could not reach registry.ollama.ai.
        if ["dial tcp", "no such host", "i/o timeout", "network is unreachable", "connection refused", "tls handshake"]
            .contains(where: lower.contains) {
            return .ollamaOffline
        }
        return .ollama(text)
    }

    /// S-015: an answer of huggingface.co other than 200 or 206 to a file: a gated repo answers 401 with
    /// `X-Error-Code: GatedRepo`; a repo or file that is not there 401 or 404 (docs/research/hugging-face-api.md).
    public static func fromHub(status: Int, headers: [String: String], repo: String, file: String) -> LoadProblem {
        let code = headers["x-error-code"]?.lowercased() ?? ""
        if code == "gatedrepo" || code == "gateddisabled" { return .needsLogin(repo) }
        if status == 401 || status == 404 || code.hasSuffix("notfound") { return .hubNotFound(file) }
        return .hubHTTP(status)
    }
}
