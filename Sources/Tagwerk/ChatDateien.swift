import AppKit
import SwiftUI
import TagwerkKit
import UniformTypeIdentifiers

/// S-107: „KI fragen“ zu gewählten Dateien. Die Dateien stehen über dem Eingabefeld des Chats; die nächste Frage geht mit
/// ihrem Text an die KI. Keine KI liest die privaten Ordner und Schlüsseldateien; Claude bekommt Dateien nur nach
/// „KI fragen“. Im Chat steht, welche Dateien die KI gelesen hat.
extension AppModel {
    /// Die privaten Ordner: der des Wikis (immer) und die aus Einstellungen > KI.
    var privateOrdner: [String] {
        let wiki = wiki.ordner.map { $0.appending(path: Dateiregeln.privat).path(percentEncoded: false) }
        return ([wiki].compactMap { $0 } + ki.einstellungen.privateOrdner)
            .map { Dateimanager.echterPfad(URL(fileURLWithPath: $0)) }
    }

    /// Zu welchen Dateien die nächste Frage geht: die über dem Eingabefeld, sonst (Einstellung „Immer“, nur mit der KI
    /// auf dem Mac) die auf der Seite Dateien gewählten.
    var dateienFuerFrage: (urls: [URL], automatisch: Bool)? {
        if !chat.dateien.isEmpty { return (chat.dateien, false) }
        guard ki.einstellungen.dateienZeigen == .immer, sidebar == .dateien,
              ki.verwaltung.modell(fuer: .chat)?.herkunft != .claude else { return nil }
        let urls = dateien.gewaehlteEintraege.filter { !$0.istOrdner }.map(\.url)
        return urls.isEmpty ? nil : (urls, true)
    }

    /// Werkzeugleiste, Rechtsklick, ⌥⌘K auf der Seite Dateien: die gewählten Dateien in den Chat.
    func dateienKIFragen(_ urls: [URL]? = nil) {
        let gewaehlt = urls ?? dateien.gewaehlteEintraege.filter { !$0.istOrdner }.map(\.url)
        guard !gewaehlt.isEmpty else {
            hinweis = String(localized: "Wähle zuerst eine oder mehrere Dateien.")
            return
        }
        chat.wikiModus = false
        chat.rechercheModus = false
        chat.dateien = gewaehlt
        kiFragen()
    }

    /// Liest die Dateien (im Hintergrund), prüft jede gegen die Sperrregel und fragt dann die KI.
    func zuDateienFragen(_ text: String?, urls: [URL], automatisch: Bool) {
        let frage = ChatModell.bereinigt(text ?? chat.eingabe)
        guard !frage.isEmpty, !chat.beschaeftigt else { return }
        chat.eingabe = ""
        let anbieter = ki.zustand == .bereit ? neuerAnbieter(fuer: .chat) : nil
        let claude = anbieter is ClaudeKI
        let privat = privateOrdner
        chat.dateienLesen = Task {
            var anhaenge: [Dateifrage.Anhang] = []
            var hinweise: [String] = []
            for url in urls {
                let name = url.lastPathComponent
                if let sperre = Dateifrage.sperre(pfad: Dateimanager.echterPfad(url), privat: privat, claude: claude, automatisch: automatisch) {
                    hinweise.append(sperre.satz(name))
                    continue
                }
                switch await KIDateitext.lesen(url) {
                case .text(let inhalt):
                    if let sperre = Dateifrage.textSperre(inhalt, claude: claude) {
                        hinweise.append(sperre.satz(name))
                    } else {
                        anhaenge.append(.init(name: name, text: inhalt))
                    }
                case .bild: hinweise.append(String(localized: "„\(name)“ ist ein Bild; dieses Modell liest keine Bilder."))
                case .keinText: hinweise.append(String(localized: "„\(name)“ enthält keinen Text, den die KI lesen kann."))
                case .zuGross: hinweise.append(String(localized: "„\(name)“ ist zu groß für die KI (über 20 MB)."))
                }
            }
            // Auch die Frage selbst geht nur ohne Schlüssel zu Claude.
            var mitKI = anbieter
            if claude, let grund = Cloudsperre.pruefen(frage) {
                hinweise.append(grund.satz)
                mitKI = nil
            }
            if anbieter == nil { hinweise.append(KIPruefung.satz(ki.zustand)) }
            chat.zuDateienFragen(frage, anweisungen: Dateifrage.anweisungen(anhaenge), gelesen: anhaenge.map(\.name),
                                 hinweis: hinweise.isEmpty ? nil : hinweise.joined(separator: " "), anbieter: mitKI)
        }
    }
}

/// Der Text einer Datei für die KI (über `Dateitext` wie die Dateisuche: Text, PDF, Word, RTF); Bilder und Unlesbares nicht.
/// Unbekannte Endungen gehen als Text, wenn sie wie Text aussehen.
enum KIDateitext {
    enum Ergebnis: Equatable, Sendable {
        case text(String)
        case bild
        case keinText
        case zuGross
    }

    nonisolated static let groesste = 20 * 1_024 * 1_024

    @concurrent nonisolated static func lesen(_ url: URL) async -> Ergebnis {
        let werte = try? url.resourceValues(forKeys: [.contentTypeKey, .fileSizeKey, .isDirectoryKey])
        if werte?.isDirectory == true { return .keinText }
        if (werte?.fileSize ?? 0) > groesste { return .zuGross }
        if werte?.contentType?.conforms(to: .image) == true { return .bild }
        var text = Dateitext.lesen(url)
        if text == nil, Dateiart.von(url.path) == nil, let daten = try? Data(contentsOf: url), !daten.prefix(4_096).contains(0) {
            text = String(data: daten, encoding: .utf8) ?? String(data: daten, encoding: .windowsCP1252)
        }
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .keinText }
        return .text(text)
    }
}

/// Unter einer Frage: „Fragt zu …“, unter einer Antwort: „Gelesen: …“.
struct GeleseneDateien: View {
    let namen: [String]
    let eigene: Bool

    var body: some View {
        let liste = namen.joined(separator: ", ")
        Label(eigene ? String(localized: "Fragt zu \(liste)") : String(localized: "Gelesen: \(liste)"), systemImage: "doc.text")
            .font(.caption)
            .opacity(eigene ? 0.85 : 1)
            .foregroundStyle(eigene ? AnyShapeStyle(Color(nsColor: .alternateSelectedControlTextColor)) : AnyShapeStyle(.secondary))
    }
}

/// Über dem Eingabefeld: die Dateien, zu denen die nächste Frage geht; je eine mit „×“, dazu alle entfernen.
struct ChatDateienLeiste: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let chat = model.chat
        if let auswahl = model.dateienFuerFrage {
            VStack(spacing: 0) {
                HStack(spacing: Space.sm) {
                    Text(auswahl.automatisch ? "Die KI sieht:" : "Fragt zu:").foregroundStyle(.secondary)
                    ScrollView(.horizontal) {
                        HStack(spacing: Space.xs) {
                            ForEach(auswahl.urls, id: \.self) { url in
                                HStack(spacing: Space.xs) {
                                    Label(url.lastPathComponent, systemImage: "doc.text").lineLimit(1)
                                    if !auswahl.automatisch {
                                        Button("Entfernen", systemImage: "xmark") { chat.dateien.removeAll { $0 == url } }
                                            .labelStyle(.iconOnly)
                                            .buttonStyle(.borderless)
                                            .help("„\(url.lastPathComponent)“ nicht mehr mitschicken")
                                    }
                                }
                                .padding(.horizontal, Space.sm)
                                .padding(.vertical, Space.xs)
                                .background(.quaternary, in: Capsule())
                            }
                        }
                    }
                    .scrollIndicators(.never)
                    if !auswahl.automatisch {
                        Button("Alle entfernen", systemImage: "xmark.circle.fill") { chat.dateien = [] }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                            .help("Ohne diese Dateien weiterfragen")
                    }
                }
                .font(.callout)
                .padding(.horizontal, Space.lg)
                .padding(.vertical, Space.sm)
                Divider()
            }
        }
    }
}

/// Einstellungen > KI, Abschnitt „Dateien“: wann die KI gewählte Dateien liest, und die privaten Ordner.
struct KIDateienSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var ki = model.ki
        Section {
            Picker("Ausgewählte Dateien der KI zeigen", selection: $ki.einstellungen.dateienZeigen) {
                Text("Nur wenn ich frage").tag(DateienZeigen.nurGefragt)
                Text("Immer, nur KI auf dem Mac").tag(DateienZeigen.immer)
            }
            LabeledContent("Private Ordner") {
                VStack(alignment: .trailing, spacing: Space.xs) {
                    if let wiki = model.wiki.ordner {
                        Text("\(Dateiregeln.privat) im Wiki")
                            .foregroundStyle(.secondary)
                            .help(wiki.appending(path: Dateiregeln.privat).path(percentEncoded: false))
                    }
                    ForEach(ki.einstellungen.privateOrdner, id: \.self) { pfad in
                        HStack(spacing: Space.xs) {
                            Text((pfad as NSString).lastPathComponent).help(pfad)
                            Button("Entfernen", systemImage: "minus.circle") { ki.einstellungen.privateOrdner.removeAll { $0 == pfad } }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .help("„\((pfad as NSString).lastPathComponent)“ ist nicht mehr privat")
                        }
                    }
                    Button("Ordner hinzufügen …") { ordnerWaehlen() }
                }
            }
        } header: {
            Text("Dateien")
        } footer: {
            Text("Keine KI liest die privaten Ordner, Schlüssel und Passwörter. Claude bekommt Dateien nur, wenn du „KI fragen“ wählst.")
                .foregroundStyle(.secondary)
        }
    }

    private func ordnerWaehlen() {
        guard !Store.isOverridden else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Privat machen")
        guard panel.runModal() == .OK else { return }
        let neu = panel.urls.map { $0.path(percentEncoded: false) }.filter { !model.ki.einstellungen.privateOrdner.contains($0) }
        model.ki.einstellungen.privateOrdner += neu
    }
}
