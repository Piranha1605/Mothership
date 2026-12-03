import AppKit
import SwiftUI

/// Feintuning 13: eine Unterschrift, mit der Maus oder dem Trackpad gezeichnet. Sie liegt nur auf diesem Mac, in
/// Motherships Datenordner (Unterschriften.json), nie im Internet.
struct Unterschrift: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    /// Striche aus Punkten, in den Maßen der Zeichenfläche (Ursprung oben links).
    var striche: [[CGPoint]]

    /// Die Striche als Pfade für eine PDF (Ursprung unten links), auf `breite` Punkt skaliert.
    func pfade(breite: CGFloat) -> (pfade: [NSBezierPath], groesse: CGSize)? {
        let punkte = striche.flatMap { $0 }
        guard let minX = punkte.map(\.x).min(), let maxX = punkte.map(\.x).max(),
              let minY = punkte.map(\.y).min(), let maxY = punkte.map(\.y).max() else { return nil }
        let w = max(maxX - minX, 1), h = max(maxY - minY, 1)
        let faktor = breite / w
        let groesse = CGSize(width: breite, height: h * faktor)
        let pfade = striche.filter { !$0.isEmpty }.map { strich -> NSBezierPath in
            let pfad = NSBezierPath()
            for (i, p) in strich.enumerated() {
                let q = NSPoint(x: (p.x - minX) * faktor, y: (maxY - p.y) * faktor)
                if i == 0 { pfad.move(to: q) } else { pfad.line(to: q) }
            }
            if strich.count == 1 { pfad.line(to: NSPoint(x: pfad.currentPoint.x + 0.5, y: pfad.currentPoint.y)) }
            return pfad
        }
        return (pfade, groesse)
    }
}

/// Die gesicherten Unterschriften. Im Prüflauf eine Datei unter APP_STORE.
@Observable
final class Unterschriften {
    static let shared = Unterschriften()
    private(set) var liste: [Unterschrift] = []
    /// „Unterschrift hinzufügen …“ ist offen.
    var neuOffen = false

    private var datei: URL {
        if let ort = ProcessInfo.processInfo.environment["APP_STORE"], !ort.isEmpty {
            return URL(fileURLWithPath: ort + ".unterschriften.json")
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Mothership/Unterschriften.json")
    }

    private init() {
        if let daten = try? Data(contentsOf: datei), let gelesen = try? JSONDecoder().decode([Unterschrift].self, from: daten) {
            liste = gelesen
        }
    }

    func hinzufuegen(_ neu: Unterschrift) {
        liste.append(neu)
        sichern()
    }

    func loeschen(_ weg: Unterschrift) {
        liste.removeAll { $0.id == weg.id }
        sichern()
    }

    /// Für den Selbsttest: von vorn.
    func leeren() {
        liste = []
        sichern()
    }

    private func sichern() {
        try? FileManager.default.createDirectory(at: datei.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(liste).write(to: datei, options: [.atomic, .completeFileProtection])
    }

    /// Ein Name, den es noch nicht gibt: „Unterschrift“, „Unterschrift 2“ …
    func freierName(_ basis: String) -> String {
        let namen = Set(liste.map(\.name))
        if !namen.contains(basis) { return basis }
        var n = 2
        while namen.contains("\(basis) \(n)") { n += 1 }
        return "\(basis) \(n)"
    }
}

/// „Unterschrift hinzufügen …“: auf der Fläche unterschreiben, benennen, sichern.
struct UnterschriftBlatt: View {
    let fertig: (Unterschrift) -> Void
    @Environment(\.dismiss) private var schliessen
    @State private var striche: [[CGPoint]] = []
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Unterschrift hinzufügen").font(.headline)
            Text("Unterschreibe mit der Maus oder auf dem Trackpad auf der Linie.")
                .foregroundStyle(.secondary)
            UnterschriftFlaeche(striche: $striche)
                .frame(width: 420, height: 160)
            HStack {
                TextField("Name", text: $name, prompt: Text(Unterschriften.shared.freierName(String(localized: "Unterschrift"))))
                    .frame(width: 200)
                Spacer()
                Button("Löschen") { striche = [] }
                    .disabled(striche.isEmpty)
                    .help("Die Fläche leeren und neu unterschreiben")
            }
            HStack {
                Spacer()
                Button("Abbrechen") { schliessen() }
                    .keyboardShortcut(.cancelAction)
                Button("Sichern") {
                    let neu = Unterschrift(name: name.isEmpty ? Unterschriften.shared.freierName(String(localized: "Unterschrift")) : name,
                                           striche: striche)
                    Unterschriften.shared.hinzufuegen(neu)
                    fertig(neu)
                    schliessen()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(striche.flatMap { $0 }.count < 2)
            }
        }
        .padding(Space.lg)
        .fitsContent()
        .noInitialFocus()
    }
}

/// Die Fläche zum Unterschreiben: weiß wie Papier, mit einer Linie.
struct UnterschriftFlaeche: View {
    @Binding var striche: [[CGPoint]]
    @State private var zeichnet = false

    var body: some View {
        Canvas { ctx, groesse in
            var linie = Path()
            linie.move(to: CGPoint(x: Space.lg, y: groesse.height - Space.xl))
            linie.addLine(to: CGPoint(x: groesse.width - Space.lg, y: groesse.height - Space.xl))
            ctx.stroke(linie, with: .color(.gray.opacity(0.5)), lineWidth: 1)
            for strich in striche where !strich.isEmpty {
                var pfad = Path()
                pfad.move(to: strich[0])
                for p in strich.dropFirst() { pfad.addLine(to: p) }
                ctx.stroke(pfad, with: .color(.black), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
        .background(.white, in: RoundedRectangle(cornerRadius: Space.sm))
        .overlay(RoundedRectangle(cornerRadius: Space.sm).stroke(.separator))
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { wert in
                if zeichnet, !striche.isEmpty { striche[striche.count - 1].append(wert.location) } else { striche.append([wert.location]) }
                zeichnet = true
            }
            .onEnded { _ in zeichnet = false })
        .accessibilityLabel("Fläche zum Unterschreiben")
    }
}
