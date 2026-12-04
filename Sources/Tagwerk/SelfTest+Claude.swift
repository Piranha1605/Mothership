import AppKit
import TagwerkKit

/// S-087: Claude über das Abo, mit dem Schein-Claude aus /tmp: suchen, Anmeldung, einschalten nur mit Zustimmung,
/// eine Frage im Chat durch die Pforte (Leuchte, Protokoll), die Sperrliste, ausschalten.
extension SelfTest {
    static func claudeAbo(model: AppModel) async {
        let ki = model.ki, claude = model.claude, pforte = model.internet.pforte
        let vorher = (ki.verwaltung, pforte.erlaubnis(.claude), ClaudeModell.testOrt)

        // Ohne Claude Code: sagen, was zu tun ist; der Schalter geht nicht.
        ClaudeModell.testOrt = nil
        await claude.pruefen()
        check("S-087 ohne Claude Code sagt Mothership, was zu tun ist; alles andere läuft", claude.stand == .fehlt
              && !ki.verwaltung.claudeAn && ki.zustand == .bereit)
        // Nicht angemeldet.
        ClaudeModell.testOrt = TestDaten.scheinClaude(angemeldet: false)
        await claude.pruefen()
        check("S-087 Claude Code ohne Anmeldung wird erkannt", claude.stand == .nichtAngemeldet, "\(claude.stand)")
        // „Bei Claude anmelden …“: im Prüflauf nur das Skript, kein Terminal.
        let anmeldeSkript = claude.anmelden()
        let anmeldeText = anmeldeSkript.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        check("Anmelden: der Knopf legt ein Skript an, das Claude Code mit dem Abo anmeldet",
              anmeldeSkript?.pathExtension == "command" && anmeldeText.contains("auth login --claudeai")
                  && anmeldeText.contains(ClaudeModell.testOrt ?? "-"), anmeldeText)
        // Angemeldet über das Abo.
        ClaudeModell.testOrt = TestDaten.scheinClaude()
        await claude.pruefen()
        check("S-087 Claude Code mit Abo gefunden; aus, bis die Person es einschaltet",
              claude.stand == .bereit && claude.ort == ClaudeModell.testOrt && !ki.verwaltung.claudeAn
                  && pforte.erlaubnis(.claude) != .erlaubt && !ki.verwaltung.modelle.contains { $0.herkunft == .claude })

        // Das Schein-Claude verrät, was es sieht: mit Schlüssel in der Umgebung und ohne Anweisungsdatei sagt es das.
        let probe = Process()
        probe.executableURL = URL(fileURLWithPath: ClaudeModell.testOrt ?? "/usr/bin/false")
        probe.arguments = ["-p", "--system-prompt", "x"]
        probe.environment = ["ANTHROPIC_API_KEY": "sk-ant-x", "PATH": "/usr/bin:/bin"]
        probe.currentDirectoryURL = TestDaten.scheinClaudeOrdner
        let probeAus = Pipe(), probeEin = Pipe()
        probe.standardOutput = probeAus
        probe.standardInput = probeEin
        try? probe.run()
        try? probeEin.fileHandleForWriting.close()
        let probeText = String(decoding: probeAus.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        probe.waitUntilExit()
        check("S-087 das Schein-Claude meldet Schlüssel, Dateien, Werkzeuge und Anweisungen auf der Befehlszeile",
              ["SCHLUESSEL", "ORDNER", "WERKZEUGE", "BEFEHLSZEILE", "OHNEANWEISUNG"].allSatisfy(probeText.contains), probeText)

        // Einschalten (nach der Zustimmung): Claude steht unter den Modellen, keiner Aufgabe voreingestellt.
        model.claudeEinschalten()
        check("S-087 eingeschaltet steht Claude unter den Modellen, die Aufgaben bleiben bei der KI auf dem Mac",
              ki.verwaltung.claudeAn && pforte.erlaubnis(.claude) == .erlaubt
                  && Modellaufgabe.allCases.allSatisfy { ki.verwaltung.modell(fuer: $0)?.herkunft != .claude })

        // Claude für den Chat: die Antwort fließt in den Chat, Leuchte und Protokoll.
        ki.zuordnen(.chat, Modelleintrag.claude.id)
        await lange { model.chat.anbieter is ClaudeKI }
        model.chat.neuerChat()
        setenv("ANTHROPIC_API_KEY", "sk-ant-pruefschluessel", 1)
        let erster = pforte.protokoll.first?.id
        let gesendet = pforte.gesendet
        model.chat.senden("Was weißt du über Glasfaser?", rahmen: model.chatRahmen)
        await warten(8, bis: { !model.chat.beschaeftigt })
        let leuchtete = pforte.gesendet == gesendet + 1
        unsetenv("ANTHROPIC_API_KEY")
        let antwort = model.chat.nachrichten.last?.text.trimmingCharacters(in: .whitespaces) ?? "-"
        check("S-087 die Antwort von Claude fließt in den Chat, ohne Schlüssel aus der Umgebung, im leeren Ordner, ohne Werkzeuge, Anweisungen aus einer Datei",
              model.chat.anbieter is ClaudeKI && antwort == TestDaten.scheinClaudeAntwort, antwort)
        let eintrag = pforte.protokoll.first
        check("S-087 die Anfrage steht im Internet-Protokoll („Claude: Frage im Chat“) und ließ die Leuchte leuchten",
              leuchtete && eintrag?.id != erster && eintrag?.zweck == .claude && eintrag?.ziel == ClaudeAbo.ziel
                  && eintrag?.was == "Claude: Frage im Chat" && eintrag?.ausgang == .fertig,
              eintrag.map { "\($0.zweck) \($0.ziel) \($0.was) \($0.ausgang)" } ?? "-")
        // Die zweite Frage kennt den Verlauf.
        model.chat.senden("Und weiter?", rahmen: model.chatRahmen)
        await warten(8, bis: { !model.chat.beschaeftigt })
        check("S-087 die zweite Frage bringt den bisherigen Chat mit",
              model.chat.nachrichten.last?.text.contains("VERLAUF") == true, model.chat.nachrichten.last?.text ?? "-")

        // Nach einem Neustart weiß Mothership noch nicht, wo Claude Code liegt: die erste Frage sieht selbst nach.
        claude.zuruecksetzen()
        model.chat.neuerChat()
        model.chat.senden("Hallo nach dem Neustart", rahmen: model.chatRahmen)
        // Claude Code erst suchen dauert unter Last länger.
        await warten(20, bis: { !model.chat.beschaeftigt })
        check("S-087 nach einem Neustart antwortet Claude, ohne dass die Einstellungen offen waren",
              claude.stand == .bereit && model.chat.nachrichten.last?.text.trimmingCharacters(in: .whitespaces) == TestDaten.scheinClaudeAntwort,
              model.chat.nachrichten.last?.text ?? "-")

        // Claude Code bricht mitten in der Antwort ab: kein Erfolg, ein Satz, „fehlgeschlagen“ im Protokoll.
        model.chat.senden("ABBRUCH bitte", rahmen: model.chatRahmen)
        await warten(8, bis: { !model.chat.beschaeftigt })
        check("S-087 eine abgebrochene Antwort gilt nicht als fertig",
              model.chat.fehler == KIFehler.claudeAntwortetNicht.satz && pforte.protokoll.first?.ausgang == .fehlgeschlagen,
              "\(model.chat.fehler ?? "-") \(pforte.protokoll.first.map { "\($0.ausgang)" } ?? "-")")

        // Die Sperrliste: ein Passwort geht nie hinaus, nichts im Protokoll.
        let vorSperre = pforte.protokoll.first?.id
        model.chat.senden("Mein WLAN-Passwort: Sonne2026!", rahmen: model.chatRahmen)
        await warten(5, bis: { !model.chat.beschaeftigt })
        check("S-087 eine Anfrage mit einem Passwort geht nicht zu Claude und sagt warum",
              model.chat.fehler == Cloudsperre.Grund.geheimnis.satz && pforte.protokoll.first?.id == vorSperre, model.chat.fehler ?? "-")

        // Ausschalten, während Claude noch antwortet: die Anfrage endet sofort, der Chat nimmt wieder die KI auf dem Mac.
        model.chat.senden("LANGSAM bitte", rahmen: model.chatRahmen)
        await warten(5, bis: { pforte.laufend > 0 && model.chat.nachrichten.last?.text.contains("Hallo") == true })
        let start = Date.now
        model.claudeAusschalten()
        await warten(6, bis: { !model.chat.beschaeftigt && pforte.laufend == 0 })
        check("S-087 Ausschalten beendet eine laufende Anfrage sofort",
              Date.now.timeIntervalSince(start) < 6 && [nil, KIFehler.claudeAus.satz].contains(model.chat.fehler)
                  && pforte.protokoll.first?.ausgang != .fertig && pforte.laufend == 0,
              "\(model.chat.fehler ?? "-") \(pforte.protokoll.first.map { "\($0.ausgang)" } ?? "-")")
        let vorSperre2 = pforte.protokoll.first?.id
        await lange { !(model.chat.anbieter is ClaudeKI) }
        check("S-087 ausgeschaltet übernimmt wieder die KI auf dem Mac, Claude darf nicht mehr hinaus",
              !ki.verwaltung.claudeAn && ki.verwaltung.modell(fuer: .chat)?.id == Modelleintrag.appleKI.id
                  && !(model.chat.anbieter is ClaudeKI) && pforte.erlaubnis(.claude) == .verboten)
        // Auch ein alter Anbieter fragt danach nicht mehr.
        let alt = ClaudeKI(ort: { ClaudeModell.testOrt }, pforte: pforte, was: "Claude: Frage im Chat")
        var abgewiesen = false
        do { for try await _ in alt.antworten(frage: "Hallo", anweisungen: "", neuerChat: true) {} } catch KIFehler.claudeAus { abgewiesen = true } catch {}
        check("S-087 ausgeschaltet geht keine Anfrage mehr hinaus", abgewiesen && pforte.protokoll.first?.id == vorSperre2)

        // Aufräumen: wie vorher.
        ki.verwaltung = vorher.0
        pforte.setzen(.claude, vorher.1)
        ClaudeModell.testOrt = vorher.2
        claude.zuruecksetzen()
        try? FileManager.default.removeItem(at: TestDaten.scheinClaudeOrdner)
        model.chat.neuerChat()
    }
}
