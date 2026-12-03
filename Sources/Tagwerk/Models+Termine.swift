import AppKit
import SwiftUI
import TagwerkKit

/// Termine (S-005, S-007, S-008, S-036): verschieben, anlegen, bearbeiten, löschen, mit Rückgängig.
/// Ausgelagert aus Models.swift; die gespeicherten Werte bleiben dort.
extension AppModel {

    /// Verschiebt einen Termin: von dem Tag, an dem er angefasst wurde, auf einen anderen Tag.
    /// Fragt bei wiederkehrenden nach, lehnt gesperrte mit Grund ab. Falsch, wenn nichts passiert.
    @discardableResult
    func verschieben(_ id: String, vonTag: Date? = nil, aufTag ziel: Date, undo: UndoManager?) -> Bool {
        guard let termin = aenderbarerTermin(id) else { return false }
        // Ein mehrtägiger Termin, am dritten Tag angefasst, rückt um den Abstand vom angefassten zum Zieltag.
        let start = kalender.startOfDay(for: vonTag ?? termin.beginn)
        let tage = kalender.dateComponents([.day], from: start, to: kalender.startOfDay(for: ziel)).day ?? 0
        guard tage != 0, let tag = kalender.date(byAdding: .day, value: tage, to: termin.beginn) else { return false }
        anwenden(termin, ziel: Verschieben.aufTag(termin, tag, kalender: kalender), undo: undo)
        return true
    }

    /// Verschiebt einen Termin auf einen neuen Beginn (Woche und Tag), auf die Viertelstunde gerundet.
    @discardableResult
    func verschieben(_ id: String, neuerBeginn: Date, undo: UndoManager?) -> Bool {
        guard let termin = aenderbarerTermin(id) else { return false }
        guard !termin.ganztaegig else {
            hinweis = String(localized: "Ganztägige Termine verschiebst du in der Monatsansicht auf einen anderen Tag.")
            return false
        }
        guard let ziel = Verschieben.aufZeit(termin, neuerBeginn, kalender: kalender) else {
            hinweis = String(localized: "So würde der Termin über Mitternacht reichen.")
            return false
        }
        guard ziel.beginn != termin.beginn else { return false }
        anwenden(termin, ziel: ziel, undo: undo)
        return true
    }

    func ausgewaehltenTerminVerschieben(umMinuten minuten: Int, undo: UndoManager?) {
        sidebar = .kalender
        guard let id = ausgewaehlterTermin, let termin = termine.first(where: { $0.id == id }) else {
            hinweis = String(localized: "Wähle zuerst einen Termin.")
            return
        }
        guard let beginn = Verschieben.zielBeginn(termin, tage: 0, minuten: Double(minuten), kalender: kalender) else {
            hinweis = String(localized: "So würde der Termin über Mitternacht reichen.")
            return
        }
        verschieben(id, neuerBeginn: beginn, undo: undo)
    }

    /// Der Termin, wenn er sich ändern lässt; sonst der Hinweis, warum nicht.
    private func aenderbarerTermin(_ id: String) -> Termin? {
        guard let termin = termine.first(where: { $0.id == id }) else { return nil }
        if let grund = Verschieben.sperrgrund(termin) {
            hinweis = grund.text
            return nil
        }
        return termin
    }

    /// Ob das Fenster „Neuer Termin“ an diesem Tag hängt.
    func entwurfAm(_ tag: Date) -> Bool {
        bearbeitungsOriginal == nil && entwurf.map { kalender.isDate($0.beginn, inSameDayAs: tag) } == true
    }

    /// Der Termin, dessen Bearbeiten-Fenster offen ist.
    var bearbeitet: String? { entwurf == nil ? nil : bearbeitungsOriginal?.id }

    /// Öffnet das Fenster am Termin; Änderungen gelten beim Schließen (Fertig, Escape, Klick daneben).
    func bearbeiten(_ id: String) {
        guard let termin = termine.first(where: { $0.id == id }) else { return }
        ausgewaehlterTermin = id
        tagMitListe = nil
        bearbeitungsOriginal = termin
        entwurfFehler = nil
        entwurf = termin
    }

    /// Schließt das Bearbeiten-Fenster und sichert, was sich geändert hat (bei Serien erst nach der Frage).
    func bearbeitungBeenden(undo: UndoManager?) {
        guard let original = bearbeitungsOriginal, let neu = entwurf else { return }
        entwurf = nil
        bearbeitungsOriginal = nil
        guard neu != original, original.aenderbar else { return }
        if let fehler = NeuerTermin.pruefen(neu) {
            // Das Fenster bleibt mit den Änderungen offen und zeigt, was fehlt.
            bearbeitungsOriginal = original
            entwurf = neu
            entwurfFehler = fehler
            return
        }
        var ziel = neu
        ziel.titel = neu.titel.trimmingCharacters(in: .whitespacesAndNewlines)
        if original.wiederkehrend, ziel.rhythmus != original.rhythmus || ziel.art != original.art {
            // Wiederholung und Art gehören der ganzen Serie: sie gelten ab diesem Termin für alle folgenden (S-036).
            ausfuehren(original, nach: ziel, wiederholung: .alleFolgenden, undo: undo, aktion: .bearbeiten)
        } else if original.wiederkehrend {
            offeneVerschiebung = OffeneVerschiebung(termin: original, ziel: ziel, aktion: .bearbeiten)
        } else {
            ausfuehren(original, nach: ziel, wiederholung: .nurDieser, undo: undo, aktion: .bearbeiten)
        }
    }

    /// Abbrechen in der Frage „Nur diesen / Alle folgenden“: beim Bearbeiten kehrt das Fenster mit den Änderungen zurück.
    func frageAbbrechen() {
        guard let offen = offeneVerschiebung else { return }
        offeneVerschiebung = nil
        if offen.aktion == .bearbeiten {
            bearbeitungsOriginal = offen.termin
            entwurf = offen.ziel
        }
    }

    /// Schließt das Fenster ohne zu sichern (nur für Bilder und Prüfungen).
    func bearbeitungVerwerfen() {
        entwurf = nil
        bearbeitungsOriginal = nil
        entwurfFehler = nil
    }

    /// Löscht einen Termin; bei wiederkehrenden erst die Frage, gesperrte bleiben mit Hinweis.
    func loeschen(_ id: String, undo: UndoManager?) {
        guard let termin = aenderbarerTermin(id) else { return }
        entwurf = nil
        bearbeitungsOriginal = nil
        if termin.wiederkehrend {
            offeneLoeschung = termin
        } else {
            loeschenAusfuehren(termin, wiederholung: .nurDieser, undo: undo)
        }
    }

    func loeschenAusfuehren(_ termin: Termin, wiederholung: Wiederholung, undo: UndoManager?) {
        offeneLoeschung = nil
        do {
            let geloescht = try Loeschen.ausfuehren(termin, wiederholung: wiederholung, in: speicher)
            terminEntfernen(termin.id)
            if ausgewaehlterTermin == termin.id { ausgewaehlterTermin = nil }
            AccessibilityNotification.Announcement(String(localized: "„\(termin.titel)“ gelöscht")).post()
            // „Alle folgenden“ lässt sich nicht zurückholen: Mothership kennt die Wiederholungsregel nicht.
            if wiederholung == .nurDieser { merkeLoeschen(geloescht, undo: undo) }
            Task { await laden() }
        } catch {
            hinweis = String(localized: "Der Termin konnte nicht gelöscht werden. Versuch es noch einmal.")
        }
    }

    /// Rückgängig holt den gelöschten Termin zurück; Wiederholen löscht ihn erneut.
    private func merkeLoeschen(_ termin: Termin, undo: UndoManager?) {
        undo?.registerUndo(withTarget: self) { [weak undo] model in
            guard let zurueck = try? Loeschen.wiederherstellen(termin, in: model.speicher) else {
                model.hinweis = String(localized: "Rückgängig ging nicht. Leg den Termin bitte neu an.")
                return
            }
            model.terminEinfuegen(zurueck)
            undo?.registerUndo(withTarget: model) { [weak undo] model in
                model.loeschenAusfuehren(zurueck, wiederholung: .nurDieser, undo: undo)
            }
            undo?.setActionName(String(localized: "Termin löschen"))
            Task { await model.laden() }
        }
        undo?.setActionName(String(localized: "Termin löschen"))
    }

    /// Wiederkehrend: erst fragen. Sonst gleich speichern.
    private func anwenden(_ termin: Termin, ziel: Termin, undo: UndoManager?) {
        if termin.wiederkehrend {
            offeneVerschiebung = OffeneVerschiebung(termin: termin, ziel: ziel, aktion: .verschieben)
        } else {
            ausfuehren(termin, nach: ziel, wiederholung: .nurDieser, undo: undo)
        }
    }

    func ausgewaehltenTerminVerschieben(umTage tage: Int, undo: UndoManager?) {
        // Der Hinweis steht im Kalender; darum dorthin wechseln, auch wenn der Befehl von woanders kam.
        sidebar = .kalender
        guard let id = ausgewaehlterTermin, let termin = termine.first(where: { $0.id == id }) else {
            hinweis = String(localized: "Wähle zuerst einen Termin.")
            return
        }
        let ziel = kalender.date(byAdding: .day, value: tage, to: termin.beginn) ?? termin.beginn
        verschieben(id, aufTag: ziel, undo: undo)
    }

    func ausfuehren(_ termin: Termin, nach ziel: Termin, wiederholung: Wiederholung, undo: UndoManager?,
                    aktion: TerminAktion = .verschieben) {
        offeneVerschiebung = nil
        do {
            let aenderung = try Verschieben.ausfuehren(termin, nach: ziel, wiederholung: wiederholung, in: speicher,
                                                       art: aktion == .bearbeiten ? .alles : .zeiten)
            nachAenderung(aenderung, undo: undo, aktion: aktion)
        } catch {
            hinweis = String(localized: "Der Termin konnte nicht gesichert werden. Versuch es noch einmal.")
        }
    }

    /// Merkt die Änderung für Rückgängig (und dessen Gegenstück Wiederholen), zeigt sie sofort und lädt neu.
    private func nachAenderung(_ aenderung: Aenderung, undo: UndoManager?, aktion: TerminAktion) {
        if ausgewaehlterTermin == aenderung.vorher.id { ausgewaehlterTermin = aenderung.nachher.id }
        // Sofort am neuen Tag zeigen; das Neuladen danach holt, was der Kalender sonst noch geändert hat.
        terminErsetzen(aenderung.vorher.id, durch: aenderung.nachher)
        let neu = aenderung.nachher
        let wann = neu.ganztaegig ? neu.beginn.tagMitWochentag
            : String(localized: "\(neu.beginn.tagMitWochentag), \(neu.beginn.uhrzeit) Uhr")
        AccessibilityNotification.Announcement(String(localized: "Verschoben auf \(wann)")).post()
        undo?.registerUndo(withTarget: self) { [weak undo] model in
            guard let gegen = try? Verschieben.rueckgaengig(aenderung, in: model.speicher) else {
                model.hinweis = String(localized: "Rückgängig ging nicht: Der Termin wurde inzwischen woanders geändert.")
                return
            }
            model.nachAenderung(gegen, undo: undo, aktion: aktion)
        }
        undo?.setActionName(aktion.name)
        Task { await laden() }
    }

    /// Öffnet „Neuer Termin“ am Tag (und in Woche und Tag zur Uhrzeit) der Klickstelle; ohne Stelle am gewählten Tag.
    func neuerTermin(tag: Date? = nil, minuten: Double? = nil) {
        sidebar = .kalender
        tagMitListe = nil
        let ziel = tag ?? ausgewaehlterTag
        zeige(ziel)
        var neu = NeuerTermin.vorschlag(tag: ziel, minuten: minuten, kalender: kalender)
        if let erster = kalenderListe.first {
            neu.kalenderID = erster.id
            neu.kalender = erster.titel
        }
        entwurfFehler = nil
        bearbeitungsOriginal = nil
        entwurf = neu
    }

    /// Legt den Entwurf an, wenn er stimmt; sonst bleibt das Fenster offen und zeigt, was fehlt.
    func anlegen(undo: UndoManager?) {
        guard let neu = entwurf else { return }
        if let fehler = NeuerTermin.pruefen(neu) {
            entwurfFehler = fehler
            return
        }
        do {
            _ = try terminEintragen(neu, undo: undo)
            entwurf = nil
            entwurfFehler = nil
        } catch {
            hinweis = String(localized: "Der Termin konnte nicht angelegt werden. Versuch es noch einmal.")
        }
    }

    /// Legt einen fertigen Termin an, mit Rückgängig: der gemeinsame Weg von Formular und Chat.
    func terminEintragen(_ termin: Termin, undo: UndoManager?, auswaehlen: Bool = true) throws -> Termin {
        var neu = termin
        neu.titel = neu.titel.trimmingCharacters(in: .whitespacesAndNewlines)
        if let info = kalenderListe.first(where: { $0.id == neu.kalenderID }) {
            neu.kalender = info.titel
            neu.farbe = info.farbe
        }
        let gespeichert = try speicher.sichern(neu, wiederholung: .nurDieser, bisherBeginn: nil)
        terminEinfuegen(gespeichert)
        if auswaehlen { ausgewaehlterTermin = gespeichert.id }
        merkeAnlegen(gespeichert, undo: undo)
        Task { await laden() }
        return gespeichert
    }

    /// Rückgängig löscht den neuen Termin wieder; Wiederholen legt ihn erneut an.
    private func merkeAnlegen(_ termin: Termin, undo: UndoManager?) {
        undo?.registerUndo(withTarget: self) { [weak undo] model in
            // Eine neue Serie geht ganz weg: das erste Vorkommen „und alle folgenden“.
            let reichweite: Wiederholung = termin.rhythmus.wiederholtSich ? .alleFolgenden : .nurDieser
            guard (try? model.speicher.loeschen(termin, wiederholung: reichweite)) != nil else {
                model.hinweis = String(localized: "Rückgängig ging nicht: Der Termin wurde inzwischen woanders geändert.")
                return
            }
            model.terminEntfernen(termin.id)
            if model.ausgewaehlterTermin == termin.id { model.ausgewaehlterTermin = nil }
            undo?.registerUndo(withTarget: model) { [weak undo] model in
                var erneut = termin
                erneut.id = UUID().uuidString
                guard let neu = try? model.speicher.sichern(erneut, wiederholung: .nurDieser, bisherBeginn: nil) else {
                    model.hinweis = String(localized: "Wiederholen ging nicht. Leg den Termin bitte neu an.")
                    return
                }
                model.terminEinfuegen(neu)
                model.merkeAnlegen(neu, undo: undo)
                Task { await model.laden() }
            }
            Task { await model.laden() }
        }
        undo?.setActionName(String(localized: "Termin anlegen"))
    }
}
