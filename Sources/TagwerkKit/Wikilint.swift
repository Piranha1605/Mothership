import Foundation

// S-091: das Wiki mit der KI prüfen, wie der Skill `lint` des Wikis: Widersprüche zwischen Seiten, fehlende Querverweise,
// Begriffe ohne eigene Seite, Wissenslücken (mit der Quelle, die sie füllen würde), veraltete Aussagen. Das Wiki geht in
// Häppchen an die KI; ihre Antworten richtet `Wikiingest.vorschlag` (ohne Quelle) zu einem Vorschlag mit Log `lint`.

public enum Wikilint {
    /// So viele Zeichen Seitentext gehen höchstens in eine Anfrage; eine einzelne Seite höchstens so viele.
    public static let haeppchenGroesse = 12_000
    public static let seitenGroesse = 6_000

    /// Die Seiten des Wikis in Häppchen, nach Thema beisammen (Pfade sortiert), jedes höchstens `groesse` Zeichen.
    public static func haeppchen(_ texte: [String: String], groesse: Int = haeppchenGroesse) -> [[String]] {
        let seiten = texte.keys.filter { $0.hasPrefix("wiki/") && $0.hasSuffix(".md") }.sorted()
        var ergebnis: [[String]] = []
        var jetzt: [String] = []
        var menge = 0
        for pfad in seiten {
            let laenge = min(texte[pfad]?.count ?? 0, seitenGroesse)
            if menge + laenge > groesse, !jetzt.isEmpty { ergebnis.append(jetzt); jetzt = []; menge = 0 }
            jetzt.append(pfad)
            menge += laenge
        }
        if !jetzt.isEmpty { ergebnis.append(jetzt) }
        return ergebnis
    }

    /// Die Anweisungen an die KI: was sie suchen soll, die Regeln des Wikis, das Inhaltsverzeichnis und das Format.
    public static func anweisungen(agents: String?, index: String, heute: String) -> String {
        """
        Du prüfst ein Wiki aus Markdown-Dateien. Heute ist \(heute). Suche in den Seiten, die du bekommst:
        - Widersprüche zwischen Seiten: vermerke sie auf beiden Seiten (Zeile beginnt mit „> Widerspruch:“ und verlinkt die andere Seite).
        - Fehlende Querverweise: Seiten, die sich aufeinander beziehen, aber nicht verlinken. Ergänze einen Satz mit [[dateiname]].
        - Begriffe ohne eigene Seite, die oft vorkommen: lege eine kurze Seite an.
        - Wissenslücken: was fehlt, und welche Quelle sie füllen würde (nur als Befund, keine erfundenen Fakten).
        - Veraltete Aussagen: was nach dem Datum oder anderen Seiten nicht mehr stimmt (als Befund, auf der Seite vermerkt).
        Ändere nichts, wofür du keinen Grund in den Seiten hast. Erfinde keine Fakten.

        Antworte nur in diesem Format, ohne weiteren Text davor oder danach:
        === BEFUND <Art: Widerspruch, Querverweis, Begriff, Lücke oder Veraltet>: <ein Satz>
        === ERGAENZEN wiki/<themenordner>/<dateiname>.md
        <nur der Text, der unten an die bestehende Seite angehängt wird>
        === NEU wiki/<themenordner>/<dateiname>.md
        <ganzer Text der neuen Seite, mit Kopfzeile zwischen --- und ---: title, type, tags>
        === ENDE
        Findest du nichts, antworte nur: === ENDE

        Regeln des Wikis (Auszug):
        \(Wikiingest.gekuerzt(agents ?? "", 4000))

        Inhaltsverzeichnis:
        \(Wikiingest.gekuerzt(index, 6000))
        """
    }

    /// Die Frage zu einem Häppchen: die Seiten mit Pfad, jede höchstens `seitenGroesse` Zeichen.
    public static func frage(seiten: [String], texte: [String: String], teil: Int, von: Int) -> String {
        let kopf = von > 1 ? "Prüfe diese Seiten (Teil \(teil) von \(von)):" : "Prüfe diese Seiten:"
        return kopf + "\n\n" + seiten.map { pfad in
            "=== SEITE \(pfad)\n" + Wikiingest.gekuerzt(texte[pfad] ?? "", seitenGroesse)
        }.joined(separator: "\n\n")
    }
}
