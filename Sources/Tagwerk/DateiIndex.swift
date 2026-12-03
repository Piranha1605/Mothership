import AppKit
import CryptoKit
import Foundation
import TagwerkKit

/// S-082: der Suchindex für die Dateien im Wiki-Ordner außerhalb von `wiki/` (Eingang, Dateilager). Er liegt in
/// Motherships Datenordner, nie im Wiki, wird im Hintergrund gebaut und bei Änderungen nachgeführt.
actor DateiIndexArbeiter {
    private var index: Suchindex?
    private var datei: URL?

    func oeffnen(_ datei: URL) -> Bool {
        if self.datei == datei, index != nil { return true }
        index = try? Suchindex(datei: datei)
        self.datei = index == nil ? nil : datei
        return index != nil
    }

    func schliessen() {
        index = nil
        datei = nil
    }

    func leeren() { index?.leeren() }

    /// Neu und geändert lesen, Verschwundenes und jetzt Ausgenommenes entfernen. Das Lesen einer Datei läuft außerhalb
    /// des Arbeiters, so kommt eine Suche dazwischen. Hält an, sobald die Aufgabe abgebrochen ist; was schon drin ist, bleibt.
    /// Den Fortschritt meldet er nur, wenn es viel zu lesen gibt (oder der Index leer war). Nil: kein Index offen.
    func abgleichen(ordner: URL, einstellungen: Dateisucheinstellungen,
                    fortschritt: @escaping @Sendable (Int, Int) async -> Void) async -> Int? {
        guard let index else { return nil }
        let platte = await Task.detached { Dateisammler.sammeln(ordner: ordner, einstellungen: einstellungen) }.value
        let bisher = index.stand()
        let grenze = einstellungen.groessteMB * 1_000_000
        let plan = Indexabgleich.plan(platte: platte, index: bisher, grenze: grenze)
        index.anfangen()
        for pfad in plan.weg { index.entfernen(pfad) }
        index.beenden()
        let zeigen = bisher.isEmpty || plan.lesen.count >= 20
        if zeigen, !plan.lesen.isEmpty { await fortschritt(0, plan.lesen.count) }
        let ausnahmen = einstellungen.ausnahmen
        index.anfangen()
        for (nummer, pfad) in plan.lesen.enumerated() {
            if Task.isCancelled { break }
            guard let stand = platte[pfad] else { continue }
            let zuGross = stand.groesse > grenze
            // Unmittelbar vor dem Lesen noch einmal: keine Verknüpfung, nicht in den privaten Ordner (auch nicht über einen
            // verknüpften Ordner). Gelesen wird außerhalb des Arbeiters (PDF und Word brauchen etwas).
            let text: String? = zuGross ? nil : await Task.detached {
                Dateiregeln.sicher(pfad, ordner: ordner, ausnahmen: ausnahmen) ? Dateitext.lesen(ordner.appendingPathComponent(pfad)) : nil
            }.value
            if Task.isCancelled { break }
            index.setzen(pfad, text: text, stand: stand, zuGross: zuGross)
            if (nummer + 1) % 50 == 0 {
                index.beenden()
                if zeigen { await fortschritt(nummer + 1, plan.lesen.count) }
                index.anfangen()
            }
        }
        index.beenden()
        return index.anzahl()
    }

    func suchen(_ text: String) -> [Dateitreffer] { index?.suchen(text) ?? [] }
}

/// S-082: was die Suche über die Dateien weiß: ob der Index gebaut wird, die Treffer, die Einstellungen.
@Observable
final class DateiSuche {
    enum Stand: Equatable {
        /// Kein Wiki-Ordner (oder kein lesbarer).
        case aus
        /// Der Index wird gebaut; `gesamt` 0: Mothership schaut noch, was neu ist. Kleines Nachführen zeigt sich nicht.
        case baut(fertig: Int, gesamt: Int)
        case bereit
    }

    private(set) var stand: Stand = .aus
    var baut: Bool { if case .baut = stand { true } else { false } }
    /// Wie viele Dateien im Index stehen (für Einstellungen > Wiki).
    private(set) var anzahl = 0
    private(set) var treffer: [Dateitreffer] = []
    /// Wofür `treffer` gilt (getrimmt); Treffer zu einem anderen Text zeigt und öffnet niemand.
    private(set) var gesucht = ""
    var einstellungen: Dateisucheinstellungen {
        didSet {
            guard einstellungen != oldValue else { return }
            Preferences.saveJSON(einstellungen, for: .dateisuche)
            abgleichen()
        }
    }

    @ObservationIgnored private let arbeiter = DateiIndexArbeiter()
    @ObservationIgnored private(set) var ordner: URL?
    @ObservationIgnored private var aufgabe: Task<Void, Never>?
    /// Ein Abgleich läuft (auch ein kleiner, der sich nicht zeigt).
    @ObservationIgnored private(set) var laeuft = false
    /// Während eines Abgleichs kam eine Änderung von außen: danach noch einmal (statt neu anzufangen).
    @ObservationIgnored private var nochmal = false
    @ObservationIgnored private var nachfuehren: Task<Void, Never>?
    /// Zählt die Suchen: eine ältere, die später fertig wird, überschreibt keine neuere.
    @ObservationIgnored private var suchNummer = 0
    /// Im Prüflauf: welche Dateien „geöffnet“ wurden (statt sie wirklich zu öffnen).
    @ObservationIgnored static var geoeffnetImPruefLauf: [String] = []

    init() {
        einstellungen = Preferences.json(.dateisuche) ?? Dateisucheinstellungen()
    }

    /// Die Datei des Index für einen Wiki-Ordner: ein Index je Wiki, benannt nach seinem echten Pfad (gekürzt).
    static func indexDatei(fuer ordner: URL) -> URL {
        let schluessel = WikiModell.schluessel(ordner)
        let kurz = Insecure.SHA1.hash(data: Data(schluessel.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        return WikiModell.datenordner.appendingPathComponent("Suchindex", isDirectory: true)
            .appendingPathComponent((schluessel as NSString).lastPathComponent + " " + kurz + ".sqlite")
    }

    /// Die Treffer für genau diesen Suchtext, sonst keine (die Suche läuft kurz nach dem Tippen).
    func treffer(fuer text: String) -> [Dateitreffer] {
        gesucht == text.trimmingCharacters(in: .whitespaces) ? treffer : []
    }

    /// Nach dem Lesen des Wikis: derselbe Ordner bleibt, ein anderer öffnet seinen Index; ohne Ordner ist die Suche aus.
    func starten(ordner neu: URL?) {
        guard let neu else {
            if ordner != nil { anhalten() }
            return
        }
        if neu == ordner, stand != .aus { return }
        ordner = neu
        treffer = []
        gesucht = ""
        suchNummer += 1
        stand = .baut(fertig: 0, gesamt: 0)
        abgleichen()
    }

    func anhalten() {
        aufgabe?.cancel()
        nachfuehren?.cancel()
        ordner = nil
        stand = .aus
        treffer = []
        gesucht = ""
        suchNummer += 1
        anzahl = 0
        laeuft = false
        // In der Reihe der Abgleiche: ein Abgleich danach öffnet den Index erst, wenn er hier geschlossen ist.
        let vorher = aufgabe
        aufgabe = Task { [arbeiter] in
            await vorher?.value
            await arbeiter.schliessen()
        }
    }

    /// Einstellungen > Wiki > „Index neu aufbauen“: alles weg und neu lesen (mit Fortschritt).
    func neuAufbauen() {
        guard ordner != nil else { return }
        stand = .baut(fertig: 0, gesamt: 0)
        abgleichen(leeren: true)
    }

    /// Eine Änderung im Wiki-Ordner (von der Wache): kurz warten, dann abgleichen. Läuft gerade einer, kommt danach noch einer.
    func geaendert() {
        guard ordner != nil else { return }
        nachfuehren?.cancel()
        nachfuehren = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, !Task.isCancelled else { return }
            if self.laeuft { self.nochmal = true } else { self.abgleichen() }
        }
    }

    /// Den Index mit dem Ordner abgleichen. Ein laufender Abgleich endet (geänderte Einstellungen) und dieser beginnt.
    func abgleichen(leeren: Bool = false) {
        guard let ordner else { return }
        aufgabe?.cancel()
        let vorher = aufgabe
        let einstellungen = einstellungen
        let datei = Self.indexDatei(fuer: ordner)
        let melden: @Sendable (Int, Int) async -> Void = { @MainActor [weak self] fertig, gesamt in
            guard let self, self.ordner == ordner else { return }
            self.stand = .baut(fertig: fertig, gesamt: gesamt)
        }
        laeuft = true
        nochmal = false
        aufgabe = Task { [weak self, arbeiter] in
            await vorher?.value
            guard !Task.isCancelled else { return }
            guard await arbeiter.oeffnen(datei) else {
                self?.laeuft = false
                self?.stand = .aus
                return
            }
            if leeren { await arbeiter.leeren() }
            let zahl = await arbeiter.abgleichen(ordner: ordner, einstellungen: einstellungen, fortschritt: melden)
            guard let self, !Task.isCancelled, self.ordner == ordner else { return }
            self.laeuft = false
            // Kein Index offen (gerade geschlossen und wieder gestartet): noch einmal, dann ist er offen.
            guard let zahl else { return self.abgleichen() }
            self.anzahl = zahl
            self.stand = .bereit
            if self.nochmal { return self.abgleichen() }
            // Was gerade gesucht wird, mit dem fertigen Index noch einmal.
            if !self.gesucht.isEmpty { await self.suchen(self.gesucht) }
        }
    }

    /// Die Treffer für einen Suchtext (leer: keine). Gilt nur, solange keine neuere Suche und kein anderer Ordner kam.
    func suchen(_ text: String) async {
        let rein = text.trimmingCharacters(in: .whitespaces)
        suchNummer += 1
        let nummer = suchNummer
        guard !rein.isEmpty, stand != .aus else {
            treffer = []
            gesucht = rein
            return
        }
        let gefunden = await arbeiter.suchen(rein)
        guard nummer == suchNummer else { return }
        treffer = gefunden
        gesucht = rein
    }

    /// Nur für Bilder im Prüflauf: der Fortschritt, als würde gerade gebaut; `abgleichen()` stellt den echten Stand her.
    func fortschrittImPruefLauf(_ fertig: Int, von gesamt: Int) {
        guard Store.isOverridden else { return }
        stand = .baut(fertig: fertig, gesamt: gesamt)
    }

    /// Die Adresse einer gefundenen Datei: im Wiki-Ordner, keine Verknüpfung, nie im privaten oder einem ausgenommenen Ordner.
    func adresse(_ pfad: String) -> URL? {
        guard let ordner, Dateiregeln.sicher(pfad, ordner: ordner, ausnahmen: einstellungen.ausnahmen) else { return nil }
        return ordner.appendingPathComponent(pfad)
    }

    /// Öffnet die Datei mit dem passenden Programm (im Prüflauf nur gemerkt).
    func oeffnen(_ pfad: String) {
        guard let url = adresse(pfad) else { return }
        if Store.isOverridden { Self.geoeffnetImPruefLauf.append(pfad) } else { NSWorkspace.shared.open(url) }
    }

    func imFinderZeigen(_ pfad: String) {
        guard let url = adresse(pfad), !Store.isOverridden else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
