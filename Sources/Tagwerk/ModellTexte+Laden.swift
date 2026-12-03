import Foundation
import KIFinderKit

/// Die Sätze der Seite Laden (S-048, S-049), übersetzbar. KIFinderKit schreibt sie fest auf Deutsch und mit „KIFinder“;
/// Mothership baut sie hier aus den Teilen, die das Kit offenlegt, neu. Größen formt das Kit weiter auf Deutsch (`SizeText`).
extension ModellTexte {
    /// Der eine Satz zu einem Problem, mit dem Ausweg.
    static func problem(_ problem: LoadProblem) -> String {
        switch problem {
        case .ollamaNotRunning: String(localized: "Ollama läuft nicht. Öffne Ollama aus dem Ordner Programme oder starte im Terminal „ollama serve“.")
        case .ollamaNotInstalled: String(localized: "Ollama ist nicht installiert. Lade es von ollama.com, öffne es und klicke dann auf „Erneut prüfen“.")
        case .offline: String(localized: "Keine Verbindung zu ollama.com. Prüfe die Internetverbindung und versuche es erneut.")
        case .ollamaOffline: String(localized: "Ollama erreicht das Internet nicht. Prüfe die Verbindung und versuche es erneut.")
        case .unknownVariant(let variante): String(localized: "„\(variante)“ gibt es bei Ollama nicht.")
        case .diskFull: String(localized: "Auf dem Mac ist nicht genug Platz für dieses Modell. Lege Modelle, die du nicht brauchst, in den Papierkorb.")
        case .libraryUnreadable: String(localized: "ollama.com hat seine Seite geändert; Mothership kann sie nicht lesen. Ein Update von Mothership behebt das.")
        case .ollama(let text): String(localized: "Ollama meldet: \(text)")
        case .http(let status): String(localized: "ollama.com antwortet mit Fehler \(status). Versuche es später noch einmal.")
        case .unfinished: String(localized: "Der Download endete ohne Abschluss. Versuche es noch einmal.")
        case .hubUnreadable: String(localized: "huggingface.co antwortet anders als erwartet; Mothership kann die Antwort nicht lesen. Ein Update von Mothership behebt das.")
        case .hubOffline: String(localized: "Keine Verbindung zu huggingface.co. Prüfe die Internetverbindung und versuche es erneut.")
        case .needsLogin: String(localized: "Dieses Modell braucht eine Anmeldung bei Hugging Face. Mothership lädt es nicht; öffne seine Seite auf Hugging Face.")
        case .hubNotFound(let datei): String(localized: "„\(datei)“ gibt es auf Hugging Face nicht (mehr).")
        case .hubHTTP(let status): String(localized: "huggingface.co antwortet mit Fehler \(status). Versuche es später noch einmal.")
        case .lmStudioNotInstalled: String(localized: "LM Studio ist nicht installiert. Lade es von lmstudio.ai, öffne es einmal und klicke dann auf „Erneut prüfen“.")
        case .checksumMismatch(let datei): String(localized: "„\(datei)“ kam beschädigt an (die Prüfsumme stimmt nicht). Lade die Variante noch einmal.")
        case .writeFailed(let datei): String(localized: "Mothership konnte „\(datei)“ nicht in den Ordner von LM Studio schreiben.")
        case .notAllowed: String(localized: "Mothership darf zum Laden von Modellen nicht ins Internet. Erlaube es hier oder in der Internet-Leuchte.")
        }
    }

    /// Die Überschrift über einer leeren Liste, wenn die Suche nicht ging.
    static func suchProblem(_ problem: LoadProblem) -> String {
        switch problem {
        case .offline: String(localized: "Keine Verbindung zu ollama.com")
        case .hubOffline: String(localized: "Keine Verbindung zu huggingface.co")
        case .libraryUnreadable: String(localized: "ollama.com hat seine Seite geändert")
        case .hubUnreadable: String(localized: "huggingface.co antwortet anders als erwartet")
        case .notAllowed: String(localized: "Modelle laden ist nicht erlaubt")
        default: String(localized: "Die Suche hat nicht geklappt")
        }
    }

    /// Was ein Modell kann: das Kit schreibt „Werkzeuge“, „Denken“, „Bilder“ …
    static func faehigkeit(_ wort: String) -> String {
        switch wort {
        case "Werkzeuge": String(localized: "Werkzeuge")
        case "Denken": String(localized: "Denken")
        case "Bilder": String(localized: "Bilder")
        case "Bild": String(localized: "Bild")
        case "Einbettung": String(localized: "Einbettung")
        case "Audio": String(localized: "Audio")
        case "Cloud": String(localized: "Cloud")
        default: wort
        }
    }

    /// Die Beschreibung eines Treffers; bei Hugging Face „Fassung von Qwen/Qwen3-14B“.
    static func zusammenfassung(_ modell: CatalogModel) -> String {
        let vorsilbe = "Fassung von "
        guard modell.isOnHub, modell.summary.hasPrefix(vorsilbe) else { return modell.summary }
        let basis = String(modell.summary.dropFirst(vorsilbe.count))
        return String(localized: "Fassung von \(basis)")
    }

    /// Die Zeile unter einem Treffer: „0.6B, 8B, 235B · 58 Varianten · 45,3 Mio. Downloads“.
    static func trefferZeile(_ modell: CatalogModel) -> String {
        var teile: [String] = []
        if !modell.sizes.isEmpty { teile.append(modell.sizes.joined(separator: ", ")) }
        if let anzahl = modell.variantCount {
            teile.append(anzahl == 1 ? String(localized: "1 Variante") : String(localized: "\(anzahl) Varianten"))
        }
        if let downloads = modell.downloads {
            teile.append(String(localized: "\(anzahl(downloads)) Downloads"))
        }
        return teile.joined(separator: " · ")
    }

    /// „950“, „281 Tsd.“, „45,3 Mio.“, „1,2 Mrd.“: eine Nachkommastelle unter 100 einer Einheit, keine ab 100 (wie KIFinder).
    static func anzahl(_ wert: Int) -> String {
        func kurz(_ zahl: Double) -> String {
            zahl.formatted(.number.precision(.fractionLength(0...(zahl >= 100 ? 0 : 1))).locale(.tagwerk))
        }
        switch wert {
        case ..<1_000: return wert.formatted(.number.locale(.tagwerk))
        case ..<1_000_000: return String(localized: "\(kurz(Double(wert) / 1e3)) Tsd.")
        case ..<1_000_000_000: return String(localized: "\(kurz(Double(wert) / 1e6)) Mio.")
        default: return String(localized: "\(kurz(Double(wert) / 1e9)) Mrd.")
        }
    }

    /// Die Zeile in der Leiste: „42 % · 220 MB von 523 MB · 12,5 MB/s“.
    static func fortschritt(_ stand: DownloadProgress?) -> String {
        guard let stand else { return String(localized: "Bereite vor …") }
        switch stand.phase {
        case .preparing: return String(localized: "Bereite vor …")
        case .verifying: return String(localized: "Prüfe die Dateien …")
        case .done: return String(localized: "Fertig")
        case .downloading:
            var teile: [String] = []
            if let prozent = stand.percent { teile.append("\(prozent) %") }
            if stand.total > 0 {
                teile.append(String(localized: "\(SizeText.format(stand.completed)) von \(SizeText.format(stand.total))"))
            }
            if let tempo = stand.bytesPerSecond, tempo > 0 { teile.append("\(SizeText.format(Int64(tempo)))/s") }
            return teile.isEmpty ? String(localized: "Lade …") : teile.joined(separator: " · ")
        }
    }

    /// Kurz unter der Variante: „Passt in 16 GB“.
    static func passtKurz(_ passt: MemoryFit, speicher: UInt64) -> String {
        let gesamt = SizeText.memory(speicher)
        return switch passt {
        case .fits: String(localized: "Passt in \(gesamt)")
        case .tight: String(localized: "Knapp für \(gesamt)")
        case .tooBig: String(localized: "Zu groß für \(gesamt)")
        }
    }

    /// Der ganze Satz (Tooltip, VoiceOver).
    static func passt(_ passt: MemoryFit, speicher: UInt64) -> String {
        let gesamt = SizeText.memory(speicher)
        return switch passt {
        case .fits: String(localized: "Passt in den Arbeitsspeicher (\(gesamt))")
        case .tight: String(localized: "Knapp: braucht fast den ganzen Arbeitsspeicher (\(gesamt))")
        case .tooBig: String(localized: "Zu groß für den Arbeitsspeicher (\(gesamt))")
        }
    }

    /// „„qwen3:0.6b“ ist geladen und steht unter Ollama.“
    static func geladen(_ titel: String, programm: Program) -> String {
        String(localized: "„\(titel)“ ist geladen und steht unter \(programm.name).")
    }
}
