import AppKit
import SwiftUI
import TagwerkKit
import UniformTypeIdentifiers

/// Die Verbindung zwischen Format-Leiste, Menü Format und dem Textfeld der Notiz.
/// Jede Änderung läuft über das Textfeld, damit ⌘Z sie zurücknimmt.
@Observable
final class EditorSteuerung {
    /// Der Absatzstil an der Einfügemarke, für die Anzeige in der Leiste.
    private(set) var stil: Absatzstil = .text
    /// Ein neuer Editor holt sich den Fokus, wenn eine Notiz gerade angelegt wurde.
    @ObservationIgnored var fokusAnfordern = false
    /// Die gerade angelegte Notiz beginnt mit dem Stil Titel.
    @ObservationIgnored var neueNotiz = false
    /// Das Blatt „Diagramm“, wenn es offen ist (S-019).
    var diagrammBearbeitung: DiagrammBearbeitung? {
        // Jedes Öffnen des Blatts beginnt mit leerem „Mit KI beschreiben“.
        didSet { if diagrammBearbeitung?.id != oldValue?.id, diagrammBearbeitung != nil { diagrammKI = DiagrammKIModell() } }
    }
    /// „Mit KI beschreiben“ im offenen Diagramm-Blatt (S-027).
    private(set) var diagrammKI = DiagrammKIModell()
    /// Ohne offene Notiz sagt das Menü Format, was zu tun ist.
    @ObservationIgnored var ohneEditor: () -> Void = {}

    @ObservationIgnored weak var textfeld: NSTextView?
    @ObservationIgnored var notiz: UUID?
    @ObservationIgnored var geaendert: (UUID, NSAttributedString) -> Void = { _, _ in }

    /// Das Textfeld der offenen Notiz; ohne meldet es sich mit einem Hinweis.
    private var feld: NSTextView? {
        if let textfeld, notiz != nil { return textfeld }
        ohneEditor()
        return nil
    }

    func auswahlGeaendert() {
        guard let feld = textfeld else { return }
        let ort = feld.selectedRange().location
        let schrift = ort < feld.textStorage?.length ?? 0
            ? feld.textStorage?.attribute(.font, at: ort, effectiveRange: nil) as? NSFont
            : feld.typingAttributes[.font] as? NSFont
        let neu = Textformat.stil(von: schrift)
        if neu != stil { stil = neu }
    }

    /// Ändert den Text über eine Regel aus TagwerkKit, mit Rückgängig.
    private func aendern(_ name: String, _ regel: (NSMutableAttributedString, NSRange) -> NSRange?) {
        guard let feld, let speicher = feld.textStorage else { return }
        let auswahl = feld.selectedRange()
        let absaetze = (speicher.string as NSString).paragraphRange(for: auswahl)
        let kopie = NSMutableAttributedString(attributedString: speicher.attributedSubstring(from: absaetze))
        let neu = regel(kopie, NSRange(location: auswahl.location - absaetze.location, length: auswahl.length))
        Haekchenbild.ausrichten(kopie)
        guard feld.shouldChangeText(in: absaetze, replacementString: kopie.string) else { return }
        speicher.replaceCharacters(in: absaetze, with: kopie)
        feld.didChangeText()
        feld.undoManager?.setActionName(name)
        if let neu { feld.setSelectedRange(NSRange(location: absaetze.location + neu.location, length: neu.length)) }
        auswahlGeaendert()
    }

    func stil(_ stil: Absatzstil) {
        aendern(stil.name) { text, bereich in Textformat.stil(text, bereich, stil) }
        textfeld?.typingAttributes[.font] = stil.schrift
    }

    /// Ein neuer Absatz nach einer Überschrift ist wieder Text (wie in Pages).
    func nachZeilenumbruch() {
        guard let feld = textfeld, let speicher = feld.textStorage else { return }
        let ort = feld.selectedRange().location
        guard ort > 0, ort <= speicher.length else { return }
        let vorige = (speicher.string as NSString).paragraphRange(for: NSRange(location: ort - 1, length: 0))
        let schrift = speicher.attribute(.font, at: vorige.location, effectiveRange: nil) as? NSFont
        if Textformat.stil(von: schrift) != .text, ort == speicher.length || (speicher.string as NSString).character(at: ort) == 10 {
            feld.typingAttributes[.font] = Absatzstil.text.schrift
            let absatz = NSMutableParagraphStyle()
            absatz.paragraphSpacing = Absatzstil.text.abstand.nach
            feld.typingAttributes[.paragraphStyle] = absatz
        }
    }

    func merkmal(_ merkmal: Schriftmerkmal) {
        guard let feld else { return }
        if feld.selectedRange().length == 0 {
            // Ohne Auswahl gilt es für das, was als Nächstes getippt wird.
            feld.typingAttributes[.font] = Textformat.schrift((feld.typingAttributes[.font] as? NSFont) ?? Absatzstil.text.schrift, merkmal)
            return
        }
        aendern(merkmal == .fett ? String(localized: "Fett") : String(localized: "Kursiv")) { text, bereich in
            Textformat.merkmal(text, bereich, merkmal)
            return bereich
        }
    }

    func unterstreichen() {
        feld?.underline(nil)
    }

    func liste(_ art: Listenart) {
        aendern(art.name) { text, bereich in Textformat.liste(text, bereich, art, haekchenBild: Haekchenbild.png(an: false)) }
    }

    /// Setzt oder löscht das Häkchen im Absatz der Einfügemarke.
    func haekchenUmschalten() {
        guard let feld, let speicher = feld.textStorage else { return }
        let absatz = (speicher.string as NSString).paragraphRange(for: feld.selectedRange())
        guard absatz.length > 0, let anhang = speicher.attribute(.attachment, at: absatz.location, effectiveRange: nil) as? NSTextAttachment
        else { return }
        haekchenUmschalten(anhang, bei: absatz.location)
    }

    /// Ein Klick auf ein Häkchen schaltet es um.
    func haekchenUmschalten(_ anhang: NSTextAttachment, bei ort: Int) {
        guard let an = Textformat.istHaekchen(anhang), let feld = textfeld, let speicher = feld.textStorage else { return }
        let bereich = NSRange(location: ort, length: 1)
        let neu = NSMutableAttributedString(attachment: Textformat.haekchen(an: !an, bild: Haekchenbild.png(an: !an)))
        Haekchenbild.ausrichten(neu)
        neu.addAttributes(speicher.attributes(at: ort, effectiveRange: nil).filter { $0.key != .attachment },
                          range: NSRange(location: 0, length: neu.length))
        guard feld.shouldChangeText(in: bereich, replacementString: neu.string) else { return }
        speicher.replaceCharacters(in: bereich, with: neu)
        feld.didChangeText()
        feld.undoManager?.setActionName(an ? String(localized: "Häkchen entfernen") : String(localized: "Häkchen setzen"))
    }

    /// Gesprochenes an der Einfügemarke (S-029), mit Leerzeichen davor, wenn nötig; ⌘Z nimmt es zurück.
    func einfuegen(_ text: String) {
        // Ist die Notiz nicht mehr offen, gibt es keine Stelle für den Text (die Person hat gewechselt).
        guard let feld, let speicher = feld.textStorage else { return }
        let stelle = feld.selectedRange()
        let davor = stelle.location > 0 ? (speicher.string as NSString).substring(with: NSRange(location: stelle.location - 1, length: 1)) : ""
        let neu = (davor.isEmpty || davor == " " || davor == "\n" ? "" : " ") + text
        // Ein eigener Schritt für ⌘Z: nur das Gesprochene, nicht das Getippte davor.
        feld.breakUndoCoalescing()
        feld.insertText(neu, replacementRange: stelle)
        feld.undoManager?.setActionName(String(localized: "Sprechen"))
    }

    func tabelleEinfuegen() {
        guard let feld, let speicher = feld.textStorage else { return }
        let ort = (speicher.string as NSString).paragraphRange(for: feld.selectedRange())
        // Am Anfang des nächsten Absatzes, damit der aktuelle Text erhalten bleibt.
        let ziel = feld.selectedRange().location == ort.location ? ort.location : ort.location + ort.length
        var tabelle = Textformat.tabelle(spalten: 3, zeilen: 2, attribute: [.font: Absatzstil.text.schrift])
        if ziel == speicher.length, speicher.length > 0, !speicher.string.hasSuffix("\n") {
            let mitUmbruch = NSMutableAttributedString(string: "\n", attributes: [.font: Absatzstil.text.schrift])
            mitUmbruch.append(tabelle)
            tabelle = mitUmbruch
        }
        let bereich = NSRange(location: ziel, length: 0)
        guard feld.shouldChangeText(in: bereich, replacementString: tabelle.string) else { return }
        speicher.replaceCharacters(in: bereich, with: tabelle)
        feld.didChangeText()
        feld.undoManager?.setActionName(String(localized: "Tabelle einfügen"))
        feld.setSelectedRange(NSRange(location: ziel + (tabelle.string.hasPrefix("\n") ? 1 : 0), length: 0))
    }

    /// Diagramm einfügen…: öffnet das Blatt mit einem ersten Kästchen. Ist es schon offen, bleibt es, wie es ist.
    func diagrammEinfuegen() {
        guard diagrammBearbeitung == nil, feld != nil, let notiz else { return }
        diagrammBearbeitung = DiagrammBearbeitung(diagramm: .neu(), notiz: notiz, anhang: nil)
    }

    /// Diagramm mit KI zeichnen…: dasselbe Blatt, das Feld „Mit KI beschreiben“ hat gleich den Fokus (S-027).
    func diagrammMitKI() {
        guard diagrammBearbeitung == nil, feld != nil, let notiz else { return }
        diagrammBearbeitung = DiagrammBearbeitung(diagramm: .neu(), notiz: notiz, anhang: nil, mitKI: true)
    }

    /// Doppelklick auf ein Diagramm in der Notiz.
    func diagrammBearbeiten(_ anhang: NSTextAttachment) {
        guard diagrammBearbeitung == nil, let notiz, let diagramm = DiagrammAnhang.diagramm(anhang) else { return }
        diagrammBearbeitung = DiagrammBearbeitung(diagramm: diagramm, notiz: notiz, anhang: anhang)
    }

    /// „Fertig“ im Blatt: setzt das Diagramm ein oder ersetzt das alte, mit Rückgängig. Nil heißt „Abbrechen“.
    func diagrammUebernehmen(_ bearbeitung: DiagrammBearbeitung?) {
        diagrammBearbeitung = nil
        guard let bearbeitung, let feld, let speicher = feld.textStorage else { return }
        // Hat die Person inzwischen eine andere Notiz geöffnet, gehört das Diagramm nicht hierher.
        guard notiz == bearbeitung.notiz else { return ohneEditor() }
        let neu = NSMutableAttributedString(attachment: DiagrammAnhang.anhang(bearbeitung.diagramm))
        let bereich: NSRange
        if let alt = bearbeitung.anhang {
            // Den Anhang dort finden, wo er jetzt steht.
            var ort: Int?
            speicher.enumerateAttribute(.attachment, in: NSRange(location: 0, length: speicher.length)) { wert, r, stop in
                if (wert as AnyObject?) === alt { ort = r.location; stop.pointee = true }
            }
            guard let ort else { return }
            bereich = NSRange(location: ort, length: 1)
            neu.addAttributes(speicher.attributes(at: ort, effectiveRange: nil).filter { $0.key != .attachment },
                              range: NSRange(location: 0, length: neu.length))
        } else {
            // Ein neues Diagramm steht in einem eigenen Absatz hinter der Auswahl; die Auswahl bleibt.
            bereich = NSRange(location: NSMaxRange(feld.selectedRange()), length: 0)
            let schlicht: [NSAttributedString.Key: Any] = [.font: Absatzstil.text.schrift, .paragraphStyle: NSParagraphStyle.default]
            neu.addAttributes(schlicht, range: NSRange(location: 0, length: neu.length))
            neu.append(NSAttributedString(string: "\n", attributes: schlicht))
            if bereich.location > 0, (speicher.string as NSString).character(at: bereich.location - 1) != 10 {
                neu.insert(NSAttributedString(string: "\n", attributes: schlicht), at: 0)
            }
        }
        guard feld.shouldChangeText(in: bereich, replacementString: neu.string) else { return }
        speicher.replaceCharacters(in: bereich, with: neu)
        feld.didChangeText()
        feld.undoManager?.setActionName(bearbeitung.anhang == nil ? String(localized: "Diagramm einfügen") : String(localized: "Diagramm ändern"))
        feld.window?.makeFirstResponder(feld)
    }

    /// Bild einfügen…: ein Bild vom Mac wählen.
    func bildEinfuegen() {
        guard let feld, let fenster = feld.window else { return }
        let auswahl = NSOpenPanel()
        auswahl.allowedContentTypes = [.image]
        auswahl.allowsMultipleSelection = false
        auswahl.message = String(localized: "Wähle ein Bild für die Notiz.")
        auswahl.prompt = String(localized: "Einfügen")
        auswahl.beginSheetModal(for: fenster) { antwort in
            guard antwort == .OK, let url = auswahl.url, let daten = try? Data(contentsOf: url) else { return }
            self.bildEinfuegen(daten, name: url.lastPathComponent)
        }
    }

    func bildEinfuegen(_ daten: Data, name: String) {
        guard let feld = textfeld else { return }
        let huelle = FileWrapper(regularFileWithContents: daten)
        huelle.preferredFilename = name
        let anhang = NSTextAttachment(fileWrapper: huelle)
        feld.insertText(NSAttributedString(attachment: anhang), replacementRange: feld.selectedRange())
    }
}

extension Absatzstil {
    var name: String {
        switch self {
        case .titel: String(localized: "Titel")
        case .ueberschrift: String(localized: "Überschrift")
        case .unterueberschrift: String(localized: "Unterüberschrift")
        case .text: String(localized: "Text")
        }
    }

    /// ⌃⌘1, ⌃⌘2, ⌃⌘3, ⌃⌘0.
    var taste: KeyEquivalent {
        switch self {
        case .titel: "1"
        case .ueberschrift: "2"
        case .unterueberschrift: "3"
        case .text: "0"
        }
    }
}

extension Listenart {
    var name: String {
        switch self {
        case .punkte: String(localized: "Liste")
        case .nummern: String(localized: "Nummerierte Liste")
        case .haekchen: String(localized: "Häkchen-Liste")
        }
    }

    var symbol: String {
        switch self {
        case .punkte: "list.bullet"
        case .nummern: "list.number"
        case .haekchen: "checklist"
        }
    }

    /// ⇧⌘7, ⇧⌘9, ⇧⌘L wie in Apples Notizen.
    var taste: KeyEquivalent {
        switch self {
        case .punkte: "7"
        case .nummern: "9"
        case .haekchen: "l"
        }
    }
}

/// Die Grafik der Häkchen, aus SF Symbols gezeichnet. Die Farbe steckt fest im Bild (RTFD speichert Bilder):
/// ein mittleres Grau ist hell und dunkel lesbar, das gesetzte Häkchen in Systemblau.
enum Haekchenbild {
    static let groesse = NSSize(width: 16, height: 16)

    static func png(an: Bool) -> Data {
        let symbol = NSImage(systemSymbolName: an ? "checkmark.square.fill" : "square", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .medium)
                .applying(.init(paletteColors: [an ? NSColor(srgbRed: 0, green: 0.48, blue: 1, alpha: 1)
                                                   : NSColor(srgbRed: 0.56, green: 0.56, blue: 0.58, alpha: 1)])))
        let bild = NSImage(size: Self.groesse, flipped: false) { rahmen in
            symbol?.draw(in: rahmen.insetBy(dx: 1, dy: 1))
            return true
        }
        return bild.png ?? Data()
    }

    /// Setzt Häkchen auf die Schriftlinie, über eine eigene Zelle. Nicht über `image`: das löscht den Dateinamen,
    /// an dem Mothership das Häkchen erkennt (FIXLOG 2026-11-27).
    static func ausrichten(_ text: NSMutableAttributedString) {
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { wert, _, _ in
            guard let anhang = wert as? NSTextAttachment, let an = Textformat.istHaekchen(anhang),
                  let bild = NSImage(data: png(an: an)) else { return }
            anhang.attachmentCell = HaekchenZelle(imageCell: bild)
        }
    }
}

/// Zeichnet ein Häkchen 16 × 16 groß und drei Punkt unter der Schriftlinie, damit es neben dem Text sitzt.
final class HaekchenZelle: NSTextAttachmentCell {
    nonisolated override func cellSize() -> NSSize { NSSize(width: 16, height: 16) }
    nonisolated override func cellBaselineOffset() -> NSPoint { NSPoint(x: 0, y: -3) }
}

/// Das Textfeld der Notiz: Apples NSTextView mit TextKit 1, weil nur das Tabellen kann.
struct NotizEditor: NSViewRepresentable {
    let id: UUID
    let modell: NotizenModell
    /// Steigt, wenn die Notiz von außen ersetzt wurde; der Editor lädt dann neu.
    var ladeNummer = 0

    func makeCoordinator() -> Koordinator { Koordinator(steuerung: modell.steuerung) }

    func makeNSView(context: Context) -> NSScrollView {
        let feld = NSTextView(usingTextLayoutManager: false)
        feld.isRichText = true
        feld.importsGraphics = true
        feld.allowsUndo = true
        feld.allowsImageEditing = false
        feld.usesFontPanel = true
        feld.usesAdaptiveColorMappingForDarkAppearance = true
        feld.drawsBackground = true
        feld.backgroundColor = .textBackgroundColor
        feld.textContainerInset = NSSize(width: Space.xxl, height: Space.xl)
        feld.isVerticallyResizable = true
        feld.isHorizontallyResizable = false
        feld.autoresizingMask = [.width]
        feld.textContainer?.widthTracksTextView = true
        feld.typingAttributes = [.font: Absatzstil.text.schrift]
        feld.setAccessibilityLabel(String(localized: "Text der Notiz"))
        feld.delegate = context.coordinator
        let rolle = NSScrollView()
        rolle.hasVerticalScroller = true
        rolle.documentView = feld
        rolle.drawsBackground = false
        context.coordinator.feld = feld
        return rolle
    }

    func updateNSView(_ rolle: NSScrollView, context: Context) {
        let k = context.coordinator
        guard k.id != id || k.ladeNummer != ladeNummer, let feld = k.feld else { return }
        k.id = id
        k.ladeNummer = ladeNummer
        k.laedt = true
        let text = NSMutableAttributedString(attributedString: modell.text(id))
        Haekchenbild.ausrichten(text)
        DiagrammAnhang.zeichnen(text)
        feld.textStorage?.setAttributedString(text)
        k.laedt = false
        // Jede Notiz hat ihren eigenen Rückgängig-Verlauf.
        k.rueckgaengig = UndoManager()
        feld.breakUndoCoalescing()
        feld.setSelectedRange(NSRange(location: 0, length: 0))
        let steuerung = modell.steuerung
        steuerung.textfeld = feld
        steuerung.notiz = id
        if steuerung.neueNotiz {
            steuerung.neueNotiz = false
            let absatz = NSMutableParagraphStyle()
            absatz.paragraphSpacing = Absatzstil.titel.abstand.nach
            feld.typingAttributes = [.font: Absatzstil.titel.schrift, .paragraphStyle: absatz]
        } else {
            feld.typingAttributes = [.font: Absatzstil.text.schrift]
        }
        let fokus = steuerung.fokusAnfordern
        steuerung.fokusAnfordern = false
        // Beobachteten Zustand erst nach dieser Aktualisierung ändern, nicht mitten darin.
        DispatchQueue.main.async {
            steuerung.auswahlGeaendert()
            if fokus { Self.fokusSetzen(feld, versuche: 10) }
        }
    }

    /// Den Fokus ins Feld; hängt es noch nicht im Fenster, kurz darauf noch einmal (eine neue Notiz baut den Editor
    /// gerade erst auf).
    static func fokusSetzen(_ feld: NSTextView, versuche: Int) {
        if let fenster = feld.window {
            fenster.makeFirstResponder(feld)
        } else if versuche > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { fokusSetzen(feld, versuche: versuche - 1) }
        }
    }

    static func dismantleNSView(_ rolle: NSScrollView, coordinator: Koordinator) {
        // Hatte das alte Feld den Fokus (der Editor wird neu aufgebaut), bekommt ihn das neue.
        if let feld = coordinator.feld, feld.window?.firstResponder === feld { coordinator.steuerung.fokusAnfordern = true }
        if coordinator.steuerung.textfeld === coordinator.feld { coordinator.steuerung.textfeld = nil }
    }

    final class Koordinator: NSObject, NSTextViewDelegate {
        let steuerung: EditorSteuerung
        weak var feld: NSTextView?
        var id: UUID?
        var ladeNummer = 0
        var laedt = false
        var rueckgaengig = UndoManager()

        init(steuerung: EditorSteuerung) { self.steuerung = steuerung }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.insertNewline(_:)) {
                textView.insertNewline(nil)
                steuerung.nachZeilenumbruch()
                return true
            }
            return false
        }

        func textDidChange(_ notification: Notification) {
            guard !laedt, let id, let feld else { return }
            steuerung.geaendert(id, NSAttributedString(attributedString: feld.attributedString()))
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            steuerung.auswahlGeaendert()
        }

        func undoManager(for view: NSTextView) -> UndoManager? { rueckgaengig }

        func textView(_ textView: NSTextView, doubleClickedOn cell: any NSTextAttachmentCellProtocol, in cellFrame: NSRect,
                      at charIndex: Int) {
            if let anhang = cell.attachment, DiagrammAnhang.diagramm(anhang) != nil {
                steuerung.diagrammBearbeiten(anhang)
            }
        }

        func textView(_ textView: NSTextView, clickedOn cell: any NSTextAttachmentCellProtocol, in cellFrame: NSRect, at charIndex: Int) {
            if let anhang = cell.attachment { steuerung.haekchenUmschalten(anhang, bei: charIndex) }
        }
    }
}
