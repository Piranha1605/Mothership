import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-065 Regeln des Wikis")
struct WikiTests {

    @Test func `S-065 Themen kommen aus dem themen-Block in seiner Reihenfolge, ohne Block aus den Ordnern`() {
        let anweisung = """
        # Schema

        ### Themen
        Ordner | Titel im Index.
        ```themen
        next|neXt
        systeme|Systeme und Geräte
        archiv|Archiv
        ```
        ### Seitenarten
        """
        let ordner = ["archiv", "systeme", "next", "fremd"]
        #expect(Wikiaufbau.themen(anweisung: anweisung, ordner: ordner) == [
            WikiThema(ordner: "next", titel: "neXt"),
            WikiThema(ordner: "systeme", titel: "Systeme und Geräte"),
            WikiThema(ordner: "archiv", titel: "Archiv"),
        ])
        #expect(Wikiaufbau.themen(anweisung: "# Schema ohne Block", ordner: ["systeme", "Archiv", "next"]) == [
            WikiThema(ordner: "Archiv", titel: "Archiv"),
            WikiThema(ordner: "next", titel: "next"),
            WikiThema(ordner: "systeme", titel: "systeme"),
        ])
        #expect(Wikiaufbau.themen(anweisung: nil, ordner: ["b", "a"]).map(\.ordner) == ["a", "b"])
        // Mit Windows-Zeilenenden gilt derselbe Block.
        #expect(Wikiaufbau.themen(anweisung: anweisung.replacingOccurrences(of: "\n", with: "\r\n"), ordner: ordner)
                == Wikiaufbau.themen(anweisung: anweisung, ordner: ordner))
    }

    static let seite = """
    ---
    title: "FRITZ!Box 6490 Cable — 192.168.178.1"
    type: source
    created: 2026-11-20
    updated: 2026-11-21
    tags: [systeme, netzwerk]
    sources: ["raw/fritzbox.md"]
    ---

    # FRITZ!Box

    Text mit `updated: 2026-11-21` im Code.

    """

    @Test func `S-065 Kopfzeile lesen, updated setzen ändert nur diese Zeile`() {
        let kopf = Kopfzeile.lesen(Self.seite)
        #expect(kopf == WikiKopf(titel: "FRITZ!Box 6490 Cable — 192.168.178.1", art: .source, erstellt: "2026-11-20",
                                 geaendert: "2026-11-21", tags: ["systeme", "netzwerk"], quellen: ["raw/fritzbox.md"]))
        let neu = Kopfzeile.setzen("updated", "2026-12-01", in: Self.seite)
        #expect(neu == Self.seite.replacingOccurrences(of: "updated: 2026-11-21\ntags", with: "updated: 2026-12-01\ntags"))
        #expect(neu.hasSuffix("Text mit `updated: 2026-11-21` im Code.\n"))
        #expect(Kopfzeile.lesen("# Nur Text\n") == nil)
        // Fehlt das Feld, kommt es ans Ende der Kopfzeile; der Text danach bleibt gleich.
        let ohne = "---\ntitle: X\n---\nText\n"
        #expect(Kopfzeile.setzen("updated", "2026-12-01", in: ohne) == "---\ntitle: X\nupdated: 2026-12-01\n---\nText\n")
        // Eine Block-Liste wird ganz ersetzt, nicht nur ihre erste Zeile.
        #expect(Kopfzeile.setzen("tags", "[x]", in: "---\ntags:\n  - a\n  - b\ntype: source\n---\n")
                == "---\ntags: [x]\ntype: source\n---\n")
        #expect(Kopfzeile.lesen("---\ntags:\n  - a\n  - b\n---\n")?.tags == ["a", "b"])
        // Leerzeichen hinter dem schließenden Strich schaden nicht (wie im Prüfskript).
        #expect(Kopfzeile.lesen("---\ntitle: X\n--- \nText")?.titel == "X")
        // Windows-Zeilenenden: Kopfzeile wird gelesen, Setzen behält die Zeilenenden.
        let crlf = "---\r\ntitle: X\r\nupdated: 2026-11-21\r\n---\r\nText\r\n"
        #expect(Kopfzeile.lesen(crlf)?.titel == "X" && Kopfzeile.lesen(crlf)?.geaendert == "2026-11-21")
        #expect(Kopfzeile.setzen("updated", "2026-12-01", in: crlf) == crlf.replacingOccurrences(of: "2026-11-21", with: "2026-12-01"))
    }

    @Test func `S-065 Dateiname aus dem Titel, ohne Umlaute, vergebene Namen bekommen eine Zahl`() {
        #expect(Wikiname.aus("FRITZ!Box 6490 Cable") == "fritzbox-6490-cable")
        #expect(Wikiname.aus("Größe & Maße") == "groesse-und-masse")
        #expect(Wikiname.aus("  Café: Öffnungszeiten / Übersicht  ") == "cafe-oeffnungszeiten-uebersicht")
        #expect(Wikiname.aus("neXt — Plan") == "next-plan")
        #expect(Wikiname.aus("FRITZ!Box 6490 Cable", vergeben: ["fritzbox-6490-cable"]) == "fritzbox-6490-cable-2")
        #expect(Wikiname.aus("FRITZ!Box 6490 Cable", vergeben: ["fritzbox-6490-cable", "fritzbox-6490-cable-2"])
                == "fritzbox-6490-cable-3")
        #expect(Wikiname.aus("!!!") == "seite")
    }

    @Test func `S-065 Neue Seite: Titel mit Anführungszeichen, Backslash und Zeilenumbruch bleibt lesbar`() {
        let text = Wikiseite.neu(titel: "Pfad \"C:\\Daten\"\nzweite Zeile", art: .concept, ordner: "systeme/netz", datum: "2026-12-01")
        let kopf = Kopfzeile.lesen(text)
        #expect(kopf?.titel == "Pfad \"C:\\Daten\" zweite Zeile")
        #expect(kopf?.tags == ["systeme", "netz"] && kopf?.art == .concept && kopf?.erstellt == "2026-12-01")
        #expect(text.split(separator: "\n").count == 8)
    }

    @Test func `S-065 Schreiben unter raw und files wird abgewiesen, log.md nur anhängen`() {
        #expect(Wikischutz.erlaubt("wiki/systeme/fritzbox.md"))
        #expect(Wikischutz.erlaubt("index.md"))
        #expect(!Wikischutz.erlaubt("raw/artikel.md"))
        #expect(!Wikischutz.erlaubt("raw/assets/bild.png"))
        #expect(!Wikischutz.erlaubt("files/privat/zugang.txt"))
        #expect(!Wikischutz.erlaubt("wiki/../raw/artikel.md"))
        #expect(!Wikischutz.erlaubt("./files/x.md"))
        #expect(!Wikischutz.erlaubt("/raw/x.md"))
        #expect(!Wikischutz.erlaubt("../anderswo.md"))
        #expect(!Wikischutz.erlaubt("log.md", .ersetzen))
        // Die Platte des Mac unterscheidet Groß und klein nicht: RAW ist raw.
        #expect(!Wikischutz.erlaubt("RAW/artikel.md"))
        #expect(!Wikischutz.erlaubt("Files/privat/zugang.txt"))
        #expect(!Wikischutz.erlaubt("LOG.md", .ersetzen))
        #expect(Wikischutz.erlaubt("log.md", .anhaengen))
        #expect(Wikischutz.erlaubt("wiki/systeme/fritzbox.md", .anhaengen))
    }

    @Test func `S-065 Wikilinks in allen vier Formen, nicht in Code`() {
        let text = """
        Siehe [[fritzbox-6490-cable]] und [[next-plan|den Plan]], dort [[next-plan#Bausteine]].
        ![[router.png]] und [[ziel#Teil|Text]].
        Im Satz `[[kein-link]]` und im Block:
        ```
        [[auch-kein-link]]
        ```
        """
        #expect(Verlinkung.finden(text) == [
            WikiLink(ziel: "fritzbox-6490-cable"),
            WikiLink(ziel: "next-plan", text: "den Plan"),
            WikiLink(ziel: "next-plan", abschnitt: "Bausteine"),
            WikiLink(ziel: "router.png", eingebettet: true),
            WikiLink(ziel: "ziel", abschnitt: "Teil", text: "Text"),
        ])
        // Ein leerer Link ist ein toter Link, wie im Prüfskript.
        #expect(Verlinkung.finden("Leer: [[ ]]") == [WikiLink(ziel: "")])
        #expect(Verlinkung.aufloesen("", von: "index.md", dateien: ["index.md"]) == nil)
    }

    @Test func `S-065 Links auflösen: die nächstgelegene Datei gewinnt, dann eine Seite unter wiki`() {
        let dateien = ["index.md", "wiki/systeme/router.md", "wiki/next/router.md", "raw/router.md",
                       "wiki/systeme/netz/fritzbox.md", "raw/assets/router.png", "journal/2026-12-01.md"]
        #expect(Verlinkung.aufloesen("router", von: "wiki/systeme/netz/fritzbox.md", dateien: dateien) == "wiki/systeme/router.md")
        #expect(Verlinkung.aufloesen("router", von: "wiki/next/plan.md", dateien: dateien) == "wiki/next/router.md")
        #expect(Verlinkung.aufloesen("router", von: "journal/2026-12-01.md", dateien: dateien) == "wiki/next/router.md")
        #expect(Verlinkung.aufloesen("router", von: "raw/notiz.md", dateien: dateien) == "raw/router.md")
        #expect(Verlinkung.aufloesen("router.png", von: "wiki/systeme/router.md", dateien: dateien) == "raw/assets/router.png")
        #expect(Verlinkung.aufloesen("fritzbox.md", von: "index.md", dateien: dateien) == "wiki/systeme/netz/fritzbox.md")
        #expect(Verlinkung.aufloesen("wiki/systeme/router", von: "index.md", dateien: dateien) == "wiki/systeme/router.md")
        #expect(Verlinkung.aufloesen("gibt-es-nicht", von: "index.md", dateien: dateien) == nil)
        // Derselbe Ordner liegt näher als ein Unterordner.
        #expect(Verlinkung.aufloesen("router", von: "wiki/s/seite.md", dateien: ["wiki/s/a/router.md", "wiki/s/router.md"])
                == "wiki/s/router.md")
    }

    @Test func `S-065 Backlinks ohne Selbstverweis und tote Links, Code zählt nicht`() {
        let texte = [
            "wiki/systeme/router.md": "Router. Siehe [[router]] und [[fritzbox]].",
            "wiki/systeme/fritzbox.md": "Die Box hängt am [[router|Router]]. [[fehlt-noch]] ![[bild.png]]",
            "wiki/next/plan.md": "Code: `[[router]]` und [[fritzbox#Zugang]]",
            "index.md": "- [[router]] — Router",
        ]
        let wiki = Wiki(themen: [], dateien: Array(texte.keys), texte: texte)
        #expect(wiki.seiten == ["wiki/next/plan.md", "wiki/systeme/fritzbox.md", "wiki/systeme/router.md"])
        #expect(wiki.backlinks("wiki/systeme/router.md") == ["wiki/systeme/fritzbox.md"])
        #expect(wiki.backlinks("wiki/systeme/fritzbox.md") == ["wiki/next/plan.md", "wiki/systeme/router.md"])
        #expect(wiki.toteLinks("wiki/systeme/fritzbox.md") == [WikiLink(ziel: "fehlt-noch")])
        #expect(wiki.toteLinks("wiki/systeme/router.md").isEmpty)
    }

    static let index = """
    # Index

    Eine Zeile je Wiki-Seite.

    ## neXt
    - [[next]] — Projekt

    ## Systeme und Geräte
    - [[router]] — Router im Flur
    - [[nas]] — NAS

    ## Archiv
    - [[alt]] — alt

    """

    @Test func `S-065 Index-Zeile am Ende ihres Abschnitts, fehlender Abschnitt wird angelegt`() {
        let zeile = Inhaltsverzeichnis.zeile(name: "fritzbox-6490-cable", satz: "Kabelrouter im Keller")
        #expect(zeile == "- [[fritzbox-6490-cable]] — Kabelrouter im Keller")
        #expect(Inhaltsverzeichnis.einfuegen(zeile, abschnitt: "Systeme und Geräte", in: Self.index)
                == Self.index.replacingOccurrences(of: "- [[nas]] — NAS\n", with: "- [[nas]] — NAS\n\(zeile)\n"))
        #expect(Inhaltsverzeichnis.einfuegen(zeile, abschnitt: "Archiv", in: Self.index)
                == Self.index.replacingOccurrences(of: "- [[alt]] — alt\n", with: "- [[alt]] — alt\n\(zeile)\n"))
        #expect(Inhaltsverzeichnis.einfuegen(zeile, abschnitt: "Vorlagen", in: Self.index)
                == Self.index + "\n## Vorlagen\n\(zeile)\n")
        #expect(Inhaltsverzeichnis.einfuegen(zeile, abschnitt: "Vorlagen", in: "# Index")
                == "# Index\n\n## Vorlagen\n\(zeile)\n")
        // Mit der Reihenfolge der Themen kommt ein neuer Abschnitt an seinen Platz.
        #expect(Inhaltsverzeichnis.einfuegen(zeile, abschnitt: "Designsysteme", in: Self.index,
                                            reihenfolge: ["neXt", "Systeme und Geräte", "Designsysteme", "Archiv"])
                == Self.index.replacingOccurrences(of: "## Archiv\n", with: "## Designsysteme\n\(zeile)\n\n## Archiv\n"))
    }

    /// Die Regeln aus `.tools/pruefen.py` von neXt, hier unabhängig nachgebaut, für die vier Punkte der Story.
    func pruefen(_ ordner: URL) throws -> [String] {
        let fm = FileManager.default
        let index = try String(contentsOf: ordner.appendingPathComponent("index.md"), encoding: .utf8)
        let wiki = ordner.appendingPathComponent("wiki")
        let pfade = fm.enumerator(atPath: wiki.path)!.compactMap { $0 as? String }.filter { $0.hasSuffix(".md") }
        let texte = try Dictionary(uniqueKeysWithValues: pfade.map {
            ($0, try String(contentsOf: wiki.appendingPathComponent($0), encoding: .utf8))
        })
        let link = try! Regex(#"\[\[([^\]|#]+)"#)
        let code = try! Regex(#"(?s)```.*?```|`[^`\n]*`"#)
        func namen(_ t: String) -> [String] {
            t.replacing(code, with: "").matches(of: link).map { String($0.output[1].substring!).trimmingCharacters(in: .whitespaces) }
        }
        let agents = try String(contentsOf: ordner.appendingPathComponent("AGENTS.md"), encoding: .utf8)
        let themen = agents.components(separatedBy: "```themen\n")[1].components(separatedBy: "```")[0]
            .split(separator: "\n").map { String($0.split(separator: "|")[0]) }
        let alleNamen = Set(texte.keys.map { String($0.split(separator: "/").last!.dropLast(3)) } + ["index"])
        var funde: [String] = []
        for (pfad, text) in texte {
            let teile = pfad.split(separator: "/").map(String.init)
            let name = String(teile.last!.dropLast(3))
            if !themen.contains(teile[0]) { funde.append("Seite außerhalb der Themenordner: \(pfad)") }
            if name.wholeMatch(of: try! Regex("[a-z0-9]+(-[a-z0-9]+)*")) == nil { funde.append("nicht Kebab-Case: \(pfad)") }
            for ziel in namen(text) where !alleNamen.contains(ziel) { funde.append("Toter Link [[\(ziel)]]: \(pfad)") }
            guard text.hasPrefix("---\n"), let ende = text.range(of: "\n---", range: text.index(text.startIndex, offsetBy: 4)..<text.endIndex)
            else { funde.append("Kopfzeile fehlt: \(pfad)"); continue }
            let kopf = text[text.index(text.startIndex, offsetBy: 4)..<ende.lowerBound]
            for feld in ["title", "type", "created", "updated", "tags", "sources"] where !kopf.contains("\n\(feld):") && !kopf.hasPrefix("\(feld):") {
                funde.append("Feld \(feld) fehlt: \(pfad)")
            }
            let felder = Dictionary(kopf.split(separator: "\n").compactMap { zeile -> (String, String)? in
                let t = zeile.split(separator: ":", maxSplits: 1)
                return t.count == 2 ? (String(t[0]), t[1].trimmingCharacters(in: .whitespaces)) : nil
            }, uniquingKeysWith: { a, _ in a })
            let tags = (felder["tags"] ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            if Array(tags.prefix(teile.count - 1)) != Array(teile.dropLast()) { funde.append("Tags passen nicht zum Ordner: \(pfad)") }
            if !["source", "entity", "concept", "analysis"].contains(felder["type"] ?? "") { funde.append("type: \(pfad)") }
            if !namen(index).contains(name) { funde.append("Nicht in index.md: \(pfad)") }
            if !texte.contains(where: { $0.key != pfad && namen($0.value).contains(name) }) { funde.append("Kein eingehender Link: \(pfad)") }
            if namen(text).isEmpty { funde.append("Kein ausgehender Link: \(pfad)") }
        }
        return funde
    }

    @Test func `S-065 Ein von Mothership angelegtes Test-Wiki besteht die Regeln des Prüfskripts`() throws {
        let ordner = FileManager.default.temporaryDirectory.appendingPathComponent("Mothership-Wiki-\(UUID().uuidString)")
        let fm = FileManager.default
        try fm.createDirectory(at: ordner.appendingPathComponent("wiki/systeme/netz"), withIntermediateDirectories: true)
        try fm.createDirectory(at: ordner.appendingPathComponent("wiki/next"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: ordner) }
        // Ein verknüpfter Ordner ist keine Datei.
        try fm.createSymbolicLink(at: ordner.appendingPathComponent("wiki/next/verknuepft"), withDestinationURL: fm.temporaryDirectory)
        try "# Index\n".write(to: ordner.appendingPathComponent("index.md"), atomically: true, encoding: .utf8)
        try "```themen\nnext|neXt\nsysteme|Systeme und Geräte\n```\n".write(
            to: ordner.appendingPathComponent("AGENTS.md"), atomically: true, encoding: .utf8)

        var index = "# Index\n"
        let seiten: [(titel: String, ordner: String, abschnitt: String, art: WikiArt, verweis: String)] = [
            ("FRITZ!Box 6490 Cable — 192.168.178.1", "systeme/netz", "Systeme und Geräte", .source, "next-plan"),
            ("neXt — Plan", "next", "neXt", .analysis, "fritzbox-6490-cable-192-168-178-1"),
        ]
        var vergeben: Set<String> = []
        for s in seiten {
            let name = Wikiname.aus(s.titel, vergeben: vergeben)
            vergeben.insert(name)
            let text = Wikiseite.neu(titel: s.titel, art: s.art, ordner: s.ordner, datum: "2026-12-01",
                                     text: "# \(s.titel)\n\nSiehe [[\(s.verweis)]].\n")
            #expect(Wikischutz.erlaubt("wiki/\(s.ordner)/\(name).md"))
            try text.write(to: ordner.appendingPathComponent("wiki/\(s.ordner)/\(name).md"), atomically: true, encoding: .utf8)
            index = Inhaltsverzeichnis.einfuegen(Inhaltsverzeichnis.zeile(name: name, satz: s.titel), abschnitt: s.abschnitt, in: index)
        }
        try index.write(to: ordner.appendingPathComponent("index.md"), atomically: true, encoding: .utf8)

        #expect(try pruefen(ordner) == [])
        let gelesen = try Wiki.lesen(ordner: ordner)
        #expect(gelesen.themen.map(\.ordner) == ["next", "systeme"])
        #expect(!gelesen.dateien.contains("wiki/next/verknuepft"))
        #expect(gelesen.seiten == ["wiki/next/next-plan.md", "wiki/systeme/netz/fritzbox-6490-cable-192-168-178-1.md"])
        #expect(gelesen.backlinks("wiki/next/next-plan.md") == ["wiki/systeme/netz/fritzbox-6490-cable-192-168-178-1.md"])
        #expect(Kopfzeile.lesen(try #require(gelesen.texte["wiki/systeme/netz/fritzbox-6490-cable-192-168-178-1.md"]))?.tags == ["systeme", "netz"])
        #expect(Kopfzeile.lesen(try #require(gelesen.texte["wiki/next/next-plan.md"]))?.titel == "neXt — Plan")
    }
}
