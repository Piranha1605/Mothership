import AppKit
import SwiftUI
import TagwerkKit
import UniformTypeIdentifiers

extension UTType {
    /// Das Sicherungspaket „….tagwerknotizen“ (in Info.plist angemeldet, ein Paket: der Finder zeigt es als eine Datei).
    nonisolated static let notizsicherung = UTType(exportedAs: "com.tagwerk.mac.notizsicherung")
}

/// Ablage > Notizen sichern… und Notizen wiederherstellen… (S-021).
extension NotizenModell {
    func sichernUnter() {
        guard !liste.isEmpty else { return melden(String(localized: "Es gibt noch keine Notizen zum Sichern.")) }
        let auswahl = NSSavePanel()
        auswahl.allowedContentTypes = [.notizsicherung]
        let datum = Date.now.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(.tagwerk))
        auswahl.nameFieldStringValue = String(localized: "Mothership Notizen \(datum)")
        auswahl.canCreateDirectories = true
        auswahl.message = String(localized: "Alle Notizen kommen in eine Datei, die du auch auf einen anderen Mac mitnehmen kannst.")
        zeigen(auswahl) { [weak self] url in self?.sicherungSchreiben(nach: url) }
    }

    func wiederherstellenAus() {
        let auswahl = NSOpenPanel()
        auswahl.allowedContentTypes = [.notizsicherung]
        auswahl.allowsMultipleSelection = false
        auswahl.canChooseDirectories = false
        auswahl.treatsFilePackagesAsDirectories = false
        auswahl.message = String(localized: "Wähle eine Sicherung von Mothership-Notizen.")
        auswahl.prompt = String(localized: "Wählen")
        zeigen(auswahl) { [weak self] url in self?.sicherungPruefen(url) }
    }

    private func zeigen(_ fenster: NSSavePanel, dann: @escaping (URL) -> Void) {
        // Bei geschlossenem Hauptfenster öffnet es sich, damit auch die Frage danach zu sehen ist.
        let ende: (NSApplication.ModalResponse) -> Void = { antwort in
            guard antwort == .OK, let url = fenster.url else { return }
            dann(url)
        }
        if let haupt = Hauptfenster.fenster, haupt.isVisible, !haupt.isMiniaturized {
            fenster.beginSheetModal(for: haupt, completionHandler: ende)
        } else {
            ende(fenster.runModal())
        }
    }
}

extension View {
    /// Die Frage vor dem Wiederherstellen.
    func notizenWiederherstellenFrage(_ notizen: NotizenModell) -> some View {
        alert("Notizen wiederherstellen?",
              isPresented: Binding(get: { notizen.offeneWiederherstellung != nil }, set: { _ in }),
              presenting: notizen.offeneWiederherstellung?.plan) { _ in
            Button("Wiederherstellen") { notizen.sicherungEinspielen() }
            Button("Abbrechen", role: .cancel) { notizen.offeneWiederherstellung = nil }
        } message: { plan in
            Text(plan.frage)
        }
    }
}
