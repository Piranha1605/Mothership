import Foundation
import TagwerkKit

/// S-082: die Suche findet Dateien im Wiki-Ordner (PDF, Word), nie im privaten Ordner, und führt den Index nach.
extension SelfTest {
    /// Wartet, bis der Index fertig ist (höchstens `sekunden`).
    private static func indexFertig(_ dateien: DateiSuche, sekunden: Double = 15) async -> Bool {
        let ende = Date().addingTimeInterval(sekunden)
        while Date() < ende {
            if dateien.stand == .bereit, !dateien.laeuft { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    /// Wartet, bis eine Suche (nicht) findet, was sie soll (die Wache meldet mit Verzögerung).
    private static func warten(_ dateien: DateiSuche, _ text: String, sekunden: Double = 10,
                               bis bedingung: ([Dateitreffer]) -> Bool) async -> [Dateitreffer] {
        let ende = Date().addingTimeInterval(sekunden)
        var zuletzt: [Dateitreffer] = []
        while Date() < ende {
            if dateien.stand == .bereit {
                await dateien.suchen(text)
                zuletzt = dateien.treffer
                if bedingung(zuletzt) { return zuletzt }
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return zuletzt
    }

    static func dateisuche(model: AppModel) async {
        let wiki = model.wiki
        await wiki.laden()
        let dateien = wiki.dateien
        guard let ordner = wiki.ordner else { return check("S-082 ein Wiki-Ordner für die Dateisuche", false) }
        check("S-082 der Index wird gebaut, sobald das Wiki gelesen ist", await indexFertig(dateien), "\(dateien.stand)")
        let datei = DateiSuche.indexDatei(fuer: ordner).standardizedFileURL.path
        check("S-082 der Index liegt in Motherships Datenordner (im Prüflauf in /tmp), nie im Wiki",
              (datei.hasPrefix("/tmp/") || datei.hasPrefix("/private/tmp/")) && !datei.hasPrefix(ordner.standardizedFileURL.path)
              && FileManager.default.fileExists(atPath: datei), datei)

        let pdf = "files/eingang/kabelmodem-anleitung.pdf"
        await dateien.suchen("Werkseinstellung")
        check("S-082 ein Wort aus dem Text einer PDF findet die PDF", dateien.treffer.contains { $0.pfad == pdf },
              dateien.treffer.map(\.pfad).joined(separator: ", "))
        await dateien.suchen("kabelmodem")
        check("S-082 der private Ordner erscheint nie, auch wenn das Wort darin steht",
              dateien.treffer.contains { $0.pfad == pdf } && !dateien.treffer.contains { $0.pfad.lowercased().hasPrefix(Dateiregeln.privat) },
              dateien.treffer.map(\.pfad).joined(separator: ", "))
        await dateien.suchen("glasfaser angeb")
        check("S-082 Word: alle Wörter, jedes als Wortanfang", dateien.treffer.map(\.pfad) == ["files/lager/angebot-glasfaser.docx"],
              dateien.treffer.map(\.pfad).joined(separator: ", "))
        // Eine Seite im Eingang (raw/) ist eine Datei, öffnet aber im Wiki.
        model.suche.text = "Handbuch"
        await dateien.suchen(model.suche.text)
        check("S-082 eine Seite im Eingang des Wikis steht unter Dateien", model.dateiSuchtreffer.contains { $0.pfad == "raw/router-handbuch.md" })
        model.oeffne(.datei("raw/router-handbuch.md"))
        check("S-082 sie öffnet im Wiki, die Suche endet", model.sidebar == .wiki && wiki.gewaehlt == "raw/router-handbuch.md" && !model.suche.aktiv)
        model.suche.text = "Werkseinstellung"
        check("S-082 Treffer einer früheren Eingabe zeigen sich nicht", model.dateiSuchtreffer.isEmpty)

        // Nachführen: eine neue Datei (über die Ordnerwache), dann weg.
        let neu = ordner.appendingPathComponent("files/eingang/zebrastreifen.txt")
        try? "Zebrastreifen vor dem Haus\n".write(to: neu, atomically: true, encoding: .utf8)
        var gefunden = await warten(dateien, "zebrastreifen") { $0.contains { $0.name == "zebrastreifen.txt" } }
        check("S-082 eine neue Datei ist bald in der Suche", gefunden.contains { $0.name == "zebrastreifen.txt" })
        try? FileManager.default.removeItem(at: neu)
        gefunden = await warten(dateien, "zebrastreifen") { $0.isEmpty }
        check("S-082 eine gelöschte Datei fällt aus der Suche", gefunden.isEmpty)

        // Ein ausgenommener Ordner fällt heraus und kommt wieder.
        dateien.einstellungen.ausnahmen = ["files/lager"]
        check("S-082 eine geänderte Einstellung gleicht den Index ab", dateien.laeuft)
        _ = await indexFertig(dateien)
        let angebot = "files/lager/angebot-glasfaser.docx"
        await dateien.suchen("glasfaser")
        let ohne = !dateien.treffer.contains { $0.pfad == angebot }
        dateien.einstellungen.ausnahmen = []
        _ = await indexFertig(dateien)
        await dateien.suchen("glasfaser")
        check("S-082 ein ausgenommener Ordner erscheint nicht, wieder aufgenommen schon",
              ohne && dateien.treffer.filter { $0.pfad == angebot }.count == 1, dateien.treffer.map(\.pfad).joined(separator: ", "))

        // In den Treffern: Return öffnet die Datei mit dem passenden Programm, die Suche bleibt; Übersicht über das Menü.
        DateiSuche.geoeffnetImPruefLauf = []
        model.suche.text = "Werkseinstellung"
        await dateien.suchen(model.suche.text)
        model.erstenSuchtrefferOeffnen()
        check("S-082 Return öffnet die Datei und die Suche bleibt", DateiSuche.geoeffnetImPruefLauf == [pdf] && model.suche.aktiv,
              DateiSuche.geoeffnetImPruefLauf.joined(separator: ", "))
        model.suche.gewaehlteDatei = pdf
        check("S-082 Ablage > Übersicht geht, sobald eine Datei gewählt ist", MenuState.shared.dateiGewaehlt)
        model.dateiVorschauUmschalten()
        check("S-082 Übersicht zeigt die Datei", model.suche.vorschau?.lastPathComponent == "kabelmodem-anleitung.pdf")
        model.dateiVorschauUmschalten()
        check("S-082 noch einmal schließt die Übersicht", model.suche.vorschau == nil)
        model.suche.beenden()
        check("S-082 nach der Suche ist keine Datei mehr gewählt", !MenuState.shared.dateiGewaehlt)
        check("S-082 eine Adresse außerhalb des Wiki-Ordners oder im privaten Ordner gibt es nicht",
              dateien.adresse("../ausserhalb.pdf") == nil && dateien.adresse("files/privat/kabelmodem-privat.txt") == nil)
    }
}
