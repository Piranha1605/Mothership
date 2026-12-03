import AppKit
import Foundation
import SwiftUI
import TagwerkKit

/// S-086: Artikel aus dem Browser in den Eingang des Wikis. Wege hinein: der Knopf in der Leiste des Browsers
/// (`mothership://eingang?…`, mit Schlüssel), das Dienste-Menü und Ablage > Artikel in den Eingang … Ohne gültigen
/// Schlüssel fragt Mothership erst (eine fremde Seite kann die Adresse auch aufrufen).
@Observable
final class ArtikelEingang {
    /// Das Fenster „Artikel in den Eingang“: Adresse und markierte Stelle; nil, wenn es zu ist.
    var offen: Entwurf?
    /// Ein Artikel wird gerade geholt.
    private(set) var laeuft = false

    struct Entwurf: Equatable {
        var adresse = ""
        var auswahl: String?
        /// Kam von einer Webseite ohne den Schlüssel der Person (nicht von ihrem Knopf).
        var vonWebseite = false
    }
    /// Adressen, die gerade geholt werden (zweimal klicken holt nicht zweimal).
    @ObservationIgnored var inArbeit: Set<URL> = []

    /// Erkennt den Knopf der Person; im Prüflauf ein fester Wert, sonst einmal zufällig erzeugt und gemerkt.
    @ObservationIgnored let schluessel: String
    /// Ein Auftrag, der kam, bevor das Fenster da war (Mothership startet über die Adresse).
    static var wartend: [Artikel.Auftrag] = []
    /// Markierter Text ohne Adresse aus dem Dienste-Menü: das Fenster öffnet mit ihm.
    static var markiert: String?
    /// Eine Adresse `mothership://…`, die Mothership nicht nimmt (ohne https, kein Eingang): sagen statt schweigen.
    static var abgewiesen = false

    init() {
        if Store.isOverridden {
            schluessel = "pruefschluessel"
        } else if let da = Preferences.string(.artikelSchluessel), da.count >= 16 {
            schluessel = da
        } else {
            let neu = (0..<4).map { _ in String(format: "%08x", UInt32.random(in: .min ... .max)) }.joined()
            Preferences.save(neu, for: .artikelSchluessel)
            schluessel = neu
        }
        ArtikelDienst.schluessel = schluessel
    }

    /// Das Lesezeichen für die Leiste des Browsers (zum Ziehen) und sein Text (zum Kopieren).
    var lesezeichen: String { Artikel.lesezeichen(schluessel: schluessel) }
    var lesezeichenAdresse: URL? {
        let erlaubt = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "#%"))
        return lesezeichen.dropFirst("javascript:".count).addingPercentEncoding(withAllowedCharacters: erlaubt)
            .flatMap { URL(string: "javascript:" + $0) }
    }

    /// Ablage > Artikel in den Eingang …: das Fenster, leer (⌘V setzt eine Adresse ein; Mothership liest die
    /// Zwischenablage nicht von selbst).
    func fensterOeffnen() {
        offen = Entwurf()
    }
}

extension AppModel {
    /// Ein Auftrag von außen (Knopf im Browser): mit dem Schlüssel der Person sofort holen, sonst erst fragen.
    func artikelAnnehmen(_ auftrag: Artikel.Auftrag) {
        if auftrag.schluessel == artikel.schluessel {
            Task { await artikelHolen(auftrag.adresse, auswahl: auftrag.auswahl) }
        } else if artikel.offen == nil {
            sidebar = .wiki
            artikel.offen = .init(adresse: auftrag.adresse.absoluteString, auswahl: auftrag.auswahl, vonWebseite: true)
        } else {
            // Ein offenes Fenster ersetzt eine Webseite nie (sonst holte Return eine fremde Adresse).
            return
        }
        if !Store.isOverridden { NSApp.activate() }
    }

    /// Holt den Artikel über die Internet-Pforte, legt ihn als neue Datei in `raw/` und zeigt ihn im Eingang.
    /// Gibt den Pfad zurück, wenn es ging.
    @discardableResult
    func artikelHolen(_ adresse: URL, auswahl: String?) async -> String? {
        guard wiki.zustand == .bereit, let ordner = wiki.ordner else {
            hinweis = String(localized: "Wähle zuerst einen Wiki-Ordner, dann kommen Artikel in seinen Eingang.")
            return nil
        }
        guard Artikel.darfHolen(adresse) else {
            hinweis = String(localized: "Mothership holt Artikel nur über https aus dem Internet, nie aus deinem eigenen Netz.")
            return nil
        }
        guard !artikel.inArbeit.contains(adresse) else { return nil }
        artikel.inArbeit.insert(adresse)
        artikel.laeuftSetzen(true)
        defer {
            artikel.inArbeit.remove(adresse)
            artikel.laeuftSetzen(!artikel.inArbeit.isEmpty)
        }
        let daten: Data
        do {
            daten = try await internet.pforte.anfrage(adresse, zweck: .artikel, was: String(localized: "Artikel: \(adresse.host() ?? "")"))
        } catch InternetFehler.nichtErlaubt {
            hinweis = String(localized: "„Artikel holen“ darf nicht ins Internet. Umstellen unter Einstellungen > Internet.")
            return nil
        } catch {
            hinweis = String(localized: "Der Artikel ließ sich nicht holen. Prüf die Adresse und die Verbindung.")
            return nil
        }
        let html = String(data: daten, encoding: .utf8) ?? String(data: daten, encoding: .windowsCP1252) ?? ""
        guard let gelesen = await Task.detached(operation: { Artikel.lesen(html: html, adresse: adresse) }).value else {
            hinweis = String(localized: "Auf dieser Seite fand Mothership keinen Artikeltext.")
            return nil
        }
        // Nie überschreiben: liegt schon eine Datei mit dem Namen da (die Liste des Wikis kann einen Augenblick alt sein,
        // Syncthing bringt gerade eine), der nächste freie Name.
        var vorhanden = wiki.wiki?.dateien ?? []
        let rohOrdner = ordner.appendingPathComponent("raw", isDirectory: true)
        // `raw` darf keine Verknüpfung nach draußen sein.
        if (try? rohOrdner.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
            hinweis = String(localized: "Der Ordner „raw“ ist eine Verknüpfung. Mothership legt dort nichts ab.")
            return nil
        }
        var datei: Artikel.Datei?
        for _ in 0..<5 {
            let neu = Artikel.datei(titel: gelesen.titel, markdown: gelesen.markdown, adresse: adresse, auswahl: auswahl,
                                    datum: Wikibearbeitung.heute(), vorhanden: vorhanden)
            guard Artikel.neueQuelleErlaubt(neu.pfad) else { return nil }
            let ziel = ordner.appendingPathComponent(neu.pfad)
            do {
                try FileManager.default.createDirectory(at: rohOrdner, withIntermediateDirectories: true)
                try Data(neu.text.utf8).write(to: ziel, options: .withoutOverwriting)
                datei = neu
                break
            } catch let fehler as CocoaError where fehler.code == .fileWriteFileExists {
                vorhanden.append(neu.pfad)
            } catch {
                hinweis = String(localized: "Der Artikel ließ sich nicht in den Eingang legen: \(error.localizedDescription)")
                return nil
            }
        }
        guard let datei else {
            hinweis = String(localized: "Der Artikel ließ sich nicht in den Eingang legen: \(String(localized: "Der Name ist schon vergeben."))")
            return nil
        }
        await wiki.laden()
        sidebar = .wiki
        wiki.gewaehlt = datei.pfad
        hinweis = String(localized: "„\(gelesen.titel.isEmpty ? (adresse.host() ?? "") : gelesen.titel)“ liegt jetzt im Eingang.")
        return datei.pfad
    }
}

extension ArtikelEingang {
    func laeuftSetzen(_ wert: Bool) { laeuft = wert }
}

extension AppModel {
    /// Nimmt die Aufträge an, die vor dem Fenster kamen (vom AppDelegate oder Dienste-Menü).
    func artikelWartendeAnnehmen() {
        let auftraege = ArtikelEingang.wartend
        ArtikelEingang.wartend = []
        for auftrag in auftraege { artikelAnnehmen(auftrag) }
        if ArtikelEingang.abgewiesen {
            ArtikelEingang.abgewiesen = false
            hinweis = String(localized: "Mothership holt Artikel nur über https aus dem Internet, nie aus deinem eigenen Netz.")
        }
        if let text = ArtikelEingang.markiert {
            ArtikelEingang.markiert = nil
            sidebar = .wiki
            artikel.offen = .init(adresse: "", auswahl: text)
            if !Store.isOverridden { NSApp.activate() }
        }
    }
}

/// S-086: Dienste > „An Mothership-Eingang senden“. Die Person wählt den Dienst selbst, darum gilt er wie der Knopf mit
/// Schlüssel: eine Adresse wird gleich geholt. Markierter Text ohne Adresse öffnet das Fenster mit dem Text als Markierung.
final class ArtikelDienst: NSObject {
    static let shared = ArtikelDienst()
    /// Der Schlüssel der Person (vom Modell gesetzt, sobald es da ist).
    static var schluessel: String?

    @objc func inEingangLegen(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let adresse = (pboard.string(forType: .URL) ?? pboard.string(forType: .string))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let adresse, !adresse.contains(" "), let url = URL(string: adresse), Artikel.darfHolen(url) {
            ArtikelEingang.wartend.append(.init(adresse: url, auswahl: nil, schluessel: Self.schluessel))
        } else if let text = pboard.string(forType: .string), !text.isEmpty {
            ArtikelEingang.markiert = String(text.prefix(4000))
        } else {
            error.pointee = String(localized: "Mothership braucht eine Adresse mit https.") as NSString
            return
        }
        AppDelegate.fensterZeigen()
        NotificationCenter.default.post(name: .artikelEingang, object: nil)
    }
}

extension Notification.Name {
    /// S-086: ein Artikel aus dem Browser (Knopf in der Leiste oder Dienste-Menü), vom AppDelegate.
    static let artikelEingang = Notification.Name("Mothership.artikelEingang")
}

/// S-086: das Fenster „Artikel in den Eingang“: Adresse (aus der Zwischenablage oder vom Browser), die markierte Stelle,
/// Return holt den Artikel, Escape bricht ab.
struct ArtikelEingangBlatt: View {
    @Environment(AppModel.self) private var model
    @FocusState private var fokus: Bool
    @State private var zuletzt: ArtikelEingang.Entwurf?

    var body: some View {
        let artikel = model.artikel
        let stand = artikel.offen ?? zuletzt ?? .init()
        let adresse = Binding(get: { stand.adresse }, set: { if artikel.offen != nil { artikel.offen?.adresse = $0 } })
        let url = URL(string: stand.adresse.trimmingCharacters(in: .whitespacesAndNewlines))
        let gueltig = url.map(Artikel.darfHolen) ?? false
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("Artikel in den Eingang").font(.headline)
            Text("Mothership holt die Seite, nimmt den Text ohne Menüs und Werbung und legt ihn in den Eingang deines Wikis.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if stand.vonWebseite {
                Label("Kam von einer Webseite, nicht von deinem Knopf. Prüf die Adresse, bevor du sie holst.", systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Form {
                TextField("Adresse", text: adresse, prompt: Text(verbatim: "https://"))
                    .focused($fokus)
                if let auswahl = stand.auswahl {
                    LabeledContent("Markiert") {
                        Text(auswahl).lineLimit(4).foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.columns)
            if !stand.adresse.isEmpty, !gueltig {
                Text("Nur Adressen mit https im Internet, nie Rechner in deinem eigenen Netz.")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Abbrechen") { artikel.offen = nil }
                    .keyboardShortcut(.cancelAction)
                Button("In den Eingang") {
                    guard artikel.offen != nil, let url, gueltig else { return }
                    let auswahl = stand.auswahl
                    artikel.offen = nil
                    Task { await model.artikelHolen(url, auswahl: auswahl) }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!gueltig || artikel.offen == nil)
            }
        }
        .padding(Space.xl)
        .frame(width: 460)
        .fitsContent()
        // Mit Adresse ruhig öffnen (nichts markiert); ohne Adresse steht der Cursor im Feld.
        .noInitialFocus()
        .onAppear {
            zuletzt = artikel.offen
            fokus = artikel.offen?.adresse.isEmpty != false
        }
        .onChange(of: artikel.offen) { _, neu in if let neu { zuletzt = neu } }
    }
}

/// S-086: Einstellungen > Wiki: der Knopf „In Mothership“ für die Lesezeichenleiste jedes Browsers.
struct ArtikelAbschnitt: View {
    @Environment(AppModel.self) private var model
    @State private var kopiert = false

    var body: some View {
        let artikel = model.artikel
        Section {
            LabeledContent("Lesezeichen") {
                HStack(spacing: Space.sm) {
                    if let url = artikel.lesezeichenAdresse {
                        Label("In Mothership", systemImage: "tray.and.arrow.down")
                            .padding(.horizontal, Space.sm)
                            .padding(.vertical, Space.xs)
                            .background(.quaternary, in: Capsule())
                            .draggable(url)
                            .help("In die Lesezeichenleiste des Browsers ziehen")
                    }
                    Button(kopiert ? "Kopiert" : "Kopieren") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(artikel.lesezeichen, forType: .string)
                        kopiert = true
                    }
                    .help("Den Text des Lesezeichens kopieren, für Browser, die kein Ziehen erlauben")
                }
            }
        } header: {
            Text("Artikel aus dem Browser")
        } footer: {
            Text("Ein Klick auf den Knopf in der Leiste schickt die offene Seite und eine markierte Stelle an Mothership. Mothership holt die Seite selbst, nimmt den Text ohne Menüs und Werbung und legt ihn in den Eingang. Bilder bleiben im Netz. Ohne Lesezeichen: im Browser über Dienste > An Mothership-Eingang senden, oder Ablage > Artikel in den Eingang … mit der Adresse.")
                .foregroundStyle(.secondary)
        }
    }
}
