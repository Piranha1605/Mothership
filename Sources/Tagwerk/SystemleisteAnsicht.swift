import AppKit
import Darwin
import SwiftUI
import TagwerkKit

/// Feintuning 14: die Systemleiste unten im Hauptfenster: Prozessor, Arbeitsspeicher, Festplatte, Netzwerk und die KI.
/// Misst alle drei Sekunden, solange das Fenster zu sehen ist. Neue Werte erscheinen nur, wenn der Zeiger sich bewegt
/// oder nicht über dem Fenster steht: steht er still, könnte gerade ein Tooltip kommen, und jedes Neuzeichnen nähme ihn
/// wieder weg (CLAUDE.md, Tooltips).
@MainActor
@Observable
final class SystemleisteModell {
    private(set) var werte: [Leistenwert] = Systemleiste.werte(nil, netz: nil)
    private(set) var ki = KIAnteil.zeile(.aus, speicherGesamt: 0)
    private(set) var kiTaetigkeit = Systemleiste.kiTaetigkeit(chatDenkt: false, agenten: 0, artikel: false)

    @ObservationIgnored var quelle: @Sendable () async -> (Systemwerte, ProzessorTakte?) = SystemMessung.lesen
    @ObservationIgnored var netzQuelle: @Sendable () -> Netzzaehler? = NetzMessung.zaehler
    @ObservationIgnored var kiQuelle: () async -> KIAnteil = { .aus }
    @ObservationIgnored var taetigkeitQuelle: () -> String = { Systemleiste.kiTaetigkeit(chatDenkt: false, agenten: 0, artikel: false) }

    @ObservationIgnored private var letzteTakte: ProzessorTakte?
    @ObservationIgnored private var letztesNetz: (Netzzaehler, Date)?
    /// Gemessen, aber noch nicht gezeigt (der Zeiger stand still).
    @ObservationIgnored private var wartend: (werte: [Leistenwert], ki: KIAnteil.Zeile, taetigkeit: String)?
    @ObservationIgnored private var zeiger: (ort: NSPoint, seit: Date) = (.zero, .distantPast)

    static let takt: Duration = .seconds(3)
    static let blick: Duration = .milliseconds(500)

    /// Eine Messung; das Ergebnis wartet, bis es gezeigt werden darf.
    func messen() async {
        var (neu, takte) = await quelle()
        if let takte {
            neu.prozessor = letzteTakte.flatMap { Systemanzeige.last(vorher: $0, nachher: takte) }
                .map(Prozessorwert.anteil) ?? .nochKeiner
            letzteTakte = takte
        }
        var rate: Netzrate?
        if let jetzt = netzQuelle() {
            if let (vorher, um) = letztesNetz {
                rate = Systemleiste.rate(vorher: vorher, nachher: jetzt, sekunden: Date().timeIntervalSince(um))
            }
            letztesNetz = (jetzt, Date())
        }
        let anteil = await kiQuelle()
        guard !Task.isCancelled else { return }
        wartend = (Systemleiste.werte(neu, netz: rate), KIAnteil.zeile(anteil, speicherGesamt: neu.speicher?.gesamt ?? 0),
                   taetigkeitQuelle())
        zeigenWennErlaubt()
    }

    /// Schreibt Wartendes nur, wenn es sich vom Gezeigten unterscheidet und kein Tooltip gestört würde.
    func zeigenWennErlaubt(zeigerStehtStill: Bool? = nil) {
        guard let w = wartend else { return }
        guard !(zeigerStehtStill ?? zeigerRuht()) else { return }
        wartend = nil
        if w.werte != werte { werte = w.werte }
        if w.ki != ki { ki = w.ki }
        if w.taetigkeit != kiTaetigkeit { kiTaetigkeit = w.taetigkeit }
    }

    /// Steht der Zeiger seit einer halben Sekunde still über dem aktiven Hauptfenster? Dann könnte ein Tooltip kommen.
    private func zeigerRuht() -> Bool {
        let ort = NSEvent.mouseLocation
        if ort != zeiger.ort { zeiger = (ort, Date()) }
        guard NSApp.isActive, let fenster = Hauptfenster.fenster, fenster.frame.contains(ort) else { return false }
        return Date().timeIntervalSince(zeiger.seit) > 0.4
    }

    /// Alle halbe Sekunde nach dem Zeiger sehen, alle drei Sekunden messen; nur solange das Fenster zu sehen ist.
    func laufen() async {
        var bisMessung = Duration.zero
        while !Task.isCancelled {
            let sichtbar = Hauptfenster.fenster?.occlusionState.contains(.visible) ?? true
            if sichtbar, bisMessung <= .zero {
                await messen()
                bisMessung = Self.takt
            } else {
                zeigenWennErlaubt()
            }
            try? await Task.sleep(for: Self.blick)
            bisMessung -= Self.blick
        }
    }
}

/// Liest die Zähler aller Netzwerke (WLAN, Ethernet, …) außer der Schleife.
enum NetzMessung {
    @Sendable nonisolated static func zaehler() -> Netzzaehler? {
        var liste: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&liste) == 0, let erster = liste else { return nil }
        defer { freeifaddrs(liste) }
        var runter: UInt64 = 0, hoch: UInt64 = 0
        var zeiger: UnsafeMutablePointer<ifaddrs>? = erster
        while let eintrag = zeiger {
            let ifa = eintrag.pointee
            if let adresse = ifa.ifa_addr, adresse.pointee.sa_family == UInt8(AF_LINK),
               (ifa.ifa_flags & UInt32(IFF_LOOPBACK)) == 0, (ifa.ifa_flags & UInt32(IFF_UP)) != 0,
               let daten = ifa.ifa_data?.assumingMemoryBound(to: if_data.self) {
                runter += UInt64(daten.pointee.ifi_ibytes)
                hoch += UInt64(daten.pointee.ifi_obytes)
            }
            zeiger = ifa.ifa_next
        }
        return Netzzaehler(empfangen: runter, gesendet: hoch)
    }
}

extension Leistenwert.Art {
    var symbol: String {
        switch self {
        case .prozessor: "cpu"
        case .speicher: "memorychip"
        case .platte: "internaldrive"
        case .netz: "network"
        case .ki: "sparkles"
        }
    }

    var name: String {
        switch self {
        case .prozessor: String(localized: "Prozessor")
        case .speicher: String(localized: "Arbeitsspeicher")
        case .platte: String(localized: "Festplatte")
        case .netz: String(localized: "Netzwerk")
        case .ki: String(localized: "KI")
        }
    }

    var farbe: Color {
        switch self {
        case .prozessor: .orange
        case .speicher: .green
        case .platte: .blue
        case .netz: .teal
        case .ki: .purple
        }
    }
}

/// Die Leiste selbst. Eine Zeile über die ganze Breite; wird es eng, fallen zuerst die Namen weg.
struct SystemleisteAnsicht: View {
    let modell: SystemleisteModell

    var body: some View {
        HStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                zeile(mitNamen: true)
                zeile(mitNamen: false)
                zeile(mitNamen: false, ohneKI: true)
            }
            Spacer(minLength: 0)
        }
        .font(.caption)
        .monospacedDigit()
        .lineLimit(1)
        .padding(.horizontal, Space.lg)
        .frame(height: 24)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .task { await modell.laufen() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Systemleiste")
    }

    private func zeile(mitNamen: Bool, ohneKI: Bool = false) -> some View {
        HStack(spacing: Space.lg) {
            ForEach(modell.werte) { wert in
                eintrag(wert.art, wert: wert.wert, anteil: wert.anteil, mitNamen: mitNamen, erklaerung: wert.erklaerung)
            }
            if !ohneKI {
                let taetig = modell.kiTaetigkeit != String(localized: "ruhig")
                // „llama3.2 · 4,1 GB“ mit Zahl, sonst nur der Name („Apple-KI“) oder der Zustand („aus“).
                let ki = modell.ki
                eintrag(.ki, wert: ki.anteil != nil ? "\(ki.detail ?? "") · \(ki.wert)" : ki.detail ?? ki.wert, anteil: nil,
                        mitNamen: mitNamen, erklaerung: "\(modell.ki.vorlesen). \(String(localized: "Gerade: \(modell.kiTaetigkeit)"))",
                        zusatz: modell.kiTaetigkeit, hervor: taetig)
            }
        }
        .fixedSize()
    }

    private func eintrag(_ art: Leistenwert.Art, wert: String, anteil: Double?, mitNamen: Bool, erklaerung: String,
                         zusatz: String? = nil, hervor: Bool = false) -> some View {
        HStack(spacing: Space.xs) {
            Image(systemName: art.symbol)
                .foregroundStyle(hervor ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .symbolEffect(.pulse, isActive: hervor)
            if mitNamen { Text(art.name).foregroundStyle(.secondary) }
            if let anteil {
                Capsule().fill(.quaternary)
                    .frame(width: 28, height: 4)
                    .overlay(alignment: .leading) {
                        Capsule().fill(art.farbe).frame(width: max(28 * anteil, 2), height: 4)
                    }
            }
            Text(wert)
            if let zusatz { Text("· \(zusatz)").foregroundStyle(hervor ? .primary : .secondary) }
        }
        .help(erklaerung)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(erklaerung)
    }
}
