import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-090 Aus dem Eingang einarbeiten")
struct WikiingestTests {
    static let agents = "# Schema\n\n```themen\nsysteme|Systeme und Geräte\nquellen|Quellen\n```\n"
    static let router = Wikiseite.neu(titel: "Router im Flur", art: .entity, ordner: "systeme", datum: "2026-11-01",
                                      text: "# Router im Flur\n\nDer Router hängt im Flur. Siehe [[nas]].\n")
    static let nas = Wikiseite.neu(titel: "NAS", art: .entity, ordner: "systeme", datum: "2026-11-01", text: "# NAS\n\nAm [[router-im-flur]].\n")
    static let index = "# Index\n\n## Systeme und Geräte\n- [[router-im-flur]] — Router im Flur\n- [[nas]] — NAS\n"
    static let texte = ["AGENTS.md": agents, "index.md": index, "log.md": "# Log\n",
                        "wiki/systeme/router-im-flur.md": router, "wiki/systeme/nas.md": nas,
                        "raw/glasfaser.md": "# Glasfaser im Haus\n\nDer Anschluss kommt im Keller an.\n"]
    static let lage = Wikiingest.Lage(dateien: Array(texte.keys), texte: texte,
                                      themen: [WikiThema(ordner: "systeme", titel: "Systeme und Geräte"), WikiThema(ordner: "quellen", titel: "Quellen")],
                                      stamm: ["AGENTS.md", "index.md", "log.md", "wiki", "raw"], agents: agents)

    static let guteAntwort = """
    === TITEL Glasfaser im Haus
    === WARUM Der Artikel beschreibt den Glasfaseranschluss; dazu eine Quellseite, eine neue Seite und ein Satz beim Router.
    === NEU wiki/quellen/glasfaser-im-haus-quelle.md
    ---
    title: "Glasfaser im Haus (Artikel)"
    type: source
    tags: [quellen]
    ---
    # Glasfaser im Haus (Artikel)

    Rohdatei: `raw/glasfaser.md`

    - Der Anschluss kommt im Keller an.
    - Siehe [[glasfaseranschluss]] und [[router-im-flur]].
    === NEU wiki/systeme/glasfaseranschluss.md
    ---
    title: "Glasfaseranschluss"
    type: concept
    tags: [systeme, netz]
    ---
    # Glasfaseranschluss

    Kommt im Keller an und geht zum [[router-im-flur]].
    === ERGAENZEN wiki/systeme/router-im-flur.md
    > Widerspruch: Laut [[glasfaser-im-haus-artikel]] kommt das Netz im Keller an, nicht im Flur.
    === ENDE
    """

    @Test func `S-090 Anfrage aus Wiki-Anweisung, Index und Quelle; lange Quellen in Stücken`() {
        let anweisungen = Wikiingest.anweisungen(agents: Self.agents, index: Self.index, themen: Self.lage.themen, heute: "2026-12-02")
        #expect(anweisungen.contains("Systeme und Geräte") && anweisungen.contains("[[router-im-flur]]") && anweisungen.contains("=== NEU")
                && anweisungen.contains("2026-12-02") && anweisungen.contains("wiki/quellen/"))
        let frage = Wikiingest.frage(quelle: "raw/glasfaser.md", text: "Inhalt", teil: 2, von: 3)
        #expect(frage.contains("`raw/glasfaser.md`") && frage.contains("Teil 2 von 3") && frage.hasSuffix("Inhalt"))
        let lang = (1...40).map { "Absatz \($0) " + String(repeating: "x", count: 500) }.joined(separator: "\n\n")
        let stuecke = Wikiingest.stuecke(lang, groesse: 5000)
        #expect(stuecke.count > 1 && stuecke.allSatisfy { $0.count <= 5000 } && stuecke.joined(separator: "\n\n") == lang)
        #expect(Wikiingest.stuecke("kurz") == ["kurz"])
    }

    @Test func `S-090 Antwort lesen; mehrere Stücke zusammen`() {
        let a = Wikiingest.lesen("Vorweg Gerede\n```\n" + Self.guteAntwort + "\n```")
        #expect(a.titel == "Glasfaser im Haus" && a.neu.map(\.pfad) == ["wiki/quellen/glasfaser-im-haus-quelle.md", "wiki/systeme/glasfaseranschluss.md"]
                && a.ergaenzen.map(\.pfad) == ["wiki/systeme/router-im-flur.md"])
        #expect(a.neu[1].text.hasPrefix("---\ntitle: \"Glasfaseranschluss\"") && a.neu[1].text.hasSuffix("[[router-im-flur]].\n"))
        let zwei = Wikiingest.zusammen([a, Wikiingest.lesen("=== NEU wiki/systeme/glasfaseranschluss.md\n# Glasfaseranschluss\n\nNoch mehr.\n=== ENDE")])
        #expect(zwei.neu.count == 2 && zwei.ergaenzen.count == 2 && zwei.ergaenzen[1].text.contains("Noch mehr."))
        #expect(Wikiingest.lesen("Ich kann das nicht.").istLeer)
    }

    /// Wendet einen Vorschlag auf die Lage an (alle Änderungen, ohne Log).
    static func angewendet(_ v: Wikivorschlag) -> [String: String] {
        var t = Self.texte
        for a in v.aenderungen { t[a.pfad] = a.nachher }
        t["log.md"] = Wikivorschlag.logAngehaengt(v.log ?? "", an: t["log.md"] ?? "")
        return t
    }

    @Test func `S-090 eine gute Antwort wird ein Vorschlag, nach dem die Prüfung nichts Neues findet`() throws {
        let v = try #require(Wikiingest.vorschlag(Wikiingest.lesen(Self.guteAntwort), quelle: "raw/glasfaser.md", quellTitel: "Glasfaser im Haus",
                                                  lage: Self.lage, heute: "2026-12-02"))
        #expect(v.quelle == "raw/glasfaser.md" && v.titel.contains("Glasfaser im Haus"))
        #expect(v.aenderungen.map(\.pfad) == ["wiki/quellen/glasfaser-im-haus-artikel.md", "wiki/systeme/glasfaseranschluss.md",
                                              "wiki/systeme/router-im-flur.md", "index.md"], "\(v.aenderungen.map(\.pfad))")
        let quelle = v.aenderungen[0].nachher
        #expect(quelle.contains("type: source") && quelle.contains("sources: [\"raw/glasfaser.md\"]") && quelle.contains("tags: [quellen]")
                && quelle.contains("created: 2026-12-02"))
        #expect(v.aenderungen[1].nachher.contains("tags: [systeme, netz]"))
        #expect(v.aenderungen[2].nachher.contains("> Widerspruch:") && v.aenderungen[2].nachher.contains("updated: 2026-12-02"))
        #expect(v.aenderungen[3].nachher.contains("- [[glasfaseranschluss]] — Glasfaseranschluss")
                && v.aenderungen[3].nachher.contains("## Quellen\n- [[glasfaser-im-haus-artikel]]"))
        #expect(v.log?.hasPrefix("## [2026-12-02] ingest | Glasfaser im Haus\n\n- Rohquelle: `raw/glasfaser.md`") == true
                && v.log?.contains("Ergänzt: [[router-im-flur]]") == true)
        let danach = Self.angewendet(v)
        let funde = Wikipruefung.pruefen(dateien: Array(danach.keys), texte: danach, stamm: Self.lage.stamm, agents: Self.agents).funde
        #expect(funde.isEmpty, "\(funde.map(\.skriptzeile))")
        #expect(v.hinweise.isEmpty, "\(v.hinweise)")
        #expect(Wikieingang.neueQuellen(Wiki(themen: Self.lage.themen, dateien: Array(danach.keys), texte: danach)).isEmpty)
    }

    @Test func `S-090 eine schlechte Antwort wird gerichtet: Titel, Dateiname, Tags, Thema, Index`() throws {
        let schlecht = """
        === NEU wiki/irgendwo/Glasfaser_Artikel.md
        ---
        title: glasfaser-artikel.md
        ---
        Der Anschluss liegt im Keller.
        === NEU wiki/systeme/router-im-flur.md
        # Router im Flur
        Neu: hat jetzt Glasfaser.
        === ERGAENZEN wiki/systeme/gibt-es-nicht.md
        Text
        """
        let v = try #require(Wikiingest.vorschlag(Wikiingest.lesen(schlecht), quelle: "raw/glasfaser.md", quellTitel: "Glasfaser im Haus",
                                                  lage: Self.lage, heute: "2026-12-02"))
        let pfade = v.aenderungen.map(\.pfad)
        // Die erste Seite nennt die Rohdatei nicht und ist keine Quelle: sie wird eine Seite im ersten Thema mit lesbarem Titel;
        // die Quellseite legt Mothership selbst an; „router-im-flur“ gibt es: ergänzen statt doppelt.
        #expect(pfade.contains("wiki/systeme/glasfaser-artikel.md") && pfade.contains("wiki/quellen/glasfaser-im-haus.md")
                && pfade.contains("wiki/systeme/router-im-flur.md") && !pfade.contains { $0.contains("irgendwo") || $0.contains("_") }, "\(pfade)")
        let seite = try #require(v.aenderungen.first { $0.pfad == "wiki/systeme/glasfaser-artikel.md" }?.nachher)
        #expect(seite.contains("title: \"Glasfaser artikel\"") && seite.contains("tags: [systeme]") && seite.contains("# Glasfaser artikel")
                && seite.contains("updated: 2026-12-02"))
        #expect(v.aenderungen.first { $0.pfad == "wiki/systeme/router-im-flur.md" }?.nachher.contains("Neu: hat jetzt Glasfaser.") == true)
        #expect(v.hinweise.contains { $0.contains("gibt-es-nicht") })
        let danach = Self.angewendet(v)
        let funde = Wikipruefung.pruefen(dateien: Array(danach.keys), texte: danach, stamm: Self.lage.stamm, agents: Self.agents).funde
        #expect(funde.isEmpty, "\(funde.map(\.skriptzeile))")
        #expect(Wikiingest.vorschlag(Wikiingest.Antwort(), quelle: "raw/glasfaser.md", quellTitel: "x", lage: Self.lage, heute: "x") == nil)
    }
}

@Suite("S-091 Mit KI prüfen")
struct WikilintTests {
    @Test func `S-091 das Wiki in Häppchen; Anfrage und Frage`() {
        var texte: [String: String] = ["index.md": "# Index", "raw/q.md": "x"]
        for i in 1...10 { texte["wiki/systeme/s\(i).md"] = String(repeating: "a", count: 3000) }
        texte["wiki/systeme/riesig.md"] = String(repeating: "b", count: 50_000)
        let haeppchen = Wikilint.haeppchen(texte, groesse: 10_000)
        #expect(Set(haeppchen.flatMap { $0 }) == Set(texte.keys.filter { $0.hasPrefix("wiki/") }))
        #expect(haeppchen.allSatisfy { h in h.count == 1 || h.reduce(0) { $0 + min(texte[$1]!.count, Wikilint.seitenGroesse) } <= 10_000 })
        let frage = Wikilint.frage(seiten: ["wiki/systeme/riesig.md"], texte: texte, teil: 2, von: 3)
        #expect(frage.contains("Teil 2 von 3") && frage.contains("=== SEITE wiki/systeme/riesig.md") && frage.count < 6_200)
        let anweisungen = Wikilint.anweisungen(agents: WikiingestTests.agents, index: WikiingestTests.index, heute: "2026-12-02")
        #expect(anweisungen.contains("=== BEFUND") && anweisungen.contains("Widerspruch") && anweisungen.contains("[[router-im-flur]]"))
    }

    @Test func `S-091 ein Widerspruch wird ein Vorschlag, der ihn auf beiden Seiten vermerkt; Log lint`() throws {
        let antwort = Wikiingest.lesen("""
        === BEFUND Widerspruch: Router im Flur sagt Flur, NAS sagt Keller.
        === BEFUND Lücke: Zum Glasfaseranschluss fehlt eine Quelle; ein Datenblatt des Anbieters würde helfen.
        === ERGAENZEN wiki/systeme/router-im-flur.md
        > Widerspruch: [[nas]] nennt den Keller als Standort.
        === ERGAENZEN wiki/systeme/nas.md
        > Widerspruch: [[router-im-flur]] nennt den Flur.
        === ENDE
        """)
        let v = try #require(Wikiingest.vorschlag(antwort, quelle: nil, quellTitel: "Mit KI geprüft", lage: WikiingestTests.lage, heute: "2026-12-02"))
        #expect(v.titel == "Mit KI geprüft" && v.quelle == nil)
        #expect(Set(v.aenderungen.map(\.pfad)) == ["wiki/systeme/router-im-flur.md", "wiki/systeme/nas.md"])
        #expect(v.aenderungen.allSatisfy { $0.nachher.contains("> Widerspruch:") && $0.nachher.contains("updated: 2026-12-02") })
        #expect(v.log?.hasPrefix("## [2026-12-02] lint | Mit KI geprüft") == true && v.log?.contains("- Lücke:") == true)
        #expect(v.warum.contains("2 Befunde") && v.befunde == ["Widerspruch: Router im Flur sagt Flur, NAS sagt Keller.",
                                          "Lücke: Zum Glasfaseranschluss fehlt eine Quelle; ein Datenblatt des Anbieters würde helfen."])
        // Zwei Häppchen mit demselben Befund: nur einmal.
        #expect(Wikiingest.zusammen([antwort, antwort]) == antwort)
        // Nichts gefunden: kein Vorschlag.
        #expect(Wikiingest.vorschlag(Wikiingest.lesen("=== ENDE"), quelle: nil, quellTitel: "x", lage: WikiingestTests.lage, heute: "x") == nil)
    }
}

@Suite("M11 Durchsicht")
struct M11DurchsichtTests {
    @Test func `eine Unterstreichung oder === im Code beendet die Seite nicht`() {
        let a = Wikiingest.lesen("=== NEU wiki/systeme/x.md\n# X\n\nRouter\n======\nText danach.\n```\n=== kein Befehl\n```\n=== ENDE")
        #expect(a.neu.count == 1 && a.neu[0].text.contains("Text danach.") && a.neu[0].text.contains("=== kein Befehl"))
    }

    @Test func `Tags ohne Klammern lassen sich beheben`() throws {
        let text = "---\ntitle: \"X\"\ntype: entity\ntags: systeme\ncreated: 2026-11-01\nupdated: 2026-11-01\nsources: []\n---\n# X\n"
        let fund = Wikifund(art: .tagsFalsch, pfad: "wiki/systeme/x.md", detail: "systeme")
        let plan = try #require(Wikipruefung.beheben(fund, texte: ["wiki/systeme/x.md": text], themen: [], datum: "2026-12-02"))
        #expect(plan.angewendet(auf: ["wiki/systeme/x.md": text])["wiki/systeme/x.md"]?.contains("tags: [systeme]") == true)
    }
}
