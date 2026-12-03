import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-080 Zwei Seiten zusammenführen")
struct WikizusammenfuehrenTests {
    typealias T = WikipflegeTests

    @Test func `S-080 Text unter einer Überschrift ans Ende, Quellen und Tags ohne Doppel, Links und Index nachgezogen`() throws {
        var texte = T.texte
        texte["wiki/systeme/router.md"] = Kopfzeile.setzen("sources", "[raw/a.md, raw/b.md]", in: texte["wiki/systeme/router.md"]!)
        texte["wiki/systeme/nas.md"] = Kopfzeile.setzen("tags", "[systeme, backup, netzwerk]",
                                                        in: Kopfzeile.setzen("sources", "[raw/b.md, raw/c.md]", in: texte["wiki/systeme/nas.md"]!))
        texte["wiki/next/plan.md"] = T.seite("Plan", "next", "Siehe [[nas]] und [[nas|das NAS]].\n")
        let wiki = Wiki(themen: T.themen, dateien: Array(texte.keys).sorted(), texte: texte)
        let p = try T().plan(Wikipflege.zusammenfuehren("wiki/systeme/nas.md", in: "wiki/systeme/router.md", wiki: wiki,
                                                        index: texte["index.md"]!, datum: "2026-12-02"))
        #expect(p.loeschen == ["wiki/systeme/nas.md"])
        #expect(p.umziehen.isEmpty)
        let ziel = try #require(p.schreiben["wiki/systeme/router.md"])
        let kopf = try #require(Kopfzeile.lesen(ziel))
        #expect(kopf.quellen == ["raw/a.md", "raw/b.md", "raw/c.md"])
        // Der Ordner-Tag von B („systeme“) zählt nicht als eigener Tag; hier hat A ihn ohnehin.
        #expect(kopf.tags == ["systeme", "netzwerk", "backup"])
        #expect(kopf.geaendert == "2026-12-02")
        // Der eigene Text von A bleibt vorne, sein Link auf B zeigt auf den neuen Abschnitt; B kommt unter „## NAS“.
        #expect(ziel.contains("# Router\n\nAm [[router#NAS]].\n"))
        #expect(ziel.hasSuffix("\n## NAS\n\nSiehe [[router]], [[router|den Router]], [[router#Ports]] und ![[router]].\n```\n[[router]]\n```\nund `[[router]]`.\n"))
        // Links auf B zeigen auf A.
        #expect(p.schreiben["wiki/next/plan.md"]?.contains("Siehe [[router]] und [[router|das NAS]].") == true)
        // Die Index-Zeile von B fällt weg.
        #expect(p.schreiben["index.md"]?.contains("[[nas]]") == false)
        #expect(p.schreiben["index.md"]?.contains("- [[router]] — Router im Flur") == true)
    }

    @Test func `S-080 Überschriften von B rutschen eine Ebene tiefer, Code bleibt`() throws {
        var texte = T.texte
        texte["wiki/next/plan.md"] = T.seite("Plan", "next", "# Plan\n\n## Teil\n\nText\n```\n# kein Titel\n```\n")
        let wiki = Wiki(themen: T.themen, dateien: Array(texte.keys).sorted(), texte: texte)
        let p = try T().plan(Wikipflege.zusammenfuehren("wiki/next/plan.md", in: "wiki/systeme/router.md", wiki: wiki,
                                                        index: texte["index.md"]!, datum: "2026-12-02"))
        let ziel = try #require(p.schreiben["wiki/systeme/router.md"])
        #expect(ziel.hasSuffix("\n## Plan\n\n### Teil\n\nText\n```\n# kein Titel\n```\n"))
    }

    @Test func `S-080 abgewiesen: dieselbe Seite, eine Seite außerhalb des Wikis`() {
        #expect(Wikipflege.zusammenfuehren("wiki/systeme/nas.md", in: "wiki/systeme/nas.md", wiki: T.wiki, index: "", datum: "x")
                == .failure(.gleicherName))
        #expect(Wikipflege.zusammenfuehren("index.md", in: "wiki/systeme/nas.md", wiki: T.wiki, index: "", datum: "x")
                == .failure(.geschuetzt))
    }

    @Test func `S-080 gleicher Name in einem anderen Thema: der Link bekommt den Pfad`() throws {
        var texte = T.texte
        texte["wiki/next/router.md"] = T.seite("Router neXt", "next", "# Router neXt\n")
        texte["wiki/next/plan.md"] = T.seite("Plan", "next", "Siehe [[nas]].\n")
        let wiki = Wiki(themen: T.themen, dateien: Array(texte.keys).sorted(), texte: texte)
        let p = try T().plan(Wikipflege.zusammenfuehren("wiki/systeme/nas.md", in: "wiki/systeme/router.md", wiki: wiki,
                                                        index: texte["index.md"]!, datum: "2026-12-02"))
        #expect(p.schreiben["wiki/next/plan.md"]?.contains("Siehe [[wiki/systeme/router]].") == true)
    }

    @Test func `S-080 Ordner-Tags von B, andere Index-Formen, Windows-Zeilenenden`() throws {
        var texte = T.texte
        texte["wiki/next/plan.md"] = Kopfzeile.setzen("tags", "[next, idee]", in: T.seite("Plan", "next", "# Plan\n\nText.\n"))
        texte["wiki/systeme/router.md"] = texte["wiki/systeme/router.md"]!.replacingOccurrences(of: "\n", with: "\r\n")
        let index = "# Index\n\n## neXt\n* [[wiki/next/plan]] — Plan\n\n## Systeme\n- [[router]] — Router\n"
        let wiki = Wiki(themen: T.themen, dateien: Array(texte.keys).sorted(), texte: texte)
        let p = try T().plan(Wikipflege.zusammenfuehren("wiki/next/plan.md", in: "wiki/systeme/router.md", wiki: wiki,
                                                        index: index, datum: "2026-12-02"))
        let ziel = try #require(p.schreiben["wiki/systeme/router.md"])
        #expect(Kopfzeile.lesen(ziel)?.tags == ["systeme", "netzwerk", "idee"])
        #expect(p.schreiben["index.md"]?.contains("plan") == false)
        #expect(ziel.hasSuffix("\r\n## Plan\r\n\r\nText.\r\n"))
        #expect(!ziel.replacingOccurrences(of: "\r\n", with: "").contains("\n"))
    }

    @Test func `S-080 Vorschau zählt, was das Zusammenführen ändert`() {
        var texte = T.texte
        texte["wiki/next/plan.md"] = T.seite("Plan", "next", "Siehe [[nas]].\n")
        texte["log.md"] = "[[nas]] angelegt\n"
        let wiki = Wiki(themen: T.themen, dateien: Array(texte.keys).sorted(), texte: texte)
        let v = Wikipflege.zusammenfuehrenVorschau("wiki/systeme/nas.md", in: "wiki/systeme/router.md", wiki: wiki, index: texte["index.md"]!)
        // Plan zeigt auf B, A auch (Am [[nas]]); die Index-Zeile von B fällt weg, das Protokoll bleibt.
        #expect(v.links == 2 && v.seiten == 3)
    }
}
