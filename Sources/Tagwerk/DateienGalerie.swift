import AppKit
import SwiftUI
import TagwerkKit

/// S-103: die Galerie wie im Finder: oben das gewählte Objekt groß, unten die Reihe der Miniaturen. ← und → blättern;
/// Info zeigt bei Bildern Maße, Kamera und Aufnahmedatum.
extension DateienModell {
    /// ← und →: das Objekt davor oder danach wählen. Ohne Auswahl ist das erste groß zu sehen, von dort geht es weiter.
    func galerieWeiter(um schritt: Int) {
        let liste = eintraege.map(\.url)
        guard !liste.isEmpty else { return }
        let jetzt = liste.lastIndex { auswahl.contains($0) } ?? 0
        let ziel = min(max(0, jetzt + schritt), liste.count - 1)
        auswahl = [liste[ziel]]
    }

    /// Was groß zu sehen ist: das gewählte Objekt, ohne Auswahl das erste.
    var galerieObjekt: Dateimanager.Eintrag? {
        gewaehlteEintraege.last ?? eintraege.first
    }
}

struct DateienGalerie: View {
    @Environment(AppModel.self) private var model
    static let miniatur: CGFloat = 56

    var body: some View {
        let dateien = model.dateien
        VStack(spacing: 0) {
            // Oben groß: die Kante in Stufen, damit beim Ziehen am Fenster nicht jedes Pixel ein neues Bild holt.
            GeometryReader { flaeche in
                let kante = max(64, ((min(flaeche.size.width, flaeche.size.height) - Space.section * 2) / 64).rounded(.down) * 64)
                if let eintrag = dateien.galerieObjekt {
                    VStack(spacing: Space.sm) {
                        DateiVorschau(eintrag: eintrag, kante: kante)
                        Text(eintrag.name)
                            .font(.headline)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contextMenu { DateienKontextmenue(ziele: [eintrag.url]) }
                    .onTapGesture(count: 2) { Task { await dateien.oeffnen(eintrag: eintrag) } }
                }
            }
            Divider()
            streifen
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { druck in
            guard druck.modifiers.isEmpty, dateien.umbenennen == nil else { return .ignored }
            dateien.galerieWeiter(um: druck.key == .leftArrow ? -1 : 1)
            return .handled
        }
        .dateienTasten()
        .dateienZwischenablage()
        .dropDestination(for: URL.self) { urls, _ in
            dateien.abgelegt(urls, auf: dateien.ordner, wahltaste: NSEvent.modifierFlags.contains(.option), undo: Hauptfenster.undo)
        }
        // Ohne Auswahl ist das erste gewählt, damit Info und die Tasten wissen, worum es geht.
        .task(id: dateien.ordner) {
            if dateien.auswahl.isEmpty, let erstes = dateien.eintraege.first { dateien.auswahl = [erstes.url] }
        }
        .accessibilityLabel("Dateien in „\(dateien.anzeigename(dateien.ordner))“")
    }

    /// Die Reihe der Miniaturen; das gewählte Objekt bleibt im Blick.
    private var streifen: some View {
        let dateien = model.dateien
        return ScrollViewReader { leser in
            ScrollView(.horizontal) {
                LazyHStack(spacing: Space.xs) {
                    ForEach(dateien.eintraege) { eintrag in
                        let gewaehlt = dateien.auswahl.contains(eintrag.url)
                        DateiVorschau(eintrag: eintrag, kante: Self.miniatur)
                            .padding(Space.xs)
                            .background(gewaehlt ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: Space.sm))
                            .overlay {
                                if gewaehlt {
                                    RoundedRectangle(cornerRadius: Space.sm).strokeBorder(.tint, lineWidth: 2)
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { dateien.auswahl = [eintrag.url] }
                            .draggable(eintrag.url)
                            .help(eintrag.name)
                            .accessibilityLabel(eintrag.name)
                            .accessibilityAddTraits(gewaehlt ? [.isButton, .isSelected] : .isButton)
                            .id(eintrag.url)
                    }
                }
                .padding(.horizontal, Space.lg)
                .padding(.vertical, Space.sm)
            }
            .frame(height: Self.miniatur + Space.xs * 2 + Space.sm * 2)
            .onChange(of: dateien.auswahl) {
                if let url = dateien.gewaehlteEintraege.last?.url { withAnimation { leser.scrollTo(url, anchor: .center) } }
            }
        }
    }
}
