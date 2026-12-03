import Foundation
import Testing
@testable import TagwerkKit

/// S-089: ein Test-Vault mit je einem Fehler jeder Art. Mit `PRUEFSKRIPT=<Pfad zu pruefen.py>` vergleicht ein Test die Funde
/// mit dem Prüfskript selbst (es liegt nicht im Projekt).
@Suite("S-089 Wiki prüfen")
struct WikipruefungTests {
    static func seite(_ titel: String, typ: String = "concept", tags: String = "[systeme]", felder: [String] = Wikipruefung.felder,
                      text: String) -> String {
        var kopf = "---\n"
        let werte = ["title": "\"\(titel)\"", "type": typ, "created": "2026-11-20", "updated": "2026-11-20", "tags": tags, "sources": "[]"]
        for feld in felder { kopf += "\(feld): \(werte[feld]!)\n" }
        return kopf + "---\n\n# \(titel)\n\n" + text + "\n"
    }

    static let texte: [String: String] = [
        "AGENTS.md": "# Schema\n\n```themen\nsysteme|Systeme und Geräte\nnext|neXt\n```\n",
        "index.md": "# Index\n\n## Systeme und Geräte\n" + ["router", "nas", "ohne-kopf", "ohne-feld", "falsche-tags", "falscher-typ",
                                                              "Gross-Name", "allein", "stumm", "quelle-seite", "geist"]
            .map { "- [[\($0)]] — \($0)" }.joined(separator: "\n") + "\n",
        "log.md": "# Log\n",
        "wiki/systeme/router.md": seite("Router", text: "[[nas]] [[ohne-kopf]] [[ohne-feld]] [[falsche-tags]] [[falscher-typ]] [[Gross-Name]] [[stumm]] [[nicht-im-index]] [[quelle-seite]] [[fehlt]] `[[im-code]]`"),
        "wiki/systeme/nas.md": seite("NAS", text: "Am [[router|Router]]."),
        "wiki/systeme/ohne-kopf.md": "# Ohne Kopf\n\nAm [[router]].\n",
        "wiki/systeme/ohne-feld.md": seite("Ohne Feld", felder: ["title", "type", "created", "tags", "sources"], text: "[[router]]"),
        "wiki/systeme/falsche-tags.md": seite("Falsche Tags", tags: "[netz, eigen]", text: "[[router]]"),
        "wiki/systeme/falscher-typ.md": seite("Falscher Typ", typ: "notiz", text: "[[router]]"),
        "wiki/systeme/Gross-Name.md": seite("Groß", text: "[[router#Abschnitt]]"),
        "wiki/systeme/allein.md": seite("Allein", text: "[[router]]"),
        "wiki/systeme/stumm.md": seite("Stumm", text: "Kein Link."),
        "wiki/systeme/nicht-im-index.md": seite("Nicht im Index", text: "[[router]]"),
        "wiki/systeme/quelle-seite.md": seite("Quelle", typ: "source", text: "[[router]] aus `raw/quelle.md`"),
        "wiki/irgendwo.md": "# Irgendwo\n\n[[router]]\n",
        "journal/router.md": "Notiz zu [[router]].\n",
        "journal/leer.md": "  \n",
        "raw/quelle.md": "# Quelle\n",
        "raw/offen.md": "# Offen\n",
    ]
    static let dateien = Array(texte.keys) + ["raw/assets/bild.png"]
    static let stamm = ["AGENTS.md", "index.md", "log.md", "wiki", "raw", "journal", "notizen.txt", ".obsidian"]

    static func pruefen(_ texte: [String: String] = texte) -> Wikipruefung.Ergebnis {
        Wikipruefung.pruefen(dateien: Array(texte.keys) + ["raw/assets/bild.png"], texte: texte, stamm: stamm, agents: texte["AGENTS.md"])
    }

    static let erwartet: Set<Wikifund> = [
        Wikifund(art: .toterLink, pfad: "wiki/systeme/router.md", detail: "fehlt"),
        Wikifund(art: .indexNenntFehlende, pfad: "index.md", detail: "geist"),
        Wikifund(art: .nameDoppelt, pfad: "wiki/systeme/router.md", detail: "journal/router.md"),
        Wikifund(art: .ausserhalbThemen, pfad: "wiki/irgendwo.md"),
        Wikifund(art: .keinKebab, pfad: "wiki/systeme/Gross-Name.md"),
        Wikifund(art: .kopfzeileFehlt, pfad: "wiki/systeme/ohne-kopf.md"),
        Wikifund(art: .feldFehlt, pfad: "wiki/systeme/ohne-feld.md", detail: "updated"),
        Wikifund(art: .typFalsch, pfad: "wiki/systeme/falscher-typ.md", detail: "notiz"),
        Wikifund(art: .tagsFalsch, pfad: "wiki/systeme/falsche-tags.md", detail: "systeme"),
        Wikifund(art: .nichtImIndex, pfad: "wiki/systeme/nicht-im-index.md"),
        Wikifund(art: .keinAusgehenderLink, pfad: "wiki/systeme/stumm.md"),
        Wikifund(art: .keinEingehenderLink, pfad: "wiki/systeme/allein.md"),
        Wikifund(art: .rohOhneQuelle, pfad: "raw/offen.md"),
        Wikifund(art: .leer, pfad: "journal/leer.md"),
        Wikifund(art: .fremdImStamm, pfad: "notizen.txt"),
    ]

    @Test func `S-089 je ein Fehler jeder Art: genau diese Funde`() {
        let ergebnis = Self.pruefen()
        #expect(Set(ergebnis.funde) == Self.erwartet, "\(Set(ergebnis.funde).symmetricDifference(Self.erwartet).map(\.skriptzeile))")
        #expect(ergebnis.funde.count == Self.erwartet.count)
        #expect(Set(Wikifund.Art.allCases) == Set(ergebnis.funde.map(\.art)))
        #expect(ergebnis.seiten == 12 && ergebnis.dateien == Self.texte.count)
        // Ohne Fehler: keine Funde (ein ordentliches Mini-Wiki).
        let sauber = ["index.md": "# Index\n\n## neXt\n- [[a]] — A\n- [[b]] — B\n",
                      "wiki/next/a.md": Self.seite("A", tags: "[next]", text: "[[b]]"), "wiki/next/b.md": Self.seite("B", tags: "[next, eigen]", text: "[[a]]")]
        #expect(Wikipruefung.pruefen(dateien: Array(sauber.keys), texte: sauber, stamm: ["index.md", "wiki"], agents: Self.texte["AGENTS.md"]).funde.isEmpty)
    }

    @Test func `S-089 Aufbau nach Seitenart ohne Themenblock`() {
        let texte = ["index.md": "- [[a]]\n- [[b]]\n", "wiki/concepts/a.md": Self.seite("A", typ: "concept", tags: "[x]", text: "[[b]]"),
                     "wiki/concepts/b.md": Self.seite("B", typ: "entity", tags: "[x]", text: "[[a]]"), "wiki/notizen/c.md": "x [[a]]"]
        let funde = Wikipruefung.pruefen(dateien: Array(texte.keys), texte: texte, stamm: [], agents: nil).funde
        #expect(Set(funde) == [Wikifund(art: .typFalsch, pfad: "wiki/concepts/b.md", detail: "entity@concepts"),
                               Wikifund(art: .ausserhalbThemen, pfad: "wiki/notizen/c.md", detail: "art")])
        #expect(funde.first { $0.art == .typFalsch }?.skriptzeile == "type 'entity' passt nicht zum Ordner concepts/: wiki/concepts/b.md")
    }

    @Test func `S-089 Beheben macht den Fund weg und ändert sonst nichts`() {
        let themen = [WikiThema(ordner: "systeme", titel: "Systeme und Geräte"), WikiThema(ordner: "next", titel: "neXt")]
        let behebbar = Self.erwartet.filter(\.behebbar)
        #expect(Set(behebbar.map(\.art)) == [.nichtImIndex, .tagsFalsch, .feldFehlt, .kopfzeileFehlt])
        #expect(Self.erwartet.filter { !$0.behebbar }.allSatisfy { Wikipruefung.beheben($0, texte: Self.texte, themen: themen, datum: "2026-12-02") == nil })
        for fund in behebbar {
            guard let plan = Wikipruefung.beheben(fund, texte: Self.texte, themen: themen, datum: "2026-12-02") else {
                Issue.record("kein Plan für \(fund.skriptzeile)"); continue
            }
            let danach = plan.angewendet(auf: Self.texte)
            // Genau eine Datei geändert, sonst alles gleich.
            #expect(danach.filter { Self.texte[$0.key] != $0.value }.count == 1 && plan.loeschen.isEmpty && plan.umziehen.isEmpty)
            var neu = Set(Self.pruefen(danach).funde)
            // Eine ergänzte Kopfzeile kennt die Art nicht (die weiß nur die Person): dieser Fund bleibt mit Hinweis.
            if fund.art == .kopfzeileFehlt {
                #expect(neu.remove(Wikifund(art: .feldFehlt, pfad: fund.pfad, detail: "type")) != nil)
                #expect(neu.remove(Wikifund(art: .typFalsch, pfad: fund.pfad, detail: "None")) != nil)
            }
            #expect(neu == Self.erwartet.subtracting([fund]), "\(fund.skriptzeile): \(neu.symmetricDifference(Self.erwartet.subtracting([fund])).map(\.skriptzeile))")
        }
        // Tags richten behält eigene Tags dahinter; das Inhaltsverzeichnis bekommt die Zeile im Abschnitt des Themas.
        let tags = Wikipruefung.beheben(Wikifund(art: .tagsFalsch, pfad: "wiki/systeme/falsche-tags.md", detail: "systeme"),
                                        texte: Self.texte, themen: themen, datum: "2026-12-02")
        #expect(tags?.schreiben["wiki/systeme/falsche-tags.md"]?.contains("tags: [systeme, netz, eigen]") == true)
        let index = Wikipruefung.beheben(Wikifund(art: .nichtImIndex, pfad: "wiki/systeme/nicht-im-index.md"), texte: Self.texte, themen: themen, datum: "x")
        #expect(index?.schreiben["index.md"]?.contains("- [[nicht-im-index]] — Nicht im Index\n") == true)
    }

    @Test func `S-089 gleiche Funde wie das Prüfskript`() throws {
        guard let skript = ProcessInfo.processInfo.environment["PRUEFSKRIPT"], FileManager.default.fileExists(atPath: skript) else { return }
        let ordner = FileManager.default.temporaryDirectory.appendingPathComponent("pruefen-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: ordner) }
        for (pfad, text) in Self.texte {
            let ziel = ordner.appendingPathComponent(pfad)
            try FileManager.default.createDirectory(at: ziel.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: ziel)
        }
        try FileManager.default.createDirectory(at: ordner.appendingPathComponent("raw/assets"), withIntermediateDirectories: true)
        try Data().write(to: ordner.appendingPathComponent("raw/assets/bild.png"))
        try Data().write(to: ordner.appendingPathComponent("notizen.txt"))
        try FileManager.default.createDirectory(at: ordner.appendingPathComponent(".obsidian"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: ordner.appendingPathComponent(".tools"), withIntermediateDirectories: true)
        try FileManager.default.copyItem(atPath: skript, toPath: ordner.appendingPathComponent(".tools/pruefen.py").path)
        let lauf = Process()
        lauf.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        lauf.arguments = [ordner.appendingPathComponent(".tools/pruefen.py").path]
        let aus = Pipe()
        lauf.standardOutput = aus
        try lauf.run()
        let text = String(decoding: aus.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        lauf.waitUntilExit()
        let zeilen = text.split(separator: "\n").filter { $0.hasPrefix("  - ") }.map { String($0.dropFirst(4)) }
        // „Name doppelt“ nennt das Skript in der Reihenfolge der Platte: beide Reihenfolgen zählen gleich.
        func ohneReihenfolge(_ z: String) -> String {
            guard z.hasPrefix("Name doppelt: ") else { return z }
            return "Name doppelt: " + z.dropFirst(14).components(separatedBy: " und ").sorted().joined(separator: " und ")
        }
        #expect(Set(zeilen.map(ohneReihenfolge)) == Set(Self.pruefen().funde.map { ohneReihenfolge($0.skriptzeile) }), "\(text)")
    }

    /// Nur lesend: mit `PRUEFVAULT=<Wiki-Ordner>` dieselben Funde wie dessen Prüfskript (`.tools/pruefen.py`) auf dem Wiki selbst.
    @Test func `S-089 auf einem echten Wiki gleiche Funde wie sein Prüfskript`() throws {
        guard let pfad = ProcessInfo.processInfo.environment["PRUEFVAULT"] else { return }
        let ordner = URL(fileURLWithPath: pfad)
        let skript = ordner.appendingPathComponent(".tools/pruefen.py")
        guard FileManager.default.fileExists(atPath: skript.path) else { return }
        let lauf = Process()
        lauf.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        lauf.arguments = [skript.path]
        let aus = Pipe()
        lauf.standardOutput = aus
        try lauf.run()
        let text = String(decoding: aus.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        lauf.waitUntilExit()
        func ohneReihenfolge(_ z: String) -> String {
            guard z.hasPrefix("Name doppelt: ") else { return z }
            return "Name doppelt: " + z.dropFirst(14).components(separatedBy: " und ").sorted().joined(separator: " und ")
        }
        let skriptFunde = Set(text.split(separator: "\n").filter { $0.hasPrefix("  - ") }.map { ohneReihenfolge(String($0.dropFirst(4))) })
        let wiki = try Wiki.lesen(ordner: ordner)
        let stamm = try FileManager.default.contentsOfDirectory(atPath: ordner.path)
        let agents = try? String(contentsOf: ordner.appendingPathComponent("AGENTS.md"), encoding: .utf8)
        let eigene = Set(Wikipruefung.pruefen(dateien: wiki.dateien, texte: wiki.texte, stamm: stamm, agents: agents,
                                              existiert: { FileManager.default.fileExists(atPath: ordner.appendingPathComponent($0).path) })
            .funde.map { ohneReihenfolge($0.skriptzeile) })
        #expect(eigene == skriptFunde, "nur Skript: \(skriptFunde.subtracting(eigene).sorted()) nur Mothership: \(eigene.subtracting(skriptFunde).sorted())")
        print("PRUEFVAULT \(skriptFunde.count) Funde im Skript, \(eigene.count) in Mothership")
    }

    @Test func `S-089 Windows-Zeilenenden, ein schon behobener Fund und ein einzelnes Tag`() {
        let themen = [WikiThema(ordner: "systeme", titel: "Systeme und Geräte")]
        // Eine Seite mit \r\n hat eine Kopfzeile; Beheben fasst sie nicht an.
        let crlf = Self.seite("Router", text: "[[nas]]").replacingOccurrences(of: "\n", with: "\r\n")
        let texte = ["index.md": "- [[router]]\r\n- [[nas]]\r\n", "wiki/systeme/router.md": crlf,
                     "wiki/systeme/nas.md": Self.seite("NAS", text: "[[router]]"),
                     "AGENTS.md": "```themen\r\nsysteme|Systeme\r\n```\r\n"]
        #expect(Wikipruefung.pruefen(dateien: Array(texte.keys), texte: texte, stamm: ["index.md", "wiki", "AGENTS.md"], agents: texte["AGENTS.md"]).funde.isEmpty)
        #expect(Wikipruefung.beheben(Wikifund(art: .kopfzeileFehlt, pfad: "wiki/systeme/router.md"), texte: texte, themen: themen, datum: "x") == nil)
        // Steht die Seite inzwischen im Index, das Feld in der Kopfzeile, die Tags richtig: nichts zu tun.
        let behoben = ["index.md": "- [[a]]\n", "wiki/systeme/a.md": Self.seite("A", text: "x")]
        #expect(Wikipruefung.beheben(Wikifund(art: .nichtImIndex, pfad: "wiki/systeme/a.md"), texte: behoben, themen: themen, datum: "x") == nil)
        #expect(Wikipruefung.beheben(Wikifund(art: .feldFehlt, pfad: "wiki/systeme/a.md", detail: "created"), texte: behoben, themen: themen, datum: "x") == nil)
        #expect(Wikipruefung.beheben(Wikifund(art: .tagsFalsch, pfad: "wiki/systeme/a.md", detail: "systeme"), texte: behoben, themen: themen, datum: "x") == nil)
        #expect(Wikipruefung.beheben(Wikifund(art: .kopfzeileFehlt, pfad: "wiki/systeme/a.md"), texte: behoben, themen: themen, datum: "x") == nil)
        // Ein einzelnes Tag ohne Klammern bleibt beim Richten erhalten.
        let einzeln = ["wiki/systeme/b.md": Self.seite("B", tags: "netz", text: "x")]
        let plan = Wikipruefung.beheben(Wikifund(art: .tagsFalsch, pfad: "wiki/systeme/b.md", detail: "systeme"), texte: einzeln, themen: themen, datum: "x")
        #expect(plan?.schreiben["wiki/systeme/b.md"]?.contains("tags: [systeme, netz]") == true)
    }
}
