import AppKit
import Foundation
import SwiftUI
import TagwerkKit

/// S-069: eine Wiki-Seite bearbeiten, an eine feste Datei gebunden, mit Rückfragen, Fehlerzustand und Rettungskopie.
/// Ausgelagert aus WikiModell.swift; die gespeicherten Werte bleiben dort.
extension WikiModell {
    // MARK: Bearbeiten (S-069)

    /// Was auf der Platte steht, wenn Mothership sichern will, aber nicht die eigene letzte Fassung ist.
    enum Konflikt: Equatable {
        /// Jemand anderes hat die Datei geändert: ihr Text.
        case geaendert(String)
        /// Die Datei ist weg (gelöscht oder umbenannt).
        case geloescht
    }

    /// Nur Seiten unter `wiki/`, nie der Eingang und nie Dateien, die Mothership nicht schreiben darf.
    var darfBearbeiten: Bool {
        guard let gewaehlt, gewaehlteSeite?.text != nil, nebenansicht == nil else { return false }
        return gewaehlt.hasPrefix("wiki/") && Wikischutz.erlaubt(gewaehlt)
    }

    var imEingang: Bool { gewaehlt.map(Wikieingang.istRoh) ?? false }

    func bearbeitenUmschalten() {
        if bearbeitet { bearbeitenBeenden() } else { bearbeitenBeginnen() }
    }

    func bearbeitenBeginnen() {
        guard !bearbeitet, darfBearbeiten, let gewaehlt, let url = adresse(gewaehlt),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        // S-078: der Editor steht in der Mitte, nicht der Graph.
        if graph.offen { graph.schliessen(); MenuState.shared.wikiGraphOffen = false }
        bearbeitungsDatei = url
        bearbeitungsPfad = gewaehlt
        bekannt = text
        entwurf = Wikibearbeitung.teilen(text).rumpf
        ungesichert = false
        gesichertUm = nil
        schreibfehler = nil
        konflikt = nil
        editorNeu += 1
        bearbeitet = true
    }

    /// Jede Änderung im Editor; gesichert wird nach einer Sekunde Pause (nicht, solange die Vorschlagsliste offen ist).
    func entwurfGeaendert(_ text: String, sichernPlanen: Bool = true) {
        guard bearbeitet, text != entwurf else { return }
        entwurf = text
        ungesichert = true
        sichernAufgabe?.cancel()
        if sichernPlanen { sichernSpaeter() }
    }

    /// Sichert nach einer Sekunde Pause (jede neue Änderung schiebt es auf).
    func sichernSpaeter() {
        sichernAufgabe?.cancel()
        guard bearbeitet, ungesichert else { return }
        sichernAufgabe = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.sichern()
        }
    }

    /// Sichert jetzt (⌘S, nach der Pause, beim Beenden), immer in die Datei, die beim Beginnen gewählt war. Steht dort
    /// inzwischen etwas anderes oder nichts mehr, wird nicht geschrieben, sondern gefragt. Wahr, wenn nichts offen ist.
    @discardableResult
    func sichern() -> Bool {
        sichernAufgabe?.cancel()
        guard bearbeitet, ungesichert else { return true }
        guard konflikt == nil, let url = bearbeitungsDatei else { return false }
        let aufPlatte = try? String(contentsOf: url, encoding: .utf8)
        if Wikibearbeitung.konflikt(bekannt: bekannt, aufPlatte: aufPlatte) {
            konflikt = aufPlatte.map(Konflikt.geaendert) ?? .geloescht
            return false
        }
        return schreiben()
    }

    /// Schreibt den Entwurf in die Datei des Editors. Ersetzt die Datei so, dass Finder-Tags und andere Angaben bleiben;
    /// eine Verknüpfung bleibt eine Verknüpfung (geschrieben wird ihr Ziel).
    @discardableResult
    private func schreiben() -> Bool {
        guard let url = bearbeitungsDatei, let pfad = bearbeitungsPfad, Wikischutz.erlaubt(pfad) else { return false }
        let neu = Wikibearbeitung.sichern(original: bekannt, rumpf: entwurf, datum: Wikibearbeitung.heute())
        // S-079: was vorher auf der Platte stand, als Version (beim Tippen höchstens eine je zehn Minuten).
        versionSichern(bekannt, von: pfad, anlass: .tippen)
        do {
            try dateiErsetzen(url, mit: neu)
        } catch {
            schreibfehler = String(localized: "Sichern ging nicht: \(error.localizedDescription) Dein Text bleibt im Editor.")
            return false
        }
        bekannt = neu
        ungesichert = false
        schreibfehler = nil
        gesichertUm = .now
        eigeneSchreibungen[pfad] = (neu, .now)
        // Das Wiki kennt den neuen Text gleich; Backlinks rechnet der Hintergrund neu, ohne den Ordner neu zu lesen.
        if let wiki, let ordner, url.path.hasPrefix(ordner.path) {
            self.wiki = wiki.mitText(pfad, neu)
            let neuesWiki = self.wiki
            Task { [weak self] in
                let verzeichnis = await Task.detached { neuesWiki?.backlinkVerzeichnis() ?? [:] }.value
                guard let self, self.wiki?.texte[pfad] == neu else { return }
                self.backlinkVerzeichnis = verzeichnis
            }
        }
        return true
    }

    /// „Andere Fassung übernehmen“: der Editor bekommt den Text von der Platte; der eigene geht als Kopie in den Papierkorb.
    func andereFassungUebernehmen() {
        guard case .geaendert(let andere) = konflikt else { return }
        let meine = Wikibearbeitung.sichern(original: bekannt, rumpf: entwurf, datum: Wikibearbeitung.heute())
        guard inDenPapierkorb(meine, name: String(localized: "meine Fassung")) else { return }
        // S-079: die eigene Fassung bleibt auch als Version.
        if let pfad = bearbeitungsPfad { versionSichern(meine, von: pfad, anlass: .andereFassung) }
        konflikt = nil
        bekannt = andere
        entwurf = Wikibearbeitung.teilen(andere).rumpf
        ungesichert = false
        editorNeu += 1
    }

    /// „Meine behalten“: was jetzt auf der Platte steht, kommt als Kopie in den Papierkorb, dann wird der eigene Text
    /// gesichert. Bei einer gelöschten Datei: „Wieder anlegen“.
    func meineBehalten() {
        guard konflikt != nil, let url = bearbeitungsDatei else { return }
        if let jetzt = try? String(contentsOf: url, encoding: .utf8) {
            guard inDenPapierkorb(jetzt, name: String(localized: "andere Fassung")) else { return }
            bekannt = jetzt
        }
        konflikt = nil
        ungesichert = true
        schreiben()
    }

    /// Bei einer gelöschten oder umbenannten Seite: nicht wieder anlegen; der eigene Text geht als Kopie in den
    /// Papierkorb, der Editor schließt.
    func geloeschtLassen() {
        guard konflikt == .geloescht else { return }
        guard inDenPapierkorb(Wikibearbeitung.sichern(original: bekannt, rumpf: entwurf, datum: Wikibearbeitung.heute()),
                              name: String(localized: "meine Fassung")) else { return }
        konflikt = nil
        ungesichert = false
        editorSchliessen()
    }

    /// Legt einen Text als Datei in den Papierkorb (Prüfläufe merken ihn sich nur). Falsch, wenn das nicht ging; dann bleibt
    /// alles, wie es ist.
    private func inDenPapierkorb(_ text: String, name: String) -> Bool {
        if Store.isOverridden {
            Self.papierkorbImPruefLauf.append(text)
            return true
        }
        let seite = bearbeitungsDatei?.deletingPathExtension().lastPathComponent ?? "Seite"
        let kopie = FileManager.default.temporaryDirectory.appendingPathComponent("\(seite) (\(name)).md")
        do {
            try Data(text.utf8).write(to: kopie, options: .atomic)
            try FileManager.default.trashItem(at: kopie, resultingItemURL: nil)
            return true
        } catch {
            schreibfehler = String(localized: "Die Kopie für den Papierkorb ging nicht: \(error.localizedDescription) Nichts wurde geändert.")
            return false
        }
    }

    /// „Fertig“: sichern und zurück zum Lesen. Geht das nicht (Rückfrage, Fehler), bleibt der Editor offen.
    func bearbeitenBeenden() {
        guard bearbeitet, sichern() else { return }
        editorSchliessen()
    }

    private func editorSchliessen() {
        bearbeitet = false
        bearbeitungsDatei = nil
        bearbeitungsPfad = nil
        entwurf = ""
        schreibfehler = nil
    }

    /// Beim Beenden von Mothership: sichern; geht das nicht, kommt der Text als Rettungskopie in Motherships Datenordner.
    func vorDemBeenden() {
        guard bearbeitet, ungesichert || konflikt != nil else { return }
        if konflikt == nil, sichern() { return }
        let text = Wikibearbeitung.sichern(original: bekannt, rumpf: entwurf, datum: Wikibearbeitung.heute())
        let ordner = Self.rettungsordner
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        let name = (bearbeitungsPfad.map { ($0 as NSString).lastPathComponent } ?? "seite.md")
        try? Data(text.utf8).write(to: ordner.appendingPathComponent("\(Wikibearbeitung.heute())-\(name)"), options: .atomic)
    }

    /// Wo Rettungskopien liegen (im Prüflauf in /tmp).
    static var rettungsordner: URL {
        if let test = ProcessInfo.processInfo.environment["APP_STORE"], !test.isEmpty {
            return URL(fileURLWithPath: test + "-wiki-rettung", isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Mothership/Wiki-Rettung", isDirectory: true)
    }

    /// Vorschläge nach `[[` für den Editor: Dateinamen der passenden Seiten.
    func vorschlaege(_ eingabe: String) -> [String] {
        Wikibearbeitung.vorschlaege(eingabe, seiten: Array(alleEintraege.values))
            .map { String(($0.pfad as NSString).lastPathComponent.dropLast(3)) }
    }
}
