import AppKit
import Foundation
import SwiftUI
import TagwerkKit

/// S-071: eine neue Wiki-Seite anlegen und das Anlegen zurücknehmen.
/// Ausgelagert aus WikiModell.swift; die gespeicherten Werte bleiben dort.
extension WikiModell {
    // MARK: Neue Seite (S-071)

    /// Was im Fenster „Neue Wiki-Seite“ steht.
    struct NeueSeite: Equatable {
        var titel = ""
        var thema: WikiThema?
        var art: WikiArt = .concept
        var satz = ""
        /// Fester Dateiname (aus einem toten Link); sonst aus dem Titel.
        var name: String?
        /// Der tote Link, aus dem die Seite entsteht.
        var ausLink: String?
        /// S-085: die Rohdatei aus dem Eingang, die diese Seite übernimmt.
        var quelle: String?
        /// Das Inhaltsverzeichnis, einmal beim Öffnen gelesen (nicht bei jedem Tastendruck).
        var index = ""
        /// Feintuning 12: die Überblicksseite eines neuen Projekts (der Satz ist dann das Ziel).
        var projekt = false
    }


    /// Öffnet „Neue Wiki-Seite“; das Thema ist das der gewählten Seite, sonst das erste.
    func neueSeiteOeffnen(titel: String = "", name: String? = nil, ausLink: String? = nil) {
        guard zustand == .bereit, let wiki, !bearbeitet else { return }
        let thema = gewaehlteSeite?.thema ?? wiki.themen.first
        schreibfehler = nil
        neueSeite = NeueSeite(titel: titel, thema: thema, name: name, ausLink: ausLink, index: indexText())
    }

    /// Ein toter Link: die Seite mit genau diesem Namen anlegen (wenn er als Dateiname taugt); der Titel wird lesbar
    /// („fehlt-noch“ → „Fehlt noch“).
    func neueSeiteAusLink(_ link: String) {
        toterLink = nil
        let name = Wikiname.aus(link) == link ? link : nil
        var titel = name.map { $0.replacingOccurrences(of: "-", with: " ") } ?? link
        if let erstes = titel.first { titel = erstes.uppercased() + titel.dropFirst() }
        neueSeiteOeffnen(titel: titel, name: name, ausLink: link)
    }

    /// Was „Anlegen“ täte: eine neue Datei oder der Hinweis, dass es den Namen schon gibt.
    var neueSeitePlan: Wikineu.Plan? {
        guard let neu = neueSeite, let thema = neu.thema, let wiki,
              !neu.titel.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        if neu.projekt {
            return Projekt.plan(name: neu.titel, ziel: neu.satz, datum: Wikibearbeitung.heute(), wiki: wiki, index: neu.index)?.seite
        }
        return Wikineu.plan(titel: neu.titel, thema: thema, art: neu.art, satz: neu.satz, datum: Wikibearbeitung.heute(),
                            name: neu.name, quelle: neu.quelle, wiki: wiki, index: neu.index)
    }

    func indexText() -> String {
        adresse("index.md").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "# Index\n"
    }

    /// „Anlegen“: Datei schreiben, Zeile ins Inhaltsverzeichnis, Seite im Editor öffnen. ⌘Z nimmt es zurück, solange die
    /// Seite unverändert ist. Geht das Inhaltsverzeichnis nicht, wird auch die Seite nicht angelegt.
    @discardableResult
    func neueSeiteAnlegen(undo: UndoManager?) -> Bool {
        guard case .anlegen(let pfad, let text, let zeile, _, let abschnittNeu)? = neueSeitePlan,
              let datei = adresse(pfad), let indexDatei = adresse("index.md"),
              Wikischutz.erlaubt(pfad), Wikischutz.erlaubt("index.md") else { return false }
        // Das Inhaltsverzeichnis jetzt neu lesen: hat es jemand inzwischen geändert, kommt die Zeile in dessen Stand.
        let jetzt = indexText()
        let thema = neueSeite?.thema?.titel ?? ""
        let projekt = neueSeite?.projekt == true
        let index = Inhaltsverzeichnis.einfuegen(zeile, abschnitt: thema, in: jetzt, reihenfolge: wiki?.themen.map(\.titel) ?? [])
        do {
            try FileManager.default.createDirectory(at: datei.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: datei, options: .withoutOverwriting)
        } catch {
            schreibfehler = String(localized: "Die Seite ließ sich nicht anlegen: \(error.localizedDescription)")
            return false
        }
        do {
            try dateiErsetzen(indexDatei, mit: index)
        } catch {
            try? FileManager.default.removeItem(at: datei)
            schreibfehler = String(localized: "Die Seite ließ sich nicht anlegen: \(error.localizedDescription)")
            return false
        }
        eigeneSchreibungen[pfad] = (text, .now)
        eigeneSchreibungen["index.md"] = (index, .now)
        neueSeite = nil
        undo?.registerUndo(withTarget: self) { modell in
            modell.anlegenZuruecknehmen(pfad: pfad, text: text, zeile: zeile, abschnittMitnehmen: abschnittNeu)
        }
        undo?.setActionName(String(localized: "Anlegen der Seite"))
        Task {
            await laden()
            gewaehlt = pfad
            // Ein Projekt zeigt seinen Überblick; eine leere Seite will gleich geschrieben werden.
            if !projekt { bearbeitenBeginnen() }
        }
        return true
    }

    /// ⌘Z nach dem Anlegen: nur, solange die Seite unverändert ist (sonst bleibt sie, und ein Satz sagt warum). Dann kommt die
    /// Datei in den Papierkorb und die Zeile aus dem Inhaltsverzeichnis. Prüfläufe legen nichts in den Papierkorb der Person.
    func anlegenZuruecknehmen(pfad: String, text: String, zeile: String, abschnittMitnehmen: Bool) {
        if bearbeitungsPfad == pfad { bearbeitenBeenden() }
        guard bearbeitungsPfad != pfad, let datei = adresse(pfad) else {
            zuruecknehmenHinweis = String(localized: "Die neue Seite ist noch im Editor; erst „Fertig“, dann ⌘Z.")
            return
        }
        let jetzt = (try? String(contentsOf: datei, encoding: .utf8)) ?? ""
        // Geändert (von dir, Claude Code oder neXt)? Dann bleibt die Seite: ⌘Z soll nie Text wegwerfen.
        guard Wikibearbeitung.teilen(jetzt).rumpf.trimmingCharacters(in: .whitespacesAndNewlines)
                == Wikibearbeitung.teilen(text).rumpf.trimmingCharacters(in: .whitespacesAndNewlines) else {
            zuruecknehmenHinweis = String(localized: "Die Seite wurde seit dem Anlegen geändert und bleibt. Löschen geht im Finder.")
            return
        }
        if Store.isOverridden {
            Self.papierkorbImPruefLauf.append(jetzt)
            try? FileManager.default.removeItem(at: datei)
        } else {
            do {
                try FileManager.default.trashItem(at: datei, resultingItemURL: nil)
            } catch {
                zuruecknehmenHinweis = String(localized: "Die Seite ließ sich nicht in den Papierkorb legen: \(error.localizedDescription)")
                return
            }
        }
        if let indexDatei = adresse("index.md") {
            let index = indexText()
            let ohne = Inhaltsverzeichnis.entfernen(zeile, aus: index, abschnittMitnehmen: abschnittMitnehmen)
            if ohne != index, (try? dateiErsetzen(indexDatei, mit: ohne)) != nil { eigeneSchreibungen["index.md"] = (ohne, .now) }
        }
        if gewaehlt == pfad { vonGeloeschterSeiteZurueck() }
        Task { await laden() }
    }


    /// Ersetzt eine Datei so, dass Finder-Tags und andere Angaben bleiben (eine Verknüpfung: ihr Ziel).
    func dateiErsetzen(_ url: URL, mit text: String) throws {
        let ziel = url.resolvingSymlinksInPath()
        guard FileManager.default.fileExists(atPath: ziel.path) else {
            try Data(text.utf8).write(to: ziel, options: .atomic)
            return
        }
        let zwischen = FileManager.default.temporaryDirectory.appendingPathComponent("Mothership-\(UUID().uuidString).md")
        try Data(text.utf8).write(to: zwischen)
        _ = try FileManager.default.replaceItemAt(ziel, withItemAt: zwischen)
    }
}
