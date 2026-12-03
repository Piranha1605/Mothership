import AppKit
import TagwerkKit

/// S-086: ein Artikel aus dem Browser kommt über `mothership://eingang?…` (mit dem Schlüssel der Person), das Schein-Netz
/// liefert die Seite; ohne Schlüssel fragt Mothership erst, Rechner im eigenen Netz holt es nie.
extension SelfTest {
    static func artikel(model: AppModel) async {
        let wiki = model.wiki
        guard let ordner = wiki.ordner else { return check("S-086 das Test-Wiki ist da", false) }
        let pforte = model.internet.pforte
        pforte.setzen(.artikel, .erlaubt)
        let vorher = Set(wiki.wiki?.dateien ?? [])
        // Das Protokoll hält höchstens 200 Einträge: verglichen wird der neueste, nicht die Zahl.
        let neuester = { pforte.protokoll.first?.id }
        let vorherNeuester = neuester()
        func auftrag(_ adresse: String, schluessel: String) -> URL {
            var teile = URLComponents(string: "mothership://eingang")!
            teile.queryItems = [.init(name: "adresse", value: adresse), .init(name: "auswahl", value: "Er braucht keinen eigenen Namen im Netz."),
                                .init(name: "schluessel", value: schluessel)]
            return teile.url!
        }

        // Mit dem Schlüssel: gleich holen, als Rohdatei in den Eingang, gewählt.
        ArtikelEingang.wartend = [Artikel.auftrag(aus: auftrag("https://blog.example.com/switch", schluessel: model.artikel.schluessel))!]
        NotificationCenter.default.post(name: .artikelEingang, object: nil)
        await lange { wiki.gewaehlt == "raw/switch-im-keller-einrichten.md" && wiki.neueQuellen.contains("raw/switch-im-keller-einrichten.md") }
        let pfad = "raw/switch-im-keller-einrichten.md"
        let text = (try? String(contentsOf: ordner.appendingPathComponent(pfad), encoding: .utf8)) ?? ""
        check("S-086 Adresse an mothership:// mit Schlüssel: der Artikel liegt im Eingang und ist gewählt",
              wiki.gewaehlt == pfad && wiki.neueQuellen.contains(pfad) && model.sidebar == .wiki, wiki.gewaehlt ?? "-")
        check("S-086 die Rohdatei hat Kopfkommentar, markierte Stelle als Zitat, Text ohne Menü, Werbung und Fußzeile",
              text.hasPrefix("<!-- Abgerufen ") && text.contains("https://blog.example.com/switch")
                  && text.contains("> Er braucht keinen eigenen Namen im Netz.") && text.contains("# Switch im Keller einrichten")
                  && text.contains("1. Strom anschließen") && !text.contains("Jetzt kaufen") && !text.contains("Impressum")
                  && !text.contains("Blog]"), String(text.prefix(300)))
        let eintrag = pforte.protokoll.first
        check("S-086 das Holen steht im Internet-Protokoll unter „Artikel holen“",
              eintrag?.id != vorherNeuester && eintrag?.zweck == .artikel && eintrag?.ziel == "blog.example.com"
                  && pforte.protokoll.dropFirst().first?.id == vorherNeuester,
              eintrag.map { "\($0.zweck) \($0.ziel)" } ?? "-")

        // Noch einmal dieselbe Seite: eine zweite Datei, die erste bleibt, wie sie war.
        let zweiter = await model.artikelHolen(URL(string: "https://blog.example.com/switch")!, auswahl: nil)
        let ersterDanach = (try? String(contentsOf: ordner.appendingPathComponent(pfad), encoding: .utf8)) ?? ""
        check("S-086 dieselbe Seite noch einmal überschreibt nie: „… -2“", zweiter == "raw/switch-im-keller-einrichten-2.md"
              && ersterDanach == text, zweiter ?? "-")

        // Liegt die Datei schon da, ohne dass das Wiki sie kennt (Syncthing brachte sie eben): der nächste freie Name.
        let fremd = "raw/switch-im-keller-einrichten-3.md"
        try? "fremd\n".write(to: ordner.appendingPathComponent(fremd), atomically: false, encoding: .utf8)
        let dritter = await model.artikelHolen(URL(string: "https://blog.example.com/switch")!, auswahl: nil)
        check("S-086 eine Datei, die das Wiki noch nicht kennt, bleibt; der Artikel bekommt den nächsten Namen",
              dritter != nil && dritter != fremd
                  && (try? String(contentsOf: ordner.appendingPathComponent(fremd), encoding: .utf8)) == "fremd\n", dritter ?? "-")

        // Eine Weiterleitung steht im Protokoll; eine ins eigene Netz geht nicht.
        let vorWeiter = neuester()
        let weitergeleitet = await model.artikelHolen(URL(string: "https://weiter.example.com/a")!, auswahl: nil)
        let ziele = pforte.protokoll.prefix { $0.id != vorWeiter }.map(\.ziel)
        check("S-086 eine Weiterleitung steht mit ihrem Ziel im Internet-Protokoll",
              weitergeleitet != nil && ziele.contains("weiter.example.com") && ziele.contains("blog.example.com"), ziele.joined(separator: ", "))
        let vorUmleitung = neuester()
        let umgeleitet = await model.artikelHolen(URL(string: "https://umleitung.example.com/a")!, auswahl: nil)
        let umleitung = pforte.protokoll.prefix { $0.id != vorUmleitung }
        check("S-086 eine Weiterleitung ins eigene Netz holt nichts",
              umgeleitet == nil && umleitung.count == 1 && umleitung.first?.ausgang == .fehlgeschlagen
                  && !umleitung.contains { $0.ziel == "nas.local" }, umleitung.map { "\($0.ziel) \($0.ausgang)" }.joined(separator: ", "))

        // Ohne Schlüssel (eine fremde Seite ruft die Adresse auf): nichts holen, erst fragen.
        let stand = neuester()
        ArtikelEingang.wartend = [Artikel.auftrag(aus: auftrag("https://blog.example.com/anders", schluessel: "falsch"))!]
        NotificationCenter.default.post(name: .artikelEingang, object: nil)
        await lange { model.artikel.offen != nil }
        check("S-086 mit falschem Schlüssel öffnet „Artikel in den Eingang“ mit der Adresse und holt nichts",
              model.artikel.offen?.adresse == "https://blog.example.com/anders" && model.artikel.offen?.vonWebseite == true
                  && neuester() == stand)
        // Ein zweiter Aufruf ersetzt das offene Fenster nicht.
        ArtikelEingang.wartend = [Artikel.auftrag(aus: URL(string: "mothership://eingang?adresse=https%3A%2F%2Fboese.example.com")!)!]
        NotificationCenter.default.post(name: .artikelEingang, object: nil)
        try? await Task.sleep(for: .milliseconds(300))
        check("S-086 eine Webseite ersetzt ein offenes „Artikel in den Eingang“ nie",
              model.artikel.offen?.adresse == "https://blog.example.com/anders")
        model.artikel.offen = nil
        await lange { Hauptfenster.fenster?.attachedSheet == nil }
        // Ganz ohne Schlüssel: ebenso.
        ArtikelEingang.wartend = [Artikel.auftrag(aus: URL(string: "mothership://eingang?adresse=https%3A%2F%2Fblog.example.com%2Fohne")!)!]
        NotificationCenter.default.post(name: .artikelEingang, object: nil)
        await lange { model.artikel.offen != nil }
        check("S-086 ohne Schlüssel öffnet „Artikel in den Eingang“ und holt nichts",
              model.artikel.offen?.adresse == "https://blog.example.com/ohne" && neuester() == stand)
        model.artikel.offen = nil

        // Rechner im eigenen Netz und Adressen ohne https holt Mothership nie, auch nicht mit Schlüssel.
        let lokal = await model.artikelHolen(URL(string: "https://nas.local/notizen")!, auswahl: nil)
        let ohneTLS = await model.artikelHolen(URL(string: "http://blog.example.com/switch")!, auswahl: nil)
        let ip = await model.artikelHolen(URL(string: "https://192.168.1.1/")!, auswahl: nil)
        check("S-086 nie ein Rechner im eigenen Netz, nie ohne https", lokal == nil && ohneTLS == nil && ip == nil
              && neuester() == stand)

        // Ablage > Artikel in den Eingang … steht in der Menüleiste und geht mit Wiki.
        let punkt = MenuBarProbe.item(in: "Ablage") { $0.title == "Artikel in den Eingang …" }
        check("S-086 Ablage > Artikel in den Eingang … steht in der Menüleiste und geht", MenuBarProbe.isEnabled(punkt) == true,
              punkt?.title ?? "fehlt")

        // Aufräumen: die geholten Dateien wieder weg, damit spätere Prüfungen den Eingang wie vorher sehen.
        for neu in Set(wiki.wiki?.dateien ?? []).subtracting(vorher) {
            try? FileManager.default.removeItem(at: ordner.appendingPathComponent(neu))
        }
        await wiki.laden()
        wiki.gewaehlt = nil
    }
}
