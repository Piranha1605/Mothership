import AppKit
import SwiftUI

/// Feintuning 3, wie in neXt, aber Apple-treu (Entscheidung der Person): Glas bleibt bei Werkzeugleiste und schwebenden
/// Knöpfen. „Standard“ lässt die Seitenleiste durchscheinen, wie macOS sie zeichnet; „Flach“ macht sie deckend.
enum Stil: String, CaseIterable, Identifiable {
    case standard, flach
    var id: String { rawValue }
    var titel: String { self == .standard ? String(localized: "Standard") : String(localized: "Flach") }
}

/// Hell, Dunkel oder wie das System; gilt für alle Fenster von Mothership.
enum Erscheinung: String, CaseIterable, Identifiable {
    case system, hell, dunkel
    var id: String { rawValue }
    var titel: String {
        switch self {
        case .system: String(localized: "Wie System")
        case .hell: String(localized: "Hell")
        case .dunkel: String(localized: "Dunkel")
        }
    }

    var appearance: NSAppearance? {
        switch self {
        case .system: nil
        case .hell: NSAppearance(named: .aqua)
        case .dunkel: NSAppearance(named: .darkAqua)
        }
    }
}

@MainActor
@Observable
final class DarstellungsModell {
    var stil: Stil {
        didSet { Preferences.save(stil.rawValue, for: .stil) }
    }

    var erscheinung: Erscheinung {
        didSet {
            Preferences.save(erscheinung.rawValue, for: .erscheinung)
            anwenden()
        }
    }

    init() {
        stil = Preferences.string(.stil).flatMap(Stil.init) ?? .standard
        erscheinung = Preferences.string(.erscheinung).flatMap(Erscheinung.init) ?? .system
        // „Wie System“ lässt alles, wie es ist (auch die Bildermodi, die selbst hell und dunkel setzen).
        if erscheinung != .system { anwenden() }
    }

    func anwenden() {
        NSApplication.shared.appearance = erscheinung.appearance
    }

    /// Deckend statt durchscheinend: bei „Flach“ und wenn in macOS „Transparenz reduzieren“ an ist.
    static func deckend(_ stil: Stil, wenigerTransparenz: Bool) -> Bool {
        stil == .flach || wenigerTransparenz
    }
}

/// Hintergrund der Seitenleiste: bei „Flach“ deckend.
struct Spaltengrund: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceTransparency) private var weniger

    func body(content: Content) -> some View {
        if DarstellungsModell.deckend(model.darstellung.stil, wenigerTransparenz: weniger) {
            content
                .scrollContentBackground(.hidden)
                .background(Color(nsColor: .windowBackgroundColor))
        } else {
            content
        }
    }
}

extension View {
    func spaltengrund() -> some View { modifier(Spaltengrund()) }
}

/// Der Tab „Darstellung“ in den Einstellungen: Bilder zum Anklicken, wie in neXt.
struct DarstellungEinstellungen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceTransparency) private var weniger

    var body: some View {
        @Bindable var darstellung = model.darstellung
        Section {
            HStack(spacing: Space.section) {
                Spacer()
                ForEach(Stil.allCases) { stil in
                    Auswahlbild(titel: stil.titel, gewaehlt: darstellung.stil == stil) {
                        darstellung.stil = stil
                    } bild: {
                        Fensterbild(flach: stil == .flach, dunkel: false)
                    }
                }
                Spacer()
            }
            .padding(.vertical, Space.sm)
        } header: {
            Text("Stil")
        } footer: {
            Text(weniger
                 ? String(localized: "In macOS ist „Transparenz reduzieren“ eingeschaltet (Bedienungshilfen). Mothership zeigt darum flach.")
                 : String(localized: "„Flach“ macht die Seitenleiste deckend. Werkzeugleiste und schwebende Knöpfe bleiben aus Glas, wie macOS sie zeichnet."))
        }
        Section {
            HStack(spacing: Space.section) {
                Spacer()
                ForEach(Erscheinung.allCases) { erscheinung in
                    Auswahlbild(titel: erscheinung.titel, gewaehlt: darstellung.erscheinung == erscheinung) {
                        darstellung.erscheinung = erscheinung
                    } bild: {
                        let flach = darstellung.stil == .flach
                        switch erscheinung {
                        case .hell: Fensterbild(flach: flach, dunkel: false)
                        case .dunkel: Fensterbild(flach: flach, dunkel: true)
                        case .system:
                            // Ein Fenster, links hell, rechts dunkel.
                            ZStack {
                                Fensterbild(flach: flach, dunkel: false)
                                Fensterbild(flach: flach, dunkel: true)
                                    .mask(alignment: .trailing) { Rectangle().frame(width: 52) }
                            }
                        }
                    }
                }
                Spacer()
            }
            .padding(.vertical, Space.sm)
        } header: {
            Text("Erscheinungsbild")
        } footer: {
            Text("„Wie System“ folgt der Einstellung in macOS, auch dem automatischen Wechsel am Abend.")
        }
    }
}

/// Ein Bild zum Anklicken mit Titel und Haken darunter.
struct Auswahlbild<Bild: View>: View {
    let titel: String
    let gewaehlt: Bool
    let aktion: () -> Void
    @ViewBuilder let bild: () -> Bild

    var body: some View {
        Button(action: aktion) {
            VStack(spacing: Space.sm) {
                bild()
                    .frame(width: 104, height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: Space.sm, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Space.sm, style: .continuous)
                        .strokeBorder(gewaehlt ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: gewaehlt ? 3 : 1))
                Text(titel).font(.callout)
                Image(systemName: gewaehlt ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(gewaehlt ? Color.accentColor : Color.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(titel)
        .accessibilityAddTraits(gewaehlt ? [.isButton, .isSelected] : .isButton)
        .help(titel)
    }
}

/// Ein kleines gezeichnetes Fenster: hell oder dunkel, durchscheinende oder deckende Seitenleiste. Feste Farben, weil
/// das Bild hell und dunkel zeigen soll, egal wie Mothership gerade aussieht.
struct Fensterbild: View {
    let flach: Bool
    let dunkel: Bool

    var body: some View {
        let grund = dunkel ? Color(white: 0.12) : Color(white: 0.94)
        let flaeche = dunkel ? Color(white: 0.22) : Color.white
        ZStack {
            // Der Schreibtisch hinter dem Fenster: scheint bei „Standard“ durch die Seitenleiste.
            LinearGradient(colors: [.blue.opacity(0.7), .purple.opacity(0.6), .orange.opacity(0.6)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(spacing: Space.xs) {
                RoundedRectangle(cornerRadius: Space.xs)
                    .fill(flach ? AnyShapeStyle(grund) : AnyShapeStyle(flaeche.opacity(0.45)))
                    .frame(width: 24)
                VStack(spacing: Space.xs) {
                    RoundedRectangle(cornerRadius: Space.xs).fill(flaeche).frame(height: 16)
                    RoundedRectangle(cornerRadius: Space.xs).fill(flaeche)
                }
            }
            .padding(Space.xs)
            .background(flach ? grund : grund.opacity(0.35))
        }
        .accessibilityHidden(true)
    }
}

/// Darstellung > Erscheinungsbild und Stil in der Menüleiste. Bekommt das Modell direkt: im Menü gibt es kein Modell in
/// der Umgebung.
struct DarstellungMenue: View {
    @Bindable var darstellung: DarstellungsModell

    var body: some View {
        Picker("Erscheinungsbild", selection: $darstellung.erscheinung) {
            ForEach(Erscheinung.allCases) { Text($0.titel).tag($0) }
        }
        Picker("Stil", selection: $darstellung.stil) {
            ForEach(Stil.allCases) { Text($0.titel).tag($0) }
        }
    }
}
