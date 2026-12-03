import AppKit
import TagwerkKit

/// S-092: „Wiki fragen“ im Chat mit der Schein-KI: Belege, klickbare Links, „Als Seite sichern“ als Vorschlag; ohne KI
/// die passenden Seiten; eine Seite mit „cloud: false“ geht nicht zu Claude.
extension SelfTest {
    static func wikiFragen(model: AppModel) async {
        let wiki = model.wiki
        let chat = model.chat
        let ki = model.agentenTestKI
        guard let ordner = wiki.ordner, let ablage = wiki.vorschlagsablage else { return check("S-092 das Test-Wiki ist da", false) }
        let router = "wiki/systeme/router-im-flur.md", fritz = "wiki/systeme/netz/fritzbox-6490-cable-quelle.md"
        let alt = (ki.antwort, ki.dauer)
        ki.antwort = TestDaten.wikiFragenAntwort
        ki.dauer = .milliseconds(2)
        await wiki.laden()
        for v in wiki.vorschlaege { ablage.entfernen(v.id) }
        wiki.vorschlaegeLaden()
        chat.neuerChat()

        chat.rechercheModus = true
        chat.wikiModus = true
        let ausschluss = !chat.rechercheModus
        chat.rechercheModus = true
        check("S-092 Wiki fragen und Recherche schließen sich aus", ausschluss && !chat.wikiModus)
        chat.rechercheModus = false

        // Mit KI: die Antwort nur aus dem Wiki, Links klickbar, die Seiten darunter.
        chat.wikiFragen("Wo steht der Router?", kontext: { wiki.frageKontext($0) }, anbieter: ki, claude: false)
        await lange { !chat.beschaeftigt }
        let antwort = chat.nachrichten.last
        check("S-092 die KI bekommt das Inhaltsverzeichnis und die passenden Seiten und soll nur daraus antworten",
              ki.rahmen.contains("=== SEITE [[router-im-flur]]") && ki.rahmen.contains("nicht aus eigenem Wissen")
                  && ki.rahmen.contains("Inhaltsverzeichnis"))
        check("S-092 unter der Antwort stehen die benutzten Seiten; sie lässt sich als Seite sichern",
              antwort?.ueberschrift == "Wiki" && antwort?.belege == [router, fritz] && antwort?.wikiFrage == "Wo steht der Router?",
              "\(antwort?.belege ?? [])")
        let md = Wikifrage.markdown(antwort?.text ?? "", dateien: wiki.wiki?.dateien ?? [])
        model.wikiSeiteZeigen("fritzbox-6490-cable-quelle")
        check("S-092 ein Link in der Antwort ist klickbar und öffnet die Seite",
              md.contains("[FRITZ!Box 6490 Cable](mothership-wiki:fritzbox-6490-cable-quelle)") && model.sidebar == .wiki && wiki.gewaehlt == fritz)

        // Als Seite sichern: ein Vorschlag (Analyse, Log query), der gezeigt wird.
        if let antwort {
            model.wikiAntwortSichern(antwort, thema: "systeme")
            await lange { !wiki.vorschlaege.isEmpty }
            let v = wiki.vorschlaege.first
            let seite = v?.aenderungen.first { $0.pfad == "wiki/systeme/wo-steht-der-router.md" }?.nachher ?? ""
            check("S-092 Als Seite sichern: ein Vorschlag mit einer Analyse-Seite, Belegen und Log „query“",
                  seite.contains("type: analysis") && seite.contains("[[router-im-flur]]") && v?.log?.contains("query | Wo steht der Router") == true
                      && wiki.nebenansicht == .vorschlag(v?.id), "\(v?.aenderungen.map(\.pfad) ?? [])")
            for v in wiki.vorschlaege { ablage.entfernen(v.id) }
            wiki.vorschlaegeLaden()
            wiki.nebenansicht = nil
        }

        // Ohne KI: die passenden Seiten als Treffer; nichts Passendes: ein Satz.
        chat.wikiFragen("Wo steht der Router?", kontext: { wiki.frageKontext($0) }, anbieter: nil, claude: false)
        let ohne = chat.nachrichten.last
        check("S-092 ohne KI zeigt Wiki fragen die passenden Seiten",
              ohne?.text == "Passende Seiten im Wiki:" && ohne?.belege.contains(router) == true && ohne?.wikiFrage == nil)
        chat.wikiFragen("Quantenchromodynamik?", kontext: { wiki.frageKontext($0) }, anbieter: nil, claude: false)
        check("S-092 steht nichts im Wiki, sagt die Antwort das", chat.nachrichten.last?.text == "Im Wiki steht dazu nichts.")

        // Claude: eine passende Seite mit „cloud: false“ hält die Anfrage auf (die Seiten stehen trotzdem da).
        let geheim = "wiki/systeme/geheimer-router.md"
        let url = ordner.appendingPathComponent(geheim)
        try? "---\ntitle: \"Geheimer Router\"\ntype: entity\ntags: [systeme]\ncloud: false\n---\n# Geheimer Router\n\nDer Router im Keller.\n"
            .write(to: url, atomically: true, encoding: .utf8)
        await wiki.laden()
        let chatsVorher = ki.neueChats
        chat.wikiFragen("Welcher Router?", kontext: { wiki.frageKontext($0) }, anbieter: ki, claude: true)
        await lange { !chat.beschaeftigt }
        check("S-092 eine Seite mit „cloud: false“ geht nicht zu Claude",
              chat.fehler == Cloudsperre.Grund.nichtFuerDieCloud(geheim).satz && ki.neueChats == chatsVorher
                  && chat.nachrichten.last?.belege.contains(geheim) == true, chat.fehler ?? "-")
        try? FileManager.default.removeItem(at: url)

        // Der Weg über den Chat: im Modus „Wiki fragen“ geht Senden ans Wiki.
        chat.neuerChat()
        chat.wikiModus = true
        chat.eingabe = "Wo steht der Router?"
        model.chatSenden()
        await lange { !chat.beschaeftigt && chat.nachrichten.count == 2 }
        check("S-092 im Modus Wiki fragen geht die Frage ans Wiki", chat.nachrichten.last?.ueberschrift == "Wiki"
              && chat.nachrichten.last?.belege.contains(router) == true)
        let punkt = Self.menuepunkte().first { ["Wiki fragen", "Nicht mehr im Wiki fragen"].contains($0.title) }
        check("S-092 Darstellung > Wiki fragen (⌃⌘W)", punkt?.keyEquivalent.lowercased() == "w"
              && punkt?.keyEquivalentModifierMask.intersection([.command, .option, .shift, .control]) == [.command, .control],
              "\(punkt?.title ?? "-") \(punkt?.keyEquivalent ?? "-") \(punkt?.keyEquivalentModifierMask.rawValue ?? 0)")

        // Aufräumen.
        chat.neuerChat()
        (ki.antwort, ki.dauer) = alt
        await wiki.laden()
    }
}
