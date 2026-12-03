import AppKit
import Foundation

/// Eine Notiz in der Liste: was Liste und Suche brauchen, ohne die RTFD-Datei zu laden (Titel, Anfang, Text ohne Formatierung).
public struct NotizInfo: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    /// Der Name in der Liste: der eigene Name, sonst die erste Zeile des Texts.
    public var titel: String
    /// Der Anfang des übrigen Texts, für die Liste.
    public var anfang: String
    public let erstellt: Date
    public var geaendert: Date
    /// Wann die Person sie zuletzt geöffnet hat (für „Letzte Notizen“).
    public var geoeffnet: Date?
    /// Der ganze Text ohne Formatierung, für die Suche (S-018).
    public var volltext: String = ""
    /// Der Name, den die Person der Notiz gegeben hat (S-040); nil: die erste Zeile ist der Name.
    public var eigenerName: String? = nil
}

extension NotizInfo {
    private enum CodingKeys: String, CodingKey { case id, titel, anfang, erstellt, geaendert, geoeffnet, volltext, eigenerName }

    /// Ältere Verzeichnisse ohne `volltext` lesen sich weiter; der Text kommt beim nächsten Sichern dazu.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        titel = try c.decode(String.self, forKey: .titel)
        anfang = try c.decode(String.self, forKey: .anfang)
        erstellt = try c.decode(Date.self, forKey: .erstellt)
        geaendert = try c.decode(Date.self, forKey: .geaendert)
        geoeffnet = try c.decodeIfPresent(Date.self, forKey: .geoeffnet)
        volltext = try c.decodeIfPresent(String.self, forKey: .volltext) ?? ""
        eigenerName = try c.decodeIfPresent(String.self, forKey: .eigenerName)
    }
}

public enum NotizFehler: Error, Equatable {
    case nichtGefunden
    case unlesbar
}

/// Die Notizen in Motherships eigenem Ordner: je Notiz eine RTFD-Datei (öffnet auch in TextEdit und Pages),
/// dazu `notizen.json` mit Titel und Daten. Gelöschte Notizen liegen im Unterordner „Papierkorb“, bis die Person
/// sie mit Rückgängig zurückholt.
@MainActor
public final class Notizablage {
    public let ordner: URL
    /// Zuletzt geänderte zuerst.
    public private(set) var liste: [NotizInfo] = []

    private var verzeichnis: URL { ordner.appendingPathComponent("notizen.json") }
    private var papierkorb: URL { ordner.appendingPathComponent("Papierkorb", isDirectory: true) }

    /// Gelöschte Notizen bleiben so lange im Papierkorb, dann räumt Mothership sie beim Start weg.
    public static let papierkorbTage = 30

    /// Legt den Ordner an, wenn es ihn noch nicht gibt, und liest das Verzeichnis. Fehlt es oder ist es kaputt,
    /// baut Mothership es aus den Notizdateien neu auf; eine Notizdatei ohne Eintrag kommt dazu. So geht keine Notiz verloren.
    public init(ordner: URL, jetzt: Date = .now) throws {
        self.ordner = ordner
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        let dekoder = JSONDecoder()
        dekoder.dateDecodingStrategy = .iso8601
        let gelesen = (try? Data(contentsOf: verzeichnis)).flatMap { try? dekoder.decode([NotizInfo].self, from: $0) } ?? []
        // Nur Einträge, deren Datei es gibt.
        liste = gelesen.filter { FileManager.default.fileExists(atPath: datei($0.id).path) }
        var ergaenzt = liste.count != gelesen.count
        for url in (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        where url.pathExtension == "rtfd" {
            var angaben: NSDictionary?
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent), !liste.contains(where: { $0.id == id }),
                  let text = try? NSAttributedString(url: url, options: [.documentType: NSAttributedString.DocumentType.rtfd],
                                                     documentAttributes: &angaben) else { continue }
            let datum = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? jetzt
            // S-040: der eigene Name steht auch als Titel in der Datei.
            let name = (angaben?[NSAttributedString.DocumentAttributeKey.title] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let (titel, anfang) = Self.titelUndAnfang(text.string, name: name)
            liste.append(NotizInfo(id: id, titel: titel, anfang: anfang, erstellt: datum, geaendert: datum, geoeffnet: nil,
                                   volltext: Self.volltext(text.string), eigenerName: name))
            ergaenzt = true
        }
        // Einträge aus der Zeit vor der Suche in Notizen (S-018) bekommen ihren Suchtext einmal aus der Datei.
        for i in liste.indices where liste[i].volltext.isEmpty {
            guard let text = try? NSAttributedString(url: datei(liste[i].id), options: [.documentType: NSAttributedString.DocumentType.rtfd],
                                                     documentAttributes: nil) else { continue }
            let volltext = Self.volltext(text.string)
            if !volltext.isEmpty { liste[i].volltext = volltext; ergaenzt = true }
        }
        sortieren()
        if ergaenzt { try verzeichnisSichern() }
        papierkorbLeeren(jetzt: jetzt)
    }

    /// Löscht, was länger als `papierkorbTage` im Papierkorb liegt.
    private func papierkorbLeeren(jetzt: Date) {
        let grenze = jetzt.addingTimeInterval(-Double(Self.papierkorbTage) * 86_400)
        for url in (try? FileManager.default.contentsOfDirectory(at: papierkorb, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            let datum = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? jetzt
            if datum < grenze { try? FileManager.default.removeItem(at: url) }
        }
    }

    private func datei(_ id: UUID, in ort: URL? = nil) -> URL {
        (ort ?? ordner).appendingPathComponent("\(id.uuidString).rtfd", isDirectory: true)
    }

    public func info(_ id: UUID) -> NotizInfo? { liste.first { $0.id == id } }

    /// Eine leere Notiz „Neue Notiz“.
    public func neu(jetzt: Date = .now) throws -> NotizInfo {
        let info = NotizInfo(id: UUID(), titel: Self.ohneTitel, anfang: "", erstellt: jetzt, geaendert: jetzt, geoeffnet: jetzt)
        try schreiben(NSAttributedString(string: ""), nach: datei(info.id))
        liste.append(info)
        sortieren()
        try verzeichnisSichern()
        return info
    }

    public static var ohneTitel: String { String(localized: "Neue Notiz") }

    public func laden(_ id: UUID) throws -> NSAttributedString {
        guard info(id) != nil else { throw NotizFehler.nichtGefunden }
        let text: NSAttributedString
        do {
            text = try NSAttributedString(url: datei(id), options: [.documentType: NSAttributedString.DocumentType.rtfd],
                                          documentAttributes: nil)
        } catch {
            throw NotizFehler.unlesbar
        }
        return Self.listenzeichenErgaenzen(text)
    }

    /// Schreibt den Text; Titel und Anfang kommen aus dem Text.
    @discardableResult
    public func sichern(_ id: UUID, _ text: NSAttributedString, jetzt: Date = .now) throws -> NotizInfo {
        guard let i = liste.firstIndex(where: { $0.id == id }) else { throw NotizFehler.nichtGefunden }
        try schreiben(Self.zumSichern(text), nach: datei(id), name: liste[i].eigenerName)
        let (titel, anfang) = Self.titelUndAnfang(text.string, name: liste[i].eigenerName)
        liste[i].titel = titel
        liste[i].anfang = anfang
        liste[i].volltext = Self.volltext(text.string)
        liste[i].geaendert = jetzt
        sortieren()
        try verzeichnisSichern()
        return liste.first { $0.id == id }!
    }

    /// Gibt der Notiz einen eigenen Namen (S-040); ein leerer Name macht wieder die erste Zeile zum Namen.
    /// Ändert weder den Text noch die Reihenfolge der Liste.
    @discardableResult
    public func umbenennen(_ id: UUID, _ name: String, jetzt: Date = .now) throws -> NotizInfo {
        guard let i = liste.firstIndex(where: { $0.id == id }) else { throw NotizFehler.nichtGefunden }
        let sauber = name.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        let neu = sauber.isEmpty ? nil : String(sauber.prefix(80))
        // Der Name steht auch in der Datei (als Titel), damit er ein neu aufgebautes Verzeichnis übersteht;
        // und er zählt als Änderung, damit eine Sicherung ihn zurückbringt.
        let text = try laden(id)
        try schreiben(Self.zumSichern(text), nach: datei(id), name: neu)
        liste[i].eigenerName = neu
        (liste[i].titel, liste[i].anfang) = Self.titelUndAnfang(text.string, name: neu)
        liste[i].geaendert = jetzt
        sortieren()
        try verzeichnisSichern()
        return liste.first { $0.id == id }!
    }

    /// Merkt, wann die Person die Notiz geöffnet hat; ändert die Reihenfolge der Liste nicht.
    public func geoeffnet(_ id: UUID, jetzt: Date = .now) {
        guard let i = liste.firstIndex(where: { $0.id == id }) else { return }
        liste[i].geoeffnet = jetzt
        try? verzeichnisSichern()
    }

    /// Legt die Notiz in den Papierkorb von Mothership; `wiederherstellen` holt sie zurück.
    public func loeschen(_ id: UUID) throws -> NotizInfo {
        guard let i = liste.firstIndex(where: { $0.id == id }) else { throw NotizFehler.nichtGefunden }
        try FileManager.default.createDirectory(at: papierkorb, withIntermediateDirectories: true)
        let ziel = datei(id, in: papierkorb)
        try? FileManager.default.removeItem(at: ziel)
        try FileManager.default.moveItem(at: datei(id), to: ziel)
        // Der Papierkorb zählt ab dem Löschen.
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: ziel.path)
        let info = liste.remove(at: i)
        try verzeichnisSichern()
        return info
    }

    public func wiederherstellen(_ info: NotizInfo) throws {
        try FileManager.default.moveItem(at: datei(info.id, in: papierkorb), to: datei(info.id))
        liste.append(info)
        sortieren()
        try verzeichnisSichern()
    }

    /// Häkchen mit Bild und Rahmen (wie im Editor) schreibt RTFD unter anderem Namen; vor dem Sichern bekommen sie
    /// wieder ihre schlichte Form mit festem Dateinamen, damit Mothership sie beim Laden erkennt.
    static func zumSichern(_ text: NSAttributedString) -> NSAttributedString {
        let kopie = NSMutableAttributedString(attributedString: text)
        kopie.enumerateAttribute(.attachment, in: NSRange(location: 0, length: kopie.length)) { wert, r, _ in
            guard let anhang = wert as? NSTextAttachment, let an = Textformat.istHaekchen(anhang),
                  let bild = anhang.fileWrapper?.regularFileContents else { return }
            let schlicht = Textformat.haekchen(an: an, bild: bild)
            kopie.addAttribute(.attachment, value: schlicht, range: r)
        }
        return kopie
    }

    /// RTF merkt sich Listen, aber nicht ihre sichtbaren Zeichen („\t•\t“). Der Editor braucht sie im Text,
    /// darum kommen sie beim Laden wieder vor jeden Listenabsatz, nummeriert je Liste.
    static func listenzeichenErgaenzen(_ text: NSAttributedString) -> NSAttributedString {
        let ergebnis = NSMutableAttributedString(attributedString: text)
        // Aufeinanderfolgende Absätze mit derselben Art Liste zählen weiter; ein Absatz ohne Liste beendet sie.
        var laufend: (format: NSTextList.MarkerFormat, nummer: Int)?
        var position = 0
        while position < ergebnis.length {
            let absatz = (ergebnis.string as NSString).paragraphRange(for: NSRange(location: position, length: 0))
            if let stil = ergebnis.attribute(.paragraphStyle, at: absatz.location, effectiveRange: nil) as? NSParagraphStyle,
               let liste = stil.textLists.last {
                let nummer = laufend?.format == liste.markerFormat ? laufend!.nummer + 1 : liste.startingItemNumber
                laufend = (liste.markerFormat, nummer)
                let zeichen = "\t\(liste.marker(forItemNumber: nummer))\t"
                let anfang = (ergebnis.string as NSString).substring(with: absatz)
                if !anfang.hasPrefix(zeichen) {
                    let attribute = ergebnis.attributes(at: absatz.location, effectiveRange: nil)
                    ergebnis.insert(NSAttributedString(string: zeichen, attributes: attribute), at: absatz.location)
                    position = absatz.location + absatz.length + (zeichen as NSString).length
                    continue
                }
            } else {
                laufend = nil
            }
            position = absatz.location + Swift.max(absatz.length, 1)
        }
        return ergebnis
    }

    /// Die Zeilen eines Texts ohne Listenzeichen („\t•\t“) und Anhänge (Häkchen, Bilder), leere weggelassen.
    static func zeilen(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { roh in
            let zeile = String(roh).replacingOccurrences(of: "\u{FFFC}", with: "")
            return String(zeile.dropFirst(Textformat.listenzeichenLaenge(zeile))).trimmingCharacters(in: .whitespaces)
        }
        .filter { !$0.isEmpty }
    }

    /// Der Text für die Suche: alle Zeilen, mit Leerzeichen verbunden.
    static func volltext(_ text: String) -> String { zeilen(text).joined(separator: " ") }

    /// Die zuletzt benutzten Notizen, die neueste zuerst: zählt, was später war, Öffnen oder Ändern; nie geöffnete nach
    /// dem letzten Ändern.
    public static func zuletztGeoeffnet(_ liste: [NotizInfo], anzahl: Int) -> [NotizInfo] {
        Array(liste.sorted { benutzt($1) < benutzt($0) }.prefix(anzahl))
    }

    /// Wann eine Notiz zuletzt benutzt wurde: geöffnet oder geändert, was später war.
    public static func benutzt(_ n: NotizInfo) -> Date {
        // Nicht `max` auf Date (stürzt in diesem Werkzeugstand ab, FIXLOG 2026-11-26).
        guard let offen = n.geoeffnet, n.geaendert < offen else { return n.geaendert }
        return offen
    }

    /// „heute“, „gestern“ oder „27. Nov.“
    public static func tagWort(_ datum: Date, jetzt: Date, kalender: Calendar = Monatsraster.kalender()) -> String {
        if kalender.isDate(datum, inSameDayAs: jetzt) { return String(localized: "heute") }
        if let gestern = kalender.date(byAdding: .day, value: -1, to: jetzt), kalender.isDate(datum, inSameDayAs: gestern) { return String(localized: "gestern") }
        return datum.formatted(Date.FormatStyle(locale: Textsprache.locale, calendar: kalender, timeZone: kalender.timeZone).day().month(.abbreviated))
    }

    /// Die RTFD-Datei einer Notiz (für Sicherungen).
    public func dateiURL(_ id: UUID) -> URL { datei(id) }

    /// Übernimmt eine Notiz aus einer Sicherung. Die neue Fassung liegt erst bereit, bevor die alte weicht; die alte
    /// kommt unter eigenem Namen in den Papierkorb und wird nie überschrieben. Geht das Einsetzen schief, kommt die
    /// alte zurück.
    public func uebernehmen(_ info: NotizInfo, datei quelle: URL, jetzt: Date = .now) throws {
        let ziel = datei(info.id)
        let bereit = ordner.appendingPathComponent(".\(info.id.uuidString).uebernahme", isDirectory: true)
        try? FileManager.default.removeItem(at: bereit)
        try FileManager.default.copyItem(at: quelle, to: bereit)
        defer { try? FileManager.default.removeItem(at: bereit) }
        var alteFassung: URL?
        if FileManager.default.fileExists(atPath: ziel.path) {
            try FileManager.default.createDirectory(at: papierkorb, withIntermediateDirectories: true)
            let stempel = Int(jetzt.timeIntervalSince1970)
            let korb = papierkorb.appendingPathComponent("\(info.id.uuidString) ersetzt \(stempel)-\(UUID().uuidString.prefix(4)).rtfd",
                                                       isDirectory: true)
            try FileManager.default.moveItem(at: ziel, to: korb)
            try? FileManager.default.setAttributes([.modificationDate: jetzt], ofItemAtPath: korb.path)
            alteFassung = korb
        }
        do {
            try FileManager.default.moveItem(at: bereit, to: ziel)
        } catch {
            if let alteFassung { try? FileManager.default.moveItem(at: alteFassung, to: ziel) }
            throw error
        }
        liste.removeAll { $0.id == info.id }
        liste.append(info)
        sortieren()
        try verzeichnisSichern()
    }

    /// Erste nicht leere Zeile als Titel (höchstens 80 Zeichen), danach der Anfang des Rests.
    static func titelUndAnfang(_ text: String, name: String? = nil) -> (String, String) {
        let zeilen = zeilen(text)
        // Mit eigenem Namen gehört die erste Zeile zum Anfang (S-040).
        if let name { return (name, String(zeilen.joined(separator: " ").prefix(120))) }
        let titel = zeilen.first.map { String($0.prefix(80)) } ?? ohneTitel
        let anfang = zeilen.dropFirst().joined(separator: " ")
        return (titel, String(anfang.prefix(120)))
    }

    private func schreiben(_ text: NSAttributedString, nach url: URL, name: String? = nil) throws {
        var angaben: [NSAttributedString.DocumentAttributeKey: Any] = [.documentType: NSAttributedString.DocumentType.rtfd]
        if let name { angaben[.title] = name }
        let huelle = try text.fileWrapper(from: NSRange(location: 0, length: text.length), documentAttributes: angaben)
        // Erst daneben schreiben, dann tauschen: ein Absturz mitten im Schreiben lässt die alte Fassung stehen.
        let neu = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).neu", isDirectory: true)
        try? FileManager.default.removeItem(at: neu)
        try huelle.write(to: neu, options: .atomic, originalContentsURL: nil)
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: neu)
        } else {
            try FileManager.default.moveItem(at: neu, to: url)
        }
    }

    private func sortieren() {
        liste.sort { $0.geaendert != $1.geaendert ? $1.geaendert < $0.geaendert : $0.titel < $1.titel }
    }

    private func verzeichnisSichern() throws {
        let enkoder = JSONEncoder()
        enkoder.dateEncodingStrategy = .iso8601
        enkoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enkoder.encode(liste).write(to: verzeichnis, options: .atomic)
    }
}
