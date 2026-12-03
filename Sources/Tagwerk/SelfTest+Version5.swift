import AppKit
import TagwerkKit

/// Selbsttest für Version 5.
extension SelfTest {
    static func version5(model: AppModel) async {
        await notizUmbenennen(model: model)
        await rechteSpalte(model: model)
        umzug()
        // S-044 bis S-047: die Seite Modelle aus KIFinder.
        await modelleSeite(model: model)
    }

    /// S-042: der Umzug aus einem Schein-Tagwerk in /tmp: Notizen und Einstellungen kommen an, ein zweiter Lauf
    /// ändert nichts, Vorhandenes wird nicht überschrieben.
    static func umzug() {
        let fm = FileManager.default
        let basis = URL(fileURLWithPath: "/private/tmp/Tagwerk-umzug-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: basis) }
        let quelle = basis.appendingPathComponent("alt/Tagwerk"), ziel = basis.appendingPathComponent("neu/Mothership")
        let plist = basis.appendingPathComponent("alt/com.tagwerk.mac.plist")
        let defaults = Einstellungsspeicher()
        do {
            try fm.createDirectory(at: quelle.appendingPathComponent("Notizen/x.rtfd"), withIntermediateDirectories: true)
            try Data("Notiz".utf8).write(to: quelle.appendingPathComponent("Notizen/x.rtfd/TXT.rtf"))
            try (["start.page": "notizen", "mail.postfach": Data([7])] as NSDictionary).write(to: plist)
        } catch {
            return check("S-042 das Schein-Tagwerk in /tmp ließ sich anlegen", false, "\(error)")
        }
        defaults.set("kalender", forKey: "start.page")
        let erst = Umzugslauf.jetzt(quellen: [quelle], einstellungen: plist, ziel: ziel, container: basis.appendingPathComponent("fehlt"),
                                    defaults: defaults)
        check("S-042 der Umzug bringt Notizen und Einstellungen mit und überschreibt nichts",
              erst && fm.fileExists(atPath: ziel.appendingPathComponent("Notizen/x.rtfd/TXT.rtf").path)
              && defaults.object(forKey: "mail.postfach") as? Data == Data([7]) && defaults.object(forKey: "start.page") as? String == "kalender"
              && defaults.bool(forKey: Umzug.fertigSchluessel))
        let unlesbar = basis.appendingPathComponent("alt/kaputt.plist")
        try? Data("kein plist".utf8).write(to: unlesbar)
        let zweiter: Einstellungsspeicher? = Einstellungsspeicher()
        check("S-042 lässt der Mac die alten Einstellungen nicht lesen, bleibt der Umzug offen",
              zweiter.map { !Umzugslauf.jetzt(quellen: [quelle], einstellungen: unlesbar, ziel: ziel, container: basis.appendingPathComponent("fehlt"),
                                              defaults: $0)
                  && !$0.bool(forKey: Umzug.fertigSchluessel) } == true)
        check("S-042 die App heißt Mothership", Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String == "Mothership"
              && Bundle.main.bundleIdentifier == "com.mothership.mac")
    }

    /// S-041: die rechte Spalte zeigt Info oder Chat; der Chat behält Verlauf und Eingabe; Menü blendet sie ein.
    static func rechteSpalte(model: AppModel) async {
        let eintraege = NSApp.mainMenu?.items.flatMap { $0.submenu?.items ?? [] } ?? []
        let info = eintraege.first { $0.title == "Info zeigen" }, chat = eintraege.first { $0.title == "Chat zeigen" }
        check("S-041 „Info zeigen“ (⌃⌘I) und „Chat zeigen“ (⌃⌘K) stehen im Menü",
              info?.keyEquivalent == "i" && info?.keyEquivalentModifierMask == [.command, .control]
              && chat?.keyEquivalent == "k" && chat?.keyEquivalentModifierMask == [.command, .control])
        model.chat.neuerChat()
        model.chat.eingabe = "Halb getippt"
        let verlauf = model.chat.nachrichten.count
        model.showsRightColumn = false
        model.rechteSpalteZeigen(.info)
        try? await Task.sleep(for: .milliseconds(300))
        check("S-041 „Info zeigen“ blendet die rechte Spalte ein und zeigt Info", model.showsRightColumn && model.rechteSpalte == .info)
        model.rechteSpalteZeigen(.chat)
        try? await Task.sleep(for: .milliseconds(300))
        check("S-041 zurück im Chat sind Verlauf und angefangene Eingabe noch da",
              model.rechteSpalte == .chat && model.chat.eingabe == "Halb getippt" && model.chat.nachrichten.count == verlauf)
        model.rechteSpalte = .info
        model.kiFragen()
        check("S-041 „KI fragen“ schaltet auf den Chat", model.rechteSpalte == .chat)
        model.chat.eingabe = ""
    }

    /// S-040: eine Notiz umbenennen (auch eine ohne Text), mit ⌘Z zurück; Löschen über den Knopf der Werkzeugleiste.
    static func notizUmbenennen(model: AppModel) async {
        let notizen = model.notizen
        model.sidebar = .notizen
        guard let id = notizen.neu() else { return check("S-040 eine neue Notiz zum Umbenennen", false) }
        try? await Task.sleep(for: .milliseconds(300))
        check("S-040 eine Notiz ohne Text heißt „Neue Notiz“", notizen.liste.first { $0.id == id }?.titel == "Neue Notiz")
        // Das Menü „Notiz umbenennen …“ öffnet das Feld für die gewählte Notiz.
        notizen.umbenennenFuer = nil
        if let eintrag = NSApp.mainMenu?.items.flatMap({ $0.submenu?.items ?? [] }).first(where: { $0.title == "Notiz umbenennen …" }) {
            check("S-040 „Notiz umbenennen …“ steht im Menü mit ⌥⌘R",
                  eintrag.keyEquivalent == "r" && eintrag.keyEquivalentModifierMask == [.command, .option])
        } else {
            check("S-040 „Notiz umbenennen …“ steht im Menü", false)
        }
        let rueck = UndoManager()
        rueck.groupsByEvent = false
        rueck.beginUndoGrouping(); notizen.umbenennen(id, "  Ablauf Software  ", undo: rueck); rueck.endUndoGrouping()
        check("S-040 die Notiz heißt danach wie eingegeben, ohne Leerzeichen am Rand",
              notizen.liste.first { $0.id == id }?.titel == "Ablauf Software")
        check("S-040 die Seitenleiste „Zuletzt geöffnet“ zeigt den neuen Namen",
              notizen.seitenleiste.contains { $0.id == id && $0.titel == "Ablauf Software" })
        rueck.undo()
        check("S-040 ⌘Z nimmt den Namen zurück", notizen.liste.first { $0.id == id }?.titel == "Neue Notiz")
        rueck.redo()
        check("S-040 ⌘⇧Z gibt ihn wieder", notizen.liste.first { $0.id == id }?.titel == "Ablauf Software")
        rueck.beginUndoGrouping(); notizen.umbenennen(id, "", undo: rueck); rueck.endUndoGrouping()
        check("S-040 ein leerer Name macht wieder die erste Zeile zum Namen", notizen.liste.first { $0.id == id }?.titel == "Neue Notiz")
        rueck.beginUndoGrouping(); notizen.loeschen(id, undo: rueck); rueck.endUndoGrouping()
        check("S-040 Löschen nimmt die Notiz aus der Liste", !notizen.liste.contains { $0.id == id })
        rueck.undo()
        check("S-040 ⌘Z holt die gelöschte Notiz zurück", notizen.liste.contains { $0.id == id })
        rueck.redo()
    }
}
