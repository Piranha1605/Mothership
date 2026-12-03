import AppKit
import SwiftUI
import TagwerkKit

/// S-102: die Spalten-Ansicht wie im Finder. Jede Spalte ist ein Ordner, von der ersten Spalte bis zum offenen Ordner;
/// ein gewählter Ordner zeigt rechts daneben seinen Inhalt, eine gewählte Datei ihre Vorschau. → geht in den gewählten
/// Ordner, ← zurück in die Spalte davor. Der offene Ordner ist immer die Spalte mit der Auswahl, darum wirken alle
/// Befehle (Umbenennen, Kopieren, Info …) wie in Liste und Symbolen.
extension DateienModell {
    /// Die Ordner der Spalten, von der ersten bis zum offenen.
    var spaltenOrdner: [URL] {
        var liste = [ordner]
        var teil = ordner
        while Dateimanager.echterPfad(teil) != Dateimanager.echterPfad(spaltenWurzel), teil.path != "/" {
            teil = teil.deletingLastPathComponent()
            liste.insert(teil, at: 0)
        }
        return liste
    }

    /// Die Datei, deren Vorschau rechts steht (genau eine Datei gewählt).
    var spaltenVorschau: Dateimanager.Eintrag? {
        let gewaehlt = gewaehlteEintraege
        guard gewaehlt.count == 1, let eintrag = gewaehlt.first, !eintrag.istOrdner else { return nil }
        return eintrag
    }

    /// →: in den gewählten Ordner, dort ist das erste Objekt gewählt. Ein leerer Ordner bleibt zu (wie im Finder).
    func spalteRechts() async {
        guard gewaehlteEintraege.count == 1, let eintrag = gewaehlteEintraege.first, eintrag.istOrdner else { return }
        let ziel = eintrag.url
        let anzahl = await Task.detached { (try? Dateimanager.lesen(ziel))?.count ?? 0 }.value
        guard anzahl > 0 else { return }
        await oeffnen(ziel)
        if let erstes = eintraege.first { auswahl = [erstes.url] }
    }

    /// ←: zurück in die Spalte davor; der Ordner, aus dem man kommt, ist dort gewählt.
    func spalteLinks() async {
        await hoch()
    }

    /// Klick in eine Spalte: in der offenen Spalte wählt er, in einer anderen öffnet er deren Ordner und wählt dort.
    func spalteWaehlen(_ url: URL, in spalte: URL) async {
        if Dateimanager.echterPfad(spalte) == Dateimanager.echterPfad(ordner) {
            auswahl = [url]
        } else {
            await oeffnen(spalte, auswaehlen: url)
        }
    }
}

/// Die Spalten nebeneinander; die letzte bleibt beim Wählen im Blick.
struct DateienSpalten: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let dateien = model.dateien
        let spalten = dateien.spaltenOrdner
        let gewaehlt = dateien.gewaehlteEintraege
        ScrollViewReader { leser in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(spalten.enumerated()), id: \.element) { nummer, ordner in
                        let offen = nummer == spalten.count - 1
                        DateienSpalte(ordner: ordner, offen: offen, gewaehlt: offen ? nil : spalten[nummer + 1])
                        Divider()
                    }
                    if gewaehlt.count == 1, let eintrag = gewaehlt.first {
                        if eintrag.istOrdner {
                            DateienSpalte(ordner: eintrag.url, offen: false, gewaehlt: nil)
                                .id(eintrag.url)
                            Divider()
                        } else {
                            DateienSpaltenVorschau(eintrag: eintrag)
                        }
                    }
                    Color.clear.frame(width: 1).id("ende")
                }
            }
            .scrollIndicators(.automatic)
            .onChange(of: dateien.ordner) { leser.scrollTo("ende", anchor: .trailing) }
            .onChange(of: dateien.auswahl) { leser.scrollTo("ende", anchor: .trailing) }
            .onAppear { leser.scrollTo("ende", anchor: .trailing) }
        }
        .dropDestination(for: URL.self) { urls, _ in
            dateien.abgelegt(urls, auf: dateien.ordner, wahltaste: NSEvent.modifierFlags.contains(.option), undo: Hauptfenster.undo)
        }
        .accessibilityLabel("Dateien in „\(dateien.anzeigename(dateien.ordner))“")
    }
}

/// Eine Spalte: der offene Ordner mit der Auswahl (und allen Tasten der Liste) oder ein Ordner davor oder danach,
/// dessen Inhalt sie selbst im Hintergrund liest.
struct DateienSpalte: View {
    @Environment(AppModel.self) private var model
    let ordner: URL
    /// Die Spalte des offenen Ordners: hier liegt die Auswahl.
    let offen: Bool
    /// In einer Spalte davor: der Ordner, der in der nächsten Spalte offen ist.
    let gewaehlt: URL?
    @State private var gelesen: [Dateimanager.Eintrag] = []
    @FocusState private var fokus: Bool

    static let breite: CGFloat = 220

    var body: some View {
        @Bindable var dateien = model.dateien
        Group {
            if offen {
                List(selection: $dateien.auswahl) {
                    ForEach(dateien.eintraege) { eintrag in zeile(eintrag) }
                }
                .contextMenu(forSelectionType: URL.self) { urls in
                    DateienKontextmenue(ziele: urls)
                } primaryAction: { urls in
                    dateien.auswahl = urls
                    Task { await dateien.oeffnenGewaehlte() }
                }
                .focused($fokus)
                .onAppear { fokus = true }
                .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { druck in
                    guard druck.modifiers.isEmpty, dateien.umbenennen == nil else { return .ignored }
                    Task { druck.key == .rightArrow ? await dateien.spalteRechts() : await dateien.spalteLinks() }
                    return .handled
                }
                .dateienTasten()
                .dateienZwischenablage()
            } else {
                let markiert = gewaehlt.flatMap { ziel in
                    gelesen.first { Dateimanager.echterPfad($0.url) == Dateimanager.echterPfad(ziel) }?.url
                }
                List(selection: Binding<URL?>(get: { markiert }, set: { neu in
                    if let neu { Task { await dateien.spalteWaehlen(neu, in: ordner) } }
                })) {
                    ForEach(gelesen) { eintrag in zeile(eintrag) }
                }
                .task(id: ordner) {
                    let ziel = ordner
                    let liste = await Task.detached { (try? Dateimanager.lesen(ziel)) ?? [] }.value
                    gelesen = dateien.sortiert(liste)
                }
            }
        }
        .listStyle(.inset)
        .frame(width: Self.breite)
        .accessibilityLabel(dateien.anzeigename(ordner))
    }

    private func zeile(_ eintrag: Dateimanager.Eintrag) -> some View {
        let dateien = model.dateien
        return HStack(spacing: Space.sm) {
            DateiSymbol(url: eintrag.url, groesse: 16)
            if offen, dateien.umbenennen == eintrag.url {
                DateiNamensfeld(eintrag: eintrag)
            } else {
                Text(eintrag.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
            if eintrag.istOrdner {
                Image(systemName: "chevron.right")
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .help(eintrag.name)
        .tag(eintrag.url)
        .listRowSeparator(.hidden)
        // S-100: ziehen (auch zum Finder); ein Ordner nimmt Gezogenes auf.
        .onDrag { NSItemProvider(object: eintrag.url as NSURL) }
        .dropDestination(for: URL.self) { urls, _ in
            guard eintrag.istOrdner else { return false }
            return dateien.abgelegt(urls, auf: eintrag.url.resolvingSymlinksInPath(),
                                    wahltaste: NSEvent.modifierFlags.contains(.option), undo: Hauptfenster.undo)
        }
    }
}

/// Rechts neben den Spalten: die gewählte Datei groß, mit Name, Art und Größe (wie die Vorschau-Spalte im Finder).
struct DateienSpaltenVorschau: View {
    let eintrag: Dateimanager.Eintrag

    var body: some View {
        VStack(spacing: Space.sm) {
            DateiVorschau(eintrag: eintrag, kante: 160)
            Text(eintrag.name)
                .font(.headline)
                .multilineTextAlignment(.center)
                .lineLimit(3)
            Text(eintrag.art)
                .foregroundStyle(.secondary)
            if let groesse = eintrag.groesse {
                Text(DateienGroesse.text(groesse))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(Space.lg)
        .frame(width: DateienSpalte.breite + Space.section * 2)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
