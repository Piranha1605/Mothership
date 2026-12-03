import AppKit
import CoreSpotlight
import Foundation
import SwiftUI
import TagwerkKit
import UniformTypeIdentifiers

/// S-083: wohin die Einträge gehen: Spotlight des Mac, im Prüflauf eine Liste im Speicher (nie der echte Index).
/// Falsch heißt: ging nicht (dann fängt der nächste Abgleich von vorn an).
protocol SpotlightZiel: AnyObject {
    func eintragen(_ eintraege: [Spotlighteintrag], domain: String) async -> Bool
    func entfernen(_ ids: [String]) async -> Bool
    func allesEntfernen() async -> Bool
}

/// Der Spotlight-Index des Mac, nur für Mothership (eigener Name): alles bleibt auf diesem Mac.
final class MacSpotlight: SpotlightZiel {
    private let index = CSSearchableIndex(name: "Mothership-Wiki")

    func eintragen(_ eintraege: [Spotlighteintrag], domain: String) async -> Bool {
        for stueck in stride(from: 0, to: eintraege.count, by: 200) {
            let items = eintraege[stueck..<min(stueck + 200, eintraege.count)].map { e in
                let a = CSSearchableItemAttributeSet(contentType: .text)
                a.title = e.titel
                a.displayName = e.titel
                a.contentDescription = e.beschreibung
                a.textContent = e.text
                a.keywords = e.tags
                let item = CSSearchableItem(uniqueIdentifier: e.id, domainIdentifier: domain, attributeSet: a)
                // Sonst nimmt Spotlight Einträge nach etwa einem Monat heraus, auch wenn die Seite unverändert bleibt.
                item.expirationDate = .distantFuture
                return item
            }
            do { try await index.indexSearchableItems(items) } catch { return false }
        }
        return true
    }

    func entfernen(_ ids: [String]) async -> Bool {
        guard !ids.isEmpty else { return true }
        do { try await index.deleteSearchableItems(withIdentifiers: ids); return true } catch { return false }
    }

    func allesEntfernen() async -> Bool {
        do { try await index.deleteAllSearchableItems(); return true } catch { return false }
    }
}

/// Im Prüflauf: was in Spotlight stünde.
final class TestSpotlight: SpotlightZiel {
    private(set) var eintraege: [String: Spotlighteintrag] = [:]

    func eintragen(_ neu: [Spotlighteintrag], domain: String) async -> Bool {
        for e in neu { eintraege[e.id] = e }
        return true
    }
    func entfernen(_ ids: [String]) async -> Bool {
        for id in ids { eintraege[id] = nil }
        return true
    }
    func allesEntfernen() async -> Bool {
        eintraege = [:]
        return true
    }
}

/// S-083: Wiki-Seiten (Titel, Text, Tags) in Spotlight; ein Treffer dort öffnet die Seite in Mothership.
/// Standard an, abschaltbar in Einstellungen > Wiki; Ausschalten entfernt die Einträge.
@Observable
final class WikiSpotlight {
    var an: Bool {
        didSet {
            guard an != oldValue else { return }
            Preferences.save(an, for: .wikiSpotlight)
            if an { naechstes?() } else { ausschalten() }
        }
    }
    /// Wie viele Seiten in Spotlight stehen (für Einstellungen > Wiki und die Prüfung).
    private(set) var anzahl = 0

    @ObservationIgnored let ziel: SpotlightZiel
    /// Was eingetragen ist: Kennung → Fingerabdruck.
    @ObservationIgnored private var bisher: [String: Int] = [:]
    /// Beim ersten Abgleich (und nach einem Fehler) alles Alte weg: frühere Sitzungen, ein anderer Wiki-Ordner.
    @ObservationIgnored private var erstesMal = true
    @ObservationIgnored private var aufgabe: Task<Void, Never>?
    @ObservationIgnored private var warten: Task<Void, Never>?
    /// Holt die aktuellen Seiten, wenn Spotlight wieder angeht (gesetzt vom Wiki).
    @ObservationIgnored var naechstes: (() -> Void)?
    /// Zählt die Aufträge; nur der letzte meldet „fertig“.
    @ObservationIgnored private var auftrag = 0
    /// Ein Abgleich steht an oder läuft (für die Prüfung).
    @ObservationIgnored private(set) var arbeitet = false
    /// Ein Treffer aus Spotlight, bevor das Fenster da war.
    static var wartend: String?
    /// Öffnet das Hauptfenster wieder (gesetzt vom Fenster; Mothership kann ohne offenes Fenster laufen).
    static var fensterOeffnen: (() -> Void)?

    init() {
        an = Preferences.bool(.wikiSpotlight) ?? true
        ziel = Store.isOverridden ? TestSpotlight() : MacSpotlight()
    }

    /// Nach einer Änderung des Wikis: kurz warten (beim Tippen sichert der Editor jede Sekunde), dann abgleichen.
    /// `holen` liefert das Wiki und die Titel (billig); aufbereitet wird im Hintergrund, nur was sich geändert hat.
    func nachfuehren(ordner: URL?, warten sekunden: Double = 3, holen: @escaping () -> (Wiki?, [String: String])) {
        guard an else { return }
        warten?.cancel()
        auftrag += 1
        let nummer = auftrag
        arbeitet = true
        warten = Task { [weak self] in
            try? await Task.sleep(for: .seconds(sekunden))
            guard let self, !Task.isCancelled else { return }
            self.warten = nil
            let (wiki, titel) = holen()
            self.abgleichen(ordner: ordner, wiki: wiki, titel: titel, nummer: nummer)
        }
    }

    private func abgleichen(ordner: URL?, wiki: Wiki?, titel: [String: String], nummer: Int) {
        let vorher = aufgabe
        let schluessel = ordner.map(WikiModell.schluessel) ?? ""
        aufgabe = Task { [weak self] in
            await vorher?.value
            guard let self else { return }
            defer { if nummer == self.auftrag { self.arbeitet = false } }
            guard self.an else { return }
            if self.erstesMal {
                guard await self.ziel.allesEntfernen() else { return }
                self.bisher = [:]
                self.erstesMal = false
            }
            let bisher = self.bisher
            let plan = await Task.detached {
                Wikispotlight.plan(wiki.map { Wikispotlight.seiten($0, titel: titel) } ?? [], ordner: schluessel, bisher: bisher)
            }.value
            let entfernt = await self.ziel.entfernen(plan.entfernen)
            let eingetragen = await self.ziel.eintragen(plan.eintragen, domain: schluessel)
            guard self.an else { return }
            if entfernt && eingetragen {
                self.bisher = plan.stand
            } else {
                // Ging etwas nicht: beim nächsten Mal von vorn, statt Seiten für eingetragen zu halten, die es nicht sind.
                self.erstesMal = true
            }
            self.anzahl = plan.stand.count
        }
    }

    /// Eine Kennung, deren Seite es nicht mehr gibt (ein alter Treffer), aus Spotlight nehmen.
    func entfernen(_ id: String) {
        bisher[id] = nil
        let vorher = aufgabe
        aufgabe = Task { [ziel] in
            await vorher?.value
            _ = await ziel.entfernen([id])
        }
    }

    private func ausschalten() {
        warten?.cancel()
        warten = nil
        auftrag += 1
        let nummer = auftrag
        arbeitet = true
        let vorher = aufgabe
        aufgabe = Task { [weak self] in
            await vorher?.value
            guard let self else { return }
            _ = await self.ziel.allesEntfernen()
            self.bisher = [:]
            self.anzahl = 0
            self.erstesMal = true
            if nummer == self.auftrag { self.arbeitet = false }
        }
    }
}

extension Notification.Name {
    /// S-083: ein Treffer in Spotlight soll seine Seite zeigen (vom AppDelegate, falls SwiftUI ihn nicht bekommt).
    static let spotlightOeffnen = Notification.Name("Mothership.spotlightOeffnen")
}

extension AppModel {
    /// S-083: ein Treffer aus Spotlight: die Seite im Wiki zeigen, wenn sie zu diesem Wiki-Ordner gehört und es sie gibt.
    func spotlightOeffnen(_ id: String) {
        guard let ordner = wiki.ordner, let pfad = Wikispotlight.pfad(aus: id, ordner: WikiModell.schluessel(ordner)) else {
            hinweis = String(localized: "Diese Seite gehört zu einem anderen Wiki-Ordner.")
            return
        }
        // Ist das Wiki gelesen und die Seite weg (ein alter Treffer): sagen und den Eintrag aus Spotlight nehmen.
        if let gelesen = wiki.wiki, gelesen.texte[pfad] == nil {
            hinweis = String(localized: "Diese Seite gibt es nicht mehr.")
            wiki.spotlight.entfernen(id)
            return
        }
        suche.beenden()
        sidebar = .wiki
        wiki.graph.schliessen()
        MenuState.shared.wikiGraphOffen = false
        wiki.gewaehlt = pfad
        if !Store.isOverridden { NSApp.activate() }
    }
}
