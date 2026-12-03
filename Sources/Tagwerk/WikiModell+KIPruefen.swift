import Foundation
import TagwerkKit

/// S-091: „Mit KI prüfen“: die KI der Aufgabe „Wiki“ liest das ganze Wiki in Häppchen und sucht, was die festen Regeln
/// nicht finden (Widersprüche, fehlende Querverweise, Begriffe ohne Seite, Lücken, Veraltetes). Nur auf Klick, nie von
/// selbst. Das Ergebnis ist ein Vorschlag (S-088) mit Log `lint`; ins Wiki kommt erst, was die Person übernimmt.
extension WikiModell {
    enum KIPruefErgebnis { case vorschlag(Wikivorschlag), nichts, unbrauchbar }

    /// Ob unten in der Prüfung ein Stand der Prüfung mit KI steht.
    var kiPruefungZeigen: Bool { kiPruefungLaeuft || kiPruefungFehler != nil || kiPruefungNichts }

    /// Ob „Mit KI prüfen“ jetzt geht.
    var darfMitKIPruefen: Bool { zustand == .bereit && !bearbeitet && !kiPruefungLaeuft }

    func mitKIPruefen() {
        guard let ordner, zustand == .bereit, !bearbeitet, !kiPruefungLaeuft else { return }
        kiPruefungFehler = nil
        kiPruefungNichts = false
        guard let anbieter = kiFuerWiki?() else {
            kiPruefungFehler = String(localized: "Keine KI für das Wiki bereit. Wähle ein Modell in Einstellungen > KI.")
            return
        }
        kiPruefungLaeuft = true
        kiPruefungAufgabe = Task { [weak self] in
            guard let self else { return }
            do {
                let ergebnis = try await kiPruefen(ordner: ordner, anbieter: anbieter)
                guard !Task.isCancelled, self.ordner == ordner, kiPruefungLaeuft else { return }
                switch ergebnis {
                case .vorschlag(let vorschlag):
                    // Schreibt die Person gerade, bleibt der Vorschlag in der Liste, statt den Editor zu schließen.
                    if vorschlagAblegen(vorschlag) { if !bearbeitet { vorschlagZeigen(vorschlag.id) } }
                    else { kiPruefungFehler = String(localized: "Mothership konnte den Vorschlag nicht ablegen.") }
                case .nichts: kiPruefungNichts = true
                case .unbrauchbar: kiPruefungFehler = String(localized: "Die Antwort der KI ließ sich nicht verwenden.")
                }
            } catch is CancellationError {
                return
            } catch {
                guard self.ordner == ordner, kiPruefungLaeuft else { return }
                if case KIFehler.nichtFuerClaude(let satz) = error { kiPruefungFehler = satz } else {
                    kiPruefungFehler = String(localized: "Die KI konnte das Wiki nicht prüfen.")
                }
            }
            kiPruefungEnde()
        }
    }

    /// Bricht die Prüfung mit KI ab; nichts wird abgelegt.
    func kiPruefenAbbrechen() {
        kiPruefungAufgabe?.cancel()
        kiPruefungEnde()
    }

    func kiPruefungEnde() {
        kiPruefungAufgabe = nil
        kiPruefungLaeuft = false
        kiPruefungTeil = nil
    }

    /// Liest das Wiki frisch, fragt die KI Häppchen für Häppchen und baut den Vorschlag.
    func kiPruefen(ordner: URL, anbieter: KIAnbieter) async throws -> KIPruefErgebnis {
        guard let lage = await Task.detached(priority: .userInitiated, operation: { Self.lage(ordner: ordner) }).value else {
            throw KIFehler.anderer
        }
        let heute = Self.heute
        // S-087: mit Claude bleiben Seiten draußen, die nie hinausgehen (privat, Schlüssel, „cloud: false“); stehen
        // Regeln oder Inhaltsverzeichnis darunter, geht gar nichts hinaus.
        let texte = try Self.kiTexte(lage, claude: anbieter is ClaudeKI)
        let anweisungen = Wikilint.anweisungen(agents: lage.agents, index: lage.texte["index.md"] ?? "", heute: heute)
        let haeppchen = Wikilint.haeppchen(texte)
        guard !haeppchen.isEmpty else { return .nichts }
        var antworten: [Wikiingest.Antwort] = []
        var formatGesehen = false
        for (i, seiten) in haeppchen.enumerated() {
            try Task.checkCancellation()
            kiPruefungTeil = haeppchen.count > 1 ? (i + 1, haeppchen.count) : nil
            var letzte = ""
            let frage = Wikilint.frage(seiten: seiten, texte: texte, teil: i + 1, von: haeppchen.count)
            for try await teil in anbieter.antworten(frage: frage, anweisungen: anweisungen, neuerChat: true) { letzte = teil }
            try Task.checkCancellation()
            if letzte.contains("===") { formatGesehen = true }
            antworten.append(Wikiingest.lesen(letzte))
        }
        let antwort = Wikiingest.zusammen(antworten)
        if antwort.istLeer { return formatGesehen ? .nichts : .unbrauchbar }
        guard let vorschlag = Wikiingest.vorschlag(antwort, quelle: nil, quellTitel: String(localized: "Mit KI geprüft"),
                                                   lage: lage, heute: heute) else { return .unbrauchbar }
        return .vorschlag(vorschlag)
    }

    /// Die Seiten, die an die KI gehen dürfen. Mit Claude bleiben draußen: der private Ordner, Seiten mit Schlüsseln und
    /// mit „cloud: false“; stehen Regeln oder Inhaltsverzeichnis darunter, geht gar nichts hinaus.
    nonisolated static func kiTexte(_ lage: Wikiingest.Lage, claude: Bool) throws -> [String: String] {
        guard claude else { return lage.texte }
        if let grund = Cloudsperre.pruefen("", quellen: [(pfad: "index.md", text: lage.texte["index.md"] ?? ""),
                                                        (pfad: "AGENTS.md", text: lage.agents ?? "")]) {
            throw KIFehler.nichtFuerClaude(grund.satz)
        }
        return lage.texte.filter { Cloudsperre.pruefen("", quellen: [(pfad: $0.key, text: $0.value)]) == nil }
    }

    /// Das Wiki, wie es auf der Platte steht, mit dem Stamm und den Regeln (AGENTS.md).
    nonisolated static func lage(ordner: URL) -> Wikiingest.Lage? {
        guard let wiki = try? Wiki.lesen(ordner: ordner) else { return nil }
        let stamm = (try? FileManager.default.contentsOfDirectory(atPath: ordner.path)) ?? []
        let agents = try? String(contentsOf: ordner.appendingPathComponent("AGENTS.md"), encoding: .utf8)
        return Wikiingest.Lage(dateien: wiki.dateien, texte: wiki.texte, themen: wiki.themen, stamm: stamm, agents: agents)
    }
}
