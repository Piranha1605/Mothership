import AppKit
import SwiftUI
import TagwerkKit

/// S-099: Neuer Ordner, Umbenennen, Duplizieren, In den Papierkorb legen; alles mit ⌘Z. Nie still überschreiben.
/// Gesperrte oder fremde Dateien sagen, warum es nicht geht (Text von macOS).
extension DateienModell {
    /// Die Frage, bevor eine Endung wechselt (wie im Finder).
    struct EndungFrage: Equatable {
        let url: URL
        let neu: String
        let alt: String?
        let neuEndung: String?
    }

    /// Die Namen im offenen Ordner (für Kollisionen), versteckte eingeschlossen.
    var vorhandeneNamen: Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: ordner.path(percentEncoded: false))) ?? eintraege.map(\.name))
    }

    /// Ablage > Neuer Ordner (⇧⌘N): „Neuer Ordner“ (oder „Neuer Ordner 2“ …), gewählt, der Name gleich zum Tippen.
    func neuerOrdner(undo: UndoManager?) async {
        guard imPruefLaufErlaubt([ordner]) else { return melden(Self.nurTestordner) }
        let name = Dateimanager.freierName(String(localized: "Neuer Ordner"), ordner: true, vorhanden: vorhandeneNamen)
        let url = ordner.appending(path: name, directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        } catch {
            return melden(Self.fehlertext(error))
        }
        registrieren(.angelegt(url), undo: undo)
        await laden(auswaehlen: url)
        umbenennen = auswahl.first
    }

    /// Return oder Klick auf den Namen: den Namen bearbeiten.
    func umbenennenBeginnen() {
        guard gewaehlteEintraege.count == 1 else { return }
        umbenennen = gewaehlteEintraege.first?.url
    }

    /// Der neue Name ist getippt. Ändert er die Endung einer Datei, fragt Mothership erst (`endungBestaetigt`).
    func umbenennen(_ url: URL, in neu: String, endungBestaetigt: Bool = false, undo: UndoManager?) async {
        umbenennen = nil
        guard imPruefLaufErlaubt([url]) else { return melden(Self.nurTestordner) }
        let alt = url.lastPathComponent
        let name = neu.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name != alt else { return }
        let istOrdner = eintraege.first { $0.url == url }?.istOrdner ?? false
        // Die Namen im Ordner des Objekts (nicht im gerade offenen).
        let imOrdner = Set((try? FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path(percentEncoded: false))) ?? [])
        if let fehler = Dateimanager.namensfehler(name, alt: alt, vorhanden: imOrdner.subtracting([alt])) {
            return melden(fehler.text)
        }
        if !endungBestaetigt, Dateimanager.endungGeaendert(alt: alt, neu: name, ordner: istOrdner) {
            endungFrage = EndungFrage(url: url, neu: name, alt: Dateimanager.teile(alt, ordner: false).endung,
                                      neuEndung: Dateimanager.teile(name, ordner: false).endung)
            return
        }
        let ziel = url.deletingLastPathComponent().appending(path: name)
        do {
            try FileManager.default.moveItem(at: url, to: ziel)
        } catch {
            return melden(Self.fehlertext(error))
        }
        registrieren(.umbenannt(von: url, nach: ziel), undo: undo)
        await laden(auswaehlen: ziel)
    }

    /// Ablage > Duplizieren (⌘D): je Objekt „Name Kopie“ daneben; die Kopien sind danach gewählt.
    func duplizieren(undo: UndoManager?) async {
        guard imPruefLaufErlaubt(gewaehlteEintraege.map(\.url)) else { return melden(Self.nurTestordner) }
        var kopien: [URL] = []
        var namen = vorhandeneNamen
        for eintrag in gewaehlteEintraege {
            let name = Dateimanager.kopieName(eintrag.name, ordner: eintrag.istOrdner, vorhanden: namen)
            let ziel = eintrag.url.deletingLastPathComponent().appending(path: name)
            do {
                try FileManager.default.copyItem(at: eintrag.url, to: ziel)
                kopien.append(ziel)
                namen.insert(name)
            } catch {
                melden(Self.fehlertext(error))
                break
            }
        }
        guard !kopien.isEmpty else { return }
        registrieren(.dupliziert(kopien), undo: undo)
        await laden()
        auswahl = Set(eintraege.filter { kopien.map(\.lastPathComponent).contains($0.name) }.map(\.url))
    }

    /// ⌘⌫ (wie im Finder) oder Ablage > In den Papierkorb legen: ohne Frage, mit ⌘Z zurück.
    func inDenPapierkorb(undo: UndoManager?) async {
        let liste = gewaehlteEintraege
        guard !liste.isEmpty else { return }
        guard imPruefLaufErlaubt(liste.map(\.url)) else { return melden(Self.nurTestordner) }
        // Was nicht geht (gesperrt, keine Rechte), bleibt liegen; die anderen gehen trotzdem, wie im Finder.
        var weg: [Dateiaktion.Verschiebung] = []
        var fehler: String?
        for eintrag in liste {
            do {
                weg.append(.init(von: eintrag.url, nach: try papierkorb.wegwerfen(eintrag.url)))
            } catch {
                if fehler == nil { fehler = Self.fehlertext(error) }
            }
        }
        if !weg.isEmpty { registrieren(.papierkorb(weg), undo: undo) }
        let erledigt = weg.count == 1 ? String(localized: "„\(weg[0].von.lastPathComponent)“ liegt im Papierkorb.")
            : String(localized: "\(weg.count) Objekte liegen im Papierkorb.")
        if let fehler {
            // Ein Hinweis zeigt einen Text: beides zusammen, damit der Grund nicht verloren geht.
            melden(weg.isEmpty ? fehler : String(localized: "\(erledigt) \(liste.count - weg.count) nicht: \(fehler)"))
        } else if !weg.isEmpty {
            melden(erledigt)
        }
        guard !weg.isEmpty else { return }
        await laden()
    }

    /// Merkt sich die Aktion für ⌘Z; das Rückgängig registriert seinerseits das Wiederholen.
    func registrieren(_ aktion: Dateiaktion, undo: UndoManager?) {
        guard let undo else { return }
        undo.registerUndo(withTarget: self) { modell in
            MainActor.assumeIsolated {
                // ⌘Z auf einer anderen Seite: die Seite Dateien zeigen, damit sichtbar ist, was mit den Dateien geschieht.
                modell.zeigen()
                if let gegenteil = modell.ausfuehren(aktion.rueckgaengig) { modell.registrieren(gegenteil, undo: undo) }
                Task { await modell.laden() }
            }
        }
        undo.setActionName(aktion.name)
    }

    /// Führt einen Rückgängig-Plan aus; gibt zurück, was dabei geschah (für Wiederholen). Was nicht geht, bleibt liegen
    /// (der erste Grund steht im Hinweis); die übrigen Schritte laufen trotzdem. Ein belegtes Ziel wird nie überschrieben.
    func ausfuehren(_ schritte: [Dateiaktion.Schritt]) -> Dateiaktion? {
        var weggeworfen: [Dateiaktion.Verschiebung] = []
        var bewegt: [Dateiaktion.Verschiebung] = []
        var fehler: String?
        for schritt in schritte {
            do {
                switch schritt {
                case .inDenPapierkorb(let url):
                    weggeworfen.append(.init(von: url, nach: try papierkorb.wegwerfen(url)))
                case .verschieben(let von, let nach):
                    if FileManager.default.fileExists(atPath: nach.path(percentEncoded: false)),
                       von.deletingLastPathComponent() != nach.deletingLastPathComponent() || von.lastPathComponent.lowercased() != nach.lastPathComponent.lowercased() {
                        throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: nach.path(percentEncoded: false)])
                    }
                    try FileManager.default.moveItem(at: von, to: nach)
                    bewegt.append(.init(von: von, nach: nach))
                }
            } catch {
                if fehler == nil { fehler = Self.fehlertext(error) }
            }
        }
        if let fehler { melden(fehler) }
        if !weggeworfen.isEmpty { return .papierkorb(weggeworfen) }
        if !bewegt.isEmpty { return .verschoben(bewegt) }
        return nil
    }

    /// Was macOS zu einem Fehler sagt („„Rechnung.pdf“ konnte nicht umbenannt werden, da du nicht die erforderlichen
    /// Zugriffsrechte hast.“).
    static func fehlertext(_ fehler: Error) -> String {
        (fehler as NSError).localizedDescription
    }
}

/// Wohin „In den Papierkorb legen“ geht; gibt zurück, wo das Objekt jetzt liegt (für ⌘Z).
protocol DateienPapierkorb {
    func wegwerfen(_ url: URL) throws -> URL
}

/// Der Papierkorb des Macs: die Person kann alles im Finder zurücklegen.
struct MacPapierkorb: DateienPapierkorb {
    func wegwerfen(_ url: URL) throws -> URL {
        var ergebnis: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &ergebnis)
        return (ergebnis as URL?) ?? url
    }
}

/// Der Papierkorb eines Prüflaufs: ein Ordner in /tmp; nimmt nur Objekte aus /tmp.
struct OrdnerPapierkorb: DateienPapierkorb {
    let ordner: URL

    func wegwerfen(_ url: URL) throws -> URL {
        let pfad = url.standardizedFileURL.path
        guard pfad.hasPrefix("/tmp/") || pfad.hasPrefix("/private/tmp/") else { throw CocoaError(.fileWriteNoPermission) }
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        let da = Set((try? FileManager.default.contentsOfDirectory(atPath: ordner.path)) ?? [])
        let ziel = ordner.appending(path: Dateimanager.freierName(url.lastPathComponent, vorhanden: da))
        try FileManager.default.moveItem(at: url, to: ziel)
        return ziel
    }
}

/// S-099: der Name zum Bearbeiten an Ort und Stelle (Liste und Symbole). Return übernimmt, Escape bricht ab, ein Klick
/// woanders übernimmt wie im Finder.
struct DateiNamensfeld: View {
    @Environment(AppModel.self) private var model
    let eintrag: Dateimanager.Eintrag
    var mittig = false
    @State private var text = ""
    @FocusState private var fokus: Bool

    var body: some View {
        TextField("Name", text: $text)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(mittig ? .center : .leading)
            .focused($fokus)
            .onAppear {
                text = eintrag.name
                fokus = true
            }
            .onSubmit { uebernehmen() }
            .onExitCommand { model.dateien.umbenennen = nil }
            .onChange(of: fokus) { _, neu in if !neu { uebernehmen() } }
            .accessibilityLabel("Neuer Name für „\(eintrag.name)“")
    }

    private func uebernehmen() {
        let dateien = model.dateien
        guard dateien.umbenennen == eintrag.url else { return }
        let neu = text
        Task { await dateien.umbenennen(eintrag.url, in: neu, undo: Hauptfenster.undo) }
    }
}

/// S-099: „Möchtest du die Endung wirklich ändern?“ wie im Finder; „behalten“ ist die Vorgabe.
struct DateienEndungFrage: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        let dateien = model.dateien
        let frage = dateien.endungFrage
        let alt = frage?.alt.map { ".\($0)" } ?? String(localized: "keine Endung")
        let neu = frage?.neuEndung.map { ".\($0)" } ?? String(localized: "keine Endung")
        content.alert(String(localized: "Möchtest du die Endung „\(alt)“ wirklich in „\(neu)“ ändern?"),
                      isPresented: Binding(get: { dateien.endungFrage != nil }, set: { if !$0 { dateien.endungFrage = nil } })) {
            Button(String(localized: "„\(alt)“ behalten"), role: .cancel) { dateien.endungFrage = nil }
            Button(String(localized: "„\(neu)“ verwenden")) {
                guard let frage else { return }
                dateien.endungFrage = nil
                Task { await dateien.umbenennen(frage.url, in: frage.neu, endungBestaetigt: true, undo: Hauptfenster.undo) }
            }
        } message: {
            Text("Wenn du die Endung änderst, öffnet sich das Dokument vielleicht mit einem anderen Programm.")
        }
    }
}

/// Die Aktionen von Ablage für die Seite Dateien, auch im Rechtsklick und im Menü „Aktionen“ der Werkzeugleiste.
struct DateienOrdnenKnoepfe: View {
    @Environment(AppModel.self) private var model
    /// Mit Auswahl: Umbenennen, Duplizieren, In den Papierkorb; immer: Neuer Ordner.
    var mitAuswahl = true

    var body: some View {
        let dateien = model.dateien
        Button("Neuer Ordner") { Task { await dateien.neuerOrdner(undo: Hauptfenster.undo) } }
        if mitAuswahl {
            Button("Umbenennen") { dateien.umbenennenBeginnen() }
                .disabled(dateien.auswahl.count != 1)
            Button("Duplizieren") { Task { await dateien.duplizieren(undo: Hauptfenster.undo) } }
                .disabled(dateien.auswahl.isEmpty)
            Divider()
            Button("In den Papierkorb legen") { Task { await dateien.inDenPapierkorb(undo: Hauptfenster.undo) } }
                .disabled(dateien.auswahl.isEmpty)
        }
    }
}
