import AppKit
import Darwin
import Foundation
import SwiftUI
import TagwerkKit

/// Die Werte der Systemanzeige. Misst nur, solange das Widget im sichtbaren Fenster steht (S-013).
@Observable
final class SystemanzeigeModell {
    private(set) var werte: Systemwerte?
    @ObservationIgnored private var letzteTakte: ProzessorTakte?
    /// Woher die Werte kommen: der echte Mac, im Prüfmodus feste Testwerte (`TestDaten.systemwerte`).
    @ObservationIgnored var quelle: @Sendable () async -> (Systemwerte, ProzessorTakte?) = SystemMessung.lesen
    /// Wie viel Arbeitsspeicher die KI gerade braucht (S-035); vom AppModel, das weiß, welche KI den Chat hat.
    private(set) var ki: KIAnteil = .aus
    @ObservationIgnored var kiQuelle: () async -> KIAnteil = { .aus }

    /// Alle drei Sekunden.
    static let takt: Duration = .seconds(3)

    /// Eine Messung, abseits des Hauptthreads gelesen. Schreibt nur, wenn sich etwas Sichtbares ändert;
    /// die Prozentzahl des Prozessors ändert sich dabei fast jedes Mal (bewusst: die Anzeige lebt).
    func messen() async {
        var (neu, takte) = await quelle()
        // Ohne Takte bleibt der Prozessorwert der Quelle („nicht lesbar“ oder ein fester Testwert).
        if let takte {
            neu.prozessor = letzteTakte.flatMap { Systemanzeige.last(vorher: $0, nachher: takte) }
                .map(Prozessorwert.anteil) ?? .nochKeiner
            letzteTakte = takte
        }
        if Systemanzeige.ringe(werte) != Systemanzeige.ringe(neu) { werte = neu }
        let neuKI = await kiQuelle()
        // Ist das Widget inzwischen weg (abgebrochen), wird nichts mehr geschrieben.
        guard !Task.isCancelled else { return }
        if neuKI != ki { ki = neuKI }
    }
}

/// Liest Festplatte, Arbeitsspeicher und Prozessor des Mac. Geht in der Sandbox ohne Erlaubnis.
enum SystemMessung {
    /// Ein einziger Zugang zum System für alle Messungen; jeder Aufruf von `mach_host_self()` legt sonst einen neuen an.
    nonisolated static let host = mach_host_self()

    /// Alles auf einmal, nicht auf dem Hauptthread: die Abfrage der Festplatte kann dauern.
    @concurrent nonisolated static func lesen() async -> (Systemwerte, ProzessorTakte?) {
        let takte = prozessorTakte()
        let werte = Systemwerte(platte: festplatte(), speicher: speicher(),
                                prozessor: takte == nil ? .nichtLesbar : .nochKeiner)
        return (werte, takte)
    }

    /// Die Startfestplatte, wie der Finder sie zählt (verfügbar inklusive freigebbarem Platz).
    nonisolated static func festplatte() -> Belegung? {
        guard let werte = try? URL(fileURLWithPath: "/").resourceValues(
                forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
              let gesamt = werte.volumeTotalCapacity, gesamt > 0,
              let frei = werte.volumeAvailableCapacityForImportantUsage else { return nil }
        return Belegung(belegt: Swift.max(Int64(gesamt) - frei, 0), gesamt: Int64(gesamt))
    }

    nonisolated static func speicher() -> Belegung? {
        var info = vm_statistics64()
        guard statistik(HOST_VM_INFO64, &info, { host_statistics64(host, $0, $1, $2) }) else { return nil }
        let belegt = Systemanzeige.speicherBelegt(intern: UInt64(info.internal_page_count),
                                                  freigebbar: UInt64(info.purgeable_count),
                                                  fest: UInt64(info.wire_count),
                                                  komprimiert: UInt64(info.compressor_page_count),
                                                  seite: UInt64(getpagesize()))
        return Belegung(belegt: belegt, gesamt: Int64(ProcessInfo.processInfo.physicalMemory))
    }

    nonisolated static func prozessorTakte() -> ProzessorTakte? {
        var info = host_cpu_load_info()
        guard statistik(HOST_CPU_LOAD_INFO, &info, { host_statistics(host, $0, $1, $2) }) else { return nil }
        let t = info.cpu_ticks
        return ProzessorTakte(benutzer: t.0, system: t.1, leerlauf: t.2, nett: t.3)
    }

    /// Ruft eine der Statistik-Funktionen des Systems mit dem passenden Speicher auf.
    nonisolated private static func statistik<T>(_ art: Int32, _ info: inout T,
                                                 _ abfrage: (Int32, host_info_t, UnsafeMutablePointer<mach_msg_type_number_t>) -> kern_return_t) -> Bool {
        var anzahl = mach_msg_type_number_t(MemoryLayout<T>.size / MemoryLayout<integer_t>.size)
        let ergebnis = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(anzahl)) { abfrage(art, $0, &anzahl) }
        }
        return ergebnis == KERN_SUCCESS
    }
}

extension RingArt {
    var farbe: Color {
        switch self {
        case .platte: .blue
        case .speicher: .green
        case .prozessor: .orange
        }
    }
}

/// Das Widget: drei Ringe ineinander, daneben Name, Prozent und Größe.
struct SystemWidget: View {
    let modell: SystemanzeigeModell
    @Environment(\.accessibilityReduceMotion) private var wenigBewegung

    var body: some View {
        let ringe = Systemanzeige.ringe(modell.werte)
        HStack(alignment: .center, spacing: Space.lg) {
            ZStack {
                ForEach(Array(ringe.enumerated()), id: \.element.id) { i, ring in
                    let durchmesser = 120 - CGFloat(i) * 32
                    Circle().stroke(ring.art.farbe.opacity(0.2), lineWidth: 12).frame(width: durchmesser, height: durchmesser)
                    Circle()
                        .trim(from: 0, to: ring.anteil ?? 0)
                        .stroke(ring.art.farbe, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: durchmesser, height: durchmesser)
                }
            }
            .frame(width: 132, height: 132)
            .animation(wenigBewegung ? nil : .easeInOut(duration: 0.6), value: ringe.map { $0.anteil ?? 0 })
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.sm) {
                ForEach(ringe) { ring in
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: Space.xs) {
                            Circle().fill(ring.art.farbe).frame(width: 8, height: 8)
                            Text(ring.art.name).font(.callout)
                        }
                        Text(ring.wert)
                            .font(ring.anteil == nil ? .callout : .title3.weight(.semibold))
                            .foregroundStyle(ring.anteil == nil ? .secondary : .primary)
                            .monospacedDigit()
                        if let detail = ring.detail {
                            Text(detail).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(ring.vorlesen)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: Space.sm) {
            // S-035: die KI als eigene Zeile unter den Ringen (sie ist Teil des Arbeitsspeichers, kein eigener Ring).
            let z = KIAnteil.zeile(modell.ki, speicherGesamt: modell.werte?.speicher?.gesamt ?? 0)
            HStack(spacing: Space.xs) {
                Image(systemName: "sparkles").foregroundStyle(.tint)
                Text("KI").font(.callout)
                Text(z.wert).font(.callout.weight(.semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.8)
                if let detail = z.detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                Spacer(minLength: 0)
            }
            .help(z.detail.map { String(localized: "KI: \(z.wert), \($0)") } ?? String(localized: "KI: \(z.wert)"))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(z.vorlesen)
        }
        // Misst nur, solange das Widget da ist und das Fenster zu sehen ist (nicht im Dock, nicht verdeckt).
        .task {
            while !Task.isCancelled {
                if Hauptfenster.fenster?.occlusionState.contains(.visible) ?? true { await modell.messen() }
                try? await Task.sleep(for: SystemanzeigeModell.takt)
            }
        }
    }
}
