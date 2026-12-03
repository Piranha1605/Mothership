import CryptoKit
import Foundation
import TagwerkKit

/// S-079: Versionen der Wiki-Seiten in Motherships Datenordner (nicht im Wiki), 30 Tage lang.
extension WikiModell {
    /// Die Ablage des gewählten Wiki-Ordners: ein Ordner je Wiki, benannt nach seinem echten Pfad (gekürzt).
    var versionsablage: Versionsablage? {
        guard let ordner else { return nil }
        let schluessel = Self.schluessel(ordner)
        let kurz = Insecure.SHA1.hash(data: Data(schluessel.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        let name = (schluessel as NSString).lastPathComponent + " " + kurz
        return Versionsablage(ordner: Self.datenordner.appendingPathComponent("Versionen", isDirectory: true)
            .appendingPathComponent(name, isDirectory: true))
    }

    /// Hebt einen Text als Version einer Seite auf (nur Wiki-Seiten, nie leere Texte).
    func versionSichern(_ text: String, von pfad: String, anlass: Wikiversion.Anlass) {
        guard !text.isEmpty, pfad.hasPrefix("wiki/"), pfad.hasSuffix(".md") else { return }
        versionsablage?.sichern(text, von: pfad, anlass: anlass)
    }

    /// Nach dem Lesen, einmal je Wiki-Ordner und Tag: Versionen älter als 30 Tage weg.
    func versionenAufraeumen() {
        guard let ordner, let ablage = versionsablage else { return }
        if let letztes = versionenAufgeraeumt, letztes.ordner == ordner, Date().timeIntervalSince(letztes.um) < 86_400 { return }
        versionenAufgeraeumt = (ordner, .now)
        Task.detached { ablage.aufraeumen() }
    }

    /// Die Versionen der gewählten Seite, die neueste zuerst.
    var versionenDerSeite: [Wikiversion] {
        guard let gewaehlt else { return [] }
        return versionsablage?.liste(gewaehlt) ?? []
    }

    /// Ob „Versionen …“ geht: eine Wiki-Seite ist gewählt und wird nicht bearbeitet.
    var darfVersionen: Bool {
        guard let gewaehlt, !bearbeitet, nebenansicht == nil else { return false }
        return gewaehlt.hasPrefix("wiki/") && wiki?.texte[gewaehlt] != nil
    }

    func versionText(_ version: Wikiversion) -> String? {
        gewaehlt.flatMap { versionsablage?.text(version, von: $0) }
    }

    /// Was jetzt auf der Platte steht (für den Vergleich).
    var gewaehlteAufPlatte: String? {
        gewaehlt.flatMap(adresse).flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    /// „Diese Version wiederherstellen“: der jetzige Text wird selbst eine Version, dann steht die alte in der Datei.
    /// ⌘Z nimmt es zurück (solange niemand die Seite inzwischen geändert hat).
    @discardableResult
    func versionWiederherstellen(_ version: Wikiversion, undo: UndoManager?) -> Bool {
        guard darfVersionen, let gewaehlt, let text = versionText(version), text != gewaehlteAufPlatte else { return false }
        var plan = Wikiplan()
        plan.schreiben[gewaehlt] = text
        guard anwenden(plan, name: String(localized: "Version wiederherstellen"), undo: undo, anlass: .wiederherstellen) else { return false }
        versionenOffen = false
        return true
    }
}
