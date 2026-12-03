import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-073 Seiten umbenennen, verschieben, löschen")
struct WikipflegeTests {
    static let themen = [WikiThema(ordner: "next", titel: "neXt"), WikiThema(ordner: "systeme", titel: "Systeme und Geräte")]
    static func seite(_ titel: String, _ ordner: String, _ text: String, tags: String? = nil) -> String {
        var s = Wikiseite.neu(titel: titel, art: .entity, ordner: ordner, datum: "2026-11-20", text: text)
        if let tags { s = Kopfzeile.setzen("tags", tags, in: s) }
        return s
    }
    static let texte: [String: String] = [
        "wiki/systeme/router.md": seite("Router", "systeme", "# Router\n\nAm [[nas]].\n", tags: "[systeme, netzwerk]"),
        "wiki/systeme/nas.md": seite("NAS", "systeme", "Siehe [[router]], [[router|den Router]], [[router#Ports]] und ![[router]].\n```\n[[router]]\n```\nund `[[router]]`.\n"),
        "wiki/next/plan.md": seite("Plan", "next", "Ohne Link auf den Router.\n"),
        "index.md": "# Index\n\n## neXt\n- [[plan]] — Plan\n\n## Systeme und Geräte\n- [[router]] — Router im Flur\n- [[nas]] — NAS\n",
    ]
    static let wiki = Wiki(themen: themen, dateien: Array(texte.keys).sorted(), texte: texte)

    func plan(_ r: Result<Wikiplan, Wikipflege.Fehler>) throws -> Wikiplan {
        switch r { case .success(let p): return p; case .failure(let f): throw f }
    }

    @Test func `S-073 Umbenennen zieht Links aller Formen nach, Code bleibt, updated nur bei geänderten Seiten`() throws {
        let p = try plan(Wikipflege.umbenennen("wiki/systeme/router.md", titel: "Router im Flur", wiki: Self.wiki,
                                               index: Self.texte["index.md"]!, datum: "2026-12-02"))
        #expect(p.umziehen == ["wiki/systeme/router.md": "wiki/systeme/router-im-flur.md"])
        let nas = try #require(p.schreiben["wiki/systeme/nas.md"])
        #expect(nas.contains("Siehe [[router-im-flur]], [[router-im-flur|den Router]], [[router-im-flur#Ports]] und ![[router-im-flur]]."))
        #expect(nas.contains("```\n[[router]]\n```\nund `[[router]]`."))
        #expect(Kopfzeile.lesen(nas)?.geaendert == "2026-12-02")
        #expect(p.schreiben["wiki/next/plan.md"] == nil)
        let neu = try #require(p.schreiben["wiki/systeme/router-im-flur.md"])
        #expect(Kopfzeile.lesen(neu)?.titel == "Router im Flur" && Kopfzeile.lesen(neu)?.geaendert == "2026-12-02")
        #expect(neu.contains("# Router im Flur\n"))
        #expect(p.schreiben["index.md"] == Self.texte["index.md"]!.replacingOccurrences(of: "- [[router]] — Router im Flur", with: "- [[router-im-flur]] — Router im Flur"))
        // Ein vergebener Name und ein unveränderter Name werden abgewiesen.
        #expect(Wikipflege.umbenennen("wiki/systeme/router.md", titel: "NAS", wiki: Self.wiki, index: "", datum: "x") == .failure(.nameVergeben("wiki/systeme/nas.md")))
        #expect(Wikipflege.umbenennen("wiki/systeme/router.md", titel: "Router", wiki: Self.wiki, index: "", datum: "x") == .failure(.gleicherName))
        #expect(Wikipflege.umbenennen("raw/x.md", titel: "Neu", wiki: Self.wiki, index: "", datum: "x") == .failure(.geschuetzt))
    }

    @Test func `S-073 Verschieben: neuer Ordner, Tags vorne ersetzt, eigene dahinter, Index-Zeile im neuen Abschnitt`() throws {
        let p = try plan(Wikipflege.verschieben("wiki/systeme/router.md", nach: Self.themen[0], wiki: Self.wiki,
                                                index: Self.texte["index.md"]!, datum: "2026-12-02"))
        #expect(p.umziehen == ["wiki/systeme/router.md": "wiki/next/router.md"])
        let neu = try #require(p.schreiben["wiki/next/router.md"])
        #expect(Kopfzeile.lesen(neu)?.tags == ["next", "netzwerk"] && Kopfzeile.lesen(neu)?.geaendert == "2026-12-02")
        #expect(p.schreiben["index.md"] == "# Index\n\n## neXt\n- [[plan]] — Plan\n- [[router]] — Router im Flur\n\n## Systeme und Geräte\n- [[nas]] — NAS\n")
        // Links nennen nur den Namen: sie bleiben, wie sie sind.
        #expect(p.schreiben["wiki/systeme/nas.md"] == nil)
        // Nur teilweise passende Tags (Seite in systeme/netz, Tags nur [systeme, eigen]): das alte Thema bleibt nicht hängen.
        var texte = Self.texte
        texte["wiki/systeme/netz/box.md"] = Self.seite("Box", "systeme", "x\n", tags: "[systeme, eigen]")
        texte["index.md"] = Self.texte["index.md"]! + "- [[box|Die Box]] — Box\n"
        let w = Wiki(themen: Self.themen, dateien: Array(texte.keys).sorted(), texte: texte)
        let q = try plan(Wikipflege.verschieben("wiki/systeme/netz/box.md", nach: Self.themen[0], wiki: w, index: texte["index.md"]!, datum: "2026-12-02"))
        #expect(Kopfzeile.lesen(q.schreiben["wiki/next/box.md"] ?? "")?.tags == ["next", "eigen"])
        // Eine Index-Zeile mit eigenem Linktext zieht auch mit.
        #expect(q.schreiben["index.md"]?.components(separatedBy: "## Systeme")[0].contains("- [[box|Die Box]] — Box") == true)
    }

    @Test func `S-073 Nur Groß- und Kleinschreibung geändert: der Dateiname bleibt`() throws {
        let p = try plan(Wikipflege.umbenennen("wiki/systeme/router.md", titel: "ROUTER", wiki: Self.wiki, index: Self.texte["index.md"]!, datum: "2026-12-02"))
        #expect(p.umziehen.isEmpty && Kopfzeile.lesen(p.schreiben["wiki/systeme/router.md"] ?? "")?.titel == "ROUTER")
    }

    @Test func `S-073 Löschen und Rückgängig stellen Dateien und Index Byte für Byte wieder her`() throws {
        let weg = try plan(Wikipflege.loeschen("wiki/systeme/router.md", wiki: Self.wiki, index: Self.texte["index.md"]!))
        #expect(weg.loeschen == ["wiki/systeme/router.md"])
        #expect(weg.schreiben["index.md"] == "# Index\n\n## neXt\n- [[plan]] — Plan\n\n## Systeme und Geräte\n- [[nas]] — NAS\n")
        for p in [weg,
                  try plan(Wikipflege.umbenennen("wiki/systeme/router.md", titel: "Router im Flur", wiki: Self.wiki, index: Self.texte["index.md"]!, datum: "2026-12-02")),
                  try plan(Wikipflege.verschieben("wiki/systeme/router.md", nach: Self.themen[0], wiki: Self.wiki, index: Self.texte["index.md"]!, datum: "2026-12-02"))] {
            let nachher = p.angewendet(auf: Self.texte)
            #expect(nachher != Self.texte)
            let vorher = Self.texte.filter { p.betroffen.contains($0.key) }
            #expect(p.umkehrung(vorher: vorher).angewendet(auf: nachher) == Self.texte)
        }
    }
}
