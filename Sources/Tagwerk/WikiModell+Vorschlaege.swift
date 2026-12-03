import CryptoKit
import Foundation
import TagwerkKit

/// S-088 und S-089: was rechts statt einer Seite steht.
enum WikiNebenansicht: Equatable {
    /// Die Vorschläge; mit Kennung ein bestimmter, ohne die leere Ansicht.
    case vorschlag(UUID?)
    /// „Wiki prüfen“ (S-089).
    case pruefen
}

/// S-088: Vorschläge prüfen und übernehmen. Ein Vorschlag liegt in Motherships Datenordner, nie im Wiki. Übernehmen
/// sichert vorher Versionen, schreibt die gewählten Änderungen und die Log-Zeile; ⌘Z nimmt alles zurück und bringt den
/// Vorschlag wieder. Eine Seite, die sich seit dem Vorschlag geändert hat, wird nie still überschrieben.
extension WikiModell {
    /// Die Ablage des gewählten Wiki-Ordners (ein Ordner je Wiki, wie die Versionen).
    var vorschlagsablage: Vorschlagsablage? {
        guard let ordner else { return nil }
        let schluessel = Self.schluessel(ordner)
        let kurz = Insecure.SHA1.hash(data: Data(schluessel.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        let name = (schluessel as NSString).lastPathComponent + " " + kurz
        return Vorschlagsablage(ordner: Self.datenordner.appendingPathComponent("Vorschlaege", isDirectory: true)
            .appendingPathComponent(name, isDirectory: true))
    }

    func vorschlaegeLaden() {
        guard let ablage = vorschlagsablage else { vorschlaege = []; return }
        let neu = ablage.liste()
        if neu != vorschlaege { vorschlaege = neu }
        // Der gezeigte Vorschlag ist weg (übernommen, verworfen): die leere Ansicht oder der nächste.
        if case .vorschlag(let id?) = nebenansicht, !neu.contains(where: { $0.id == id }) {
            vorschlagZeigen(neu.first?.id)
        } else if nebenansicht == .vorschlag(nil), let erster = neu.first {
            // Die leere Ansicht war offen, jetzt kommt ein Vorschlag: ihn zeigen.
            vorschlagZeigen(erster.id)
        }
    }

    /// Legt einen Vorschlag ab (Ingest, Fragen, Prüfen); er erscheint in der Liste.
    @discardableResult
    func vorschlagAblegen(_ vorschlag: Wikivorschlag) -> Bool {
        guard let ablage = vorschlagsablage, !vorschlag.aenderungen.isEmpty || vorschlag.log != nil,
              (try? ablage.speichern(vorschlag)) != nil else { return false }
        vorschlaegeLaden()
        return true
    }

    /// Der gerade gezeigte Vorschlag.
    var gezeigterVorschlag: Wikivorschlag? {
        guard case .vorschlag(let id?) = nebenansicht else { return nil }
        return vorschlaege.first { $0.id == id }
    }

    /// Zeigt einen Vorschlag rechts (ohne: die Ansicht „Vorschläge“, leer oder mit dem neuesten).
    func vorschlagZeigen(_ id: UUID?) {
        if bearbeitet { bearbeitenBeenden() }
        guard !bearbeitet else { return }
        if graph.offen { graphUmschalten() }
        let ziel = id ?? vorschlaege.first?.id
        if nebenansicht != .vorschlag(ziel) {
            vorschlagAbgewaehlt = []
            nebenansicht = .vorschlag(ziel)
        }
        vorschlagJetztLesen()
    }

    /// Liest, wie die betroffenen Dateien des gezeigten Vorschlags jetzt auf der Platte stehen.
    func vorschlagJetztLesen() {
        guard let vorschlag = gezeigterVorschlag else { vorschlagJetzt = [:]; return }
        vorschlagJetzt = jetztAufPlatte(vorschlag)
    }

    /// Eine Datei, die da ist, aber kein lesbarer Text: zählt als Konflikt (passt zu keinem Text eines Vorschlags).
    static let unlesbar = "\u{0}unlesbar"

    /// Der Text jeder betroffenen Datei auf der Platte; dazu das Log (um eine schon angehängte Zeile zu erkennen).
    /// Ein Pfad, der über eine Verknüpfung aus dem Wiki hinaus oder in geschützte Ordner führt, zählt als unlesbar.
    private func jetztAufPlatte(_ vorschlag: Wikivorschlag) -> [String: String] {
        var jetzt: [String: String] = [:]
        for pfad in vorschlag.aenderungen.map(\.pfad) + ["log.md"] {
            guard let url = adresse(pfad) else { continue }
            guard pfad == "log.md" || pfadBleibtImWiki(pfad) else { jetzt[pfad] = Self.unlesbar; continue }
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            jetzt[pfad] = (try? String(contentsOf: url, encoding: .utf8)) ?? Self.unlesbar
        }
        return jetzt
    }

    /// Ob ein Pfad, mit allen Verknüpfungen aufgelöst, im Wiki bleibt und dort erlaubt ist.
    private func pfadBleibtImWiki(_ pfad: String, erlaubt: (String) -> Bool = Wikivorschlag.erlaubt) -> Bool {
        guard let ordner, let url = adresse(pfad), let basis = Self.echterPfad(ordner) else { return false }
        // Der tiefste Ordner, den es gibt, mit aufgelösten Verknüpfungen; der Rest (eine neue Seite) hängt daran.
        var da = url
        var rest: [String] = []
        var ziel: String?
        while ziel == nil, da.path.count > 1 {
            ziel = Self.echterPfad(da)
            if ziel == nil { rest.insert(da.lastPathComponent, at: 0); da.deleteLastPathComponent() }
        }
        guard let ziel else { return false }
        let ganz = ([ziel] + rest).joined(separator: "/")
        guard ganz.hasPrefix(basis + "/") else { return false }
        return erlaubt(String(ganz.dropFirst(basis.count + 1)))
    }

    /// Der Pfad mit allen Verknüpfungen aufgelöst (nil: gibt es nicht).
    private static func echterPfad(_ url: URL) -> String? {
        guard let echt = realpath(url.path, nil) else { return nil }
        defer { free(echt) }
        return String(cString: echt)
    }

    /// Ob die Log-Zeile des Vorschlags schon am Ende des Logs steht (dann kommt sie nicht noch einmal).
    private func logSchonDa(_ vorschlag: Wikivorschlag) -> Bool {
        guard let log = vorschlag.log?.trimmingCharacters(in: .whitespacesAndNewlines), !log.isEmpty,
              let text = vorschlagJetzt["log.md"] else { return false }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(log)
    }

    /// Ob „alles“ übernommen wird: nichts abgewählt, kein Konflikt. Nur dann kommt die Log-Zeile mit.
    private func vorschlagGanz(_ vorschlag: Wikivorschlag) -> Bool {
        vorschlagAbgewaehlt.isEmpty && vorschlag.konflikte(jetzt: vorschlagJetzt).isEmpty
    }

    /// Was beim Übernehmen geschrieben würde (die gewählten Änderungen ohne Konflikte).
    var vorschlagPlan: Wikiplan? {
        guard let vorschlag = gezeigterVorschlag else { return nil }
        let auswahl = Set(vorschlag.aenderungen.map(\.pfad)).subtracting(vorschlagAbgewaehlt)
        return vorschlag.plan(auswahl: auswahl, jetzt: vorschlagJetzt)
    }

    /// Ob „Übernehmen“ etwas tut.
    var vorschlagUebernehmbar: Bool {
        guard let vorschlag = gezeigterVorschlag, !bearbeitet else { return false }
        return !(vorschlagPlan?.schreiben.isEmpty ?? true) || (vorschlag.log != nil && vorschlagGanz(vorschlag) && !logSchonDa(vorschlag))
    }

    func vorschlagAenderungUmschalten(_ pfad: String) {
        if vorschlagAbgewaehlt.contains(pfad) { vorschlagAbgewaehlt.remove(pfad) } else { vorschlagAbgewaehlt.insert(pfad) }
    }

    /// Übernimmt die gewählten Änderungen des gezeigten Vorschlags. Liest die Platte frisch: was sich inzwischen geändert
    /// hat, bleibt unberührt. Die Log-Zeile kommt nur mit, wenn alles gewählt ist.
    func vorschlagUebernehmen(undo: UndoManager?) {
        guard let vorschlag = gezeigterVorschlag, let ablage = vorschlagsablage, !bearbeitet,
              ablage.liste().contains(where: { $0.id == vorschlag.id }) else { return }
        // Hat sich seit dem Zeigen etwas geändert, das noch nicht als Konflikt zu sehen war: nichts tun, die Ansicht
        // zeigt es jetzt (die Person entscheidet neu).
        let gezeigt = vorschlag.konflikte(jetzt: vorschlagJetzt)
        vorschlagJetztLesen()
        guard vorschlag.konflikte(jetzt: vorschlagJetzt).isSubset(of: gezeigt) else { return }
        guard vorschlagUebernehmbar, let plan = vorschlagPlan else { return }
        let ganz = vorschlagGanz(vorschlag) && !logSchonDa(vorschlag)
        let name = String(localized: "Vorschlag übernehmen")
        undo?.beginUndoGrouping()
        defer {
            undo?.setActionName(name)
            undo?.endUndoGrouping()
        }
        // Zuerst eingetragen, also beim Rückgängig zuletzt: die Ansicht liest die Platte, wenn alles zurück ist.
        jetztNachRueckgaengig(undo)
        if !plan.schreiben.isEmpty {
            ordnerAnlegen(fuer: plan.schreiben.keys.filter { vorschlagJetzt[$0] == nil }, undo: undo)
            guard anwenden(plan, name: name, undo: undo, anlass: .vorschlag) else { return }
        }
        if let log = vorschlag.log, ganz { logAnhaengen(log, undo: undo) }
        vorschlagAusAblage(vorschlag, ablage: ablage, undo: undo, name: name)
        // S-089: still prüfen, was der Vorschlag am Wiki geändert hat.
        nachVorschlagPruefen()
    }

    /// Verwirft den gezeigten Vorschlag (⌘Z holt ihn zurück). Am Wiki ändert sich nichts.
    func vorschlagVerwerfen(undo: UndoManager?) {
        guard let vorschlag = gezeigterVorschlag, let ablage = vorschlagsablage else { return }
        let name = String(localized: "Vorschlag verwerfen")
        // Eine eigene Gruppe: auch ein Rückgängig ohne Gruppen je Ereignis nimmt es an (sonst eine Ausnahme von AppKit).
        undo?.beginUndoGrouping()
        // S-090: eine verworfene Quelle arbeitet die KI nicht gleich wieder ein (bis „Jetzt verarbeiten“).
        if let quelle = vorschlag.quelle { eingangLiegenSetzen(quelle, true, undo: undo) }
        vorschlagAusAblage(vorschlag, ablage: ablage, undo: undo, name: name)
        undo?.setActionName(name)
        undo?.endUndoGrouping()
    }

    /// Nimmt den Vorschlag aus der Ablage; ⌘Z legt ihn wieder ab und zeigt ihn.
    private func vorschlagAusAblage(_ vorschlag: Wikivorschlag, ablage: Vorschlagsablage, undo: UndoManager?, name: String) {
        ablage.entfernen(vorschlag.id)
        vorschlaegeLaden()
        undo?.registerUndo(withTarget: self) { modell in
            try? ablage.speichern(vorschlag)
            modell.vorschlaegeLaden()
            modell.vorschlagZeigen(vorschlag.id)
            // Wiederholen: wieder aus der Ablage (ohne die Seiten; die bringt das Wiederholen des Schreibens). Das trägt
            // auch das nächste Rückgängig wieder ein.
            undo?.registerUndo(withTarget: modell) { m in m.vorschlagAusAblage(vorschlag, ablage: ablage, undo: undo, name: name) }
            undo?.setActionName(name)
        }
    }

    /// Trägt ein Rückgängig ein, das die betroffenen Dateien des gezeigten Vorschlags frisch liest (und beim
    /// Wiederholen dasselbe wieder einträgt).
    private func jetztNachRueckgaengig(_ undo: UndoManager?) {
        undo?.registerUndo(withTarget: self) { modell in
            modell.vorschlagJetztLesen()
            modell.jetztNachRueckgaengig(undo)
        }
    }

    /// Legt fehlende Ordner für neue Seiten an (ein neues Thema); ⌘Z nimmt sie wieder weg, wenn sie leer sind.
    private func ordnerAnlegen(fuer pfade: [String], undo: UndoManager?) {
        let fm = FileManager.default
        var neu: [URL] = []
        for pfad in pfade {
            guard let url = adresse(pfad)?.deletingLastPathComponent() else { continue }
            var ordner = url
            var fehlend: [URL] = []
            while !fm.fileExists(atPath: ordner.path), ordner.path.count > 1 { fehlend.append(ordner); ordner.deleteLastPathComponent() }
            guard !fehlend.isEmpty, (try? fm.createDirectory(at: url, withIntermediateDirectories: true)) != nil else { continue }
            neu += fehlend
        }
        guard !neu.isEmpty else { return }
        undo?.registerUndo(withTarget: self) { modell in
            for ordner in neu where (try? fm.contentsOfDirectory(atPath: ordner.path))?.isEmpty == true {
                try? fm.removeItem(at: ordner)
            }
            modell.ordnerAnlegen(fuer: pfade, undo: undo)
        }
    }

    /// Hängt eine Zeile ans Log an (nur anhängen, wie die Regeln des Wikis sagen). ⌘Z nimmt genau diese Zeile wieder weg,
    /// solange danach niemand etwas an das Log geschrieben hat.
    private func logAnhaengen(_ zeile: String, undo: UndoManager?) {
        guard Wikischutz.erlaubt("log.md", .anhaengen), pfadBleibtImWiki("log.md", erlaubt: { $0 == "log.md" }), let url = adresse("log.md") else { return }
        // Ein Log, das da ist, aber nicht lesbar: nicht anfassen.
        let da = FileManager.default.fileExists(atPath: url.path)
        let alt = (try? String(contentsOf: url, encoding: .utf8))
        guard !da || alt != nil else { return }
        let neu = Wikivorschlag.logAngehaengt(zeile, an: alt ?? "")
        guard (try? dateiErsetzen(url, mit: neu)) != nil else { return }
        eigeneSchreibungen["log.md"] = (neu, .now)
        undo?.registerUndo(withTarget: self) { modell in
            guard (try? String(contentsOf: url, encoding: .utf8)) == neu else { return }
            if let alt { try? modell.dateiErsetzen(url, mit: alt) } else { try? FileManager.default.removeItem(at: url) }
            modell.eigeneSchreibungen["log.md"] = (alt ?? "", .now)
            undo?.registerUndo(withTarget: modell) { m in m.logAnhaengen(zeile, undo: undo) }
        }
    }
}
