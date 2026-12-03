import Foundation
import ImageIO

/// S-103: was Info zu einem Bild zeigt (Galerie): Maße in Pixeln, Kamera, Aufnahmedatum. Liest nur den Kopf der Datei.
public struct Bildangaben: Equatable, Sendable {
    public let breite: Int
    public let hoehe: Int
    /// „Hersteller Modell“ (ohne doppelten Hersteller), nil ohne Angabe.
    public let kamera: String?
    /// Aus den Exif-Daten (Ortszeit der Kamera), nil ohne Angabe.
    public let aufgenommen: Date?

    /// nil, wenn die Datei kein Bild ist, das macOS lesen kann.
    public static func lesen(_ url: URL) -> Bildangaben? {
        guard let quelle = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(quelle) > 0,
              let werte = CGImageSourceCopyPropertiesAtIndex(quelle, 0, nil) as? [CFString: Any],
              let breite = werte[kCGImagePropertyPixelWidth] as? Int, let hoehe = werte[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        let tiff = werte[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let exif = werte[kCGImagePropertyExifDictionary] as? [CFString: Any]
        // Gedreht aufgenommen (Ausrichtung 5 bis 8): Breite und Höhe wie angezeigt.
        let gedreht = ((werte[kCGImagePropertyOrientation] as? Int) ?? 1) >= 5
        return Bildangaben(breite: gedreht ? hoehe : breite, hoehe: gedreht ? breite : hoehe,
                           kamera: kamera(hersteller: tiff?[kCGImagePropertyTIFFMake] as? String, modell: tiff?[kCGImagePropertyTIFFModel] as? String),
                           aufgenommen: (exif?[kCGImagePropertyExifDateTimeOriginal] as? String).flatMap(datum))
    }

    /// „Canon“ und „Canon EOS R6“ ergibt „Canon EOS R6“, „Apple“ und „iPhone 15“ ergibt „Apple iPhone 15“.
    static func kamera(hersteller: String?, modell: String?) -> String? {
        let h = hersteller?.trimmingCharacters(in: .whitespaces) ?? ""
        let m = modell?.trimmingCharacters(in: .whitespaces) ?? ""
        if m.isEmpty { return h.isEmpty ? nil : h }
        if h.isEmpty || m.lowercased().hasPrefix(h.lowercased()) { return m }
        return "\(h) \(m)"
    }

    /// Exif schreibt „2026:11:20 14:30:05“ ohne Zeitzone: als Ortszeit lesen.
    static func datum(_ text: String) -> Date? {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = .current
        format.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return format.date(from: text)
    }
}
