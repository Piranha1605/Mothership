import AppKit
import Foundation
import TagwerkKit

/// Selbsttest für Feintuning 12: Neues Projekt, Claude Code im Ordner, Schnellauswahl des Chats. Teil von version8.
extension SelfTest {
    static func projektUndSchnellauswahl(model: AppModel) async {
        let wiki = model.wiki
        let undo = UndoManager()
        model.neuesProjekt()
        check("Feintuning 12 „Neues Projekt“ öffnet das Fenster", model.projektEntwurf != nil)
        model.projektEntwurf = ProjektEntwurf(name: "Gartenhaus bauen", ziel: "Bis Mai steht das Haus")
        let plan = wiki.projektPlan(name: "Gartenhaus bauen", ziel: "Bis Mai steht das Haus")
        check("Feintuning 12 das Fenster zeigt vorab den Ordner", plan?.ordner == "files/projekte/gartenhaus-bauen")
        let geklappt = wiki.projektAnlegen(name: "Gartenhaus bauen", ziel: "Bis Mai steht das Haus", undo: undo)
        model.projektEntwurf = nil
        await lange { wiki.gewaehlt == "wiki/projekte/gartenhaus-bauen.md" }
        var istOrdner: ObjCBool = false
        let ordnerDa = wiki.adresse("files/projekte/gartenhaus-bauen").map {
            FileManager.default.fileExists(atPath: $0.path(percentEncoded: false), isDirectory: &istOrdner)
        } ?? false
        check("Feintuning 12 Anlegen schafft den Ordner unter files/projekte", geklappt && ordnerDa && istOrdner.boolValue)
        let text = wiki.adresse("wiki/projekte/gartenhaus-bauen.md").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        check("Feintuning 12 und eine Wiki-Seite mit Ziel, Ordner und nächsten Schritten",
              text.contains("**Ziel:** Bis Mai steht das Haus") && text.contains("`files/projekte/gartenhaus-bauen`")
                  && text.contains("## Nächste Schritte"))
        check("Feintuning 12 die Seite steht im Inhaltsverzeichnis unter „Projekte“",
              wiki.indexText().contains("## Projekte\n- [[gartenhaus-bauen]] — Bis Mai steht das Haus"))
        check("Feintuning 12 die Seite ist gewählt und nicht im Editor (ein Überblick, kein leeres Blatt)",
              wiki.gewaehlt == "wiki/projekte/gartenhaus-bauen.md" && !wiki.bearbeitet)
        check("Feintuning 12 Ablage > „Projekt in Claude Code öffnen“ geht nur auf einer Projektseite",
              MenuState.shared.wikiProjekt && wiki.projektOrdner == "files/projekte/gartenhaus-bauen")
        let vorherClaude = ClaudeModell.testOrt
        ClaudeModell.testOrt = nil
        model.hinweis = nil
        model.projektInClaudeCode()
        check("Feintuning 12 ohne Claude Code sagt ein Satz, dass es fehlt", model.hinweis?.contains("Claude Code") == true)
        ClaudeModell.testOrt = TestDaten.scheinClaude()
        AppModel.claudeStartImPruefLauf = nil
        model.projektInClaudeCode()
        let skript = AppModel.claudeStartImPruefLauf ?? ""
        check("Feintuning 12 „In Claude Code öffnen“ startet Claude Code im Ordner des Projekts",
              skript.contains("files/projekte/gartenhaus-bauen' && exec '") && skript.hasPrefix("#!/bin/zsh"), skript)
        ClaudeModell.testOrt = vorherClaude
        check("Feintuning 12 ein zweites Projekt mit demselben Namen geht nicht",
              { if case .vergeben? = wiki.projektPlan(name: "Gartenhaus bauen", ziel: "")?.seite { true } else { false } }())
        undo.undo()
        await lange { wiki.wiki?.texte["wiki/projekte/gartenhaus-bauen.md"] == nil }
        check("Feintuning 12 ⌘Z nimmt die Seite zurück", wiki.wiki?.texte["wiki/projekte/gartenhaus-bauen.md"] == nil
              && !wiki.indexText().contains("[[gartenhaus-bauen]]"))

        // Schnellauswahl.
        let vorher = model.schnellauswahl
        check("Feintuning 12 die Schnellauswahl beginnt mit den drei Fragen von Mothership", vorher == ChatAnsicht.beispiele)
        check("Feintuning 12 beim Sichern fallen leere und doppelte Fragen weg",
              SchnellauswahlBlatt.bereinigt(["  Was steht an? ", "", "was steht an?", "Neu"]) == ["Was steht an?", "Neu"])
        model.schnellauswahl = ["Erste", "Zweite"]
        model.schnellauswahl.remove(at: 0)
        check("Feintuning 12 Fragen lassen sich ändern und löschen", model.schnellauswahl == ["Zweite"])
        model.schnellauswahl = vorher
        check("Feintuning 12 Ablage > „Neues Projekt …“ mit ⌃⌥⌘P und Darstellung > „Schnellauswahl des Chats bearbeiten …“",
              MenuBarProbe.item(titled: "Neues Projekt …").map {
                  $0.keyEquivalent == "p" && $0.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask) == [.command, .option, .control]
              } == true
                  && MenuBarProbe.item(titled: "Schnellauswahl des Chats bearbeiten …") != nil)
        // Feintuning 21: kein Kürzel gehört zwei Befehlen zugleich (sonst reagiert nur einer).
        var vergeben: [String: [String]] = [:]
        // Zählt nur, was gerade geht: „Seite sichern“ und „Als Entwurf sichern“ teilen sich ⌘S, gelten aber nie zugleich.
        for item in MenuBarProbe.allItems where !item.keyEquivalent.isEmpty && !item.isHidden && !item.isAlternate
            && MenuBarProbe.isEnabled(item) == true {
            var taste = item.keyEquivalent
            var mit = item.keyEquivalentModifierMask.intersection([.command, .option, .control, .shift])
            if taste.count == 1, taste.lowercased() != taste { mit.insert(.shift); taste = taste.lowercased() }
            vergeben["\(mit.rawValue)-\(taste)", default: []].append(item.title)
        }
        let doppelt = vergeben.values.filter { $0.count > 1 }
        check("Feintuning 21 kein Kürzel der Menüleiste ist doppelt vergeben", doppelt.isEmpty,
              doppelt.map { $0.joined(separator: " / ") }.joined(separator: "; "))
    }
}
