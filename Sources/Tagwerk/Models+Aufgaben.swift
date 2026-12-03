import AppKit
import SwiftUI
import TagwerkKit

/// Aufgaben (S-009, S-010): sehen, abhaken, anlegen, bearbeiten, löschen, mit Rückgängig.
/// Ausgelagert aus Models.swift; die gespeicherten Werte bleiben dort.
extension AppModel {

    /// Die Gruppen der Aufgaben-Seite; gerade abgehakte stehen noch an ihrem alten Platz.
    var aufgabenGruppen: [(AufgabenGruppe, [Aufgabe])] {
        let sichtbar = aufgaben.map { a -> Aufgabe in
            var kopie = a
            if geradeAbgehakt.contains(a.id) { kopie.erledigt = false }
            return kopie
        }
        return Aufgabenliste.gruppen(sichtbar, jetzt: .now, mitErledigten: zeigeErledigte, kalender: kalender)
    }

    func istErledigt(_ id: String) -> Bool { aufgaben.first { $0.id == id }?.erledigt == true }

    func setzeErledigt(_ id: String, _ wert: Bool, undo: UndoManager?, name: String) {
        guard let i = aufgaben.firstIndex(where: { $0.id == id }) else { return }
        let vorher = aufgaben[i].erledigt
        do {
            try speicher.erledigt(aufgaben[i], wert)
        } catch {
            hinweis = String(localized: "Die Aufgabe konnte nicht gesichert werden. Versuch es noch einmal.")
            return
        }
        aufgaben[i].erledigt = wert
        let titel = aufgaben[i].titel
        abhakNummer[id, default: 0] += 1
        let nummer = abhakNummer[id]
        if wert {
            geradeAbgehakt.insert(id)
            AccessibilityNotification.Announcement(String(localized: "„\(titel)“ erledigt")).post()
            Task {
                try? await Task.sleep(for: .seconds(1))
                guard abhakNummer[id] == nummer else { return }
                geradeAbgehakt.remove(id)
                // Verschwindet die Zeile, soll keine unsichtbare Aufgabe gewählt bleiben.
                if !zeigeErledigte, ausgewaehlteAufgabe == id { ausgewaehlteAufgabe = nil }
            }
        } else {
            geradeAbgehakt.remove(id)
        }
        menuAufgabeSpiegeln()
        undo?.registerUndo(withTarget: self) { [weak undo] model in
            model.setzeErledigt(id, vorher, undo: undo, name: name)
        }
        undo?.setActionName(name)
    }

    /// Der Menüeintrag sagt, was er mit der gewählten Aufgabe tut.
    func menuAufgabeSpiegeln() {
        MenuState.shared.gewaehlteAufgabeErledigt = ausgewaehlteAufgabe.map(istErledigt) ?? false
    }

    /// „Neue Aufgabe“: im Kalender mit dem angeklickten Tag als Datum. Ist schon ein Blatt offen, bleibt es.
    func neueAufgabe(tag: Date? = nil) {
        guard aufgabenEntwurf == nil else { return }
        var neu = NeueAufgabe.vorschlag(tag: tag, kalender: kalender)
        if let erste = erinnerungsListen.first {
            neu.listeID = erste.id
            neu.liste = erste.titel
        }
        aufgabenOriginal = nil
        aufgabenFehler = nil
        aufgabenEntwurf = neu
    }

    func aufgabeBearbeiten(_ id: String) {
        guard let aufgabe = aufgaben.first(where: { $0.id == id }) else { return }
        ausgewaehlteAufgabe = id
        aufgabenOriginal = aufgabe
        aufgabenFehler = nil
        aufgabenEntwurf = aufgabe
    }

    func aufgabeAbbrechen() {
        aufgabenEntwurf = nil
        aufgabenOriginal = nil
        aufgabenFehler = nil
    }

    /// Legt an oder sichert die Änderung; ohne Titel bleibt das Blatt offen und sagt, was fehlt.
    func aufgabeSichern(undo: UndoManager?) {
        guard var neu = aufgabenEntwurf else { return }
        if let fehler = NeueAufgabe.pruefen(neu) {
            aufgabenFehler = fehler
            return
        }
        neu.titel = neu.titel.trimmingCharacters(in: .whitespacesAndNewlines)
        if let liste = erinnerungsListen.first(where: { $0.id == neu.listeID }) { neu.liste = liste.titel }
        let original = aufgabenOriginal
        // Nichts geändert: nichts sichern, kein Rückgängig-Schritt.
        if let original, original == neu {
            aufgabeAbbrechen()
            return
        }
        do {
            guard let original else {
                _ = try aufgabeEintragen(neu, undo: undo)
                aufgabeAbbrechen()
                return
            }
            let gespeichert = try speicher.sichern(neu, neu: false)
            aufgabeAbbrechen()
            if let i = aufgaben.firstIndex(where: { $0.id == gespeichert.id }) {
                aufgaben[i] = gespeichert
            } else {
                aufgaben.append(gespeichert)
            }
            ausgewaehlteAufgabe = gespeichert.id
            merkeAufgabeAendern(vorher: original, nachher: gespeichert, undo: undo)
        } catch {
            hinweis = String(localized: "Die Aufgabe konnte nicht gesichert werden. Versuch es noch einmal.")
        }
    }

    /// Legt eine neue Aufgabe an, mit Rückgängig: der gemeinsame Weg von Blatt und Chat.
    func aufgabeEintragen(_ aufgabe: Aufgabe, undo: UndoManager?, auswaehlen: Bool = true) throws -> Aufgabe {
        var neu = aufgabe
        neu.titel = neu.titel.trimmingCharacters(in: .whitespacesAndNewlines)
        if let liste = erinnerungsListen.first(where: { $0.id == neu.listeID }) { neu.liste = liste.titel }
        let gespeichert = try speicher.sichern(neu, neu: true)
        aufgaben.append(gespeichert)
        if auswaehlen { ausgewaehlteAufgabe = gespeichert.id }
        merkeAufgabeAnlegen(gespeichert, undo: undo)
        return gespeichert
    }

    func aufgabeLoeschen(_ id: String, undo: UndoManager?) {
        guard let aufgabe = aufgaben.first(where: { $0.id == id }) else { return }
        do {
            try speicher.loeschen(aufgabe)
        } catch {
            hinweis = String(localized: "Die Aufgabe konnte nicht gelöscht werden. Versuch es noch einmal.")
            return
        }
        aufgaben.removeAll { $0.id == id }
        if ausgewaehlteAufgabe == id { ausgewaehlteAufgabe = nil }
        if aufgabenOriginal?.id == id { aufgabeAbbrechen() }
        AccessibilityNotification.Announcement(String(localized: "„\(aufgabe.titel)“ gelöscht")).post()
        undo?.registerUndo(withTarget: self) { [weak undo] model in
            guard let zurueck = model.aufgabeNeuAnlegen(wie: aufgabe) else { return }
            undo?.registerUndo(withTarget: model) { [weak undo] model in model.aufgabeLoeschen(zurueck.id, undo: undo) }
            undo?.setActionName(String(localized: "Aufgabe löschen"))
        }
        undo?.setActionName(String(localized: "Aufgabe löschen"))
    }

    /// Legt eine gelöschte Aufgabe mit Motherships Angaben neu an (neue Kennung); nil mit Hinweis, wenn es nicht geht.
    func aufgabeNeuAnlegen(wie aufgabe: Aufgabe) -> Aufgabe? {
        var erneut = aufgabe
        erneut.id = UUID().uuidString
        do {
            let neu = try speicher.sichern(erneut, neu: true)
            aufgaben.append(neu)
            return neu
        } catch {
            hinweis = String(localized: "Die Aufgabe ließ sich nicht zurückholen. Leg sie bitte neu an.")
            return nil
        }
    }

    func merkeAufgabeAnlegen(_ aufgabe: Aufgabe, undo: UndoManager?) {
        undo?.registerUndo(withTarget: self) { [weak undo] model in
            guard (try? model.speicher.loeschen(aufgabe)) != nil else {
                model.hinweis = String(localized: "Rückgängig ging nicht: Die Aufgabe wurde inzwischen woanders geändert.")
                return
            }
            model.aufgaben.removeAll { $0.id == aufgabe.id }
            undo?.registerUndo(withTarget: model) { [weak undo] model in
                if let neu = model.aufgabeNeuAnlegen(wie: aufgabe) { model.merkeAufgabeAnlegen(neu, undo: undo) }
            }
            undo?.setActionName(String(localized: "Aufgabe anlegen"))
        }
        undo?.setActionName(String(localized: "Aufgabe anlegen"))
    }

    func merkeAufgabeAendern(vorher: Aufgabe, nachher: Aufgabe, undo: UndoManager?) {
        undo?.registerUndo(withTarget: self) { [weak undo] model in
            var zurueck = vorher
            zurueck.id = nachher.id
            // „Erledigt“ gehört nicht zur Bearbeitung: den aktuellen Stand behalten.
            zurueck.erledigt = model.istErledigt(nachher.id)
            guard let gespeichert = try? model.speicher.sichern(zurueck, neu: false) else {
                model.hinweis = String(localized: "Rückgängig ging nicht: Die Aufgabe wurde inzwischen woanders geändert.")
                return
            }
            if let i = model.aufgaben.firstIndex(where: { $0.id == gespeichert.id }) { model.aufgaben[i] = gespeichert }
            model.merkeAufgabeAendern(vorher: nachher, nachher: gespeichert, undo: undo)
        }
        undo?.setActionName(String(localized: "Aufgabe bearbeiten"))
    }

}
