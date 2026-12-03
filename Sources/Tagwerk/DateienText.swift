import AppKit
import SwiftUI
import TagwerkKit

/// Feintuning 13: eine Text- oder Markdown-Datei im Editor in der Mitte der Seite Dateien, wie die CSV-Tabelle (S-106).
/// ⌘S sichert im selben Zeichensatz; wer das Dokument verlässt, sichert automatisch wie in TextEdit. Markdown hat eine
/// Vorschau (⌃⌘P). Word und Excel öffnen weiter mit ihrem Programm.
@Observable
final class TextDokument {
    let url: URL
    let art: Dokumentart
    private(set) var datei: Textdatei
    /// Was im Editor steht.
    var text: String
    /// Markdown: Vorschau statt Editor.
    var vorschau = false {
        didSet { if MenuState.shared.dateienVorschau != vorschau { MenuState.shared.dateienVorschau = vorschau } }
    }
    /// Zählt hoch, wenn der Text von außen neu kommt (dann liest der Editor ihn neu).
    private(set) var stand = 0
    @ObservationIgnored var melden: (String) -> Void = { _ in }
    @ObservationIgnored var erlaubt: ([URL]) -> Bool = { _ in true }

    init(url: URL, datei: Textdatei) {
        self.url = url
        self.datei = datei
        text = datei.text
        art = Dokumentart(endung: url.pathExtension)
    }

    var geaendert: Bool { text != datei.text }
    var istMarkdown: Bool { art == .markdown }

    /// Kurz, was für eine Datei es ist: „Markdown · 12 Zeilen · UTF-8“.
    var beschreibung: String {
        let zeilen = Textdatei(text: text).zeilen
        let artName = istMarkdown ? String(localized: "Markdown") : String(localized: "Text")
        return String(localized: "\(artName) · \(zeilen) Zeilen · \(datei.zeichensatz)")
    }

    static func lesen(_ url: URL) async throws -> Textdatei {
        try await Task.detached {
            try Textdatei(daten: Data(contentsOf: url))
        }.value
    }

    /// Text von außen (Selbsttest, Einsetzen): der Editor liest ihn neu.
    func ersetzen(_ neu: String) {
        text = neu
        stand += 1
    }

    /// ⌘S: im selben Zeichensatz sichern. Ohne Änderung passiert nichts.
    @discardableResult
    func sichern() -> Bool {
        guard geaendert else { return true }
        guard erlaubt([url]) else {
            melden(DateienModell.nurTestordner)
            return false
        }
        var neu = datei
        neu.text = text
        do {
            try neu.daten().write(to: url, options: .atomic)
            datei = neu
            return true
        } catch Textdatei.Fehler.zeichensatz {
            melden(String(localized: "„\(url.lastPathComponent)“ enthält Zeichen, die \(datei.zeichensatz) nicht kennt. Nimm sie heraus, dann lässt sich die Datei sichern."))
            return false
        } catch {
            melden(String(localized: "„\(url.lastPathComponent)“ ließ sich nicht sichern: \(error.localizedDescription)"))
            return false
        }
    }
}

extension DateienModell {
    /// Öffnet die Datei im Editor; zu groß oder kein Text: mit dem Standardprogramm.
    func textOeffnen(_ url: URL) async {
        dokumentSchliessen()
        let groesse = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard groesse <= Textdatei.groesste else { return mitProgrammOeffnen(url, programm: nil) }
        do {
            let gelesen = try await TextDokument.lesen(url)
            let dokument = TextDokument(url: url, datei: gelesen)
            dokument.melden = { [weak self] text in self?.melden(text) }
            dokument.erlaubt = { [weak self] urls in self?.imPruefLaufErlaubt(urls) ?? false }
            textDokument = dokument
        } catch {
            mitProgrammOeffnen(url, programm: nil)
        }
    }

    /// Zurück zum Ordner; Änderungen werden gesichert. Die Datei bleibt gewählt.
    func textSchliessen() {
        guard let offen = textDokument else { return }
        offen.sichern()
        textDokument = nil
        if eintraege.contains(where: { $0.url == offen.url }) { auswahl = [offen.url] }
    }

    /// Ein Dokument (Tabelle, Text, PDF) ist in der Mitte offen.
    var dokumentOffen: Bool { tabelle != nil || textDokument != nil || pdfDokument != nil }

    /// Was offen ist, sichern und schließen.
    func dokumentSchliessen() {
        tabelleSchliessen()
        textSchliessen()
        pdfSchliessen()
    }

    /// Die Datei des offenen Dokuments.
    var offenesDokument: URL? { tabelle?.url ?? textDokument?.url ?? pdfDokument?.url }

    static func istText(_ url: URL) -> Bool { Dokumentart(endung: url.pathExtension).bearbeitbar }
}

/// Über dem Editor: Name, was für eine Datei, bei Markdown Bearbeiten oder Vorschau, Export, Sichern, Fertig.
struct DateienTextLeiste: View {
    @Environment(AppModel.self) private var model
    @Bindable var dokument: TextDokument

    var body: some View {
        let dateien = model.dateien
        VStack(alignment: .leading, spacing: Space.sm) {
            DokumentKopf(url: dokument.url, bearbeitet: dokument.geaendert) {
                DateienExportMenue(url: dokument.url)
                Button("Sichern") { dokument.sichern() }
                    .disabled(!dokument.geaendert)
                    .help("Im selben Zeichensatz sichern (⌘S)")
                Button("Fertig") { dateien.textSchliessen() }
                    .help("Zurück zum Ordner; Änderungen werden gesichert")
            }
            HStack(spacing: Space.sm) {
                if dokument.istMarkdown {
                    Picker("Ansicht", selection: $dokument.vorschau) {
                        Text("Bearbeiten").tag(false)
                        Text("Vorschau").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .help("Zwischen Bearbeiten und Vorschau wechseln (⌃⌘P)")
                }
                Spacer(minLength: Space.sm)
                Text(dokument.beschreibung)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
    }
}

/// Die erste Zeile über einem Dokument: Symbol und Name (kürzt in der Mitte), „Bearbeitet“, rechts die Knöpfe.
struct DokumentKopf<Knoepfe: View>: View {
    let url: URL
    let bearbeitet: Bool
    @ViewBuilder let knoepfe: Knoepfe

    var body: some View {
        HStack(spacing: Space.sm) {
            Label {
                Text(url.lastPathComponent).font(.headline).lineLimit(1).truncationMode(.middle)
            } icon: {
                DateiSymbol(url: url, groesse: 16)
            }
            .help(url.lastPathComponent)
            if bearbeitet {
                Text("Bearbeitet").foregroundStyle(.secondary).fixedSize()
            }
            Spacer(minLength: Space.sm)
            HStack(spacing: Space.sm) { knoepfe }
                .fixedSize()
        }
    }
}

/// Der Editor; bei Markdown wahlweise die Vorschau wie im Wiki.
struct DateienTextAnsicht: View {
    let dokument: TextDokument

    var body: some View {
        VStack(spacing: 0) {
            DateienTextLeiste(dokument: dokument)
            Divider()
            if dokument.istMarkdown && dokument.vorschau {
                WikiLeser(pfad: dokument.url.path, titel: dokument.url.deletingPathExtension().lastPathComponent,
                          bloecke: Markdown.bloecke(dokument.text))
            } else {
                DateienTextEditor(dokument: dokument, stand: dokument.stand)
                    .accessibilityLabel("Text von \(dokument.url.lastPathComponent)")
            }
        }
    }
}

/// Das Textfeld: Text und Quelltext in fester Schrift, Markdown in der Schrift des Wiki-Editors. Suchen mit ⌘F.
/// Ein eigenes Rückgängig je Dokument (es geht mit dem Dokument).
struct DateienTextEditor: NSViewRepresentable {
    let dokument: TextDokument
    let stand: Int

    func makeCoordinator() -> Koordinator { Koordinator(dokument: dokument) }

    func makeNSView(context: Context) -> NSScrollView {
        let rolle = NSTextView.scrollableTextView()
        rolle.drawsBackground = false
        guard let feld = rolle.documentView as? NSTextView else { return rolle }
        feld.delegate = context.coordinator
        feld.allowsUndo = true
        feld.isRichText = false
        feld.importsGraphics = false
        feld.usesFindBar = true
        feld.isIncrementalSearchingEnabled = true
        feld.drawsBackground = false
        feld.isAutomaticQuoteSubstitutionEnabled = false
        feld.isAutomaticDashSubstitutionEnabled = false
        feld.isAutomaticTextReplacementEnabled = false
        feld.isAutomaticSpellingCorrectionEnabled = false
        feld.isAutomaticTextCompletionEnabled = false
        feld.font = dokument.istMarkdown ? WikiTextView.schrift : NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        feld.textContainerInset = NSSize(width: Space.xl, height: Space.lg)
        feld.string = dokument.text
        context.coordinator.stand = stand
        return rolle
    }

    func updateNSView(_ rolle: NSScrollView, context: Context) {
        guard let feld = rolle.documentView as? NSTextView, context.coordinator.stand != stand else { return }
        context.coordinator.stand = stand
        feld.string = dokument.text
        context.coordinator.rueckgaengig.removeAllActions()
    }

    final class Koordinator: NSObject, NSTextViewDelegate {
        let dokument: TextDokument
        var stand = 0
        let rueckgaengig = UndoManager()
        init(dokument: TextDokument) { self.dokument = dokument }

        func undoManager(for view: NSTextView) -> UndoManager? { rueckgaengig }

        func textDidChange(_ notification: Notification) {
            guard let feld = notification.object as? NSTextView else { return }
            dokument.text = feld.string
        }
    }
}
