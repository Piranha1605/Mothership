import AppKit
import SwiftUI
import TagwerkKit
import UniformTypeIdentifiers
import WebKit

/// S-057: die gewählte Mail: Kopf, Hinweis auf gesperrte Inhalte mit „Bilder laden“, Text oder sicheres HTML, Anhänge darunter.
struct MailLeser: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let post = model.post
        if post.gewaehlt.count > 1 {
            MehrfachAnsicht()
        } else if let kopf = post.gewaehlterKopf {
            VStack(alignment: .leading, spacing: 0) {
                MailKopfAnsicht(kopf: kopf)
                Divider()
                // S-060: ein Entwurf: weiterschreiben (wie Doppelklick in der Liste).
                if post.istEntwurf(kopf) {
                    HStack(spacing: Space.sm) {
                        Image(systemName: "doc").foregroundStyle(.secondary)
                        Text("Entwurf, noch nicht gesendet.").font(.callout)
                        Spacer(minLength: 0)
                        Button("Weiterschreiben") { Task { await post.entwurfOeffnen(kopf) } }
                            .help("Den Entwurf im Schreibfenster öffnen (oder Doppelklick in der Liste)")
                    }
                    .padding(.horizontal, Space.lg)
                    .padding(.vertical, Space.sm)
                    .background(.bar)
                    Divider()
                }
                if let i = post.inhalt, i.id == kopf.id {
                    if !i.fernadressen.isEmpty, !i.bilderGeladen {
                        HStack(spacing: Space.sm) {
                            Image(systemName: "photo.badge.exclamationmark")
                                .foregroundStyle(.secondary)
                            Text("Bilder und Inhalte aus dem Internet sind blockiert.")
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            if post.laedtBilder {
                                ProgressView().controlSize(.small)
                            } else {
                                Button("Bilder laden") { Task { await post.bilderLaden() } }
                                    .help("Lädt die Bilder dieser Mail einmal über die Erlaubnis „E-Mail“ (⌥⇧⌘I); der Absender kann sehen, dass du sie geöffnet hast.")
                            }
                        }
                        .padding(.horizontal, Space.lg)
                        .padding(.vertical, Space.sm)
                        .background(.bar)
                        Divider()
                    }
                    switch i.art {
                    case .html:
                        MailWebAnsicht(html: i.sicheresHTML ?? "")
                    case .text(let text):
                        ScrollView {
                            Text(MailText.mitLinks(text))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(Space.lg)
                        }
                    case .leer:
                        Text("Diese E-Mail hat keinen Text.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if !i.anhaenge.isEmpty {
                        Divider()
                        MailAnhaenge(kopf: kopf, teile: i.anhaenge)
                    }
                } else if let fehler = post.lesefehler {
                    ContentUnavailableView {
                        Label("Die E-Mail ließ sich nicht laden", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(fehler)
                    } actions: {
                        Button("Erneut versuchen") { Task { await post.oeffnen(kopf) } }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        } else {
            ContentUnavailableView("Keine E-Mail gewählt", systemImage: "envelope.open",
                                   description: Text("Wähle links eine E-Mail."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Betreff, Absender, Empfänger, Kopie, Datum.
struct MailKopfAnsicht: View {
    let kopf: Mailkopf

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(kopf.betreff.isEmpty ? String(localized: "(ohne Betreff)") : kopf.betreff)
                .font(.title3.weight(.semibold))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Text(kopf.von.anzeige)
                    .fontWeight(.medium)
                    .lineLimit(1)
                    .help(kopf.von.voll)
                Spacer(minLength: 0)
                if let d = kopf.datum {
                    Text(d.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: .tagwerk)))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            if !kopf.an.isEmpty {
                Text("An: \(kopf.an.map(\.anzeige).joined(separator: ", "))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .help(kopf.an.map(\.voll).joined(separator: ", "))
            }
            if !kopf.kopie.isEmpty {
                Text("Kopie: \(kopf.kopie.map(\.anzeige).joined(separator: ", "))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .help(kopf.kopie.map(\.voll).joined(separator: ", "))
            }
        }
        .padding(Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Reiner Text mit anklickbaren Links (http, https, mailto); sie öffnen im Browser oder Mailprogramm.
enum MailText {
    static func mitLinks(_ text: String) -> AttributedString {
        var a = AttributedString(text)
        guard let finder = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return a }
        let ns = text as NSString
        for treffer in finder.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let url = treffer.url, ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? ""),
                  let r = Range(treffer.range, in: text), let von = AttributedString.Index(r.lowerBound, within: a),
                  let bis = AttributedString.Index(r.upperBound, within: a) else { continue }
            a[von..<bis].link = url
        }
        return a
    }
}

/// HTML einer Mail in WebKit: ohne JavaScript, ohne Cookies und Zwischenspeicher, mit einer Sperrliste für alles aus dem
/// Internet (Bilder nach „Bilder laden“ kommen als data: im HTML). Links öffnen im Browser, nie in der Ansicht.
struct MailWebAnsicht: NSViewRepresentable {
    let html: String

    func makeCoordinator() -> Koordinator { Koordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let einstellungen = WKWebViewConfiguration()
        einstellungen.websiteDataStore = .nonPersistent()
        einstellungen.defaultWebpagePreferences.allowsContentJavaScript = false
        einstellungen.preferences.javaScriptCanOpenWindowsAutomatically = false
        einstellungen.mediaTypesRequiringUserActionForPlayback = .all
        let web = WKWebView(frame: .zero, configuration: einstellungen)
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        web.allowsLinkPreview = false
        context.coordinator.laden(html, in: web)
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        if context.coordinator.geladen != html { context.coordinator.laden(html, in: web) }
    }

    final class Koordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var geladen: String?
        private var sperreDa = false

        /// Einmal je Start übersetzt, in einem eigenen Zwischenordner (nichts landet in den Daten der Person).
        private static var sperrliste: WKContentRuleList?

        static func sperre() async -> WKContentRuleList? {
            if let sperrliste { return sperrliste }
            let ordner = FileManager.default.temporaryDirectory.appending(path: "Mothership-Regeln", directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
            let speicher = WKContentRuleListStore(url: ordner) ?? WKContentRuleListStore.default()
            let liste = try? await speicher?.compileContentRuleList(forIdentifier: "MailSperre", encodedContentRuleList: Mailanzeige.sperrliste)
            sperrliste = liste
            return liste
        }

        func laden(_ html: String, in web: WKWebView) {
            geladen = html
            Task { @MainActor in
                if !sperreDa, let liste = await Self.sperre() {
                    web.configuration.userContentController.add(liste)
                    sperreDa = true
                }
                guard geladen == html else { return }
                web.loadHTMLString(html, baseURL: nil)
            }
        }

        /// Nur das eigene Laden (about:blank) bleibt in der Ansicht; ein Klick auf einen Link öffnet im Browser.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            let url = action.request.url
            if action.navigationType == .other, url?.scheme == "about" { return .allow }
            if action.navigationType == .linkActivated, let url, ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                Webseite.oeffnen(url)
            }
            return .cancel
        }

        /// target=_blank: kein neues Fenster in Mothership, der Link öffnet im Browser.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url, ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") { Webseite.oeffnen(url) }
            return nil
        }
    }
}

/// S-058: die Anhänge unter der Mail mit Name und Größe; Doppelklick oder Leertaste zeigt Quick Look, „Sichern…“ legt ab.
struct MailAnhaenge: View {
    @Environment(AppModel.self) private var model
    let kopf: Mailkopf
    let teile: [MIMETeil]

    var body: some View {
        @Bindable var post = model.post
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.sm) {
                Label(teile.count == 1 ? String(localized: "1 Anhang") : String(localized: "\(teile.count) Anhänge"), systemImage: "paperclip")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button(teile.count == 1 ? String(localized: "Sichern…") : String(localized: "Alle sichern…")) { post.alleSichern() }
                    .help("Anhänge an einem Ort deiner Wahl sichern (⌃⇧⌘S)")
            }
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.sm)
            List(selection: $post.anhangAuswahl) {
                ForEach(teile, id: \.nummer) { teil in
                    HStack(spacing: Space.sm) {
                        Image(nsImage: NSWorkspace.shared.icon(for: UTType(mimeType: teil.mimeTyp) ?? .data))
                            .resizable()
                            .frame(width: 16, height: 16)
                        Text(PostModell.name(teil))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(PostModell.name(teil))
                        Spacer(minLength: Space.xs)
                        if post.laedt(teil) { ProgressView().controlSize(.small) }
                        Text(teil.geschaetzteGroesse.formatted(.byteCount(style: .file)))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                        Button("Sichern…", systemImage: "square.and.arrow.down") { post.sichernUnter(teil) }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .help("„\(PostModell.name(teil))“ sichern…")
                    }
                    .tag(teil.nummer as String?)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            // Bis drei Zeilen ohne Rollen, mehr rollen.
            .frame(height: CGFloat(min(teile.count, 3)) * 28 + Space.sm)
            .padding(.bottom, Space.xs)
            .contextMenu(forSelectionType: String.self) { nummern in
                if let teil = teile.first(where: { $0.nummer == nummern.first }) {
                    Button("Ansehen") { post.ansehen(teil) }
                    Button("Sichern…") { post.sichernUnter(teil) }
                }
            } primaryAction: { nummern in
                if let teil = teile.first(where: { $0.nummer == nummern.first }) { post.ansehen(teil) }
            }
            .onKeyPress(.space) {
                guard let teil = teile.first(where: { $0.nummer == post.anhangAuswahl }) else { return .ignored }
                post.ansehen(teil)
                return .handled
            }
        }
    }
}
