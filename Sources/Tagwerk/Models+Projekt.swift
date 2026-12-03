import AppKit
import Foundation
import TagwerkKit

/// Feintuning 12: was im Fenster „Neues Projekt“ steht.
struct ProjektEntwurf: Equatable {
    var name = ""
    var ziel = ""
}

extension AppModel {
    /// Öffnet „Neues Projekt“. Ohne Wiki geht es nicht: Projekte liegen im Wiki-Ordner.
    func neuesProjekt() {
        guard wiki.zustand == .bereit else {
            sidebar = .wiki
            hinweis = String(localized: "Ein Projekt liegt in deinem Wiki. Wähle zuerst den Ordner deines Wikis.")
            return
        }
        projektEntwurf = ProjektEntwurf()
    }

    func projektAnlegen() {
        guard let entwurf = projektEntwurf else { return }
        guard wiki.projektAnlegen(name: entwurf.name, ziel: entwurf.ziel, undo: Hauptfenster.undo) else { return }
        projektEntwurf = nil
        sidebar = .wiki
        let name = entwurf.name.trimmingCharacters(in: .whitespaces)
        hinweis = String(localized: "Projekt „\(name)“ angelegt: ein Ordner unter files/projekte und eine Seite im Wiki.")
    }

    /// Im Prüflauf: das Skript, das Terminal bekommen hätte (es wird nichts gestartet).
    static var claudeStartImPruefLauf: String?

    /// Öffnet Terminal im Ordner des Projekts und startet dort Claude Code.
    func projektInClaudeCode() {
        guard let relativ = wiki.projektOrdner, let ordner = wiki.adresse(relativ) else { return }
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        let claude: String?
        if Store.isOverridden {
            claude = ClaudeModell.testOrt
        } else {
            let orte = ClaudeAbo.orte(home: FileManager.default.homeDirectoryForCurrentUser.path,
                                      pfad: ProcessInfo.processInfo.environment["PATH"])
            claude = ClaudeAbo.finden(orte) { FileManager.default.isExecutableFile(atPath: $0) }
        }
        guard let claude else {
            hinweis = String(localized: "Claude Code ist auf diesem Mac nicht installiert. Mehr dazu unter Einstellungen > KI.")
            return
        }
        // Ohne Schrägstrich am Ende (ein Ordner-URL hat einen).
        let skript = Projekt.claudeSkript(ordner: (ordner.path(percentEncoded: false) as NSString).standardizingPath, claude: claude)
        if Store.isOverridden {
            Self.claudeStartImPruefLauf = skript
            return
        }
        let datei = FileManager.default.temporaryDirectory.appending(path: "Mothership \((relativ as NSString).lastPathComponent).command")
        do {
            try Data(skript.utf8).write(to: datei)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: datei.path(percentEncoded: false))
            NSWorkspace.shared.open(datei)
        } catch {
            hinweis = String(localized: "Terminal ließ sich nicht öffnen: \(error.localizedDescription)")
        }
    }
}
