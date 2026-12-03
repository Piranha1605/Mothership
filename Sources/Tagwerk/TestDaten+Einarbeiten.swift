import Foundation

/// S-090: feste Antworten der Schein-KI auf „Quelle einarbeiten“: eine gute (Quellseite, neue Seite, Ergänzung beim Router)
/// und eine schlechte (Dateiname als Titel, falscher Ordner, ohne Tags, ohne Quellseite).
extension TestDaten {
    static let einarbeitenGut = """
    === TITEL Glasfaser im Haus
    === WARUM Der Artikel beschreibt den Weg der Glasfaser vom Keller in die Wohnung; dazu eine Quellseite, eine Seite zum Anschluss und ein Satz beim Router.
    === NEU wiki/systeme/glasfaser-im-haus-artikel.md
    ---
    title: "Glasfaser im Haus (Artikel)"
    type: source
    tags: [systeme]
    ---
    # Glasfaser im Haus (Artikel)

    Rohdatei: `raw/artikel-glasfaser.md`

    - Der Anschluss kommt im Keller an.
    - Von dort geht es zum [[router-im-flur]] und zum [[glasfaseranschluss]].
    === NEU wiki/systeme/glasfaseranschluss.md
    ---
    title: "Glasfaseranschluss"
    type: concept
    tags: [systeme, netz]
    ---
    # Glasfaseranschluss

    Kommt im Keller an und geht zum [[router-im-flur]].
    === ERGAENZEN wiki/systeme/router-im-flur.md
    > Widerspruch: Laut [[glasfaser-im-haus-artikel]] kommt das Netz im Keller an.
    === ENDE
    """

    static let einarbeitenSchlecht = """
    === NEU wiki/irgendwo/Glasfaser_Artikel.md
    ---
    title: glasfaser-artikel.md
    ---
    Der Anschluss liegt im Keller.
    === ENDE
    """
}

/// S-091: feste Antwort der Schein-KI auf „Mit KI prüfen“: ein Widerspruch zwischen Router und NAS, auf beiden Seiten.
extension TestDaten {
    static let kiPruefenWiderspruch = """
    === BEFUND Widerspruch: Router im Flur nennt den Flur, NAS im Keller sagt, das Netz kommt im Keller an.
    === ERGAENZEN wiki/systeme/router-im-flur.md
    > Widerspruch: [[nas-im-keller]] sagt, das Netz kommt im Keller an.
    === ERGAENZEN wiki/systeme/nas-im-keller.md
    > Widerspruch: [[router-im-flur]] nennt den Flur als Ort des Routers.
    === ENDE
    """
}

/// S-092: feste Antwort der Schein-KI auf „Wiki fragen“, mit Links auf zwei Seiten des Test-Wikis.
extension TestDaten {
    static let wikiFragenAntwort = "Der Router hängt im Flur ([[router-im-flur]]) an der [[fritzbox-6490-cable-quelle|FRITZ!Box 6490 Cable]]."
}
