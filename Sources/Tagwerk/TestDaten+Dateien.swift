import AppKit
import TagwerkKit

/// S-095: der Benutzerordner der Seite Dateien im Prüflauf, in /tmp neben APP_STORE (nie der Ordner der Person):
/// Schreibtisch, Dokumente, Downloads und Programme mit ein paar Dateien mit festen Daten, dazu ein Ordner ohne Rechte
/// für den Hinweis „Kein Zugriff“.
extension TestDaten {
    /// Das feste Änderungsdatum der Testdateien: 20. November 2026 gegen Mittag, je Datei anderthalb Stunden früher.
    static let dateienDatum = Date(timeIntervalSince1970: 1_795_168_800)

    static func dateienHeim(_ pfad: String) -> URL {
        let heim = URL(fileURLWithPath: pfad, isDirectory: true)
        let standard = heim.standardizedFileURL.path
        guard standard.hasPrefix("/tmp/") || standard.hasPrefix("/private/tmp/") else { return heim }
        let fm = FileManager.default
        // Ein Ordner ohne Rechte vom letzten Lauf ließe sich sonst nicht wegräumen.
        if let alt = fm.enumerator(atPath: heim.path) {
            for case let teil as String in alt { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: heim.appending(path: teil).path) }
        }
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: heim.appending(path: e("Gesperrt", "Locked")).path)
        try? fm.removeItem(at: heim)
        var nummer = 0
        func datei(_ relativ: String, _ daten: Data = Data("Mothership\n".utf8)) {
            let ziel = heim.appending(path: relativ)
            try? fm.createDirectory(at: ziel.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? daten.write(to: ziel)
            nummer += 1
            try? fm.setAttributes([.modificationDate: dateienDatum.addingTimeInterval(Double(-nummer) * 5_400)], ofItemAtPath: ziel.path)
        }
        func ordner(_ relativ: String) {
            try? fm.createDirectory(at: heim.appending(path: relativ), withIntermediateDirectories: true)
        }
        for o in ["Desktop", "Documents", "Downloads", "Applications"] { ordner(o) }
        let rechnung = e("Rechnung", "Invoice")
        datei("Documents/\(rechnung) 2.pdf", Data(repeating: 37, count: 48_200))
        datei("Documents/\(rechnung) 10.pdf", Data(repeating: 37, count: 51_900))
        datei("Documents/\(e("Übersicht Urlaub", "Holiday plan")).txt", Data(e("Packliste und Zugzeiten", "Packing list and trains").utf8))
        datei("Documents/\(e("Projekte", "Projects"))/\(e("Garten", "Garden")).md", Data("# \(e("Garten", "Garden"))\n".utf8))
        datei("Documents/\(e("Projekte", "Projects"))/\(e("Werkstatt", "Workshop")).md", Data("# \(e("Werkstatt", "Workshop"))\n".utf8))
        datei("Documents/\(e("Fotos", "Photos"))/\(e("Bergsee", "Mountain lake")).png", testbild(farbe: .systemTeal))
        datei("Documents/\(e("Fotos", "Photos"))/\(e("Abendrot", "Sunset")).png", testbild(farbe: .systemOrange))
        for (name, farbe) in [(e("Wiese", "Meadow"), NSColor.systemGreen), (e("Lavendel", "Lavender"), .systemPurple),
                              (e("Kirschblüte", "Cherry blossom"), .systemPink), (e("Nachthimmel", "Night sky"), .systemIndigo)] {
            datei("Documents/\(e("Fotos", "Photos"))/\(name).png", testbild(farbe: farbe, groesse: 256))
        }
        datei("Documents/.DS_Store")
        datei("Desktop/\(e("Notizen", "Notes")).txt")
        datei("Downloads/\(e("Anleitung Router", "Router manual")).pdf", Data(repeating: 1, count: 1_250_000))
        datei("Downloads/\(e("Kontoauszug", "Statement")).csv")
        ordner("Applications/Mothership.app/Contents")
        // Die Ordner selbst bekommen feste Daten (das Anlegen der Dateien hat sie verändert).
        for relativ in ["Documents/\(e("Projekte", "Projects"))", "Documents/\(e("Fotos", "Photos"))", "Applications/Mothership.app"] {
            try? fm.setAttributes([.modificationDate: dateienDatum.addingTimeInterval(-86_400)], ofItemAtPath: heim.appending(path: relativ).path)
        }
        let gesperrt = heim.appending(path: e("Gesperrt", "Locked"))
        ordner(gesperrt.lastPathComponent)
        try? fm.setAttributes([.modificationDate: dateienDatum.addingTimeInterval(-172_800), .posixPermissions: 0],
                              ofItemAtPath: gesperrt.path)
        return heim
    }

    /// Ein kleines Bild in einer Farbe (für die Vorschaubilder, S-096).
    static func testbild(farbe: NSColor, groesse: Int = 64) -> Data {
        let bild = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: groesse, pixelsHigh: groesse, bitsPerSample: 8, samplesPerPixel: 4,
                                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        guard let bild else { return Data() }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bild)
        farbe.setFill()
        NSRect(x: 0, y: 0, width: groesse, height: groesse).fill()
        NSColor.white.withAlphaComponent(0.5).setFill()
        NSBezierPath(ovalIn: NSRect(x: groesse / 4, y: groesse / 4, width: groesse / 2, height: groesse / 2)).fill()
        NSGraphicsContext.restoreGraphicsState()
        return bild.representation(using: .png, properties: [:]) ?? Data()
    }
}
