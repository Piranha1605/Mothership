import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import TagwerkKit

@Suite("S-103 Bildangaben")
struct BildangabenTests {
    @Test func `S-103 Maße, Kamera und Aufnahmedatum aus einem JPEG mit Exif; ohne Bild nil`() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "Bild-\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: url) }
        let kontext = try #require(CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        kontext.setFillColor(red: 1, green: 0.5, blue: 0, alpha: 1)
        kontext.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        let bild = try #require(kontext.makeImage())
        let ziel = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(ziel, bild, [
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "Canon", kCGImagePropertyTIFFModel: "Canon EOS R6"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:11:20 14:30:05"],
        ] as CFDictionary)
        #expect(CGImageDestinationFinalize(ziel))
        let angaben = try #require(Bildangaben.lesen(url))
        #expect(angaben.breite == 40 && angaben.hoehe == 30 && angaben.kamera == "Canon EOS R6")
        let teile = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: try #require(angaben.aufgenommen))
        #expect(teile.year == 2026 && teile.month == 11 && teile.day == 20 && teile.hour == 14 && teile.minute == 30)
        #expect(Bildangaben.kamera(hersteller: "Apple", modell: "iPhone 15") == "Apple iPhone 15")
        #expect(Bildangaben.kamera(hersteller: nil, modell: nil) == nil)
        let text = FileManager.default.temporaryDirectory.appending(path: "Kein-Bild-\(UUID().uuidString).txt")
        try Data("hallo".utf8).write(to: text)
        defer { try? FileManager.default.removeItem(at: text) }
        #expect(Bildangaben.lesen(text) == nil)
    }
}
