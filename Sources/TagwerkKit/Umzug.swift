import Foundation

/// S-042: Was Mothership gespeichert hat, zieht zu Mothership um. Kopiert nur, löscht und überschreibt nie:
/// was am Ziel schon liegt, bleibt; das Alte bleibt liegen, bis die Person es selbst wegräumt.
/// Wohin Einstellungen umziehen: die Einstellungen des Mac, in Tests ein Speicher im Arbeitsspeicher (damit kein
/// Prüflauf Dateien in ~/Library/Preferences hinterlässt).
public protocol Einstellungsziel: AnyObject {
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
    func bool(forKey key: String) -> Bool
}

extension UserDefaults: Einstellungsziel {}

/// Ein Einstellungsziel nur im Arbeitsspeicher, für Tests und den Selbsttest.
public final class Einstellungsspeicher: Einstellungsziel {
    public private(set) var werte: [String: Any] = [:]
    public init(_ werte: [String: Any] = [:]) { self.werte = werte }
    public func object(forKey key: String) -> Any? { werte[key] }
    public func set(_ value: Any?, forKey key: String) { werte[key] = value }
    public func bool(forKey key: String) -> Bool { werte[key] as? Bool ?? false }
}

public enum Umzug {
    /// In den Einstellungen von Mothership: der Umzug ist erledigt (oder es gab nichts umzuziehen).
    public static let fertigSchluessel = "umzug.tagwerk.fertig"
    static let arbeitsname = ".umzug-"

    /// Kopiert aus `alt` nach `neu`, was es dort noch nicht gibt, Ordner für Ordner (ein schon angelegter Ordner wie
    /// „Notizen“ bekommt die fehlenden Dateien dazu); Pakete wie eine Notiz (.rtfd) als Ganzes. Erst unter einem
    /// Arbeitsnamen, dann umbenannt: ein abgebrochener Lauf hinterlässt keine halbe Kopie unter dem richtigen Namen,
    /// und der nächste Lauf macht fertig. Überschreibt nie. Gibt zurück, wie viele Einträge kopiert wurden.
    @discardableResult
    public static func ordnerUebernehmen(von alt: URL, nach neu: URL) throws -> Int {
        let fm = FileManager.default
        guard fm.fileExists(atPath: alt.path) else { return 0 }
        try fm.createDirectory(at: neu, withIntermediateDirectories: true)
        // Reste eines abgebrochenen Laufs weg.
        for rest in (try? fm.contentsOfDirectory(atPath: neu.path)) ?? [] where rest.hasPrefix(arbeitsname) {
            try? fm.removeItem(at: neu.appendingPathComponent(rest))
        }
        var zahl = 0
        for name in try fm.contentsOfDirectory(atPath: alt.path).sorted() where !name.hasPrefix(arbeitsname) {
            let quelle = alt.appendingPathComponent(name), ziel = neu.appendingPathComponent(name)
            var istOrdner: ObjCBool = false
            fm.fileExists(atPath: quelle.path, isDirectory: &istOrdner)
            let paket = ["rtfd", "app", "bundle"].contains(quelle.pathExtension.lowercased())
            if istOrdner.boolValue, !paket {
                var zielOrdner: ObjCBool = false
                if fm.fileExists(atPath: ziel.path, isDirectory: &zielOrdner) {
                    if zielOrdner.boolValue { zahl += try ordnerUebernehmen(von: quelle, nach: ziel) }
                    continue
                }
            } else if fm.fileExists(atPath: ziel.path) {
                continue
            }
            let arbeit = neu.appendingPathComponent(arbeitsname + name)
            try fm.copyItem(at: quelle, to: arbeit)
            try fm.moveItem(at: arbeit, to: ziel)
            zahl += 1
        }
        return zahl
    }

    /// Fenster- und Spaltengrößen behält Mothership, sie gehören zu diesem Bildschirm.
    static func istFenster(_ key: String) -> Bool {
        ["NSWindow Frame", "NSSplitView", "NSToolbar", "NSTableView", "NSOutlineView"].contains { key.hasPrefix($0) }
    }

    /// Übernimmt die Einstellungen von Tagwerk. Beim ersten Start nur, was fehlt; beim Nachholen (`ersetzen`) gewinnen
    /// die von Tagwerk, denn was Mothership bis dahin hatte, waren nur Anfangswerte. Gibt zurück, wie viele es waren.
    @discardableResult
    public static func einstellungenUebernehmen(_ alt: [String: Any], nach ziel: any Einstellungsziel, ersetzen: Bool = false) -> Int {
        var zahl = 0
        for (key, wert) in alt where ziel.object(forKey: key) == nil || (ersetzen && !istFenster(key)) {
            ziel.set(wert, forKey: key)
            zahl += 1
        }
        return zahl
    }
}
