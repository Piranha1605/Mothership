import Foundation
import TagwerkKit

/// S-090: Neues aus dem Eingang einarbeiten lassen. Die KI der Aufgabe „Wiki“ liest eine Quelle, Mothership richtet ihre
/// Antwort nach den Regeln, prüft sie (S-089) und legt sie als Vorschlag ab (S-088); ins Wiki kommt erst, was die Person
/// übernimmt. Von selbst eine Quelle nach der anderen, solange Mothership offen ist; von Hand „Jetzt verarbeiten“.
extension WikiModell {
    /// Neue Quellen, die auf die KI warten: nicht liegen gelassen, ohne offenen Vorschlag, ohne Fehler in dieser Sitzung.
    var eingangOffen: [String] {
        let mitVorschlag = Set(vorschlaege.compactMap(\.quelle))
        return neueQuellen.filter { !eingangLiegen.contains($0) && !mitVorschlag.contains($0) && eingangFehler[$0] == nil }
    }

    /// Ob für diese Quelle schon ein Vorschlag wartet.
    func hatVorschlag(_ pfad: String) -> Bool { vorschlaege.contains { $0.quelle == pfad } }

    /// Die nächste offene Quelle einarbeiten, wenn das von selbst geht und gerade nichts läuft.
    func eingangWeiter() {
        guard eingangVonSelbst, eingangInArbeit == nil, zustand == .bereit, let naechste = eingangOffen.first,
              let anbieter = kiFuerWiki?() else { return }
        verarbeiten(naechste, anbieter: anbieter)
    }

    /// „Jetzt verarbeiten“: die gewählte (oder genannte) Quelle, auch wenn sie liegen gelassen war oder schiefging.
    func quelleVerarbeiten(_ pfad: String? = nil) {
        guard let pfad = pfad ?? gewaehlt, neueQuellen.contains(pfad), eingangInArbeit == nil, !hatVorschlag(pfad) else { return }
        eingangFehler[pfad] = nil
        // Nicht über eingangLiegenSetzen: das stieße „von selbst“ an, und dieselbe Quelle liefe zweimal.
        if eingangLiegen.remove(pfad) != nil { eingangLiegenSichern() }
        guard let anbieter = kiFuerWiki?() else {
            eingangFehler[pfad] = String(localized: "Keine KI für das Wiki bereit. Wähle ein Modell in Einstellungen > KI.")
            return
        }
        verarbeiten(pfad, anbieter: anbieter)
    }

    /// Ob „Jetzt verarbeiten“ für die gewählte Quelle geht.
    var darfVerarbeiten: Bool {
        guard let gewaehlt, neueQuellen.contains(gewaehlt), !bearbeitet else { return false }
        return eingangInArbeit == nil && !hatVorschlag(gewaehlt)
    }

    /// Bricht das Einarbeiten ab (die Quelle bleibt im Eingang).
    func verarbeitenAbbrechen() {
        guard let pfad = eingangInArbeit else { return }
        eingangAufgabe?.cancel()
        eingangAufgabe = nil
        eingangInArbeit = nil
        // Von selbst kommt sie nicht gleich wieder dran.
        eingangLiegenSetzen(pfad, true)
    }

    private func verarbeiten(_ pfad: String, anbieter: KIAnbieter) {
        guard let ordner else { return }
        eingangInArbeit = pfad
        eingangAufgabe = Task { [weak self] in
            guard let self else { return }
            do {
                let vorschlag = try await einarbeiten(pfad, ordner: ordner, anbieter: anbieter)
                guard !Task.isCancelled, self.ordner == ordner, eingangInArbeit == pfad else { return }
                if let vorschlag, vorschlagAblegen(vorschlag) {
                    eingangFehler[pfad] = nil
                } else {
                    eingangFehler[pfad] = String(localized: "Die Antwort der KI ließ sich nicht verwenden.")
                }
            } catch is CancellationError {
                return
            } catch {
                if self.ordner == ordner, eingangInArbeit == pfad {
                    if case KIFehler.nichtFuerClaude(let satz) = error { eingangFehler[pfad] = satz } else {
                        eingangFehler[pfad] = String(localized: "Die KI konnte die Quelle nicht einarbeiten.")
                    }
                }
            }
            if eingangInArbeit == pfad {
                eingangInArbeit = nil
                eingangAufgabe = nil
                eingangWeiter()
            }
        }
    }

    /// Liest Wiki und Quelle frisch, fragt die KI (lange Quellen in Stücken) und baut den Vorschlag.
    func einarbeiten(_ pfad: String, ordner: URL, anbieter: KIAnbieter) async throws -> Wikivorschlag? {
        let gelesen = await Task.detached(priority: .userInitiated) { () -> (Wikiingest.Lage, String?)? in
            guard let lage = Self.lage(ordner: ordner) else { return nil }
            let url = ordner.appendingPathComponent(pfad)
            let text = lage.texte[pfad] ?? (try? String(contentsOf: url, encoding: .utf8)) ?? Dateitext.lesen(url)
            return (lage, text)
        }.value
        guard let (lage, quelltext) = gelesen, let quelltext,
              !quelltext.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw KIFehler.anderer }
        // S-087: was nie zu Claude darf (privater Ordner, Schlüssel, „cloud: false“), auch nicht in Quelle oder Regeln.
        if anbieter is ClaudeKI, let grund = Cloudsperre.pruefen("", quellen: [(pfad: pfad, text: quelltext),
                                                                            (pfad: "index.md", text: lage.texte["index.md"] ?? ""),
                                                                            (pfad: "AGENTS.md", text: lage.agents ?? "")]) {
            throw KIFehler.nichtFuerClaude(grund.satz)
        }
        let heute = Self.heute
        let anweisungen = Wikiingest.anweisungen(agents: lage.agents, index: lage.texte["index.md"] ?? "", themen: lage.themen, heute: heute)
        let stuecke = Wikiingest.stuecke(quelltext)
        var antworten: [Wikiingest.Antwort] = []
        for (i, stueck) in stuecke.enumerated() {
            try Task.checkCancellation()
            var letzte = ""
            let frage = Wikiingest.frage(quelle: pfad, text: stueck, teil: i + 1, von: stuecke.count)
            for try await teil in anbieter.antworten(frage: frage, anweisungen: anweisungen, neuerChat: true) { letzte = teil }
            try Task.checkCancellation()
            antworten.append(Wikiingest.lesen(letzte))
        }
        let titel = Wikieingang.titel(pfad: pfad, text: lage.texte[pfad])
        return Wikiingest.vorschlag(Wikiingest.zusammen(antworten), quelle: pfad, quellTitel: titel, lage: lage, heute: heute)
    }

    // MARK: Liegen lassen

    /// „Nicht verarbeiten“ (an) und „Wieder verarbeiten“ (aus); bleibt über einen Neustart. ⌘Z nimmt es zurück.
    func eingangLiegenSetzen(_ pfad: String, _ liegen: Bool, undo: UndoManager? = nil) {
        guard eingangLiegen.contains(pfad) != liegen else { return }
        if liegen { eingangLiegen.insert(pfad) } else { eingangLiegen.remove(pfad) }
        eingangLiegenSichern()
        if undo != nil {
            undo?.registerUndo(withTarget: self) { modell in modell.eingangLiegenSetzen(pfad, !liegen, undo: undo) }
        }
        if !liegen { eingangWeiter() }
    }

    private var eingangLiegenDatei: URL? {
        vorschlagsablage.map { Self.datenordner.appendingPathComponent("Eingang", isDirectory: true)
            .appendingPathComponent($0.ordner.lastPathComponent + ".json") }
    }

    func eingangLiegenLaden() {
        guard let datei = eingangLiegenDatei, let daten = try? Data(contentsOf: datei),
              let liste = try? JSONDecoder().decode([String].self, from: daten) else { eingangLiegen = []; return }
        eingangLiegen = Set(liste)
    }

    func eingangLiegenSichern() {
        guard let datei = eingangLiegenDatei else { return }
        try? FileManager.default.createDirectory(at: datei.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(eingangLiegen.sorted()).write(to: datei, options: .atomic)
    }
}
