import AppKit
import Foundation
import SwiftUI
import TagwerkKit

/// S-073: eine Wiki-Seite umbenennen, in ein anderes Thema verschieben oder in den Papierkorb legen. Links und
/// Inhaltsverzeichnis ziehen mit; ⌘Z nimmt alles zurück, solange niemand die betroffenen Dateien inzwischen geändert hat.
/// Ausgelagert aus WikiModell.swift; die gespeicherten Werte bleiben dort.
extension WikiModell {
    /// Was der Plan einer Aktion schreiben, verschieben und löschen würde; nil mit Grund, wenn es nicht geht.
    func umbenennenPlan(_ titel: String) -> Result<Wikiplan, Wikipflege.Fehler>? {
        guard let gewaehlt, let wiki else { return nil }
        return Wikipflege.umbenennen(gewaehlt, titel: titel, wiki: wiki, index: indexText(), datum: Wikibearbeitung.heute())
    }

    /// Das Wiki, wie es jetzt auf der Platte steht: Pläne entstehen nie aus einem Stand, den die Wache noch nicht kennt.
    func frischesWiki() -> Wiki? {
        guard let ordner else { return nil }
        return try? Wiki.lesen(ordner: ordner)
    }

    func umbenennen(_ titel: String, undo: UndoManager?) {
        guard darfPflegen, let gewaehlt, let frisch = frischesWiki(),
              case .success(let plan) = Wikipflege.umbenennen(gewaehlt, titel: titel, wiki: frisch, index: indexText(),
                                                             datum: Wikibearbeitung.heute()) else { return }
        umbenennenOffen = false
        anwenden(plan, name: String(localized: "Umbenennen"), undo: undo, anlass: .umbenennen)
    }

    func verschieben(nach thema: WikiThema, undo: UndoManager?) {
        guard darfPflegen, let gewaehlt, let frisch = frischesWiki(), gewaehlteSeite?.thema != thema else { return }
        guard case .success(let plan) = Wikipflege.verschieben(gewaehlt, nach: thema, wiki: frisch, index: indexText(),
                                                              datum: Wikibearbeitung.heute()) else { return }
        anwenden(plan, name: String(localized: "Verschieben"), undo: undo, anlass: .umbenennen)
    }

    /// Wie viele Seiten auf die gewählte verweisen (für die Rückfrage vor dem Löschen).
    /// Gerechnet, wenn gefragt wird (nicht aus dem Verzeichnis, das nach einer Aktion kurz noch rechnet).
    var verweiseAufGewaehlte: Int {
        guard let gewaehlt, let wiki else { return 0 }
        return wiki.backlinks(gewaehlt).count
    }

    func loeschen(undo: UndoManager?) {
        loeschenFrage = false
        guard darfPflegen, let gewaehlt, let frisch = frischesWiki(),
              case .success(let plan) = Wikipflege.loeschen(gewaehlt, wiki: frisch, index: indexText()) else { return }
        anwenden(plan, name: String(localized: "In den Papierkorb legen"), undo: undo, anlass: .loeschen)
    }

    /// Ob die gewählte Seite umbenannt, verschoben oder gelöscht werden darf (nur Wiki-Seiten, nicht während des Bearbeitens).
    var darfPflegen: Bool {
        guard let gewaehlt, !bearbeitet, nebenansicht == nil else { return false }
        return gewaehlt.hasPrefix("wiki/") && Wikischutz.erlaubt(gewaehlt) && wiki?.texte[gewaehlt] != nil
    }

    /// Wendet einen Plan auf die Platte an und merkt das Gegenstück für ⌘Z. Vorher stehen die Texte aller betroffenen
    /// Dateien fest; ⌘Z setzt sie nur zurück, wenn danach niemand etwas an ihnen geändert hat.
    /// Mit `anlass` hebt Mothership vorher von jeder betroffenen Seite eine Version auf (S-079).
    @discardableResult
    func anwenden(_ plan: Wikiplan, name: String, undo: UndoManager?, anlass: Wikiversion.Anlass? = nil) -> Bool {
        let vorher = Dictionary(uniqueKeysWithValues: plan.betroffen.compactMap { pfad in
            adresse(pfad).flatMap { try? String(contentsOf: $0, encoding: .utf8) }.map { (pfad, $0) }
        })
        if let anlass { for (pfad, text) in vorher { versionSichern(text, von: pfad, anlass: anlass) } }
        guard schreibenAufPlatte(plan, vorher: vorher) else { return false }
        // S-079: Versionen ziehen mit (auch beim ⌘Z, das hierüber zurückzieht).
        versionsablage?.umziehen(plan.umziehen)
        // Das Wiki kennt den neuen Stand sofort (die nächste Aktion soll nicht auf das Neulesen warten).
        if let alt = wiki {
            var dateien = Set(alt.dateien)
            for (von, nach) in plan.umziehen { dateien.remove(von); dateien.insert(nach) }
            dateien.subtract(plan.loeschen)
            dateien.formUnion(plan.schreiben.keys)
            let neu = Wiki(themen: alt.themen, dateien: dateien.sorted(), texte: plan.angewendet(auf: alt.texte))
            wiki = neu
            Task { [weak self] in
                let verzeichnis = await Task.detached { neu.backlinkVerzeichnis() }.value
                guard let self, self.wiki?.texte == neu.texte else { return }
                self.backlinkVerzeichnis = verzeichnis
            }
        }
        // S-077: Lesezeichen ziehen mit (auch beim ⌘Z, das hierüber zurückzieht).
        lesezeichenUmziehen(plan.umziehen)
        let nachher = plan.angewendet(auf: vorher)
        let zurueck = plan.umkehrung(vorher: vorher)
        // Die gewählte Seite folgt ihrem Umzug; eine gelöschte führt zurück.
        let alt = gewaehlt
        if let alt, let neu = plan.umziehen[alt] {
            imVerlauf = true
            gewaehlt = neu
            imVerlauf = false
        }
        // Was danach nicht da sein darf: alte Pfade von Umzügen und gelöschte Dateien (legt sie jemand neu an, kein ⌘Z).
        let abwesend = Set(plan.umziehen.keys).union(plan.loeschen).subtracting(nachher.keys)
        undo?.registerUndo(withTarget: self) { modell in
            modell.zuruecknehmen(zurueck, erwartet: nachher, abwesend: abwesend, name: name, undo: undo, auswahl: alt)
        }
        undo?.setActionName(name)
        Task {
            await laden()
            // Nur, wenn die Seite wirklich fehlt (ein schnelles ⌘Z kann sie schon zurückgebracht haben).
            if let alt, plan.loeschen.contains(alt), gewaehlt == alt,
               !(adresse(alt).map { FileManager.default.fileExists(atPath: $0.path) } ?? false) { vonGeloeschterSeiteZurueck() }
        }
        return true
    }

    /// ⌘Z: nur, wenn auf der Platte noch steht, was die Aktion geschrieben hat (sonst ein Satz unten, nichts geändert).
    private func zuruecknehmen(_ plan: Wikiplan, erwartet: [String: String], abwesend: Set<String>, name: String,
                               undo: UndoManager?, auswahl: String?) {
        let jetzt = erwartet.keys.allSatisfy { pfad in
            adresse(pfad).flatMap { try? String(contentsOf: $0, encoding: .utf8) } == erwartet[pfad]
        } && abwesend.allSatisfy { pfad in adresse(pfad).map { !FileManager.default.fileExists(atPath: $0.path) } ?? true }
        guard jetzt, !bearbeitet else {
            zuruecknehmenHinweis = String(localized: "„\(name)“ lässt sich nicht zurücknehmen: die Seiten wurden seitdem geändert.")
            return
        }
        anwenden(plan, name: name, undo: undo)
        if let auswahl, wiki?.dateien.contains(auswahl) != false || plan.schreiben[auswahl] != nil {
            imVerlauf = true
            gewaehlt = auswahl
            imVerlauf = false
        }
    }

    /// Umzüge, Löschungen (Papierkorb; im Prüflauf nur gemerkt), dann neue Texte. Geht ein Schritt nicht, wird alles schon
    /// Getane zurückgedreht (aus `vorher`): kein halber Plan mit kaputten Links. Falsch mit Hinweis, wenn es nicht ging.
    private func schreibenAufPlatte(_ plan: Wikiplan, vorher: [String: String]) -> Bool {
        let fm = FileManager.default
        var umgezogen: [(von: URL, nach: URL)] = []
        var geschrieben: [String] = []
        var geloescht: [String] = []
        do {
            for (von, nach) in plan.umziehen {
                guard Wikischutz.erlaubt(von), Wikischutz.erlaubt(nach), let a = adresse(von), let b = adresse(nach) else { continue }
                try fm.createDirectory(at: b.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: a, to: b)
                umgezogen.append((a, b))
                if let text = vorher[von] { eigeneSchreibungen[nach] = (text, .now) }
            }
            for pfad in plan.loeschen {
                guard Wikischutz.erlaubt(pfad), let url = adresse(pfad) else { continue }
                if Store.isOverridden {
                    Self.papierkorbImPruefLauf.append((try? String(contentsOf: url, encoding: .utf8)) ?? "")
                    try fm.removeItem(at: url)
                } else {
                    try fm.trashItem(at: url, resultingItemURL: nil)
                }
                geloescht.append(pfad)
            }
            for (pfad, text) in plan.schreiben {
                guard Wikischutz.erlaubt(pfad), let url = adresse(pfad) else { continue }
                try dateiErsetzen(url, mit: text)
                eigeneSchreibungen[pfad] = (text, .now)
                geschrieben.append(pfad)
            }
        } catch {
            // Zurückdrehen in umgekehrter Reihenfolge: Texte, gelöschte Dateien, Umzüge.
            for pfad in geschrieben {
                guard let url = adresse(pfad) else { continue }
                // Nach einem Umzug steht der alte Text unter dem alten Pfad in `vorher`.
                let alterPfad = plan.umziehen.first(where: { $0.value == pfad })?.key ?? pfad
                if let alt = vorher[alterPfad] { try? dateiErsetzen(url, mit: alt) }
            }
            for pfad in geloescht {
                if let url = adresse(pfad), let alt = vorher[pfad] { try? Data(alt.utf8).write(to: url, options: .atomic) }
            }
            for (a, b) in umgezogen.reversed() { try? fm.moveItem(at: b, to: a) }
            zuruecknehmenHinweis = String(localized: "Das ging nicht, nichts wurde geändert: \(error.localizedDescription)")
            return false
        }
        return true
    }
}
