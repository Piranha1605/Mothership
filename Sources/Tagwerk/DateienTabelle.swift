import AppKit
import SwiftUI
import TagwerkKit

/// S-106: eine CSV-Datei als Tabelle in der Mitte der Seite Dateien. Spalten sortieren (nur die Anzeige), Zellen ändern
/// (Doppelklick oder Return), Zeilen hinzufügen und löschen, alles mit ⌘Z. Sichern mit ⌘S im selben Format; wer die
/// Tabelle verlässt, sichert wie in Pages und TextEdit automatisch. Kein Excel, keine Formeln.
@Observable
final class CSVDokument {
    let url: URL
    private(set) var tabelle: CSVTabelle
    /// Die Datenzeilen in der Reihenfolge der Anzeige (sortiert oder wie in der Datei).
    private(set) var reihenfolge: [Int] = []
    var sortierung: [CSVSortierung] = [] { didSet { ordnen() } }
    var auswahl: Set<Int> = []
    /// Die Zelle, deren Feld gerade offen ist.
    var bearbeitet: Zelle? {
        didSet { if MenuState.shared.dateienBenennt != (bearbeitet != nil) { MenuState.shared.dateienBenennt = bearbeitet != nil } }
    }
    /// Was im offenen Feld steht (noch nicht übernommen); Sichern und Verlassen übernehmen es zuerst.
    @ObservationIgnored var entwurf = ""
    @ObservationIgnored var melden: (String) -> Void = { _ in }
    @ObservationIgnored var erlaubt: ([URL]) -> Bool = { _ in true }

    struct Zelle: Hashable {
        let zeile: Int
        let spalte: Int
    }

    /// Größer öffnet Mothership nicht als Tabelle (dann das Standardprogramm).
    static let groesste = 20 * 1_024 * 1_024
    static let endungen: Set<String> = ["csv", "tsv"]

    init(url: URL, tabelle: CSVTabelle) {
        self.url = url
        self.tabelle = tabelle
        ordnen()
    }

    /// Liest die Datei im Hintergrund.
    static func lesen(_ url: URL) async throws -> CSVTabelle {
        try await Task.detached {
            let daten = try Data(contentsOf: url)
            return try CSVTabelle(daten: daten)
        }.value
    }

    var geaendert: Bool { tabelle.geaendert }
    var spalten: [Int] { Array(0..<max(tabelle.spalten, 1)) }

    /// Kurz, was für eine Datei es ist: „12 Zeilen · Semikolon · UTF-8“.
    var beschreibung: String {
        let zeilen = tabelle.zeilen.count - tabelle.erste
        let trenner = switch tabelle.trennzeichen {
        case ";": String(localized: "Semikolon")
        case "\t": String(localized: "Tabulator")
        default: String(localized: "Komma")
        }
        let zeichensatz = switch tabelle.kodierung {
        case .windowsCP1252: "Windows-1252"
        case .utf16: "UTF-16"
        default: "UTF-8"
        }
        return String(localized: "\(zeilen) Zeilen · \(trenner) · \(zeichensatz)")
    }

    private func ordnen() {
        if let erste = sortierung.first {
            reihenfolge = tabelle.reihenfolge(nach: erste.spalte, aufsteigend: erste.order == .forward)
        } else {
            reihenfolge = Array(tabelle.erste..<tabelle.zeilen.count)
        }
    }

    /// Eine Zelle ändern; ⌘Z setzt den alten Wert zurück.
    func setzen(_ zelle: Zelle, _ text: String, undo: UndoManager?) {
        let alt = tabelle.wert(zelle.zeile, zelle.spalte)
        guard alt != text else { return }
        tabelle.setzen(zelle.zeile, zelle.spalte, text)
        ordnen()
        undo?.registerUndo(withTarget: self) { dokument in
            MainActor.assumeIsolated { dokument.setzen(zelle, alt, undo: undo) }
        }
        undo?.setActionName(String(localized: "Zelle ändern"))
    }

    /// Übernimmt das offene Feld (Return, Tab, Fokus weg, Sichern, Verlassen); `weiter` öffnet danach die nächste Zelle.
    func feldUebernehmen(undo: UndoManager?, weiter: Zelle? = nil) {
        guard let zelle = bearbeitet else { return }
        setzen(zelle, entwurf, undo: undo)
        bearbeitet = weiter
    }

    /// Eine leere Zeile unter der Auswahl (sonst am Ende); sie ist danach gewählt.
    @discardableResult
    func zeileHinzufuegen(undo: UndoManager?) -> Int {
        let unter = auswahl.max().map { $0 + 1 }
        let neu = tabelle.zeileEinfuegen(bei: unter)
        ordnen()
        auswahl = [neu]
        undo?.registerUndo(withTarget: self) { dokument in
            MainActor.assumeIsolated { dokument.loeschen([neu], undo: undo) }
        }
        undo?.setActionName(String(localized: "Zeile hinzufügen"))
        return neu
    }

    /// Die gewählten Zeilen löschen (⌫); ⌘Z setzt sie wieder ein.
    func zeilenLoeschen(undo: UndoManager?) {
        loeschen(auswahl, undo: undo)
    }

    private func loeschen(_ zeilen: Set<Int>, undo: UndoManager?) {
        let weg = tabelle.zeilenLoeschen(zeilen.filter { $0 >= tabelle.erste })
        guard !weg.isEmpty else { return }
        ordnen()
        auswahl = []
        undo?.registerUndo(withTarget: self) { dokument in
            MainActor.assumeIsolated { dokument.einsetzen(weg.map { ($0.index, $0.zeile) }, undo: undo) }
        }
        undo?.setActionName(weg.count == 1 ? String(localized: "Zeile löschen") : String(localized: "Zeilen löschen"))
    }

    private func einsetzen(_ zeilen: [(Int, [String])], undo: UndoManager?) {
        for (index, zeile) in zeilen { tabelle.zeileEinsetzen(zeile, bei: index) }
        ordnen()
        auswahl = Set(zeilen.map(\.0))
        undo?.registerUndo(withTarget: self) { dokument in
            MainActor.assumeIsolated { dokument.loeschen(Set(zeilen.map(\.0)), undo: undo) }
        }
        undo?.setActionName(zeilen.count == 1 ? String(localized: "Zeile löschen") : String(localized: "Zeilen löschen"))
    }

    /// ⌘S: im selben Format sichern (Trennzeichen, Zeichensatz, Zeilenende bleiben). Ohne Änderung passiert nichts.
    @discardableResult
    func sichern(undo: UndoManager? = Hauptfenster.undo) -> Bool {
        // Was im Feld steht, gehört dazu, auch ohne Return.
        feldUebernehmen(undo: undo)
        guard geaendert else { return true }
        guard erlaubt([url]) else {
            melden(DateienModell.nurTestordner)
            return false
        }
        do {
            let daten = try tabelle.daten()
            try daten.write(to: url, options: .atomic)
            var neu = try CSVTabelle(daten: daten)
            neu.kopfzeile = tabelle.kopfzeile
            tabelle = neu
            ordnen()
            return true
        } catch {
            melden(String(localized: "„\(url.lastPathComponent)“ ließ sich nicht sichern: \(error.localizedDescription)"))
            return false
        }
    }
}

/// Die Sortierung einer Spalte. Die Tabelle sortiert selbst (Zahlen als Zahlen); der Vergleich hier wird nicht gebraucht.
struct CSVSortierung: SortComparator, Hashable {
    let spalte: Int
    var order: SortOrder = .forward
    func compare(_ lhs: CSVZeile, _ rhs: CSVZeile) -> ComparisonResult { .orderedSame }
}

extension DateienModell {
    /// Öffnet die Datei als Tabelle; zu groß oder keine Tabelle: mit dem Standardprogramm.
    func tabelleOeffnen(_ url: URL) async {
        tabelleSchliessen()
        let groesse = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard groesse <= CSVDokument.groesste else { return mitProgrammOeffnen(url, programm: nil) }
        do {
            let gelesen = try await CSVDokument.lesen(url)
            let dokument = CSVDokument(url: url, tabelle: gelesen)
            dokument.melden = { [weak self] text in self?.melden(text) }
            dokument.erlaubt = { [weak self] urls in self?.imPruefLaufErlaubt(urls) ?? false }
            tabelle = dokument
        } catch {
            melden(String(localized: "„\(url.lastPathComponent)“ ist keine lesbare Tabelle."))
            mitProgrammOeffnen(url, programm: nil)
        }
    }

    /// Zurück zum Ordner; Änderungen werden gesichert. Die Datei bleibt gewählt.
    func tabelleSchliessen() {
        guard let offen = tabelle else { return }
        // Ohne ⌘Z-Schritt: alle Schritte der Tabelle gehen gleich mit ihr.
        offen.sichern(undo: nil)
        // ⌘Z danach gälte einer Tabelle, die es nicht mehr gibt: die Schritte gehen mit ihr.
        Hauptfenster.undo?.removeAllActions(withTarget: offen)
        tabelle = nil
        if eintraege.contains(where: { $0.url == offen.url }) { auswahl = [offen.url] }
    }

    static func istTabelle(_ url: URL) -> Bool { CSVDokument.endungen.contains(url.pathExtension.lowercased()) }
}

/// Über der Tabelle: Name, was für eine Datei, Zeile hinzufügen, löschen, sichern, fertig.
struct DateienTabellenLeiste: View {
    @Environment(AppModel.self) private var model
    let dokument: CSVDokument

    var body: some View {
        let dateien = model.dateien
        HStack(spacing: Space.sm) {
            Label {
                Text(dokument.url.lastPathComponent).font(.headline).lineLimit(1).truncationMode(.middle)
            } icon: {
                DateiSymbol(url: dokument.url, groesse: 16)
            }
            Text(dokument.beschreibung)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if dokument.geaendert {
                Text("Bearbeitet").foregroundStyle(.secondary)
            }
            Spacer(minLength: Space.sm)
            Button("Zeile hinzufügen", systemImage: "plus") { dokument.zeileHinzufuegen(undo: Hauptfenster.undo) }
                .labelStyle(.iconOnly)
                .help("Zeile hinzufügen (⌥⌘↓)")
            Button("Zeilen löschen", systemImage: "minus") { dokument.zeilenLoeschen(undo: Hauptfenster.undo) }
                .labelStyle(.iconOnly)
                .disabled(dokument.auswahl.isEmpty)
                .help("Gewählte Zeilen löschen (⌫)")
            Button("Sichern") { dokument.sichern() }
                .disabled(!dokument.geaendert)
                .help("Im selben Format sichern (⌘S)")
            Button("Fertig") { dateien.tabelleSchliessen() }
                .help("Zurück zum Ordner; Änderungen werden gesichert")
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
    }
}

/// Die Tabelle: je Spalte der Name aus der Kopfzeile (sonst A, B, C); Klick auf den Kopf sortiert.
struct DateienTabelle: View {
    @Environment(AppModel.self) private var model
    @Bindable var dokument: CSVDokument

    var body: some View {
        VStack(spacing: 0) {
            DateienTabellenLeiste(dokument: dokument)
            Divider()
            Table(of: CSVZeile.self, selection: $dokument.auswahl, sortOrder: $dokument.sortierung) {
                TableColumnForEach(dokument.spalten, id: \.self) { spalte in
                    TableColumn(dokument.tabelle.spaltenname(spalte), sortUsing: CSVSortierung(spalte: spalte)) { zeile in
                        CSVZelle(dokument: dokument, zelle: .init(zeile: zeile.id, spalte: spalte))
                    }
                    .width(min: 60, ideal: 140)
                }
            } rows: {
                ForEach(dokument.reihenfolge.map(CSVZeile.init)) { TableRow($0) }
            }
            .onDeleteCommand { dokument.zeilenLoeschen(undo: Hauptfenster.undo) }
            // Return: die erste Zelle der gewählten Zeile bearbeiten (wie das Umbenennen in der Liste).
            .onKeyPress(.return) {
                guard dokument.bearbeitet == nil, let zeile = dokument.auswahl.min() else { return .ignored }
                dokument.bearbeitet = .init(zeile: zeile, spalte: 0)
                return .handled
            }
            .accessibilityLabel("Tabelle \(dokument.url.lastPathComponent)")
        }
    }
}

struct CSVZeile: Identifiable {
    let id: Int
}

/// Eine Zelle: Text; Doppelklick öffnet das Feld. Return übernimmt, Tab geht zur nächsten Zelle, Escape verwirft.
struct CSVZelle: View {
    let dokument: CSVDokument
    let zelle: CSVDokument.Zelle

    var body: some View {
        if dokument.bearbeitet == zelle {
            CSVZellenFeld(dokument: dokument, zelle: zelle)
        } else {
            let wert = dokument.tabelle.wert(zelle.zeile, zelle.spalte)
            Text(wert.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: ""))
                .lineLimit(1)
                .truncationMode(.tail)
                .monospacedDigit()
                .frame(maxWidth: .infinity, alignment: CSVTabelle.istZahl(wert, trenner: dokument.tabelle.trennzeichen) ? .trailing : .leading)
                .contentShape(Rectangle())
                .simultaneousGesture(TapGesture(count: 2).onEnded {
                    dokument.auswahl = [zelle.zeile]
                    dokument.bearbeitet = zelle
                })
                .help(wert)
        }
    }
}

struct CSVZellenFeld: View {
    let dokument: CSVDokument
    let zelle: CSVDokument.Zelle
    @State private var text = ""
    @State private var fertig = false
    @FocusState private var fokus: Bool

    var body: some View {
        TextField("Wert", text: $text)
            .textFieldStyle(.roundedBorder)
            .labelsHidden()
            .focused($fokus)
            .onAppear {
                text = dokument.tabelle.wert(zelle.zeile, zelle.spalte)
                dokument.entwurf = text
                fokus = true
            }
            .onChange(of: text) { _, neu in if dokument.bearbeitet == zelle { dokument.entwurf = neu } }
            .onSubmit { uebernehmen(weiter: nil) }
            .onKeyPress(.tab) {
                uebernehmen(weiter: zelle.spalte + 1 < dokument.spalten.count ? .init(zeile: zelle.zeile, spalte: zelle.spalte + 1) : nil)
                return .handled
            }
            .onExitCommand {
                fertig = true
                dokument.bearbeitet = nil
            }
            .onChange(of: fokus) { _, neu in if !neu { uebernehmen(weiter: nil) } }
            .accessibilityLabel("Wert in \(dokument.tabelle.spaltenname(zelle.spalte))")
    }

    private func uebernehmen(weiter: CSVDokument.Zelle?) {
        guard !fertig, dokument.bearbeitet == zelle else { return }
        fertig = true
        dokument.entwurf = text
        dokument.feldUebernehmen(undo: Hauptfenster.undo, weiter: weiter)
    }
}
