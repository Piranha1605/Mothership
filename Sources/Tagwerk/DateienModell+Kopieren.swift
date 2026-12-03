import AppKit
import KIFinderKit
import SwiftUI
import TagwerkKit

/// S-100: Kopieren und Bewegen wie im Finder: Ziehen (gleiches Laufwerk bewegt, anderes kopiert, ⌥ kopiert immer),
/// ⌘C und ⌘V, ⌥⌘V „Objekte hierher bewegen“, Ziehen von und zum Finder. Ein belegter Name fragt „Ersetzen / Beide
/// behalten / Stoppen“; Ersetztes geht in den Papierkorb. Große Mengen mit Fortschritt und Abbrechen; alles mit ⌘Z.
extension DateienModell {
    /// Was gerade kopiert oder bewegt wird (die Leiste über der Liste).
    struct Fortschritt: Equatable {
        let art: Dateimanager.Uebertragungsart
        let objekte: Int
        var fertig: Int
        var bytes: Int64
        var erledigt: Int64

        var titel: String {
            art == .kopieren ? String(localized: "Kopiere \(fertig + 1 > objekte ? objekte : fertig + 1) von \(objekte) Objekten …")
                : String(localized: "Bewege \(fertig + 1 > objekte ? objekte : fertig + 1) von \(objekte) Objekten …")
        }
        var anteil: Double { bytes > 0 ? min(1, Double(erledigt) / Double(bytes)) : (objekte > 0 ? Double(fertig) / Double(objekte) : 0) }
    }

    /// Die Frage „Ein Objekt namens … gibt es hier schon“.
    struct KollisionFrage: Equatable {
        let namen: [String]
        let art: Dateimanager.Uebertragungsart
    }

    /// Die Zwischenablage: die des Macs, im Prüflauf eine eigene (die der Person bleibt unberührt).
    var zwischenablage: NSPasteboard {
        testlauf ? NSPasteboard(name: NSPasteboard.Name("Mothership-Pruefung-Dateien")) : .general
    }

    /// ⌘C: die gewählten Objekte in die Zwischenablage (als Dateien, damit der Finder sie einsetzen kann).
    func kopieren() {
        let urls = gewaehlteEintraege.map(\.url)
        guard !urls.isEmpty else { return }
        let ablage = zwischenablage
        ablage.clearContents()
        ablage.writeObjects(urls as [NSURL])
    }

    /// Dateien in der Zwischenablage (auch aus dem Finder kopierte).
    var inZwischenablage: [URL] {
        (zwischenablage.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    /// ⌘V kopiert hierher, ⌥⌘V bewegt hierher.
    func einsetzen(bewegen: Bool, undo: UndoManager?) async {
        let urls = inZwischenablage
        guard !urls.isEmpty else { return melden(String(localized: "In der Zwischenablage liegen keine Dateien.")) }
        await uebertragen(urls, nach: ordner, art: bewegen ? .bewegen : .kopieren, undo: undo)
    }

    /// Ziehen auf einen Ordner (oder ins Leere: der offene Ordner). Gibt zurück, ob etwas angenommen wurde.
    @discardableResult
    func abgelegt(_ urls: [URL], auf ziel: URL, wahltaste: Bool, undo: UndoManager?) -> Bool {
        let dateien = urls.filter(\.isFileURL)
        guard !dateien.isEmpty else { return false }
        let zielLaufwerk = Self.laufwerk(ziel)
        let gleich = dateien.allSatisfy { Self.laufwerk($0) == zielLaufwerk && zielLaufwerk != nil }
        let art = Dateimanager.artBeimZiehen(gleichesLaufwerk: gleich, wahltaste: wahltaste)
        Task { await uebertragen(dateien, nach: ziel, art: art, undo: undo) }
        return true
    }

    /// Das Laufwerk eines Objekts (für „gleiches Laufwerk bewegt“).
    nonisolated static func laufwerk(_ url: URL) -> String? {
        ((try? url.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier).map { "\($0)" }
    }

    /// Kopiert oder bewegt `quellen` nach `ziel`: fragt bei belegten Namen, zeigt den Fortschritt, lässt sich abbrechen
    /// und merkt sich alles für ⌘Z. Ersetzt wird wie im Finder Objekt für Objekt, erst kurz bevor das neue kommt;
    /// kommt es nicht an (Fehler, Abbrechen), liegt das alte wieder an seinem Platz.
    func uebertragen(_ quellenRoh: [URL], nach zielRoh: URL, art: Dateimanager.Uebertragungsart, undo: UndoManager?) async {
        guard fortschritt == nil, kollisionFrage == nil else { return melden(String(localized: "Warte, bis das Kopieren fertig ist.")) }
        // Verknüpfungen auflösen (beim Ziel ganz, bei den Quellen nur der Ordner: eine Verknüpfung selbst wird kopiert).
        let ziel = zielRoh.resolvingSymlinksInPath()
        let quellen = quellenRoh.map { $0.deletingLastPathComponent().resolvingSymlinksInPath().appending(path: $0.lastPathComponent) }
        guard imPruefLaufErlaubt(quellen + [ziel]) else { return melden(Self.nurTestordner) }
        if let quelle = quellen.first(where: { Dateimanager.inSichSelbst($0, ziel: ziel) }) {
            return melden(String(localized: "„\(quelle.lastPathComponent)“ kann nicht in sich selbst kopiert oder bewegt werden."))
        }
        let vorhanden = Set((try? FileManager.default.contentsOfDirectory(atPath: ziel.path(percentEncoded: false))) ?? [])
        let istOrdner: (URL) -> Bool = { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false }
        var antwort: Dateimanager.Kollisionsantwort?
        let doppelt = Dateimanager.kollisionen(quellen, nach: ziel, art: art, vorhanden: vorhanden)
        if !doppelt.isEmpty {
            antwort = await fragen(KollisionFrage(namen: doppelt, art: art))
        }
        guard let plan = Dateimanager.plan(quellen, nach: ziel, art: art, vorhanden: vorhanden, antwort: antwort, istOrdner: istOrdner),
              !plan.isEmpty else { return }
        if let alt = Dateimanager.ersetztEigeneQuelle(plan) {
            return melden(String(localized: "„\(alt.lastPathComponent)“ kann nicht ersetzt werden, weil es enthält, was du kopierst oder bewegst."))
        }

        // Ab hier läuft die Übertragung (auch schon beim Messen): eine zweite wartet, Abbrechen geht.
        let stand = Uebertragungsstand()
        fortschritt = Fortschritt(art: art, objekte: plan.count, fertig: 0, bytes: 0, erledigt: 0)
        laufendeUebertragung = stand
        // Die Leiste liest den Stand des Hintergrunds alle Zehntelsekunde.
        let anzeige = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                self?.fortschritt?.fertig = stand.fertig
                self?.fortschritt?.erledigt = stand.erledigt
            }
        }
        fortschritt?.bytes = await Self.groesse(plan.map(\.quelle), stand: stand)
        let pause = pauseJeDateiImTest

        var ersetzt: [Dateiaktion.Verschiebung] = []
        var fertig: [Dateiaktion.Verschiebung] = []
        var nurKopiert: [URL] = []
        var fehler: String?
        for schritt in plan {
            if stand.abgebrochen { break }
            var weg: Dateiaktion.Verschiebung?
            if let alt = schritt.ersetzt {
                do { weg = .init(von: alt, nach: try papierkorb.wegwerfen(alt)) } catch {
                    fehler = Self.fehlertext(error)
                    break
                }
            }
            let ergebnis = await Self.schritt(schritt, art: art, stand: stand, pause: pause)
            switch ergebnis {
            case .fertig:
                fertig.append(.init(von: schritt.quelle, nach: schritt.ziel))
            case .nurKopiert(let grund):
                nurKopiert.append(schritt.ziel)
                fehler = grund
            case .abgebrochen, .fehler:
                // Das Neue kam nicht an: das Ersetzte zurück an seinen Platz (geht das nicht, holt ⌘Z es zurück).
                if let alt = weg {
                    weg = nil
                    do { try FileManager.default.moveItem(at: alt.nach, to: alt.von) } catch { weg = alt }
                }
                if case .fehler(let grund) = ergebnis { fehler = grund }
            }
            if let weg { ersetzt.append(weg) }
            if fehler != nil { break }
        }
        anzeige.cancel()
        fortschritt = nil
        laufendeUebertragung = nil

        // In dieser Reihenfolge, damit ⌘Z erst das Neue wegnimmt und dann das Ersetzte zurückholt.
        if !ersetzt.isEmpty { registrieren(.papierkorb(ersetzt), undo: undo) }
        if !fertig.isEmpty {
            registrieren(art == .kopieren ? .kopiert(fertig.map(\.nach)) : .verschoben(fertig), undo: undo)
        }
        if !nurKopiert.isEmpty { registrieren(.kopiert(nurKopiert), undo: undo) }
        let angekommen = fertig.map(\.nach) + nurKopiert
        if let fehler { melden(fehler) }
        else if stand.abgebrochen { melden(String(localized: "Abgebrochen: \(angekommen.count) von \(plan.count) Objekten sind angekommen.")) }
        await laden()
        if Dateimanager.echterPfad(ziel) == Dateimanager.echterPfad(ordner) {
            let namen = Set(angekommen.map(\.lastPathComponent))
            auswahl = Set(eintraege.filter { namen.contains($0.name) }.map(\.url))
        }
    }

    /// Im Prüflauf gehen Kopieren, Bewegen, Umbenennen und Papierkorb nur in Testordnern (nie an Dateien der Person).
    static var nurTestordner: String { String(localized: "Im Prüflauf geht das nur in einem Testordner.") }

    func imPruefLaufErlaubt(_ urls: [URL]) -> Bool {
        guard testlauf else { return true }
        let erlaubt = ["/private/tmp/", "/tmp/", "/private/var/folders/", "/var/folders/", Dateimanager.echterPfad(FileManager.default.temporaryDirectory) + "/"]
        return urls.allSatisfy { url in
            let pfad = Dateimanager.echterPfad(url)
            return erlaubt.contains { pfad.hasPrefix($0) }
        }
    }

    /// Fragt und wartet auf die Antwort aus dem Dialog (oder dem Selbsttest).
    private func fragen(_ frage: KollisionFrage) async -> Dateimanager.Kollisionsantwort {
        await withCheckedContinuation { fortsetzung in
            kollisionAntwort = fortsetzung
            kollisionFrage = frage
        }
    }

    /// Die Antwort auf die Frage nach belegten Namen.
    func kollisionBeantworten(_ antwort: Dateimanager.Kollisionsantwort) {
        let fortsetzung = kollisionAntwort
        kollisionAntwort = nil
        kollisionFrage = nil
        fortsetzung?.resume(returning: antwort)
    }

    /// „Abbrechen“ in der Leiste (oder Escape): nach dem Objekt, das gerade läuft, ist Schluss; ein halb kopiertes
    /// Objekt wird wieder entfernt.
    func uebertragungAbbrechen() {
        laufendeUebertragung?.abbrechen()
    }

    /// Wie viel zu kopieren ist (Dateien einmal gezählt, Ordner nach KIFinders Regel); hört auf Abbrechen.
    @concurrent nonisolated static func groesse(_ urls: [URL], stand: Uebertragungsstand) async -> Int64 {
        urls.reduce(Int64(0)) { summe, url in
            summe + (ModelFile(url: url)?.size ?? FolderSize.measure(url, isCancelled: { stand.abgebrochen })?.bytes ?? 0)
        }
    }

    /// Wie ein Objekt ankam.
    enum SchrittErgebnis: Sendable {
        case fertig
        /// Auf ein anderes Laufwerk bewegt: die Kopie ist ganz da, das Original ließ sich nicht (ganz) entfernen.
        case nurKopiert(String)
        case abgebrochen
        case fehler(String)
    }

    /// Kopiert oder bewegt ein Objekt im Hintergrund; ein halb kopiertes Objekt (Abbrechen, Fehler) wird wieder entfernt.
    @concurrent nonisolated static func schritt(_ schritt: Dateimanager.Uebertragung, art: Dateimanager.Uebertragungsart,
                                                stand: Uebertragungsstand, pause: Duration?) async -> SchrittErgebnis {
        let fm = FileManager.default
        // Was am Ziel schon liegt, gehört nicht uns: nie anfassen, auch nicht beim Aufräumen.
        if (try? fm.attributesOfItem(atPath: schritt.ziel.path(percentEncoded: false))) != nil {
            return .fehler(CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: schritt.ziel.path(percentEncoded: false)]).localizedDescription)
        }
        do {
            if art == .bewegen, laufwerk(schritt.quelle) == laufwerk(schritt.ziel.deletingLastPathComponent()) {
                try fm.moveItem(at: schritt.quelle, to: schritt.ziel)
                stand.dazu(bytes: ModelFile(url: schritt.ziel)?.size ?? 0)
                stand.objektFertig()
                return .fertig
            }
            let vollstaendig: Bool
            do {
                vollstaendig = try await baumKopieren(schritt.quelle, nach: schritt.ziel, stand: stand, pause: pause)
            } catch {
                entfernen(schritt.ziel)
                throw error
            }
            guard vollstaendig else {
                entfernen(schritt.ziel)
                return .abgebrochen
            }
            // Bewegen auf ein anderes Laufwerk: erst ganz kopieren, dann das Original entfernen (wie der Finder).
            if art == .bewegen {
                do { try fm.removeItem(at: schritt.quelle) } catch {
                    stand.objektFertig()
                    return .nurKopiert(String(localized: "„\(schritt.quelle.lastPathComponent)“ ist kopiert, aber das Original ließ sich nicht ganz entfernen: \((error as NSError).localizedDescription)"))
                }
            }
            stand.objektFertig()
            return .fertig
        } catch {
            return .fehler((error as NSError).localizedDescription)
        }
    }

    /// Entfernt ein halb kopiertes Objekt ganz, auch mit schreibgeschützten Ordnern oder geschützten Dateien darin.
    nonisolated static func entfernen(_ url: URL) {
        let fm = FileManager.default
        let pfad = url.path(percentEncoded: false)
        guard (try? fm.attributesOfItem(atPath: pfad)) != nil else { return }
        try? fm.setAttributes([.immutable: false, .posixPermissions: 0o755], ofItemAtPath: pfad)
        if let alles = fm.enumerator(atPath: pfad) {
            for case let teil as String in alles {
                try? fm.setAttributes([.immutable: false, .posixPermissions: 0o755], ofItemAtPath: (pfad as NSString).appendingPathComponent(teil))
            }
        }
        try? fm.removeItem(at: url)
    }

    /// Kopiert eine Datei oder einen Ordner mit allem darin; false, wenn abgebrochen wurde. Ordner behalten wie Dateien
    /// alle Angaben (Rechte, Daten, Tags, Kommentare, eigene Symbole).
    @concurrent nonisolated static func baumKopieren(_ quelle: URL, nach ziel: URL, stand: Uebertragungsstand, pause: Duration?) async throws -> Bool {
        let fm = FileManager.default
        let werte = try? quelle.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey])
        guard werte?.isDirectory == true, werte?.isSymbolicLink != true else {
            try fm.copyItem(at: quelle, to: ziel)
            stand.dazu(bytes: ModelFile(url: ziel)?.size ?? 0)
            if let pause { try? await Task.sleep(for: pause) }
            return !stand.abgebrochen
        }
        // Erst lesen, dann anlegen: so taucht der neue Ordner nie in seiner eigenen Liste auf.
        let inhalt = try fm.contentsOfDirectory(at: quelle, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [])
        try fm.createDirectory(at: ziel, withIntermediateDirectories: false)
        for teil in inhalt {
            if stand.abgebrochen { return false }
            guard try await baumKopieren(teil, nach: ziel.appending(path: teil.lastPathComponent), stand: stand, pause: pause) else { return false }
        }
        // Zuletzt die Angaben des Ordners (danach ändert sich sein Datum nicht mehr).
        _ = copyfile(quelle.path(percentEncoded: false), ziel.path(percentEncoded: false), nil,
                     copyfile_flags_t(COPYFILE_METADATA | COPYFILE_STAT))
        return !stand.abgebrochen
    }
}

/// Der Stand einer laufenden Übertragung, zwischen Hintergrund und Leiste geteilt.
nonisolated final class Uebertragungsstand: @unchecked Sendable {
    private let schloss = NSLock()
    private var _erledigt: Int64 = 0
    private var _fertig = 0
    private var _abgebrochen = false

    var erledigt: Int64 { schloss.withLock { _erledigt } }
    var fertig: Int { schloss.withLock { _fertig } }
    var abgebrochen: Bool { schloss.withLock { _abgebrochen } }
    func dazu(bytes: Int64) { schloss.withLock { _erledigt += bytes } }
    func objektFertig() { schloss.withLock { _fertig += 1 } }
    func abbrechen() { schloss.withLock { _abgebrochen = true } }
}

/// Über der Liste, solange kopiert oder bewegt wird: was läuft, wie weit, „Abbrechen“.
struct DateienFortschrittsleiste: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let fortschritt = model.dateien.fortschritt {
            ListBar(area: "dateien-fortschritt") {
                Text(fortschritt.titel)
                    .lineLimit(1)
                    .fixedSize()
                ProgressView(value: fortschritt.anteil)
                    .frame(maxWidth: .infinity)
                Button("Abbrechen") { model.dateien.uebertragungAbbrechen() }
                    .keyboardShortcut(.cancelAction)
                    .help("Nach dem Objekt, das gerade läuft, aufhören; was angekommen ist, bleibt (⌘Z nimmt es zurück)")
            }
        }
    }
}

/// Die Frage bei belegten Namen, wie im Finder: Ersetzen, Beide behalten, Stoppen (Vorgabe: Beide behalten).
struct DateienKollisionFrage: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        let dateien = model.dateien
        let frage = dateien.kollisionFrage
        let titel = frage.map { f in
            f.namen.count == 1 ? String(localized: "Ein Objekt namens „\(f.namen[0])“ gibt es an diesem Ort schon.")
                : String(localized: "\(f.namen.count) Objekte mit diesen Namen gibt es an diesem Ort schon.")
        } ?? ""
        content.alert(titel, isPresented: Binding(get: { dateien.kollisionFrage != nil },
                                                  set: { if !$0, dateien.kollisionFrage != nil { dateien.kollisionBeantworten(.stoppen) } })) {
            Button("Beide behalten") { dateien.kollisionBeantworten(.beideBehalten) }
                .keyboardShortcut(.defaultAction)
            Button("Ersetzen", role: .destructive) { dateien.kollisionBeantworten(.ersetzen) }
            Button("Stoppen", role: .cancel) { dateien.kollisionBeantworten(.stoppen) }
        } message: {
            Text(frage?.art == .bewegen
                 ? "Ersetzen legt die vorhandenen in den Papierkorb. Beide behalten gibt den neuen eine Nummer. Die Antwort gilt für alle."
                 : "Ersetzen legt die vorhandenen in den Papierkorb. Beide behalten gibt den Kopien eine Nummer. Die Antwort gilt für alle.")
        }
    }
}
