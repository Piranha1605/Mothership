import AppKit
import SwiftUI
import TagwerkKit
import WebKit

/// Feintuning 22: was ein Modell programmiert hat, zum Ansehen und Spielen. Die Seite liegt mit den echten Bildern der App
/// in einem eigenen Zwischenordner; JavaScript läuft (für das Spiel), aber nichts kommt aus dem Internet.
struct Programmvorschau: Identifiable, Equatable {
    let id = UUID()
    let titel: String
    let seite: URL
    /// Ein Spiel: der Hinweis nennt die Pfeiltasten.
    var istSpiel = false

    /// Legt die Seite an: `index.html` und daneben `bilder/` mit den Bildern aus der App. nil ohne HTML in der Antwort.
    static func anlegen(antwort: String, titel: String, istSpiel: Bool = false) -> Programmvorschau? {
        guard let html = Testcenter.html(antwort) else { return nil }
        let fm = FileManager.default
        let ordner = fm.temporaryDirectory.appending(path: "Mothership-Testcenter", directoryHint: .isDirectory)
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let bilder = ordner.appending(path: "bilder", directoryHint: .isDirectory)
        do {
            try fm.createDirectory(at: bilder, withIntermediateDirectories: true)
            for bild in Pruefaufgabe.bilder {
                guard let quelle = Self.bild(bild.datei) else { continue }
                try? fm.copyItem(at: quelle, to: bilder.appending(path: bild.datei))
            }
            let seite = ordner.appending(path: "index.html")
            try Data(html.utf8).write(to: seite)
            return Programmvorschau(titel: titel, seite: seite, istSpiel: istSpiel)
        } catch {
            return nil
        }
    }

    /// Ein Bild aus der App (Contents/Resources/Testbilder).
    static func bild(_ datei: String) -> URL? {
        guard let url = Bundle.main.resourceURL?.appending(path: "Testbilder").appending(path: datei),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }
}

extension TestcenterModell {
    /// „Ansehen“ an einer Antwort: die Seite anlegen und im Blatt zeigen.
    func ansehen(_ modellID: String, aufgabe: Pruefaufgabe) {
        guard let e = ergebnis(modellID), let einzel = e.einzeln[aufgabe.id] else { return }
        vorschau = Programmvorschau.anlegen(antwort: einzel.antwort, titel: "\(e.name) · \(aufgabe.faehigkeit.titel)",
                                            istSpiel: aufgabe.faehigkeit == .spiel)
    }
}

/// Das Blatt mit der Vorschau: groß genug zum Spielen, „Neu starten“ lädt die Seite neu.
struct ProgrammvorschauBlatt: View {
    let vorschau: Programmvorschau
    @Environment(\.dismiss) private var dismiss
    @State private var neu = 0

    var body: some View {
        VStack(spacing: 0) {
            ProgrammWebAnsicht(seite: vorschau.seite, neu: neu)
                .frame(minWidth: 720, idealWidth: 900, minHeight: 520, idealHeight: 640)
            Divider()
            HStack(spacing: Space.sm) {
                Text(vorschau.istSpiel ? String(localized: "Ohne Internet. Ins Spiel klicken, dann mit den Pfeiltasten steuern.")
                                       : String(localized: "Ohne Internet, mit den Bildern aus Mothership."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Button("Neu starten") { neu += 1 }
                    .help("Die Seite neu laden")
                Button("Fertig") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(Space.md)
        }
        .navigationTitle(vorschau.titel)
        .noInitialFocus()
    }
}

/// WebKit für die programmierte Seite: JavaScript an, keine Cookies, kein Zwischenspeicher, die Sperrliste der Mail für
/// alles aus dem Internet. Nur Dateien im eigenen Ordner; Links öffnen nichts.
struct ProgrammWebAnsicht: NSViewRepresentable {
    let seite: URL
    let neu: Int

    func makeCoordinator() -> Koordinator { Koordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let einstellungen = WKWebViewConfiguration()
        einstellungen.websiteDataStore = .nonPersistent()
        einstellungen.defaultWebpagePreferences.allowsContentJavaScript = true
        einstellungen.preferences.javaScriptCanOpenWindowsAutomatically = false
        einstellungen.mediaTypesRequiringUserActionForPlayback = .all
        let web = WKWebView(frame: .zero, configuration: einstellungen)
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        web.allowsLinkPreview = false
        context.coordinator.ordner = seite.deletingLastPathComponent()
        context.coordinator.laden(seite, neu: neu, in: web)
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        if context.coordinator.neu != neu { context.coordinator.laden(seite, neu: neu, in: web) }
    }

    final class Koordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var ordner: URL?
        var neu = -1
        private var sperreDa = false

        func laden(_ seite: URL, neu: Int, in web: WKWebView) {
            self.neu = neu
            Task { @MainActor in
                if !sperreDa, let liste = await MailWebAnsicht.Koordinator.sperre() {
                    web.configuration.userContentController.add(liste)
                    sperreDa = true
                }
                web.loadFileURL(seite, allowingReadAccessTo: seite.deletingLastPathComponent())
            }
        }

        /// Nur die eigene Seite und Anker darin; alles andere bleibt zu.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = action.request.url, let ordner else { return .cancel }
            if url.scheme == "about" { return .allow }
            if url.isFileURL, url.standardizedFileURL.path.hasPrefix(ordner.standardizedFileURL.path) { return .allow }
            return .cancel
        }

        /// Fertig geladen: die Tasten gehören der Seite (Pfeiltasten fürs Spiel).
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.window?.makeFirstResponder(webView)
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? { nil }
    }
}
