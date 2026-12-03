import AppKit
import Foundation

/// Die Arten von Listen in der Format-Leiste.
public enum Listenart: String, Sendable, CaseIterable {
    case punkte, nummern, haekchen
}

/// Die Absatzstile der Format-Leiste.
public enum Absatzstil: String, Sendable, CaseIterable, Identifiable {
    case titel, ueberschrift, unterueberschrift, text

    public var id: String { rawValue }

    /// Schriftgröße und Gewicht, wie bei Apples Notizen.
    public var schrift: NSFont {
        switch self {
        case .titel: NSFont.systemFont(ofSize: 26, weight: .bold)
        case .ueberschrift: NSFont.systemFont(ofSize: 20, weight: .bold)
        case .unterueberschrift: NSFont.systemFont(ofSize: 16, weight: .semibold)
        case .text: NSFont.systemFont(ofSize: 14)
        }
    }

    /// Abstand vor und nach dem Absatz, damit Überschriften Luft haben.
    public var abstand: (vor: CGFloat, nach: CGFloat) {
        switch self {
        case .titel: (0, 8)
        case .ueberschrift: (12, 4)
        case .unterueberschrift: (8, 2)
        case .text: (0, 4)
        }
    }
}

/// Fett, kursiv.
public enum Schriftmerkmal: Sendable {
    case fett, kursiv

    var maske: NSFontTraitMask { self == .fett ? .boldFontMask : .italicFontMask }
    var symbolisch: NSFontDescriptor.SymbolicTraits { self == .fett ? .bold : .italic }
}

/// Was die Format-Leiste mit dem Text tut, ohne Oberfläche: Listen, Häkchen, Tabellen, Stile.
@MainActor
public enum Textformat {
    /// Der Dateiname, an dem Mothership ein Häkchen erkennt; er übersteht RTFD.
    public static let haekchenAn = "Haekchen-an.png"
    public static let haekchenAus = "Haekchen-aus.png"

    /// Ein Häkchen als Anhang; `bild` liefert die Grafik (die App zeichnet sie, Tests geben Bytes).
    public static func haekchen(an: Bool, bild: Data) -> NSTextAttachment {
        let huelle = FileWrapper(regularFileWithContents: bild)
        huelle.preferredFilename = an ? haekchenAn : haekchenAus
        return NSTextAttachment(fileWrapper: huelle)
    }

    /// Nil, wenn der Anhang kein Häkchen ist; sonst ob es gesetzt ist. RTFD hängt bei gleichen Namen eine Zahl an
    /// („Haekchen-aus-1.png“); auch die zählen.
    public static func istHaekchen(_ anhang: NSTextAttachment) -> Bool? {
        guard let name = anhang.fileWrapper?.preferredFilename ?? anhang.fileWrapper?.filename else { return nil }
        if name.hasPrefix("Haekchen-an") { return true }
        if name.hasPrefix("Haekchen-aus") { return false }
        return nil
    }

    /// Wie viele Zeichen das Listenzeichen vorn in `zeile` hat („\t•\t“, „\t12.\t“); 0 ohne.
    public static func listenzeichenLaenge(_ zeile: String) -> Int {
        guard zeile.hasPrefix("\t"), let zweites = zeile.dropFirst().firstIndex(of: "\t") else { return 0 }
        return zeile.distance(from: zeile.startIndex, to: zweites) + 1
    }

    /// Ein Absatzstil zum Ändern: der vorhandene oder ein neuer.
    static func veraenderbar(_ stil: Any?) -> NSMutableParagraphStyle {
        ((stil as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
    }

    /// Das Format der nummerierten Liste: „1.“, „2.“ …
    static let nummernFormat = NSTextList.MarkerFormat("{decimal}.")

    /// Schaltet die Liste für alle Absätze, die `bereich` berührt: sind schon alle in dieser Art Liste, endet sie;
    /// sonst werden alle zu dieser Art. Gibt den neuen Bereich der Absätze zurück.
    @discardableResult
    public static func liste(_ text: NSMutableAttributedString, _ bereich: NSRange, _ art: Listenart,
                             haekchenBild: Data = Data()) -> NSRange {
        let ganz = (text.string as NSString).paragraphRange(for: bereich)
        var absaetze: [NSRange] = []
        (text.string as NSString).enumerateSubstrings(in: ganz, options: [.byParagraphs, .substringNotRequired]) { _, _, mit, _ in
            absaetze.append(mit)
        }
        if absaetze.isEmpty { absaetze = [ganz] }
        let schonAlle = absaetze.allSatisfy { self.art(text, $0) == art }
        let liste = NSTextList(markerFormat: art == .nummern ? nummernFormat : .disc, options: 0)
        var laenge = 0
        // Von hinten nach vorn, damit die vorderen Bereiche beim Einfügen stimmen.
        for absatz in absaetze.reversed() {
            var r = absatz
            r.length -= entfernen(text, absatz)
            if !schonAlle {
                let attribute = text.length > r.location ? text.attributes(at: r.location, effectiveRange: nil) : [:]
                switch art {
                case .haekchen:
                    let zeichen = NSMutableAttributedString(attachment: haekchen(an: false, bild: haekchenBild))
                    zeichen.append(NSAttributedString(string: " ", attributes: attribute))
                    text.insert(zeichen, at: r.location)
                    r.length += 2
                case .punkte, .nummern:
                    let stil = veraenderbar(attribute[.paragraphStyle])
                    stil.textLists = [liste]
                    var mitStil = attribute
                    mitStil[.paragraphStyle] = stil
                    let zeichen = "\t\(liste.marker(forItemNumber: 1))\t"
                    text.insert(NSAttributedString(string: zeichen, attributes: mitStil), at: r.location)
                    r.length += (zeichen as NSString).length
                    text.addAttribute(.paragraphStyle, value: stil, range: r)
                }
            }
            laenge += r.length
        }
        nummerieren(text)
        return NSRange(location: ganz.location, length: Swift.min(laenge, text.length - ganz.location))
    }

    /// Welche Art Liste ein Absatz ist; nil ohne Liste.
    static func art(_ text: NSAttributedString, _ absatz: NSRange) -> Listenart? {
        guard absatz.location < text.length else { return nil }
        if let anhang = text.attribute(.attachment, at: absatz.location, effectiveRange: nil) as? NSTextAttachment,
           istHaekchen(anhang) != nil { return .haekchen }
        guard let liste = (text.attribute(.paragraphStyle, at: absatz.location, effectiveRange: nil) as? NSParagraphStyle)?
            .textLists.last else { return nil }
        return liste.markerFormat == nummernFormat ? .nummern : .punkte
    }

    /// Nimmt Listenzeichen oder Häkchen vorn am Absatz weg; gibt zurück, wie viele Zeichen es waren.
    private static func entfernen(_ text: NSMutableAttributedString, _ absatz: NSRange) -> Int {
        switch art(text, absatz) {
        case .haekchen:
            let n = Swift.min(2, absatz.length)
            text.deleteCharacters(in: NSRange(location: absatz.location, length: n))
            return n
        case .punkte, .nummern:
            let inhalt = (text.string as NSString).substring(with: absatz)
            let n = (String(inhalt.prefix(listenzeichenLaenge(inhalt))) as NSString).length
            if n > 0 { text.deleteCharacters(in: NSRange(location: absatz.location, length: n)) }
            let rest = NSRange(location: absatz.location, length: absatz.length - n)
            if rest.length > 0 {
                let stil = veraenderbar(text.attribute(.paragraphStyle, at: absatz.location, effectiveRange: nil))
                stil.textLists = []
                text.addAttribute(.paragraphStyle, value: stil, range: rest)
            }
            return n
        case nil:
            return 0
        }
    }

    /// Nummeriert alle nummerierten Listen neu: aufeinanderfolgende Absätze zählen weiter.
    static func nummerieren(_ text: NSMutableAttributedString) {
        var nummer = 0
        var position = 0
        while position < text.length {
            let absatz = (text.string as NSString).paragraphRange(for: NSRange(location: position, length: 0))
            guard art(text, absatz) == .nummern,
                  let liste = (text.attribute(.paragraphStyle, at: absatz.location, effectiveRange: nil) as? NSParagraphStyle)?.textLists.last
            else {
                nummer = 0
                position = absatz.location + Swift.max(absatz.length, 1)
                continue
            }
            nummer += 1
            let inhalt = (text.string as NSString).substring(with: absatz)
            let soll = "\t\(liste.marker(forItemNumber: nummer))\t"
            let laenge = listenzeichenLaenge(inhalt)
            if laenge > 0 {
                let alt = String(inhalt.prefix(laenge))
                if alt != soll {
                    let attribute = text.attributes(at: absatz.location, effectiveRange: nil)
                    text.replaceCharacters(in: NSRange(location: absatz.location, length: (alt as NSString).length),
                                           with: NSAttributedString(string: soll, attributes: attribute))
                }
            }
            let neu = (text.string as NSString).paragraphRange(for: NSRange(location: absatz.location, length: 0))
            position = neu.location + Swift.max(neu.length, 1)
        }
    }

    /// Setzt den Stil für alle Absätze, die `bereich` berührt; kursiv bleibt kursiv.
    @discardableResult
    public static func stil(_ text: NSMutableAttributedString, _ bereich: NSRange, _ stil: Absatzstil) -> NSRange {
        let absaetze = (text.string as NSString).paragraphRange(for: bereich)
        text.enumerateAttribute(.font, in: absaetze) { wert, r, _ in
            let kursiv = (wert as? NSFont)?.fontDescriptor.symbolicTraits.contains(.italic) == true
            let neu = kursiv ? NSFontManager.shared.convert(stil.schrift, toHaveTrait: .italicFontMask) : stil.schrift
            text.addAttribute(.font, value: neu, range: r)
        }
        // Abstände setzen, Listen und Tabellen im Absatz behalten.
        text.enumerateAttribute(.paragraphStyle, in: absaetze) { wert, r, _ in
            let absatz = veraenderbar(wert)
            absatz.paragraphSpacingBefore = stil.abstand.vor
            absatz.paragraphSpacing = stil.abstand.nach
            text.addAttribute(.paragraphStyle, value: absatz, range: r)
        }
        return absaetze
    }

    /// Welcher Stil an dieser Stelle gilt: nach Größe der Schrift.
    public static func stil(von schrift: NSFont?) -> Absatzstil {
        guard let groesse = schrift?.pointSize else { return .text }
        if !(groesse < 24) { return .titel }
        if !(groesse < 19) { return .ueberschrift }
        if !(groesse < 16) { return .unterueberschrift }
        return .text
    }

    /// Die Schrift mit oder ohne Merkmal; `an` nil schaltet um.
    public static func schrift(_ alt: NSFont, _ merkmal: Schriftmerkmal, an: Bool? = nil) -> NSFont {
        let hat = alt.fontDescriptor.symbolicTraits.contains(merkmal.symbolisch)
        return (an ?? !hat) ? NSFontManager.shared.convert(alt, toHaveTrait: merkmal.maske)
                            : NSFontManager.shared.convert(alt, toNotHaveTrait: merkmal.maske)
    }

    /// Schaltet fett oder kursiv: hat der ganze Bereich es schon, fällt es weg, sonst bekommt er es.
    public static func merkmal(_ text: NSMutableAttributedString, _ bereich: NSRange, _ merkmal: Schriftmerkmal) {
        guard bereich.length > 0 else { return }
        var alle = true
        text.enumerateAttribute(.font, in: bereich) { wert, _, _ in
            if (wert as? NSFont)?.fontDescriptor.symbolicTraits.contains(merkmal.symbolisch) != true { alle = false }
        }
        text.enumerateAttribute(.font, in: bereich) { wert, r, _ in
            text.addAttribute(.font, value: schrift((wert as? NSFont) ?? Absatzstil.text.schrift, merkmal, an: !alle), range: r)
        }
    }

    /// Eine leere Tabelle mit `spalten` × `zeilen` Zellen und dünnem Rahmen, jede Zelle ein Absatz.
    public static func tabelle(spalten: Int, zeilen: Int, attribute: [NSAttributedString.Key: Any]) -> NSAttributedString {
        let tabelle = NSTextTable()
        tabelle.numberOfColumns = spalten
        tabelle.collapsesBorders = true
        let ergebnis = NSMutableAttributedString()
        for zeile in 0..<zeilen {
            for spalte in 0..<spalten {
                let zelle = NSTextTableBlock(table: tabelle, startingRow: zeile, rowSpan: 1, startingColumn: spalte, columnSpan: 1)
                zelle.setWidth(0.5, type: .absoluteValueType, for: .border)
                zelle.setBorderColor(.separatorColor)
                zelle.setWidth(4, type: .absoluteValueType, for: .padding)
                let stil = veraenderbar(attribute[.paragraphStyle])
                stil.textBlocks = [zelle]
                var mitStil = attribute
                mitStil[.paragraphStyle] = stil
                ergebnis.append(NSAttributedString(string: "\n", attributes: mitStil))
            }
        }
        return ergebnis
    }
}
