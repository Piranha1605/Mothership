import AppKit
import SwiftUI
import TagwerkKit

/// Die Notizen (S-017): Liste, gewählte Notiz, Sichern von selbst. Der Text selbst lebt im Editor
/// (`EditorSteuerung`); das Modell lädt und sichert ihn über die `Notizablage`.
@Observable
final class NotizenModell {
    private(set) var liste: [NotizInfo] = []
    /// Die Notiz im Editor.
    private(set) var gewaehlt: UUID?
    /// Zeigt einen Satz unten im Arbeitsfenster (der Hinweis des AppModel).
    @ObservationIgnored var melden: (String) -> Void = { _ in }
    /// Die Notizen unter „Zuletzt geöffnet“ in der Seitenleiste. Fest, solange die Person auf der Seite Notizen ist:
    /// sonst spränge eine angeklickte Notiz unter dem Mauszeiger nach oben.
    private(set) var seitenleiste: [NotizInfo] = []
    static let seitenleisteAnzahl = 3

    func seitenleisteAuffrischen() {
        seitenleiste = Notizablage.zuletztGeoeffnet(liste, anzahl: Self.seitenleisteAnzahl)
    }

    /// Zählt, wie oft Notizen von außen ersetzt wurden (Wiederherstellen); der Editor lädt dann neu.
    private(set) var ladeNummer = 0
    /// Der Editor der gewählten Notiz; Format-Leiste und Menü Format sprechen mit ihm.
    let steuerung = EditorSteuerung()

    @ObservationIgnored private let ablage: Notizablage?
    @ObservationIgnored private var offeneAenderung: Task<Void, Never>?
    @ObservationIgnored private var ungesichert: (id: UUID, text: NSAttributedString)?

    /// Wie lange nach der letzten Änderung Mothership sichert.
    static let sichernNach: Duration = .seconds(1)

    init(ordner: URL) {
        ablage = try? Notizablage(ordner: ordner)
        liste = ablage?.liste ?? []
        steuerung.geaendert = { [weak self] id, text in self?.geaendert(id, text) }
        // Beim Beenden sichern, was noch offen ist.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.jetztSichern() }
        }
    }

    /// Der Ordner der Notizen: in Motherships Datenordner auf dem Mac; im Prüfmodus neben APP_STORE in /tmp, jedes Mal leer.
    static var ordner: URL {
        if let test = ProcessInfo.processInfo.environment["APP_STORE"], !test.isEmpty {
            let url = URL(fileURLWithPath: test + ".notizen", isDirectory: true)
            // Nur in /tmp leeren: nie einen Ordner der Person, auch wenn APP_STORE woanders hin zeigt.
            if url.standardizedFileURL.path.hasPrefix("/tmp/") || url.standardizedFileURL.path.hasPrefix("/private/tmp/") {
                try? FileManager.default.removeItem(at: url)
            }
            return url
        }
        let basis = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return basis.appendingPathComponent("Mothership/Notizen", isDirectory: true)
    }

    var verfuegbar: Bool { ablage != nil }

    /// Öffnet eine Notiz im Editor; was in der vorigen noch ungesichert war, wird vorher gesichert.
    func waehlen(_ id: UUID?) {
        guard id != gewaehlt else { return }
        if umbenennenFuer != nil, umbenennenFuer != id { umbenennenFuer = nil }
        jetztSichern()
        gewaehlt = id
        if let id { ablage?.geoeffnet(id); liste = ablage?.liste ?? liste }
    }

    /// Der gespeicherte Text einer Notiz; leer, wenn er sich nicht lesen lässt.
    func text(_ id: UUID) -> NSAttributedString {
        (try? ablage?.laden(id)) ?? NSAttributedString()
    }

    /// Legt eine leere Notiz an und öffnet sie.
    @discardableResult
    func neu() -> UUID? {
        guard let ablage else {
            melden(String(localized: "Der Ordner für Notizen ist nicht erreichbar."))
            return nil
        }
        do {
            let info = try ablage.neu()
            liste = ablage.liste
            // Die erste Zeile einer neuen Notiz beginnt als Titel, wie in Apples Notizen.
            steuerung.neueNotiz = true
            steuerung.fokusAnfordern = true
            waehlen(info.id)
            return info.id
        } catch {
            melden(String(localized: "Die Notiz konnte nicht angelegt werden."))
            return nil
        }
    }

    /// Vom Editor bei jeder Änderung; gesichert wird eine Sekunde nach der letzten.
    private func geaendert(_ id: UUID, _ text: NSAttributedString) {
        ungesichert = (id, text)
        offeneAenderung?.cancel()
        offeneAenderung = Task { [weak self] in
            try? await Task.sleep(for: Self.sichernNach)
            guard !Task.isCancelled else { return }
            self?.jetztSichern()
        }
    }

    /// Sichert sofort, was noch offen ist (Wechsel der Notiz, Beenden, Export).
    func jetztSichern() {
        offeneAenderung?.cancel()
        guard let (id, text) = ungesichert, let ablage else { return }
        do {
            try ablage.sichern(id, text)
            ungesichert = nil
            liste = ablage.liste
        } catch {
            melden(String(localized: "Die Notiz konnte nicht gesichert werden. Mothership versucht es bei der nächsten Änderung wieder."))
        }
    }

    /// Für welche Notiz das Feld „Notiz umbenennen“ offen ist (S-040).
    var umbenennenFuer: UUID?

    /// Öffnet das Namensfeld; was im Editor noch ungesichert ist, wird vorher gesichert, damit das Feld den
    /// aktuellen Namen zeigt.
    func umbenennenBeginnen(_ id: UUID) {
        jetztSichern()
        umbenennenFuer = id
    }

    /// Gibt der Notiz einen eigenen Namen; leer heißt: die erste Zeile ist wieder der Name. ⌘Z nimmt es zurück.
    func umbenennen(_ id: UUID, _ name: String, undo: UndoManager?) {
        if ungesichert?.id == id { jetztSichern() }
        guard let ablage, let alt = ablage.info(id) else { return }
        let vorher = alt.eigenerName ?? ""
        guard (try? ablage.umbenennen(id, name)) != nil else {
            melden(String(localized: "Die Notiz konnte nicht umbenannt werden."))
            return
        }
        liste = ablage.liste
        seitenleisteAuffrischen()
        undo?.registerUndo(withTarget: self) { [weak undo] modell in modell.umbenennen(id, vorher, undo: undo) }
        undo?.setActionName(String(localized: "Notiz umbenennen"))
    }

    /// Legt die Notiz in Motherships Papierkorb; ⌘Z holt sie zurück.
    func loeschen(_ id: UUID, undo: UndoManager?) {
        if umbenennenFuer == id { umbenennenFuer = nil }
        if ungesichert?.id == id { jetztSichern() }
        guard let ablage, let info = try? ablage.loeschen(id) else {
            melden(String(localized: "Die Notiz konnte nicht gelöscht werden."))
            return
        }
        if gewaehlt == id { gewaehlt = nil }
        liste = ablage.liste
        AccessibilityNotification.Announcement(String(localized: "„\(info.titel)“ gelöscht")).post()
        undo?.registerUndo(withTarget: self) { [weak undo] modell in
            guard (try? ablage.wiederherstellen(info)) != nil else {
                modell.melden(String(localized: "Die Notiz ließ sich nicht zurückholen."))
                return
            }
            modell.liste = ablage.liste
            modell.waehlen(info.id)
            undo?.registerUndo(withTarget: modell) { [weak undo] modell in modell.loeschen(info.id, undo: undo) }
            undo?.setActionName(String(localized: "Notiz löschen"))
        }
        undo?.setActionName(String(localized: "Notiz löschen"))
    }

    // MARK: Sichern und Wiederherstellen (S-021)

    /// Eine Sicherung, die auf „Wiederherstellen“ oder „Abbrechen“ wartet.
    var offeneWiederherstellung: (url: URL, plan: Wiederherstellung)?

    /// Schreibt alle Notizen in ein Paket; gibt zurück, ob es ging.
    @discardableResult
    func sicherungSchreiben(nach url: URL) -> Bool {
        jetztSichern()
        guard let ablage else { return false }
        do {
            try Notizsicherung.sichern(ablage, nach: url)
            return true
        } catch {
            melden(String(localized: "Die Notizen konnten nicht gesichert werden."))
            return false
        }
    }

    /// Liest eine Sicherung und fragt nach, wenn sie etwas ändern würde. Offene Änderungen werden vorher gesichert,
    /// damit die Zahlen in der Frage stimmen.
    func sicherungPruefen(_ url: URL) {
        guard let ablage else { return }
        jetztSichern()
        do {
            let plan = try Notizsicherung.vorschau(url, fuer: ablage)
            if plan.neu + plan.ersetzt == 0 { return melden(String(localized: "Alle Notizen aus der Sicherung sind schon da.")) }
            offeneWiederherstellung = (url, plan)
        } catch {
            melden(String(localized: "Diese Datei ist keine Sicherung von Mothership-Notizen."))
        }
    }

    /// „Wiederherstellen“ in der Frage.
    func sicherungEinspielen() {
        guard let (url, _) = offeneWiederherstellung, let ablage else { return }
        offeneWiederherstellung = nil
        jetztSichern()
        do {
            let ergebnis = try Notizsicherung.wiederherstellen(url, in: ablage)
            liste = ablage.liste
            // Der Editor lädt die gewählte Notiz neu, falls sie ersetzt wurde.
            ladeNummer += 1
            melden(ergebnis.ergebnis)
        } catch {
            liste = ablage.liste
            melden(String(localized: "Die Sicherung ließ sich nicht ganz wiederherstellen."))
        }
    }

    /// Legt eine Notiz mit fertigem Text an, ohne sie zu öffnen (S-039: für Claude Code).
    func neuMitText(_ text: NSAttributedString) -> UUID? {
        guard let ablage, let info = try? ablage.neu() else { return nil }
        guard (try? ablage.sichern(info.id, text)) != nil else { return nil }
        liste = ablage.liste
        return info.id
    }

    /// Nur für Selbsttest und Bilder: legt Notizen mit Text an.
    func beispielAnlegen(_ texte: [NSAttributedString]) {
        guard Store.isOverridden, let ablage else { return }
        for text in texte {
            if let info = try? ablage.neu() { _ = try? ablage.sichern(info.id, text) }
        }
        liste = ablage.liste
    }
}

extension AppModel {
    /// Neue Notiz (Rechtsklick, Widget, Ablage ⌥⌘N): auf der Seite Notizen anlegen und öffnen.
    func neueNotiz() {
        sidebar = .notizen
        notizen.neu()
    }

    /// Öffnet eine Notiz auf der Seite Notizen.
    func oeffne(notiz: NotizInfo) {
        sidebar = .notizen
        notizen.waehlen(notiz.id)
    }

    func oeffne(notizID: UUID) {
        if let notiz = notizen.liste.first(where: { $0.id == notizID }) { oeffne(notiz: notiz) }
    }
}
