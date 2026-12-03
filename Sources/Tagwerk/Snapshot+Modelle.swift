import AppKit
import KIFinderKit

/// Bilder der Seite Modelle (S-044 bis S-047): `modelle-alle`, `modelle-programm`, `modelle-info`, `modelle-leer`,
/// `modelle-papierkorb-frage`, `modelle-ganzer-mac` (läuft) und `modelle-ganzer-mac-fertig`, `modelle-vollzugriff` und
/// `modelle-schmal` (kleinste Fensterbreite mit Info). `APP_SNAPSHOT_PAGES=modelle` macht nur diese; `settings-modelle` kommt
/// mit den Einstellungen. Was ein Bild ändert (Suchordner, Zugriff), legt es danach zurück, damit hell und dunkel gleich sind.
extension Snapshot {
    static func modelleBilder(model: AppModel, dir: String, mode: String, only: Set<String>?) async {
        let namen = ["modelle-alle", "modelle-programm", "modelle-info", "modelle-leer", "modelle-papierkorb-frage",
                     "modelle-ganzer-mac", "modelle-vollzugriff", "modelle-schmal"]
        func gewollt(_ name: String) -> Bool { only == nil || only?.contains("modelle") == true || only?.contains(name) == true }
        guard namen.contains(where: gewollt) else { return }
        let modelle = model.modelle
        await modelle.scanFinished()
        let spalteVorher = model.rechteSpalte
        model.showsRightColumn = true
        model.rechteSpalte = .info
        modelle.seite = .alle
        modelle.selection = nil
        model.rechteSpalte = .info

        if gewollt("modelle-alle") {
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/modelle-alle-\(mode).png")
        }
        if gewollt("modelle-programm") {
            modelle.seite = .programm(.ollama)
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/modelle-programm-\(mode).png")
            modelle.seite = .alle
        }
        if gewollt("modelle-info") {
            modelle.selection = modelle.result.models.first { $0.name == "llama3.3:70b" }?.id
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/modelle-info-\(mode).png")
        }
        if gewollt("modelle-schmal"), let fenster = Hauptfenster.fenster {
            let vorher = fenster.frame
            var rahmen = vorher
            rahmen.size.width = fenster.frameRect(forContentRect: NSRect(origin: .zero, size: fenster.contentMinSize)).width
            fenster.setFrame(rahmen, display: true)
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/modelle-schmal-\(mode).png")
            fenster.setFrame(vorher, display: true)
            try? await Task.sleep(for: .seconds(0.5))
        }
        if gewollt("modelle-papierkorb-frage"), let qwen = modelle.result.models.first(where: { $0.name == "qwen3:32b" }) {
            modelle.selection = qwen.id
            modelle.askToTrash()
            await modelle.trashFinished()
            // Das Blatt fährt animiert herein; screencapture zeigt ein Blatt im Hintergrund nicht, darum gezeichnet.
            try? await Task.sleep(for: .seconds(2.5))
            if let blatt = Hauptfenster.fenster?.attachedSheet { zeichnen(blatt, nach: "\(dir)/modelle-papierkorb-frage-\(mode).png") }
            else { print("SNAPSHOT no sheet for modelle-papierkorb-frage") }
            modelle.trashQuestion = nil
            try? await Task.sleep(for: .seconds(0.8))
        }
        modelle.selection = nil
        if gewollt("modelle-vollzugriff") {
            ModellFixture.seedMissingAccess(accessHome: modelle.accessHome)
            modelle.rescan()
            await modelle.scanFinished()
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/modelle-vollzugriff-\(mode).png")
            ModellFixture.grantAccess(accessHome: modelle.accessHome)
            modelle.rescan()
            await modelle.scanFinished()
        }
        let ordnerVorher = modelle.folderSettings
        if gewollt("modelle-ganzer-mac") {
            modelle.searchWholeMac()
            try? await Task.sleep(for: .seconds(1.5))
            capture(to: "\(dir)/modelle-ganzer-mac-\(mode).png")
            await modelle.wholeMac.finished()
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/modelle-ganzer-mac-fertig-\(mode).png")
            modelle.wholeMac.closeMessage()
            modelle.ordnerEinstellungen(ordnerVorher)
            await modelle.scanFinished()
        }
        if gewollt("modelle-leer") {
            var aus = ordnerVorher
            aus.off = Set(modelle.searchFolders.map(\.key))
            modelle.ordnerEinstellungen(aus)
            await modelle.scanFinished()
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/modelle-leer-\(mode).png")
            modelle.ordnerEinstellungen(ordnerVorher)
            await modelle.scanFinished()
        }
        modelle.seite = nil
        model.sidebar = .startseite
        model.rechteSpalte = spalteVorher
        try? await Task.sleep(for: .seconds(0.5))
    }
}
