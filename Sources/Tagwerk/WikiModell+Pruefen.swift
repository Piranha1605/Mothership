import Foundation
import TagwerkKit

/// S-089: „Wiki prüfen“ nach den festen Regeln des Prüfskripts, ohne KI. Liest das Wiki frisch von der Platte (mit dem
/// Stamm und den Regeln in AGENTS.md); „Beheben“ schreibt über `anwenden` (vorher eine Version, ⌘Z nimmt es zurück).
extension WikiModell {
    /// Zeigt rechts die Prüfung und prüft frisch.
    func pruefenZeigen() {
        if bearbeitet { bearbeitenBeenden() }
        guard !bearbeitet, zustand == .bereit else { return }
        if graph.offen { graphUmschalten() }
        nebenansicht = .pruefen
        Task { await pruefen() }
    }

    /// Prüft das Wiki auf der Platte. Liest im Hintergrund; das Ergebnis kommt in `pruefung`.
    func pruefen() async {
        guard let ordner else { pruefung = nil; return }
        // Läuft schon eine Prüfung, liest sie die Platte vielleicht vor dieser Änderung: danach noch einmal.
        if pruefungLaeuft {
            pruefenNochmal = true
            // Wer wartet, bekommt das Ergebnis des Laufs nach dieser Änderung.
            while pruefungLaeuft || pruefenNochmal { try? await Task.sleep(for: .milliseconds(50)) }
            return
        }
        pruefungLaeuft = true
        pruefNummer += 1
        let nummer = pruefNummer
        let ergebnis = await Task.detached(priority: .userInitiated) { Self.pruefen(ordner: ordner) }.value
        pruefungLaeuft = false
        // Inzwischen ein anderes Wiki gewählt: das Ergebnis gehört nicht mehr hierher.
        if nummer == pruefNummer, self.ordner == ordner {
            pruefung = ergebnis
            pruefungFehlgeschlagen = ergebnis == nil
        }
        if pruefenNochmal {
            pruefenNochmal = false
            await pruefen()
        }
    }

    /// Die Prüfung eines Wiki-Ordners: alle Dateien (ohne versteckte Ordner und `files/`), ihre Texte, der Stamm, AGENTS.md.
    nonisolated static func pruefen(ordner: URL) -> Wikipruefung.Ergebnis? {
        guard let wiki = try? Wiki.lesen(ordner: ordner) else { return nil }
        let fm = FileManager.default
        let stamm = (try? fm.contentsOfDirectory(atPath: ordner.path)) ?? []
        let agents = try? String(contentsOf: ordner.appendingPathComponent("AGENTS.md"), encoding: .utf8)
        return Wikipruefung.pruefen(dateien: wiki.dateien, texte: wiki.texte, stamm: stamm, agents: agents,
                                    existiert: { fm.fileExists(atPath: ordner.appendingPathComponent($0).path) })
    }

    /// Ein Klick auf einen Fund: die Seite zeigen (eine Datei, die keine Seite ist, wird im Finder gezeigt).
    func fundOeffnen(_ fund: Wikifund) {
        if wiki?.texte[fund.pfad] != nil {
            nebenansicht = nil
            gewaehlt = fund.pfad
        } else if let url = adresse(fund.pfad), !Store.isOverridden {
            FinderZeigen.zeigen(url)
        }
    }

    /// Heute als Datum der Kopfzeile (`2026-12-02`).
    static var heute: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: .now)
    }

    /// Behebt einen Fund (nur was sicher geht); ⌘Z nimmt es zurück.
    func beheben(_ fund: Wikifund, undo: UndoManager?) {
        behebenAlle([fund], undo: undo, name: String(localized: "Beheben"))
    }

    /// Behebt alles, was sicher geht, in einem Schritt (ein ⌘Z nimmt alles zurück).
    func allesBeheben(undo: UndoManager?) {
        behebenAlle(pruefung?.funde.filter(\.behebbar) ?? [], undo: undo, name: String(localized: "Alles beheben"))
    }

    var behebbareFunde: Int { pruefung?.funde.filter(\.behebbar).count ?? 0 }

    private func behebenAlle(_ funde: [Wikifund], undo: UndoManager?, name: String) {
        guard let ordner, !bearbeitet, !funde.isEmpty, let frisch = try? Wiki.lesen(ordner: ordner) else { return }
        // Nacheinander auf denselben Texten: mehrere Zeilen im Inhaltsverzeichnis landen alle darin.
        var texte = frisch.texte
        for fund in funde {
            guard let plan = Wikipruefung.beheben(fund, texte: texte, themen: frisch.themen, datum: Self.heute) else { continue }
            texte = plan.angewendet(auf: texte)
        }
        var plan = Wikiplan()
        for (pfad, text) in texte where frisch.texte[pfad] != text { plan.schreiben[pfad] = text }
        guard !plan.schreiben.isEmpty else { return }
        undo?.beginUndoGrouping()
        defer {
            undo?.setActionName(name)
            undo?.endUndoGrouping()
        }
        guard anwenden(plan, name: name, undo: undo, anlass: .beheben) else { return }
        nachRueckgaengigPruefen(undo)
        Task { await pruefen() }
    }

    private func nachRueckgaengigPruefen(_ undo: UndoManager?) {
        undo?.registerUndo(withTarget: self) { modell in
            Task { await modell.pruefen() }
            modell.nachRueckgaengigPruefen(undo)
        }
    }

    /// Nach einem übernommenen Vorschlag: still prüfen (die Zeile „Wiki prüfen“ zeigt die Zahl der Funde).
    func nachVorschlagPruefen() {
        Task { await pruefen() }
    }
}
