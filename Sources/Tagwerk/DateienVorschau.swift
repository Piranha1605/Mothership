import AppKit
import QuickLookThumbnailing
import SwiftUI
import TagwerkKit

/// S-096: Vorschaubilder für die Symbole-Ansicht. Quick Look macht sie im Hintergrund (höchstens vier zugleich); sie
/// liegen in einem Speicher mit Obergrenze, damit ein Ordner mit Tausenden Bildern Mothership nicht aufbläht.
@MainActor
final class Vorschaubilder {
    static let shared = Vorschaubilder()

    /// Höchstens so viele Byte Vorschaubilder im Speicher (Breite × Höhe × 4).
    static let grenze = 64 * 1024 * 1024
    static let zugleich = 4

    private(set) var speicher = Grenzspeicher<String, NSImage>(grenze: grenze)
    /// Dateien, für die Quick Look kein Bild hat (es bleibt beim Symbol); nicht jedes Mal neu fragen.
    private var ohneBild = Set<String>()
    private var laufend = 0
    private var warteschlange: [CheckedContinuation<Void, Never>] = []
    /// Für den Selbsttest: wie viele Bilder Quick Look gemacht hat.
    private(set) var erzeugt = 0

    private func schluessel(_ url: URL, _ kante: Int) -> String {
        let geaendert = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
        return "\(url.path(percentEncoded: false))|\(kante)|\(geaendert)"
    }

    /// Schon gemachtes Bild, ohne zu warten.
    func vorhanden(_ url: URL, kante: Int) -> NSImage? {
        speicher.holen(schluessel(url, kante))
    }

    /// Das Vorschaubild einer Datei in etwa `kante` Punkt (für den Bildschirm in voller Schärfe); nil, wenn Quick Look
    /// keins hat (dann zeigt die Ansicht das Symbol) oder die Ansicht nicht mehr da ist.
    func bild(_ url: URL, kante: Int, skala: CGFloat) async -> NSImage? {
        let key = schluessel(url, kante)
        if let fertig = speicher.holen(key) { return fertig }
        if ohneBild.contains(key) { return nil }
        await platzNehmen()
        defer { platzFreigeben() }
        guard !Task.isCancelled else { return nil }
        if let fertig = speicher.holen(key) { return fertig }
        let anfrage = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: kante, height: kante), scale: skala,
                                                   representationTypes: .thumbnail)
        guard let darstellung = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: anfrage) else {
            ohneBild.insert(key)
            return nil
        }
        let bild = darstellung.nsImage
        let pixel = darstellung.cgImage
        speicher.ablegen(bild, unter: key, kosten: pixel.width * pixel.height * 4)
        erzeugt += 1
        return bild
    }

    private func platzNehmen() async {
        if laufend < Self.zugleich {
            laufend += 1
            return
        }
        await withCheckedContinuation { warteschlange.append($0) }
    }

    private func platzFreigeben() {
        if warteschlange.isEmpty {
            laufend -= 1
        } else {
            warteschlange.removeFirst().resume()
        }
    }

    /// Für den Selbsttest: von vorn.
    func leeren() {
        speicher.leeren()
        ohneBild.removeAll()
        erzeugt = 0
    }
}

/// Das Vorschaubild einer Datei, bis es da ist ihr Symbol aus dem Finder. Ordner zeigen immer ihr Symbol.
struct DateiVorschau: View {
    let eintrag: Dateimanager.Eintrag
    let kante: CGFloat
    @Environment(\.displayScale) private var skala
    @State private var bild: NSImage?

    var body: some View {
        Group {
            if let bild {
                Image(nsImage: bild)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .shadow(color: .black.opacity(0.15), radius: 1, y: 1)
            } else {
                DateiSymbol(url: eintrag.url, groesse: kante)
            }
        }
        .frame(width: kante, height: kante)
        .task(id: "\(eintrag.url.path)|\(Int(kante))") {
            guard !eintrag.istOrdner else { return bild = nil }
            let k = Int(kante)
            bild = Vorschaubilder.shared.vorhanden(eintrag.url, kante: k)
            guard bild == nil else { return }
            let neu = await Vorschaubilder.shared.bild(eintrag.url, kante: k, skala: skala)
            if !Task.isCancelled { bild = neu }
        }
        .accessibilityHidden(true)
    }
}

/// S-096: die Symbole-Ansicht. Klick wählt (⌘-Klick dazu oder weg, ⇧-Klick bis hierher), Doppelklick öffnet.
struct DateienSymbole: View {
    @Environment(AppModel.self) private var model
    /// Von hier aus wählt ⇧-Klick bis zum geklickten Objekt.
    @State private var anker: URL?
    /// Zählt die Klicks; ein Klick auf den Namen startet das Umbenennen nur, wenn danach keiner mehr kam.
    @State private var klicks = 0
    /// Wie viele Symbole nebeneinander passen (für ↑ und ↓).
    @State private var spalten = 1

    var body: some View {
        let dateien = model.dateien
        let kante = dateien.symbolGroesse
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: kante + Space.section * 2), spacing: Space.sm)], spacing: Space.lg) {
                ForEach(dateien.eintraege) { eintrag in
                    DateiKachel(eintrag: eintrag, kante: kante, gewaehlt: dateien.auswahl.contains(eintrag.url),
                                umbenennen: dateien.umbenennen == eintrag.url, aufNamen: { nameKlick(eintrag) })
                        .contentShape(Rectangle())
                        // Ein Klick wählt sofort; der zweite Klick eines Doppelklicks öffnet (kein Warten auf den Doppelklick).
                        .onTapGesture { klick(eintrag) }
                        .contextMenu {
                            DateienKontextmenue(ziele: dateien.auswahl.contains(eintrag.url) ? dateien.auswahl : [eintrag.url])
                        }
                        // S-100: ziehen (auch zum Finder); ein Ordner nimmt Gezogenes auf.
                        .draggable(eintrag.url)
                        .dropDestination(for: URL.self) { urls, _ in
                            guard eintrag.istOrdner else { return false }
                            return dateien.abgelegt(urls, auf: eintrag.url.resolvingSymlinksInPath(),
                                                    wahltaste: NSEvent.modifierFlags.contains(.option), undo: Hauptfenster.undo)
                        }
                }
            }
            .padding(Space.lg)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { breite in
            let zelle = kante + Space.section * 2 + Space.sm
            spalten = max(1, Int((breite - Space.lg * 2 + Space.sm) / zelle))
        }
        // Tastatur wie im Finder: Pfeile wählen, Leertaste, Return, ⌘↓, ⌘⌫.
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], phases: [.down, .repeat]) { druck in
            guard druck.modifiers.isEmpty || druck.modifiers == .shift, dateien.umbenennen == nil else { return .ignored }
            let schritt = switch druck.key {
            case .leftArrow: -1
            case .rightArrow: 1
            case .upArrow: -spalten
            default: spalten
            }
            weiter(um: schritt)
            return .handled
        }
        .dateienTasten()
        .dateienZwischenablage()
        // Ins Leere gezogen: in den offenen Ordner.
        .dropDestination(for: URL.self) { urls, _ in
            dateien.abgelegt(urls, auf: dateien.ordner, wahltaste: NSEvent.modifierFlags.contains(.option), undo: Hauptfenster.undo)
        }
        // Ein Klick ins Leere hebt die Auswahl auf, wie im Finder.
        .background {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { dateien.auswahl = [] }
        }
        .accessibilityLabel("Dateien in „\(dateien.anzeigename(dateien.ordner))“")
    }

    /// Pfeiltasten: das nächste Objekt wählen (ohne Auswahl das erste).
    private func weiter(um schritt: Int) {
        let dateien = model.dateien
        let liste = dateien.eintraege.map(\.url)
        guard !liste.isEmpty else { return }
        let jetzt = liste.lastIndex { dateien.auswahl.contains($0) }
        let ziel = jetzt.map { min(max(0, $0 + schritt), liste.count - 1) } ?? 0
        dateien.auswahl = [liste[ziel]]
        anker = liste[ziel]
    }

    /// Klick auf den Namen eines schon allein gewählten Objekts: kurz danach umbenennen, wie im Finder (nicht bei Doppelklick).
    private func nameKlick(_ eintrag: Dateimanager.Eintrag) {
        let dateien = model.dateien
        let schonGewaehlt = dateien.auswahl == [eintrag.url]
        klick(eintrag)
        guard schonGewaehlt, NSEvent.modifierFlags.intersection([.command, .shift]).isEmpty,
              (NSApp.currentEvent?.clickCount ?? 1) == 1 else { return }
        let nummer = klicks
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            guard nummer == klicks, dateien.auswahl == [eintrag.url], dateien.umbenennen == nil else { return }
            dateien.umbenennen = eintrag.url
        }
    }

    private func klick(_ eintrag: Dateimanager.Eintrag) {
        klicks += 1
        let dateien = model.dateien
        let tasten = NSEvent.modifierFlags
        if tasten.contains(.command) {
            if dateien.auswahl.contains(eintrag.url) { dateien.auswahl.remove(eintrag.url) } else { dateien.auswahl.insert(eintrag.url) }
            anker = eintrag.url
        } else if tasten.contains(.shift) {
            bisHier(eintrag.url)
        } else {
            dateien.auswahl = [eintrag.url]
            anker = eintrag.url
            if (NSApp.currentEvent?.clickCount ?? 1) >= 2 { Task { await dateien.oeffnen(eintrag: eintrag) } }
        }
    }

    private func bisHier(_ url: URL) {
        let dateien = model.dateien
        let liste = dateien.eintraege.map(\.url)
        guard let von = anker.flatMap(liste.firstIndex(of:)), let bis = liste.firstIndex(of: url) else {
            dateien.auswahl = [url]
            anker = url
            return
        }
        dateien.auswahl = Set(liste[min(von, bis)...max(von, bis)])
    }
}

/// Ein Objekt in der Symbole-Ansicht: Vorschau, darunter der Name (zwei Zeilen), gewählt hinterlegt wie im Finder.
struct DateiKachel: View {
    let eintrag: Dateimanager.Eintrag
    let kante: CGFloat
    let gewaehlt: Bool
    var umbenennen = false
    var aufNamen: () -> Void = {}

    var body: some View {
        VStack(spacing: Space.xs) {
            DateiVorschau(eintrag: eintrag, kante: kante)
                .padding(Space.xs)
                .background(gewaehlt ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: Space.sm))
            if umbenennen {
                DateiNamensfeld(eintrag: eintrag, mittig: true)
                    .frame(width: kante + Space.section * 2)
            } else {
                Text(eintrag.name)
                    .font(.callout)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(gewaehlt ? Color(nsColor: .alternateSelectedControlTextColor) : .primary)
                    .padding(.horizontal, Space.xs)
                    .background(gewaehlt ? Color(nsColor: .selectedContentBackgroundColor) : .clear, in: RoundedRectangle(cornerRadius: 4))
                    .onTapGesture { aufNamen() }
            }
        }
        .frame(maxWidth: kante + Space.section * 2)
        .help(eintrag.name)
        .accessibilityElement(children: umbenennen ? .contain : .ignore)
        .accessibilityLabel(eintrag.name)
        .accessibilityAddTraits(gewaehlt ? [.isButton, .isSelected] : .isButton)
    }
}
