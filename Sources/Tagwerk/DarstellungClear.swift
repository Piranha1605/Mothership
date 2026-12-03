import AppKit
import SwiftUI

/// Feintuning 19: die Farben „Clear“ aus neXt, als weitere Wahl neben den Systemfarben (Wunsch der Person: „einfach
/// unser schönster“). Hell Eis, dunkel Schiefer, Akzent Petrol, dahinter ein Verlauf aus vier Lichtern. Werte aus
/// neXt (`App/Darstellung.swift`, dort aus clear.css 1.7.0). Unabhängig vom Stil: bei „Flach“ und „Transparenz
/// reduzieren“ deckend, ohne Lichter.
nonisolated enum Farben: String, CaseIterable, Identifiable {
    case standard, clear
    var id: String { rawValue }
    var titel: String { self == .standard ? String(localized: "farben.standard", defaultValue: "Systemfarben") : "Clear" }
}

nonisolated extension EnvironmentValues {
    @Entry var farben: Farben = .standard
}

/// Farbe nach Rolle, aufgelöst je Farben, Hell oder Dunkel und „Kontrast erhöhen“.
nonisolated struct ClearFarbe: ShapeStyle, Hashable {
    enum Rolle: Hashable {
        case text, text2, text3, trennlinie, grund, flaeche, glas, leuchten1, leuchten2, leuchten3, leuchten4, akzent, akzentText
    }
    let rolle: Rolle

    func resolve(in env: EnvironmentValues) -> Color.Resolved {
        Self.farbe(rolle, dunkel: env.colorScheme == .dark, mehrKontrast: env.colorSchemeContrast == .increased).resolve(in: env)
    }

    static func farbe(_ rolle: Rolle, dunkel: Bool, mehrKontrast: Bool = false) -> Color {
        switch rolle {
        case .text2 where mehrKontrast: return Color(hex: dunkel ? 0xC9D2DC : 0x3A4452)
        case .trennlinie where mehrKontrast: return Color(hex: dunkel ? 0xFFFFFF4D : 0x5B6A7E80, alpha: true)
        default: return (dunkel ? schiefer : eis)[rolle] ?? .clear
        }
    }

    /// Petrol, in Hell und Dunkel gleich (clear.css `--accent`). Feste Farbe: AppKit übernimmt den Akzent ohne die
    /// Umgebung von SwiftUI.
    static let petrol = Color(hex: 0x0B5F80)

    /// Hell: Eis.
    private static let eis: [Rolle: Color] = [
        .text: Color(hex: 0x18202B), .text2: Color(hex: 0x536072), .text3: Color(hex: 0x536072).opacity(0.7),
        .trennlinie: Color(hex: 0x7F90A640, alpha: true),
        .grund: Color(hex: 0xE9EFF4), .flaeche: Color(hex: 0xF7F9FB), .glas: Color(hex: 0xFFFFFF1A, alpha: true),
        .leuchten1: Color(hex: 0x89C4F0), .leuchten2: Color(hex: 0xBCBFD7), .leuchten3: Color(hex: 0xB3EAE0), .leuchten4: Color(hex: 0xDED8E8),
        .akzent: petrol, .akzentText: petrol,
    ]
    /// Dunkel: Schiefer.
    private static let schiefer: [Rolle: Color] = [
        .text: Color(hex: 0xE9EEF4), .text2: Color(hex: 0xA3AEBB), .text3: Color(hex: 0xA3AEBB).opacity(0.7),
        .trennlinie: Color(hex: 0xFFFFFF26, alpha: true),
        .grund: Color(hex: 0x0F1318), .flaeche: Color(hex: 0x1A2027), .glas: Color(hex: 0x222A3499, alpha: true),
        .leuchten1: Color(hex: 0x2C3E52), .leuchten2: Color(hex: 0x3A3346), .leuchten3: Color(hex: 0x23393D), .leuchten4: Color(hex: 0x3D2D30),
        .akzent: petrol, .akzentText: Color(hex: 0x1193C6),
    ]
}

nonisolated extension Color {
    /// `0xRRGGBB` oder mit `alpha: true` `0xRRGGBBAA`, Schreibweise wie in clear.css.
    init(hex: UInt64, alpha: Bool = false) {
        let v = alpha ? hex : (hex << 8) | 0xFF
        self.init(.sRGB, red: Double((v >> 24) & 0xFF) / 255, green: Double((v >> 16) & 0xFF) / 255,
                  blue: Double((v >> 8) & 0xFF) / 255, opacity: Double(v & 0xFF) / 255)
    }

    static func clear(_ rolle: ClearFarbe.Rolle) -> Color { Color(ClearFarbe(rolle: rolle)) }
}

/// Der Grund hinter dem Fenster bei Clear: Eis oder Schiefer, mit Glas dazu der Verlauf aus vier Lichtern.
struct ClearGrund: View {
    let lichter: Bool

    var body: some View {
        ZStack {
            Color.clear(.grund)
            if lichter {
                // radial-gradient(60% 55% at 12% 8%) … aus clear.css; Radien als Anteil der Fenstergröße.
                leuchten(.leuchten1, x: 0.12, y: 0.08, r: 0.84)
                leuchten(.leuchten2, x: 0.88, y: 0.15, r: 0.70)
                leuchten(.leuchten3, x: 0.80, y: 0.92, r: 0.86)
                leuchten(.leuchten4, x: 0.15, y: 0.88, r: 0.67)
            }
        }
        .accessibilityHidden(true)
    }

    private func leuchten(_ rolle: ClearFarbe.Rolle, x: Double, y: Double, r: Double) -> some View {
        let farbe = Color.clear(rolle)
        return EllipticalGradient(colors: [farbe, farbe.opacity(0)], center: UnitPoint(x: x, y: y),
                                  startRadiusFraction: 0, endRadiusFraction: r)
    }
}

/// Die Farben eines Fensters: bei Clear Akzent, Textfarben und Grund; bei den Systemfarben bleibt alles, wie es war.
struct FensterFarben: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceTransparency) private var weniger

    func body(content: Content) -> some View {
        let farben = model.darstellung.farben
        let clear = farben == .clear
        let lichter = clear && !DarstellungsModell.deckend(model.darstellung.stil, wenigerTransparenz: weniger)
        content
            .foregroundStyle(clear ? AnyShapeStyle(Color.clear(.text)) : AnyShapeStyle(.primary),
                             clear ? AnyShapeStyle(Color.clear(.text2)) : AnyShapeStyle(.secondary),
                             clear ? AnyShapeStyle(Color.clear(.text3)) : AnyShapeStyle(.tertiary))
            .tint(clear ? ClearFarbe.petrol : nil)
            .containerBackground(for: .window) {
                if clear { ClearGrund(lichter: lichter) } else { Color(nsColor: .windowBackgroundColor) }
            }
            .environment(\.farben, farben)
    }
}

/// Inhalte mit eigenem Rollgrund (Formulare, Listen im Arbeitsfenster): bei Clear scheint der Grund durch.
struct ClearRollgrund: ViewModifier {
    @Environment(\.farben) private var farben

    func body(content: Content) -> some View {
        content.scrollContentBackground(farben == .clear ? .hidden : .automatic)
    }
}

extension View {
    func fensterFarben() -> some View { modifier(FensterFarben()) }
    func clearRollgrund() -> some View { modifier(ClearRollgrund()) }
}

/// Ein kleines gezeichnetes Fenster in den Farben Clear, hell oder dunkel, für die Wahl in den Einstellungen.
struct ClearFensterbild: View {
    let dunkel: Bool

    var body: some View {
        let flaeche = ClearFarbe.farbe(.flaeche, dunkel: dunkel)
        ZStack {
            ClearFarbe.farbe(.grund, dunkel: dunkel)
            EllipticalGradient(colors: [ClearFarbe.farbe(.leuchten1, dunkel: dunkel), .clear], center: UnitPoint(x: 0.12, y: 0.08),
                               endRadiusFraction: 0.9)
            EllipticalGradient(colors: [ClearFarbe.farbe(.leuchten3, dunkel: dunkel), .clear], center: UnitPoint(x: 0.8, y: 0.92),
                               endRadiusFraction: 0.9)
            HStack(spacing: Space.xs) {
                RoundedRectangle(cornerRadius: Space.xs).fill(flaeche.opacity(0.35)).frame(width: 24)
                VStack(spacing: Space.xs) {
                    RoundedRectangle(cornerRadius: Space.xs).fill(ClearFarbe.petrol).frame(height: 16)
                    RoundedRectangle(cornerRadius: Space.xs).fill(flaeche.opacity(0.7))
                }
            }
            .padding(Space.xs)
        }
        .accessibilityHidden(true)
    }
}
