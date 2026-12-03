import AppKit
import SwiftUI
import TagwerkKit

/// S-104: das Suchfeld der Werkzeugleiste sucht auf der Seite Dateien mit Spotlight, wie im Finder: auf diesem Mac oder
/// im offenen Ordner, nach Name und Inhalt. Die Treffer stehen an Stelle des Ordners, darum wirken Info, Übersicht,
/// Öffnen, Papierkorb und Ziehen auf sie wie auf Objekte im Ordner. Der private Ordner erscheint (die Sperre für die KI
/// gilt beim Fragen). Im Prüflauf sucht ein Ersatz im Test-Benutzerordner, nie Spotlight.
extension DateienModell {
    enum SuchOrt: String, CaseIterable, Identifiable {
        case mac, ordner
        var id: String { rawValue }
    }

    var suchAktiv: Bool { !suchtext.trimmingCharacters(in: .whitespaces).isEmpty }
    /// Die Liste zeigt Treffer (Suche oder ein Tag) statt des Ordners.
    var trefferAktiv: Bool { suchAktiv || tagFilter != nil }

    /// Der Fenstertitel: das Tag, die Suche oder der Ordner.
    var titel: String {
        if let tabelle { return tabelle.url.lastPathComponent }
        if let tagFilter { return String(localized: "Tag „\(tagFilter)“") }
        if suchAktiv { return String(localized: "Suche nach „\(suchtext)“") }
        return anzeigename(ordner)
    }

    /// Nach dem Tippen kurz warten, dann suchen (oder ohne Suchtext den Ordner wieder zeigen).
    func sucheAnstossen() {
        suchAufgabe?.cancel()
        suchAufgabe = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            await self?.laden()
        }
    }

    /// Ohne Warten suchen (Return im Suchfeld, Selbsttest).
    func sucheJetzt() async {
        suchAufgabe?.cancel()
        await laden()
    }

    /// Die Treffer als Einträge (im Hintergrund gelesen).
    func suchergebnis() async -> [Dateimanager.Eintrag] {
        let text = suchtext.trimmingCharacters(in: .whitespaces)
        let ort: URL? = suchOrt == .ordner ? ordner : (testlauf ? heim : nil)
        let urls = await sucher.suchen(text, in: ort)
        return await Task.detached { urls.compactMap { Dateimanager.eintrag($0) } }.value
    }
}

/// Wer sucht: Spotlight, im Prüflauf der Ersatz im Testordner.
@MainActor
protocol DateienSucher {
    /// `ort` nil heißt: dieser Mac.
    func suchen(_ text: String, in ort: URL?) async -> [URL]
    /// S-105: alles mit diesem Tag.
    func mitTag(_ tag: String, in ort: URL?) async -> [URL]
}

/// Der Ersatz für Prüfläufe: dieselbe Regel (Name oder Text) im Testordner, ohne Spotlight.
struct OrdnerSucher: DateienSucher {
    let heim: URL
    func suchen(_ text: String, in ort: URL?) async -> [URL] {
        let ziel = ort ?? heim
        return await Task.detached { Dateimanager.ordnerSuche(text, in: ziel) }.value
    }
    func mitTag(_ tag: String, in ort: URL?) async -> [URL] {
        let ziel = ort ?? heim
        return await Task.detached { Dateimanager.mitTag(tag, in: ziel) }.value
    }
}

/// Spotlight (NSMetadataQuery): Name oder Inhalt, höchstens 1000 Treffer.
struct SpotlightSucher: DateienSucher {
    private final class Lauf: @unchecked Sendable {
        let abfrage = NSMetadataQuery()
        var beobachter: NSObjectProtocol?
    }

    func suchen(_ text: String, in ort: URL?) async -> [URL] {
        await abfragen(Self.anfrage(text), in: ort)
    }

    func mitTag(_ tag: String, in ort: URL?) async -> [URL] {
        await abfragen("kMDItemUserTags == \"\(Self.sicher(tag))\"", in: ort)
    }

    private func abfragen(_ text: String, in ort: URL?) async -> [URL] {
        let lauf = Lauf()
        guard let bedingung = NSPredicate(fromMetadataQueryString: text) else { return [] }
        lauf.abfrage.predicate = bedingung
        lauf.abfrage.searchScopes = ort.map { [$0] } ?? [NSMetadataQueryLocalComputerScope]
        return await withCheckedContinuation { fortsetzung in
            lauf.beobachter = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: lauf.abfrage,
                                                                     queue: .main) { _ in
                MainActor.assumeIsolated {
                    let abfrage = lauf.abfrage
                    abfrage.stop()
                    let pfade = (0..<min(abfrage.resultCount, 1000)).compactMap {
                        (abfrage.result(at: $0) as? NSMetadataItem)?.value(forAttribute: NSMetadataItemPathKey) as? String
                    }
                    if let beobachter = lauf.beobachter { NotificationCenter.default.removeObserver(beobachter) }
                    lauf.beobachter = nil
                    fortsetzung.resume(returning: pfade.map { URL(fileURLWithPath: $0) })
                }
            }
            lauf.abfrage.start()
        }
    }

    /// Name enthält den Text oder der Inhalt enthält ihn; groß, klein und Akzente gleich (c, d).
    static func sicher(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "*", with: "\\*")
    }

    static func anfrage(_ text: String) -> String {
        let sicher = sicher(text)
        return "kMDItemFSName == \"*\(sicher)*\"cd || kMDItemTextContent == \"*\(sicher)*\"cd"
    }
}

/// Über den Treffern: wo gesucht wird (wie im Finder „Suchen: Diesen Mac | „Dokumente““) und wie viel gefunden wurde.
struct DateienSuchleiste: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var dateien = model.dateien
        HStack(spacing: Space.sm) {
            Text("Suchen:")
                .foregroundStyle(.secondary)
            Picker("Suchen in", selection: $dateien.suchOrt) {
                Text("Diesen Mac").tag(DateienModell.SuchOrt.mac)
                Text("„\(dateien.anzeigename(dateien.ordner))“").tag(DateienModell.SuchOrt.ordner)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Auf dem ganzen Mac oder nur im offenen Ordner suchen")
            Spacer()
            if dateien.zustand == .bereit {
                Text(dateien.eintraege.count == 1 ? String(localized: "1 Treffer") : String(localized: "\(dateien.eintraege.count) Treffer"))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .font(.callout)
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.sm)
        .onChange(of: dateien.suchOrt) { dateien.sucheAnstossen() }
    }
}
