import Foundation
import TagwerkKit

/// S-077: Lesezeichen: angeheftete Seiten oben in der Liste, je Wiki-Ordner in Motherships Datenordner gespeichert.
extension WikiModell {
    /// Motherships eigener Ordner für Wiki-Daten (Lesezeichen, Versionen); im Prüflauf neben APP_STORE in /tmp.
    /// Im Prüflauf beim ersten Zugriff leer (nur in /tmp), damit kein abgebrochener Lauf Reste hinterlässt.
    static let datenordner: URL = {
        if let test = ProcessInfo.processInfo.environment["APP_STORE"], !test.isEmpty {
            let url = URL(fileURLWithPath: test + "-wiki-daten", isDirectory: true)
            if url.standardizedFileURL.path.hasPrefix("/tmp/") || url.standardizedFileURL.path.hasPrefix("/private/tmp/") {
                try? FileManager.default.removeItem(at: url)
            }
            return url
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Mothership/Wiki", isDirectory: true)
    }()

    static var lesezeichenDatei: URL { datenordner.appendingPathComponent("Lesezeichen.json") }

    /// Die Lesezeichen, die es als Seite gibt, in ihrer Reihenfolge, mit Titel.
    var sichtbareLesezeichen: [WikiEintrag] {
        let seiten = Set(wiki?.seiten ?? [])
        return Wikilesezeichen.sichtbar(lesezeichen, seiten: seiten).map {
            alleEintraege[$0] ?? WikiEintrag(pfad: $0, titel: ($0 as NSString).lastPathComponent)
        }
    }

    var gewaehlteAngeheftet: Bool { gewaehlt.map { lesezeichen.contains($0) } ?? false }

    /// Der Schlüssel eines Wiki-Ordners in der Datei: der echte Pfad (auch über eine Verknüpfung derselbe).
    static func schluessel(_ ordner: URL) -> String { ordner.resolvingSymlinksInPath().standardizedFileURL.path }

    func lesezeichenLaden() {
        lesezeichen = ordner.map { Wikilesezeichen.laden(fuer: Self.schluessel($0), aus: Self.lesezeichenDatei) } ?? []
        lesezeichenBereinigt = false
        lesezeichenSpiegeln()
    }

    /// Einmal je Ordner, nach dem ersten Lesen: Einträge ohne Seite (draußen gelöscht oder umbenannt) fallen weg.
    /// Danach blendet die Liste gelöschte nur aus, damit ⌘Z sie mit ihrem Lesezeichen zurückbringt.
    func lesezeichenBereinigen() {
        guard !lesezeichenBereinigt, let seiten = wiki.map({ Set($0.seiten) }) else { return }
        lesezeichenBereinigt = true
        let uebrig = Wikilesezeichen.sichtbar(lesezeichen, seiten: seiten)
        if uebrig != lesezeichen { lesezeichenSetzen(uebrig) }
    }

    /// Anheften oder lösen (Seite im Eingang: nein, die sind Quellen).
    func lesezeichenUmschalten(_ pfad: String? = nil) {
        guard let pfad = pfad ?? gewaehlt, pfad.hasPrefix("wiki/") || lesezeichen.contains(pfad) else { return }
        lesezeichenSetzen(Wikilesezeichen.umschalten(lesezeichen, pfad))
    }

    /// Reihenfolge per Ziehen; Indizes in der sichtbaren Liste.
    func lesezeichenVerschieben(von quelle: IndexSet, nach ziel: Int) {
        let sichtbar = sichtbareLesezeichen.map(\.pfad)
        let neu = Wikilesezeichen.verschieben(sichtbar, von: quelle, nach: ziel)
        // Unsichtbare (gerade gelöschte) bleiben hinten, damit ⌘Z sie zurückbringt.
        lesezeichenSetzen(neu + lesezeichen.filter { !sichtbar.contains($0) })
    }

    /// Nach Umbenennen, Verschieben und deren ⌘Z: die Lesezeichen ziehen mit.
    func lesezeichenUmziehen(_ umzuege: [String: String]) {
        guard !umzuege.isEmpty, lesezeichen.contains(where: { umzuege[$0] != nil }) else { return }
        lesezeichenSetzen(Wikilesezeichen.umziehen(lesezeichen, umzuege))
    }

    private func lesezeichenSetzen(_ neu: [String]) {
        lesezeichen = neu
        lesezeichenSpiegeln()
        guard let ordner else { return }
        try? Wikilesezeichen.sichern(neu, fuer: Self.schluessel(ordner), in: Self.lesezeichenDatei)
    }

    func lesezeichenSpiegeln() {
        MenuState.shared.wikiAngeheftet = gewaehlteAngeheftet
        MenuState.shared.wikiKannAnheften = gewaehlteAngeheftet || gewaehlt?.hasPrefix("wiki/") == true
    }
}
