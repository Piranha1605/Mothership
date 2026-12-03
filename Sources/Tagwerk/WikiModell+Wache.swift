import AppKit
import Foundation
import SwiftUI
import TagwerkKit

/// S-070: Änderungen von außen (Claude Code, Syncthing, neXt), gelöschte Seiten, Konfliktfassungen von Syncthing.
/// Ausgelagert aus WikiModell.swift; die gespeicherten Werte bleiben dort.
extension WikiModell {
    // MARK: Änderungen von außen (S-070)

    /// Die gewählte Seite gibt es nicht mehr (von außen gelöscht oder umbenannt).
    var gewaehlteGeloescht: Bool {
        guard let gewaehlt, let wiki else { return false }
        return !wiki.dateien.contains(gewaehlt)
    }

    /// Konfliktfassungen von Syncthing zur gewählten Seite.
    var konfliktfassungen: [String] {
        guard let gewaehlt, let wiki else { return [] }
        return Syncthing.konfliktfassungen(von: gewaehlt, dateien: wiki.dateien)
    }

    /// „Zurück“ bei einer gelöschten Seite: zur Seite davor, sonst keine Seite.
    func vonGeloeschterSeiteZurueck() {
        if kannZurueck { zurueck() } else { gewaehlt = nil }
    }

    func wacheStarten(_ ordner: URL?) {
        guard ordner != wacheOrdner else { return }
        wache?.stoppen()
        wache = nil
        guard let ordner else {
            wacheOrdner = nil
            return
        }
        wache = WikiWache(ordner: ordner) { [weak self] pfade in self?.vonAussen(pfade) }
        // Ging die Wache nicht an, versucht das nächste Lesen es wieder.
        wacheOrdner = wache == nil ? nil : ordner
    }

    /// Geänderte Pfade aus der Wache: was Mothership selbst geschrieben hat, zählt nicht; sonst kurz warten (mehrere
    /// Änderungen auf einmal) und neu lesen. Eigen heißt: auf der Platte steht genau der Text, den Mothership zuletzt
    /// geschrieben hat; die Frist dient nur dem Aufräumen (war sie kurz, galt eine eigene Schreibung bei viel Arbeit als fremd).
    /// Zwischendateien beim sicheren Schreiben (Foundation „x.md.sb-…“, Syncthing „.syncthing.x.tmp“, Editoren „~“, „.#x“)
    /// sind keine Änderung am Wiki: sie galten als fremd und lösten ein Neuladen aus (S-070, Feintuning).
    nonisolated static func istZwischendatei(_ pfad: String) -> Bool {
        let name = (pfad as NSString).lastPathComponent
        return name.contains(".sb-") || name.hasPrefix(".syncthing.") || name.hasSuffix(".tmp") || name.hasSuffix("~")
            || name.hasPrefix(".#") || name.hasPrefix("~$")
    }

    private func vonAussen(_ pfade: [String]) {
        // S-082: eine Änderung außerhalb der Wiki-Seiten führt den Suchindex der Dateien nach; `files/` betrifft das Wiki nicht.
        if pfade.contains(where: { !$0.lowercased().hasPrefix("wiki/") }) { dateien.geaendert() }
        let pfade = pfade.filter { !$0.lowercased().hasPrefix("files/") && !Self.istZwischendatei($0) }
        guard !pfade.isEmpty else { return }
        eigeneSchreibungen = eigeneSchreibungen.filter { Date().timeIntervalSince($0.value.um) < 600 }
        let fremd = pfade.filter { pfad in
            guard let eigen = eigeneSchreibungen[pfad], let url = adresse(pfad) else { return true }
            return (try? String(contentsOf: url, encoding: .utf8)) != eigen.text
        }
        guard !fremd.isEmpty else { return }
        zuletztFremd = fremd
        // S-079: was Mothership von einer von außen geänderten Seite kannte, bleibt als Version.
        for pfad in fremd where !pfad.hasPrefix(".stversions/") && pfad.hasSuffix(".md") {
            guard let alt = wiki?.texte[pfad], let url = adresse(pfad),
                  let jetzt = try? String(contentsOf: url, encoding: .utf8), jetzt != alt else { continue }
            versionSichern(alt, von: pfad, anlass: .vonAussen)
        }
        neuladenAufgabe?.cancel()
        neuladenAufgabe = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !Task.isCancelled else { return }
            self.vonAussenGeladen += 1
            await self.laden()
        }
    }
}
