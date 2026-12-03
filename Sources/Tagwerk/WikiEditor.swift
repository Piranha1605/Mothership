import AppKit
import SwiftUI
import TagwerkKit

/// S-069: der schlichte Editor für eine Wiki-Seite: Markdown mit dezenter Hervorhebung (Überschriften fett, Wikilinks in der
/// Akzentfarbe, Code in fester Schrift). Nach `[[` schlägt er Seiten vor (Liste des Mac: Pfeiltasten, Return, Escape).
/// ⌘S sichert sofort; Escape beendet das Bearbeiten, wenn keine Vorschläge offen sind. ⌘Z nimmt Tippen zurück.
struct WikiEditor: NSViewRepresentable {
    let wiki: WikiModell
    /// Zählt hoch, wenn der Text von außen neu kommt (andere Fassung übernommen).
    let neu: Int
    /// S-075: zu dieser Zeile springen (Klick in der Gliederung).
    var sprung: Int?

    func makeCoordinator() -> Koordinator { Koordinator(wiki: wiki) }

    func makeNSView(context: Context) -> NSScrollView {
        let rolle = NSScrollView()
        rolle.hasVerticalScroller = true
        rolle.drawsBackground = false
        let eigen = WikiTextView(frame: .zero)
        eigen.minSize = .zero
        eigen.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        eigen.isVerticallyResizable = true
        eigen.isHorizontallyResizable = false
        eigen.autoresizingMask = [.width]
        eigen.textContainer?.widthTracksTextView = true
        eigen.drawsBackground = false
        eigen.wiki = wiki
        eigen.delegate = context.coordinator
        eigen.allowsUndo = true
        eigen.isRichText = false
        eigen.importsGraphics = false
        eigen.usesFindBar = true
        eigen.isAutomaticQuoteSubstitutionEnabled = false
        eigen.isAutomaticDashSubstitutionEnabled = false
        eigen.isAutomaticTextReplacementEnabled = false
        eigen.isAutomaticSpellingCorrectionEnabled = false
        eigen.isAutomaticTextCompletionEnabled = false
        eigen.font = WikiTextView.schrift
        eigen.textContainerInset = NSSize(width: Space.xl, height: Space.lg)
        eigen.string = wiki.entwurf
        eigen.hervorheben()
        rolle.documentView = eigen
        context.coordinator.stand = neu
        // Fokus am Anfang des Texts, damit gleich getippt werden kann.
        DispatchQueue.main.async {
            eigen.window?.makeFirstResponder(eigen)
            eigen.setSelectedRange(NSRange(location: 0, length: 0))
        }
        return rolle
    }

    func updateNSView(_ rolle: NSScrollView, context: Context) {
        guard let text = rolle.documentView as? WikiTextView else { return }
        if context.coordinator.stand != neu {
            context.coordinator.stand = neu
            text.string = wiki.entwurf
            text.hervorheben()
            // Ein neuer Text: was vorher rückgängig zu machen war, gilt nicht mehr.
            context.coordinator.rueckgaengig.removeAllActions()
        }
        // S-075: erst nach einem neuen Text springen, damit die Zeile im richtigen Text liegt.
        if let sprung {
            // Den Sprung erst nach diesem Durchgang zurücksetzen (nicht während SwiftUI zeichnet).
            DispatchQueue.main.async { wiki.sprungZeile = nil }
            let zeichen = text.string as NSString
            var anfang = 0
            for _ in 0..<sprung where anfang < zeichen.length {
                anfang = NSMaxRange(zeichen.lineRange(for: NSRange(location: anfang, length: 0)))
            }
            let ziel = NSRange(location: min(anfang, zeichen.length), length: 0)
            text.setSelectedRange(ziel)
            // Die Zeile oben zeigen (mit dem Rand des Editors darüber), nicht nur irgendwo sichtbar; am Textende reicht sichtbar.
            if ziel.location < zeichen.length, let layout = text.layoutManager, let behaelter = text.textContainer {
                layout.ensureLayout(for: behaelter)
                let glyphen = layout.glyphRange(forCharacterRange: NSRange(location: ziel.location, length: 1), actualCharacterRange: nil)
                let rahmen = layout.boundingRect(forGlyphRange: glyphen, in: behaelter)
                text.scroll(NSPoint(x: 0, y: max(0, rahmen.minY + text.textContainerOrigin.y - text.textContainerInset.height)))
            } else {
                text.scrollRangeToVisible(ziel)
            }
            text.window?.makeFirstResponder(text)
        }
    }

    final class Koordinator: NSObject, NSTextViewDelegate {
        let wiki: WikiModell
        var stand = 0
        /// Ein eigenes Rückgängig für den Editor (nicht das des Fensters), wie bei den Notizen.
        let rueckgaengig = UndoManager()
        init(wiki: WikiModell) { self.wiki = wiki }

        func undoManager(for view: NSTextView) -> UndoManager? { rueckgaengig }

        func textDidChange(_ notification: Notification) {
            guard let text = notification.object as? WikiTextView else { return }
            text.hervorheben()
            // Während die Vorschlagsliste offen ist, steht halb Gewähltes im Text: noch nicht sichern.
            wiki.entwurfGeaendert(text.string, sichernPlanen: !text.vorschlaegeOffen)
            text.vorschlagenWennLink()
        }

        func textView(_ textView: NSTextView, completions words: [String], forPartialWordRange charRange: NSRange,
                      indexOfSelectedItem index: UnsafeMutablePointer<Int>?) -> [String] {
            guard let text = textView as? WikiTextView, let link = text.offenerLink else { return [] }
            index?.pointee = 0
            return wiki.vorschlaege(link.eingabe)
        }
    }
}

/// Das Textfeld des Editors.
final class WikiTextView: NSTextView {
    static let schrift = NSFont.systemFont(ofSize: NSFont.systemFontSize + 1)
    weak var wiki: WikiModell?
    /// Die Liste der Vorschläge ist offen (Escape schließt dann sie, nicht den Editor).
    private(set) var vorschlaegeOffen = false
    /// Während ein Vorschlag eingesetzt wird, öffnet die Liste nicht neu.
    private var setztEin = false

    /// Ein offenes `[[` vor der Schreibmarke.
    var offenerLink: (anfang: Int, eingabe: String)? {
        Wikibearbeitung.offenerLink(string, bis: selectedRange().location)
    }

    /// Nach `[[` und beim Weitertippen darin die Vorschläge zeigen.
    func vorschlagenWennLink() {
        // Im Bilder-Lauf nie: die Liste wartet auf eine Taste, die im Hintergrund nicht kommt.
        guard !Snapshot.requested, !setztEin, !vorschlaegeOffen, selectedRange().length == 0, offenerLink != nil, !(wiki?.vorschlaege(offenerLink?.eingabe ?? "").isEmpty ?? true)
        else { return }
        vorschlaegeOffen = true
        complete(nil)
    }

    override var rangeForUserCompletion: NSRange {
        guard let link = offenerLink else { return super.rangeForUserCompletion }
        return NSRange(location: link.anfang, length: selectedRange().location - link.anfang)
    }

    /// Return übernimmt den Vorschlag und schließt den Link mit `]]`.
    override func insertCompletion(_ word: String, forPartialWordRange charRange: NSRange, movement: Int, isFinal flag: Bool) {
        setztEin = true
        defer { setztEin = false }
        super.insertCompletion(word, forPartialWordRange: charRange, movement: movement, isFinal: flag)
        guard flag else { return }
        vorschlaegeOffen = false
        // Abgebrochen (Escape): nichts weiter.
        guard movement != NSTextMovement.cancel.rawValue else { return }
        let ende = selectedRange().location
        let rest = (string as NSString).substring(from: ende)
        if !rest.hasPrefix("]]") { insertText("]]", replacementRange: selectedRange()) }
        // Jetzt ist der Link fertig: sichern wie nach jedem Tippen.
        wiki?.entwurfGeaendert(string)
        wiki?.sichernSpaeter()
    }

    override func cancelOperation(_ sender: Any?) {
        if vorschlaegeOffen {
            vorschlaegeOffen = false
            super.cancelOperation(sender)
        } else {
            wiki?.bearbeitenBeenden()
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // ⌘S: jetzt sichern.
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, event.charactersIgnoringModifiers == "s" {
            wiki?.sichern()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// Dezente Hervorhebung: Überschriften fett, Wikilinks in der Akzentfarbe, Code in fester Schrift.
    func hervorheben() {
        guard let speicher = textStorage else { return }
        let ganz = NSRange(location: 0, length: speicher.length)
        let text = speicher.string as NSString
        speicher.beginEditing()
        speicher.setAttributes([.font: Self.schrift, .foregroundColor: NSColor.labelColor], range: ganz)
        text.enumerateSubstrings(in: ganz, options: .byLines) { zeile, bereich, _, _ in
            guard let zeile else { return }
            if zeile.hasPrefix("#") {
                let ebene = zeile.prefix { $0 == "#" }.count
                let groesse = Self.schrift.pointSize + CGFloat(max(0, 4 - ebene)) * 2
                speicher.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: groesse), range: bereich)
            } else if zeile.hasPrefix("---") && bereich.location == 0 {
                speicher.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: bereich)
            }
        }
        for (muster, wert) in Self.muster {
            for treffer in muster.matches(in: speicher.string, range: ganz) {
                for (schluessel, inhalt) in wert { speicher.addAttribute(schluessel, value: inhalt, range: treffer.range) }
            }
        }
        speicher.endEditing()
    }

    private static let muster: [(NSRegularExpression, [NSAttributedString.Key: Any])] = [
        (try! NSRegularExpression(pattern: #"!?\[\[[^\]\n]*\]\]"#), [.foregroundColor: NSColor.controlAccentColor]),
        (try! NSRegularExpression(pattern: "`[^`\\n]+`"),
         [.font: NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)]),
        (try! NSRegularExpression(pattern: "```[\\s\\S]*?```"),
         [.font: NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular),
          .foregroundColor: NSColor.secondaryLabelColor]),
    ]
}
