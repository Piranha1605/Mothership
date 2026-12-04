import Foundation
import Synchronization
import TagwerkKit

/// Ersatz-GitHub für ganze Läufe: je Quelle Releases, Seiten mit Pull Requests und Einzelheiten, dazu die Angaben zum
/// Repo und das Archiv. Quellen in `gesperrt` antworten mit einem Fehler (wie 403 von GitHub). Nie das echte Netz.
final class QuellenGitHub: Transport {
    struct Quelle: Sendable {
        var releases = "[]"
        var seiten: [String] = []
        var texte: [Int: String] = [:]
        var dateien: [Int: [String]] = [:]
    }
    let quellen: [String: Quelle]
    let archiv: Data
    let gesperrt: Set<String>
    private let urls = Mutex<[URL]>([])
    init(_ quellen: [String: Quelle], archiv: Data, gesperrt: Set<String> = []) {
        self.quellen = quellen; self.archiv = archiv; self.gesperrt = gesperrt
    }
    var angefragt: [URL] { urls.withLock { $0 } }
    func anzahl(_ host: String) -> Int { angefragt.filter { $0.host() == host }.count }

    func laden(_ url: URL) async throws -> Data {
        urls.withLock { $0.append(url) }
        if url.host() == "codeload.github.com" { return archiv }
        guard url.host() == "api.github.com" else { throw URLError(.cannotFindHost) }
        let teile = url.path.split(separator: "/").map(String.init)
        guard teile.count >= 3, teile[0] == "repos" else { throw URLError(.badServerResponse) }
        let repo = teile[1] + "/" + teile[2]
        if gesperrt.contains(repo) { throw URLError(.badServerResponse) }
        let q = quellen[repo] ?? Quelle()
        let rest = Array(teile.dropFirst(3))
        switch rest.count {
        case 0: return Data(#"{"default_branch":"main"}"#.utf8)
        case 1 where rest[0] == "releases": return Data(q.releases.utf8)
        case 1 where rest[0] == "pulls":
            let seite = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "page" }?.value
            let nr = Int(seite ?? "1") ?? 1
            return Data((nr >= 1 && nr <= q.seiten.count ? q.seiten[nr - 1] : "[]").utf8)
        case 2 where rest[0] == "pulls":
            let text = q.texte[Int(rest[1]) ?? 0] ?? ""
            return try JSONSerialization.data(withJSONObject: ["body": text])
        case 3 where rest[0] == "pulls" && rest[2] == "files":
            let dateien = q.dateien[Int(rest[1]) ?? 0] ?? []
            return try JSONSerialization.data(withJSONObject: dateien.map { ["filename": $0] })
        default: throw URLError(.badServerResponse)
        }
    }
}

/// Agent „Quellen beobachten“: ganze Läufe mit Ersatz-GitHub, Schein-Archiv und Schein-Claude in der Sperre.
extension SelfTest {
    /// Proben-JSON wie von GitHub.
    private static func probeJSON(_ objekt: Any) -> String {
        String(decoding: (try? JSONSerialization.data(withJSONObject: objekt)) ?? Data("[]".utf8), as: UTF8.self)
    }

    private static func probeRelease(_ repo: String, _ tag: String, _ titel: String, vor tage: Double, jetzt: Date) -> [String: Any] {
        ["tag_name": tag, "name": titel, "html_url": "https://github.com/\(repo)/releases/tag/\(tag)", "draft": false, "prerelease": false,
         "published_at": ISO8601DateFormatter().string(from: jetzt.addingTimeInterval(-tage * 86400)), "body": "Neu in \(titel)."]
    }

    private static func probePR(_ repo: String, _ nr: Int, _ titel: String, vor tage: Double, jetzt: Date, text: String = "") -> [String: Any] {
        let zeit = ISO8601DateFormatter().string(from: jetzt.addingTimeInterval(-tage * 86400))
        return ["number": nr, "title": titel, "html_url": "https://github.com/\(repo)/pull/\(nr)", "merged_at": zeit, "updated_at": zeit,
                "body": text]
    }

    /// Drei Quellen wie in der Vorlage: uix (Release, drei Pull Requests, einer mit Schlüssel), frontend (Release, ein
    /// Pull Request), core (nur ein Release).
    private static func probeQuellen(jetzt: Date) -> [String: QuellenGitHub.Quelle] {
        var uix = QuellenGitHub.Quelle()
        uix.releases = probeJSON([probeRelease("probe/uix", "v2.0", "UIX 2.0", vor: 2, jetzt: jetzt)])
        uix.seiten = [probeJSON([probePR("probe/uix", 11, "Shadow-Root-Selektoren geändert", vor: 1, jetzt: jetzt),
                                 probePR("probe/uix", 12, "Tippfehler in der Doku", vor: 1, jetzt: jetzt),
                                 probePR("probe/uix", 13, "Beispiel mit Zugang", vor: 1, jetzt: jetzt,
                                         text: "Zum Testen: sk-ant-abcdefghijklmnop1234")])]
        uix.texte = [11: "Die Selektoren für ha-card ändern sich."]
        uix.dateien = [11: ["src/selector.ts"]]
        var frontend = QuellenGitHub.Quelle()
        frontend.releases = probeJSON([probeRelease("probe/frontend", "2026.12.0", "Frontend 2026.12.0", vor: 3, jetzt: jetzt)])
        frontend.seiten = [probeJSON([probePR("probe/frontend", 21, "Neue Kachel", vor: 1, jetzt: jetzt)])]
        var core = QuellenGitHub.Quelle()
        core.releases = probeJSON([probeRelease("probe/core", "2026.12.1", "Core 2026.12.1", vor: 1, jetzt: jetzt)])
        return ["probe/uix": uix, "probe/frontend": frontend, "probe/core": core]
    }

    private static let probeBeobachtung = Beobachtung(
        quellen: [Quellrepo(name: "probe/uix", pullRequests: true), Quellrepo(name: "probe/frontend", pullRequests: true),
                  Quellrepo(name: "probe/core", pullRequests: false)],
        projekt: "probe/projekt", schwerpunkt: "custom_components/glaswerk", liste: "HATS")

    /// Ein Archiv wie von codeload.github.com mit den gegebenen Dateien unter „repo-main/“.
    private static func probeArchiv(_ dateien: [String: String]) -> Data {
        let fm = FileManager.default
        let ordner = URL(fileURLWithPath: "/tmp/mothership-quellenlauf-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: ordner) }
        for (pfad, text) in dateien {
            let ziel = ordner.appendingPathComponent("repo-main/" + pfad)
            try? fm.createDirectory(at: ziel.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(text.utf8).write(to: ziel)
        }
        let tar = ordner.appendingPathComponent("archiv.tar.gz")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        p.arguments = ["-czf", tar.path, "-C", ordner.path, "repo-main"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
        return (try? Data(contentsOf: tar)) ?? Data()
    }

    /// Was das Schein-Claude auf eine Vorauswahl oder Prüfung antwortet (nil: „[]“).
    private static func scheinAntwort(_ art: String, _ text: String?) {
        let datei = TestDaten.scheinClaudeOrdner.appendingPathComponent("quellen-\(art).antwort")
        try? FileManager.default.removeItem(at: datei)
        guard let text, let literal = try? JSONEncoder().encode(text) else { return }
        try? literal.write(to: datei)
    }

    /// Lässt das Schein-Claude auf eine Vorauswahl oder Prüfung mit Fehler enden (oder wieder antworten).
    private static func scheinFehler(_ art: String, _ an: Bool) {
        let datei = TestDaten.scheinClaudeOrdner.appendingPathComponent("quellen-\(art).fehler")
        if an { try? Data().write(to: datei) } else { try? FileManager.default.removeItem(at: datei) }
    }

    /// Die Fragen, die das Schein-Claude bekam, je mit Kopfzeile „<art><was es sah>“; leert die Liste danach.
    /// `mitAnmeldung`: auch die Auffrischungen der Anmeldung (Art `anmeldung`), sonst nur Vorauswahl und Prüfung.
    private static func scheinFragen(mitAnmeldung: Bool = false) -> [(kopf: String, frage: String)] {
        let datei = TestDaten.scheinClaudeOrdner.appendingPathComponent("quellen-fragen.txt")
        defer { try? FileManager.default.removeItem(at: datei) }
        let text = (try? String(contentsOf: datei, encoding: .utf8)) ?? ""
        return text.components(separatedBy: "=== ").filter { !$0.isEmpty }.map { teil in
            let kopf = teil.prefix { $0 != "\n" }
            return (String(kopf), String(teil.dropFirst(kopf.count)))
        }.filter { mitAnmeldung || !$0.kopf.hasPrefix("anmeldung") }
    }

    static func quellenLauf(model: AppModel) async {
        guard let schein = TestDaten.scheinClaude() else { return check("Quellen: Schein-Claude für die Läufe", false) }
        let a = model.agenten
        var proben: [UUID] = []
        func probeAgent(_ beobachtung: Beobachtung?) -> Agent {
            var agent = Agent(name: "Quellen-Probe", auftrag: "Quellen beobachten", rechte: [.quellen])
            agent.beobachtung = beobachtung
            a.hinzufuegen(agent, vorn: false)
            proben.append(agent.id)
            return agent
        }
        func umgebung(_ pforte: Internetpforte, claude: String?, jetzt: Date = .now) -> Quellenumgebung {
            Quellenumgebung(pforte: pforte, kopie: { try await model.projektkopieAuffrischen($0, pforte: pforte) },
                            claudeOrt: { claude }, jetzt: jetzt)
        }
        func laufen(_ agent: Agent, _ u: Quellenumgebung) async -> (Agentenantwort?, Error?) {
            do { return (try await a.quellenBeobachten(agent, umgebung: u), nil) } catch { return (nil, error) }
        }
        // Was das Schein-Claude in der Sperre gefragt wird, schreibt es nach stderr; das kommt nach `quellen-fragen.txt`.
        ClaudeLauf.fehlerProtokoll.withLock { $0 = TestDaten.scheinClaudeOrdner.appendingPathComponent("quellen-fragen.txt") }
        defer {
            ClaudeLauf.fehlerProtokoll.withLock { $0 = nil }
            for id in proben { a.loeschen(id, undo: nil) }
            // Das Schein-Claude mit Antworten und Fragen geht ganz (der Teil `claude` legt es bei Bedarf neu an).
            try? FileManager.default.removeItem(at: TestDaten.scheinClaudeOrdner)
        }
        let jetzt = Date()
        let archiv = probeArchiv(["README.md": "# Glaswerk\nStyler für Home Assistant mit UIX.\n", "hacs.json": #"{"name":"glaswerk"}"#,
                                  "custom_components/glaswerk/karte.js": "const selektor = 'ha-card';\n"])
        let alleIds: Set<String> = ["probe/uix@v2.0", "probe/uix#11", "probe/uix#12", "probe/uix#13", "probe/frontend@2026.12.0",
                                    "probe/frontend#21", "probe/core@2026.12.1"]
        _ = scheinFragen()

        // nichtEingerichtet: „Quellen beobachten“ ohne Beobachtung läuft nicht still ins Leere.
        let leer = probeAgent(nil)
        await a.laufen(leer.id)
        check("Quellen nichtEingerichtet: ohne Quellen und Projekt sagt der Lauf „Agent ist nicht eingerichtet“",
              a.fehler[leer.id]?.hasPrefix("Agent ist nicht eingerichtet") == true && a.wachergebnisse[leer.id] == nil,
              a.fehler[leer.id] ?? "kein Fehler")

        // githubAus: Zweck GitHub verboten → verständlicher Satz, nichts im Protokoll, keine Anfrage.
        let aus = probeAgent(probeBeobachtung)
        let ausNetz = QuellenGitHub(probeQuellen(jetzt: jetzt), archiv: archiv)
        let ausPforte = Internetpforte(transport: ausNetz, erlaubnisse: [.github: .verboten, .claude: .erlaubt])
        let (_, ausFehler) = await laufen(aus, umgebung(ausPforte, claude: schein))
        check("Quellen githubAus: ist GitHub verboten, scheitert der Lauf mit Satz, nichts im Protokoll",
              (ausFehler as? AgentenFehler)?.satz == AgentenFehler.githubAus.satz && ausPforte.protokoll.isEmpty && ausNetz.angefragt.isEmpty,
              "\(String(describing: ausFehler))")
        let modellPforte = model.internet.pforte
        let vorherGithub = modellPforte.erlaubnis(.github)
        modellPforte.setzen(.github, .verboten)
        await a.laufen(aus.id)
        modellPforte.setzen(.github, vorherGithub)
        check("Quellen githubAus: „Jetzt laufen lassen“ zeigt den Satz beim Agenten, die Pforte der App fragt nicht",
              a.fehler[aus.id] == AgentenFehler.githubAus.satz && !modellPforte.protokoll.contains { $0.zweck == .github },
              a.fehler[aus.id] ?? "kein Fehler")

        // vollerLauf und schluesselGesperrt: holen, Kopie, Vorauswahl, Einzelheiten, Prüfung.
        let voll = probeAgent(probeBeobachtung)
        let netz = QuellenGitHub(probeQuellen(jetzt: jetzt), archiv: archiv)
        let pforte = Internetpforte(transport: netz, erlaubnisse: [.github: .erlaubt, .claude: .erlaubt])
        scheinAntwort("vorauswahl", #"["probe/uix#11"]"#)
        scheinAntwort("pruefung", #"[{"neuigkeit":"probe/uix#11","zusammenfassung":"Die Karte nutzt den alten Selektor","fundstellen":[{"pfad":"custom_components/glaswerk/karte.js","zeile":1}],"stufe":"brichtBald","loesung":"Selektor anpassen"}]"#)
        let start = Date()
        let (antwort, fehler) = await laufen(voll, umgebung(pforte, claude: schein, jetzt: start))
        let e = a.wachergebnisse[voll.id]
        let alleFragen = scheinFragen(mitAnmeldung: true)
        let fragen = alleFragen.filter { !$0.kopf.hasPrefix("anmeldung") }
        check("Quellen vollerLauf: der Lauf gelingt und das Ergebnis ist gespeichert, von Claude geprüft",
              fehler == nil && e != nil && e?.geprueft == true, "\(String(describing: fehler))")
        check("Quellen vollerLauf: ein Befund, belegt mit Datei und Zeile aus der Kopie",
              e?.befunde.count == 1 && e?.befunde.first?.belegt == true && e?.befunde.first?.id == "probe/uix#11|0"
                  && e?.befunde.first?.stufe == .brichtBald, "\(e?.befunde ?? [])")
        check("Quellen vollerLauf: die übrigen Neuigkeiten stehen ohne Bezug da",
              Set(e?.ohneBezug.map(\.id) ?? []) == alleIds.subtracting(["probe/uix#11", "probe/uix#13"]), "\(e?.ohneBezug.map(\.id) ?? [])")
        check("Quellen vollerLauf: Antwort „1 Punkt betrifft probe/projekt, 5 Neuigkeiten ohne Bezug“ (Einzahl)",
              antwort?.text == "1 Punkt betrifft probe/projekt, 5 Neuigkeiten ohne Bezug", antwort?.text ?? "-")
        let githubEintraege = pforte.protokoll.filter { $0.ziel != ClaudeAbo.ziel }
        let claudeEintraege = pforte.protokoll.filter { $0.ziel == ClaudeAbo.ziel }
        check("Quellen vollerLauf: alle Anfragen im Protokoll mit Zweck GitHub, keine an andere Rechner",
              Set(netz.angefragt.compactMap { $0.host() }).isSubset(of: ["api.github.com", "codeload.github.com"])
                  && githubEintraege.count == netz.angefragt.count && githubEintraege.allSatisfy { $0.zweck == .github }
                  && claudeEintraege.count == 4 && claudeEintraege.allSatisfy { $0.zweck == .claude && $0.ausgang == .fertig },
              netz.angefragt.map(\.absoluteString).joined(separator: " "))
        check("Quellen vollerLauf: 8 Anfragen an api.github.com (3 Releases, 2 Seiten, Repo, 2 Einzelheiten) und das Archiv",
              netz.anzahl("api.github.com") == 8 && netz.anzahl("codeload.github.com") == 1,
              "api \(netz.anzahl("api.github.com")), codeload \(netz.anzahl("codeload.github.com"))")
        let vorauswahl = fragen.first { $0.kopf.hasPrefix("vorauswahl") }
        let pruefung = fragen.first { $0.kopf.hasPrefix("pruefung") }
        check("Quellen vollerLauf: Vorauswahl ohne Werkzeuge in der Kopie, mit dem Anfang der README",
              vorauswahl?.frage.contains("Styler für Home Assistant") == true && vorauswahl?.kopf.contains("WERKZEUGE") == false
                  && vorauswahl?.kopf.contains("ORDNER=README.md") == true, vorauswahl?.kopf ?? "keine Vorauswahl")
        check("Quellen vollerLauf: Prüfung mit Read, Grep, Glob in der Kopie, mit Text und Dateien des Pull Requests",
              pruefung?.kopf.contains("WERKZEUGE=Read,Grep,Glob") == true && pruefung?.kopf.contains("ORDNER=README.md") == true
                  && pruefung?.frage.contains("Dateien: src/selector.ts") == true
                  && pruefung?.frage.contains("Die Selektoren für ha-card ändern sich.") == true, pruefung?.kopf ?? "keine Prüfung")
        // Anmeldung auffrischen: In der Sperre kann Claude Code eine erneuerte Anmeldung nicht im Schlüsselbund speichern
        // (dort bliebe die alte, die danach nicht mehr gilt, und Claude Code wäre abgemeldet). Deshalb vor jeder Frage in
        // der Sperre ein kurzer Lauf ohne Sperre, ohne Werkzeuge, in einem leeren Ordner, mit dem kleinsten Modell.
        let arten = alleFragen.map { String($0.kopf.prefix { $0 != " " }) }
        let anmeldungen = alleFragen.filter { $0.kopf.hasPrefix("anmeldung") }
        check("Quellen anmeldungAuffrischen: vor jeder Frage in der Sperre frischt ein Lauf ohne Sperre die Anmeldung auf",
              arten == ["anmeldung", "vorauswahl", "anmeldung", "pruefung"]
                  && anmeldungen.allSatisfy { $0.kopf.contains(" FREI") && $0.kopf.contains("MODELL=haiku")
                      && !$0.kopf.contains("WERKZEUGE") && !$0.kopf.contains("ORDNER=") }
                  && fragen.allSatisfy { $0.kopf.contains(" GESPERRT") },
              alleFragen.map(\.kopf).joined(separator: " | "))
        let stand = a.quellenStand[voll.id]
        check("Quellen vollerLauf: letzterLauf je Quelle steht auf dem Beginn des Laufs",
              stand?.letzterLauf == ["probe/uix": start, "probe/frontend": start, "probe/core": start], "\(stand?.letzterLauf ?? [:])")
        check("Quellen vollerLauf: alles, was Claude geprüft hat, ist gesehen (nicht die Neuigkeit, die nie an Claude ging)",
              Set(stand?.gesehen.keys.map { $0 } ?? []) == alleIds.subtracting(["probe/uix#13"]), "\(stand?.gesehen.keys.sorted() ?? [])")
        check("Quellen schluesselGesperrt: die Neuigkeit mit Schlüssel-Muster steht unter „nicht an Claude geschickt“",
              e?.nichtGeschickt.map(\.id) == ["probe/uix#13"], "\(e?.nichtGeschickt.map(\.id) ?? [])")
        check("Quellen schluesselGesperrt: die Fragen an Claude enthalten sie nicht",
              fragen.count == 2 && !fragen.contains { $0.frage.contains("probe/uix#13") || $0.frage.contains("sk-ant-") })

        // nichtsDoppelt: über den echten Weg „Freigeben“. Ein zweiter Lauf mit überlappendem Zeitfenster (letzterLauf
        // zurückgesetzt) schickt geprüfte Neuigkeiten nicht wieder an Claude, auch wenn Claude seine Punkte diesmal anders
        // nummerieren würde; der freigegebene Punkt kommt nicht wieder, keine zweite Aufgabe.
        await model.testdatenNeu(zugriff: .erlaubt)
        _ = model.quellenListeAnlegen("HATS")
        func inHATS() async -> [Aufgabe] { ((try? await model.speicher.aufgaben()) ?? []).filter { $0.liste == "HATS" } }
        a.quellenAuswahl[voll.id] = ["probe/uix#11|0"]
        let freigabe = model.quellenFreigeben(voll.id, undo: nil)
        let hats1 = await inHATS()
        check("Quellen nichtsDoppelt: „Freigeben“ legt den Punkt als Aufgabe in „HATS“ an",
              freigabe == .angelegt(1) && hats1.count == 1 && a.quellenStand[voll.id]?.erledigt.contains("probe/uix#11|0") == true,
              "\(freigabe) \(hats1.map(\.titel))")
        a.quellenStand[voll.id]?.letzterLauf = [:]
        scheinAntwort("vorauswahl", #"["probe/uix#11","probe/uix#12"]"#)
        scheinAntwort("pruefung", #"[{"neuigkeit":"probe/uix#11","zusammenfassung":"Ein anderer Punkt","fundstellen":[],"stufe":"hinweis","loesung":"-"},{"neuigkeit":"probe/uix#11","zusammenfassung":"Die Karte nutzt den alten Selektor","fundstellen":[{"pfad":"custom_components/glaswerk/karte.js","zeile":1}],"stufe":"brichtBald","loesung":"Selektor anpassen"}]"#)
        let (antwort2, _) = await laufen(voll, umgebung(pforte, claude: schein))
        let e2 = a.wachergebnisse[voll.id]
        let fragen2 = scheinFragen()
        let hats2 = await inHATS()
        check("Quellen nichtsDoppelt: im zweiten Lauf kommt kein Punkt wieder, Claude bekommt nichts Geprüftes noch einmal, keine zweite Aufgabe",
              e2?.befunde.isEmpty == true && e2?.ohneBezug.isEmpty == true && fragen2.isEmpty && hats2.count == 1
                  && e2?.nichtGeschickt.map(\.id) == ["probe/uix#13"] && antwort2?.text == "0 Punkte betreffen probe/projekt, 0 Neuigkeiten ohne Bezug",
              "\(e2?.befunde.map(\.id) ?? []) \(e2?.ohneBezug.map(\.id) ?? []) \(fragen2.count) Fragen, \(hats2.count) Aufgaben, \(antwort2?.text ?? "-")")

        // offeneBefundeBleiben: weder freigegeben noch abgelehnt → der Befund bleibt, auch wenn der nächste Lauf nichts Neues bringt.
        let offen = probeAgent(probeBeobachtung)
        let offenNetz = QuellenGitHub(probeQuellen(jetzt: jetzt), archiv: archiv)
        let offenPforte = Internetpforte(transport: offenNetz, erlaubnisse: [.github: .erlaubt, .claude: .erlaubt])
        scheinAntwort("vorauswahl", #"["probe/uix#11"]"#)
        scheinAntwort("pruefung", #"[{"neuigkeit":"probe/uix#11","zusammenfassung":"Die Karte nutzt den alten Selektor","fundstellen":[{"pfad":"custom_components/glaswerk/karte.js","zeile":1}],"stufe":"brichtBald","loesung":"Selektor anpassen"}]"#)
        _ = await laufen(offen, umgebung(offenPforte, claude: schein))
        let (offenAntwort, _) = await laufen(offen, umgebung(offenPforte, claude: schein))
        let e9 = a.wachergebnisse[offen.id]
        check("Quellen offeneBefundeBleiben: der offene Befund aus dem ersten Lauf steht nach dem zweiten noch da",
              e9?.befunde.map(\.id) == ["probe/uix#11|0"] && e9?.ohneBezug.isEmpty == true
                  && offenAntwort?.text == "1 Punkt betrifft probe/projekt, 0 Neuigkeiten ohne Bezug",
              "\(e9?.befunde.map(\.id) ?? []) \(e9?.ohneBezug.map(\.id) ?? []) \(offenAntwort?.text ?? "-")")
        // Ein Lauf ohne Claude: der offene Befund bleibt, die Überschrift sagt „nicht geprüft“.
        _ = await laufen(offen, umgebung(offenPforte, claude: nil))
        let e9b = a.wachergebnisse[offen.id]
        check("Quellen offeneBefundeBleiben: auch nach einem Lauf ohne Claude steht der offene Befund da, das Ergebnis ist ungeprüft",
              e9b?.befunde.map(\.id) == ["probe/uix#11|0"] && e9b?.geprueft == false
                  && e9b.map { QuellenErgebnis.kopf($0, projekt: "probe/projekt") }?.hasSuffix("1 offener Punkt aus einem früheren Lauf") == true,
              "\(e9b?.befunde.map(\.id) ?? []) \(e9b.map { QuellenErgebnis.kopf($0, projekt: "probe/projekt") } ?? "-")")
        a.quellenStand[offen.id]?.erledigt.insert("probe/uix#11|0")
        _ = await laufen(offen, umgebung(offenPforte, claude: schein))
        check("Quellen offeneBefundeBleiben: abgelehnt ist er beim nächsten Lauf weg",
              a.wachergebnisse[offen.id]?.befunde.isEmpty == true, "\(a.wachergebnisse[offen.id]?.befunde.map(\.id) ?? [])")
        _ = scheinFragen()

        // vorauswahlUnlesbar: Claude antwortet ohne Liste → Releases und die 10 neuesten Pull Requests werden geprüft, mit Hinweis.
        let unlesbar = probeAgent(probeBeobachtung)
        let unlesbarNetz = QuellenGitHub(probeQuellen(jetzt: jetzt), archiv: archiv)
        let unlesbarPforte = Internetpforte(transport: unlesbarNetz, erlaubnisse: [.github: .erlaubt, .claude: .erlaubt])
        scheinAntwort("vorauswahl", "Folgende Pull Requests sind relevant: #11")
        scheinAntwort("pruefung", nil)
        _ = await laufen(unlesbar, umgebung(unlesbarPforte, claude: schein))
        let e10 = a.wachergebnisse[unlesbar.id]
        let pruefung10 = scheinFragen().first { $0.kopf.hasPrefix("pruefung") }?.frage ?? ""
        check("Quellen vorauswahlUnlesbar: geprüft werden alle Pull Requests (höchstens 10), mit Hinweis",
              ["probe/uix#11", "probe/uix#12", "probe/frontend#21", "probe/core@2026.12.1"].allSatisfy { pruefung10.contains($0) }
                  && e10?.hinweise.contains { $0.contains("Vorauswahl") && $0.contains("nicht lesbar") } == true
                  && unlesbarNetz.anzahl("api.github.com") == 12 && e10?.ohneBezug.count == 6,
              "\(e10?.hinweise ?? []) api \(unlesbarNetz.anzahl("api.github.com"))")

        // pruefungUnlesbar: kein JSON in der Prüfung → keine Befunde, die Liste bleibt, Hinweis.
        let pruefUnlesbar = probeAgent(probeBeobachtung)
        let puNetz = QuellenGitHub(probeQuellen(jetzt: jetzt), archiv: archiv)
        let puPforte = Internetpforte(transport: puNetz, erlaubnisse: [.github: .erlaubt, .claude: .erlaubt])
        scheinAntwort("vorauswahl", #"["probe/uix#11"]"#)
        scheinAntwort("pruefung", "Das betrifft das Projekt sehr wahrscheinlich.")
        let (puAntwort, puFehler) = await laufen(pruefUnlesbar, umgebung(puPforte, claude: schein))
        let e11 = a.wachergebnisse[pruefUnlesbar.id]
        _ = scheinFragen()
        check("Quellen pruefungUnlesbar: keine Befunde, alle Neuigkeiten bleiben ohne Bezug, Hinweis „nicht lesbar“",
              puFehler == nil && e11?.befunde.isEmpty == true && e11?.ohneBezug.count == 6
                  && e11?.hinweise.contains { $0.hasPrefix("Die Antwort von Claude war nicht lesbar") } == true && e11?.geprueft == false,
              "\(e11?.hinweise ?? [])")
        let puStand = a.quellenStand[pruefUnlesbar.id]
        check("Quellen pruefungUnlesbar: keine Quelle rückt vor, nichts ist gesehen, die Antwort sagt „nicht geprüft“ statt „ohne Bezug“",
              puStand?.letzterLauf.isEmpty == true && puStand?.gesehen.isEmpty == true
                  && puAntwort?.text == "6 Neuigkeiten, nicht gegen probe/projekt geprüft",
              "\(puStand?.letzterLauf ?? [:]) \(puAntwort?.text ?? "-")")

        // claudeFehler: Claude Code endet bei der Prüfung mit Fehler → keine Befunde, die Liste bleibt, Hinweis.
        let cf = probeAgent(probeBeobachtung)
        let cfNetz = QuellenGitHub(probeQuellen(jetzt: jetzt), archiv: archiv)
        let cfPforte = Internetpforte(transport: cfNetz, erlaubnisse: [.github: .erlaubt, .claude: .erlaubt])
        scheinAntwort("pruefung", nil)
        scheinFehler("pruefung", true)
        let (_, cfFehler) = await laufen(cf, umgebung(cfPforte, claude: schein))
        scheinFehler("pruefung", false)
        let e12 = a.wachergebnisse[cf.id]
        _ = scheinFragen()
        check("Quellen claudeFehler: endet Claude mit Fehler, bleibt die Liste, mit lesbarem Hinweis und ohne Befunde",
              cfFehler == nil && e12?.befunde.isEmpty == true && e12?.ohneBezug.count == 6
                  && e12?.hinweise.contains { $0.contains("nicht geantwortet") || $0.contains("antwortet nicht") } == true
                  && e12?.hinweise.contains("Ohne Claude nur die Liste der Neuigkeiten") == true
                  && cfPforte.protokoll.contains { $0.zweck == .claude && $0.ausgang == .fehlgeschlagen } && e12?.geprueft == false,
              "\(e12?.hinweise ?? [])")
        check("Quellen claudeFehler: scheitert Claude, rückt keine Quelle vor", a.quellenStand[cf.id]?.letzterLauf.isEmpty == true,
              "\(a.quellenStand[cf.id]?.letzterLauf ?? [:])")
        let (_, cf2Fehler) = await laufen(cf, umgebung(cfPforte, claude: schein))
        let e12b = a.wachergebnisse[cf.id]
        _ = scheinFragen()
        check("Quellen claudeFehler: der nächste Lauf holt dieselben Neuigkeiten wieder, Claude prüft sie, dann rücken die Quellen vor",
              cf2Fehler == nil && e12b?.geprueft == true && e12b?.ohneBezug.count == 6 && a.quellenStand[cf.id]?.letzterLauf.count == 3,
              "\(e12b?.ohneBezug.count ?? -1) \(e12b?.hinweise ?? [])")

        // anmeldungFehlt: lässt sich die Anmeldung nicht auffrischen (abgemeldet), fragt Mothership Claude in der Sperre
        // gar nicht erst; ein Hinweis sagt, wo man sich anmeldet.
        let af = probeAgent(probeBeobachtung)
        let afPforte = Internetpforte(transport: QuellenGitHub(probeQuellen(jetzt: jetzt), archiv: archiv),
                                      erlaubnisse: [.github: .erlaubt, .claude: .erlaubt])
        scheinFehler("anmeldung", true)
        let (_, afFehler) = await laufen(af, umgebung(afPforte, claude: schein))
        scheinFehler("anmeldung", false)
        let e13 = a.wachergebnisse[af.id]
        let afFragen = scheinFragen(mitAnmeldung: true)
        check("Quellen anmeldungFehlt: ohne gültige Anmeldung keine Frage in der Sperre, Hinweis auf Einstellungen > KI",
              afFehler == nil && afFragen.map { String($0.kopf.prefix { $0 != " " }) } == ["anmeldung"]
                  && e13?.hinweise.contains { $0.contains("nicht angemeldet") && $0.contains("Einstellungen > KI") } == true
                  && e13?.geprueft == false && e13?.ohneBezug.count == 6,
              "\(afFragen.map(\.kopf)) \(e13?.hinweise ?? [])")

        await quellenLaufGrenzen(model: model, probeAgent: probeAgent, umgebung: umgebung, laufen: laufen, schein: schein,
                                 archiv: archiv, jetzt: jetzt)

        // ohneClaude: nur die Liste der Neuigkeiten; GitHub wird trotzdem gefragt, keine Kopie, keine Frage an Claude.
        let ohne = probeAgent(probeBeobachtung)
        let ohneNetz = QuellenGitHub(probeQuellen(jetzt: jetzt), archiv: archiv)
        let ohnePforte = Internetpforte(transport: ohneNetz, erlaubnisse: [.github: .erlaubt])
        let (_, ohneFehler) = await laufen(ohne, umgebung(ohnePforte, claude: nil))
        let e3 = a.wachergebnisse[ohne.id]
        check("Quellen ohneClaude: das Ergebnis ist nur die Liste aller Neuigkeiten, mit Hinweis",
              ohneFehler == nil && e3?.befunde.isEmpty == true && Set(e3?.ohneBezug.map(\.id) ?? []) == alleIds
                  && e3?.nichtGeschickt.isEmpty == true && e3?.hinweise.contains("Ohne Claude nur die Liste der Neuigkeiten") == true,
              "\(e3?.ohneBezug.map(\.id) ?? []) \(e3?.hinweise ?? [])")
        let kopf3 = e3.map { QuellenErgebnis.kopf($0, projekt: "probe/projekt") } ?? "-"
        check("Quellen ohneClaude: das Ergebnis ist ungeprüft, die Überschrift sagt „7 Neuigkeiten, nicht gegen probe/projekt geprüft“",
              e3?.geprueft == false && kopf3 == "7 Neuigkeiten, nicht gegen probe/projekt geprüft", kopf3)
        check("Quellen ohneClaude: die Pforte wurde trotzdem gefragt, keine Kopie, keine Frage an Claude",
              ohneNetz.anzahl("api.github.com") == 5 && ohneNetz.anzahl("codeload.github.com") == 0
                  && ohnePforte.protokoll.allSatisfy { $0.zweck == .github } && scheinFragen().isEmpty)

        // grenzeErreicht: Quelle B antwortet mit Fehler (wie 403): A und C kommen, B nicht; B wird beim nächsten Mal nachgeholt.
        let grenze = probeAgent(probeBeobachtung)
        let t0 = jetzt.addingTimeInterval(-5 * 86400)
        a.quellenStand[grenze.id] = QuellenStand(letzterLauf: ["probe/uix": t0, "probe/frontend": t0])
        let grenzNetz = QuellenGitHub(probeQuellen(jetzt: jetzt), archiv: archiv, gesperrt: ["probe/frontend"])
        let grenzPforte = Internetpforte(transport: grenzNetz, erlaubnisse: [.github: .erlaubt])
        let grenzStart = Date()
        let (_, grenzFehler) = await laufen(grenze, umgebung(grenzPforte, claude: nil, jetzt: grenzStart))
        let e4 = a.wachergebnisse[grenze.id]
        let ids4 = Set(e4?.ohneBezug.map(\.id) ?? [])
        check("Quellen grenzeErreicht: Quelle A im Ergebnis, nichts von B, ein Hinweis nennt B",
              grenzFehler == nil && ids4.contains("probe/uix#11") && ids4.contains("probe/core@2026.12.1")
                  && !ids4.contains { $0.hasPrefix("probe/frontend") } && e4?.hinweise.contains { $0.contains("probe/frontend") } == true,
              "\(ids4) \(e4?.hinweise ?? [])")
        let stand4 = a.quellenStand[grenze.id]?.letzterLauf ?? [:]
        check("Quellen grenzeErreicht: letzterLauf von B bleibt, der von A rückt auf den Beginn des Laufs vor",
              stand4["probe/frontend"] == t0 && stand4["probe/uix"] == grenzStart && stand4["probe/core"] == grenzStart, "\(stand4)")

        // vieleNeuigkeiten: drei volle Seiten mit Pull Requests; nur zwei werden geholt.
        let viele = probeAgent(Beobachtung(quellen: [Quellrepo(name: "probe/viel", pullRequests: true)], projekt: "probe/projekt",
                                           schwerpunkt: "", liste: "HATS"))
        var vielQuelle = QuellenGitHub.Quelle()
        vielQuelle.seiten = (0..<3).map { s in probeJSON((0..<100).map { i in probePR("probe/viel", 1000 + s * 100 + i, "PR \(i)", vor: 1, jetzt: jetzt) }) }
        let vielNetz = QuellenGitHub(["probe/viel": vielQuelle], archiv: archiv)
        let vielPforte = Internetpforte(transport: vielNetz, erlaubnisse: [.github: .erlaubt])
        _ = await laufen(viele, umgebung(vielPforte, claude: nil))
        let e5 = a.wachergebnisse[viele.id]
        check("Quellen vieleNeuigkeiten: nur 2 Seiten geholt, Hinweis „nur die neuesten 200“",
              vielNetz.angefragt.filter { $0.path.hasSuffix("/pulls") }.count == 2 && e5?.ohneBezug.count == 200
                  && e5?.hinweise.contains { $0.contains("nur die neuesten 200") } == true && vielNetz.anzahl("api.github.com") <= 40,
              "\(vielNetz.angefragt.count) \(e5?.hinweise ?? [])")
        // 25 Quellen mit Pull Requests bräuchten 50 Anfragen: bei 40 ist Schluss, mit Hinweis; der Rest kommt beim nächsten Mal.
        let namen = (1...25).map { "probe/q\($0)" }
        let breit = probeAgent(Beobachtung(quellen: namen.map { Quellrepo(name: $0, pullRequests: true) }, projekt: "probe/projekt",
                                           schwerpunkt: "", liste: "HATS"))
        let breitNetz = QuellenGitHub([:], archiv: archiv)
        let breitPforte = Internetpforte(transport: breitNetz, erlaubnisse: [.github: .erlaubt])
        _ = await laufen(breit, umgebung(breitPforte, claude: nil))
        let e6 = a.wachergebnisse[breit.id]
        let stand6 = a.quellenStand[breit.id]?.letzterLauf ?? [:]
        check("Quellen vieleNeuigkeiten: höchstens 40 Anfragen an api.github.com je Lauf, mit Hinweis; nicht geholte Quellen rücken nicht vor",
              breitNetz.anzahl("api.github.com") == 40 && e6?.hinweise.contains { $0.contains("höchstens 40") } == true
                  && stand6.count == 20 && stand6["probe/q21"] == nil,
              "\(breitNetz.anzahl("api.github.com")) \(stand6.count) \(e6?.hinweise ?? [])")

        // M1: Claude Code hinter einem Skript, das in der Sperre scheitert, und Claude Code direkt im Home-Ordner.
        let huelle = TestDaten.scheinClaudeOrdner.appendingPathComponent("claude-huelle")
        // Außerhalb der Sperre springt es zum Schein-Claude (die Anmeldung lässt sich auffrischen), in der Sperre scheitert es.
        let huellenSkript = "#!/bin/sh\nif ( : > \"$(dirname \"$0\")/.frei-$$\" ) 2>/dev/null; then rm -f \"$(dirname \"$0\")/.frei-$$\"; exec \"\(schein)\" \"$@\"; fi\nexit 1\n"
        try? Data(huellenSkript.utf8).write(to: huelle)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: huelle.path)
        let skript = probeAgent(probeBeobachtung)
        let skriptNetz = QuellenGitHub(probeQuellen(jetzt: jetzt), archiv: archiv)
        let skriptPforte = Internetpforte(transport: skriptNetz, erlaubnisse: [.github: .erlaubt, .claude: .erlaubt])
        let (_, skriptFehler) = await laufen(skript, umgebung(skriptPforte, claude: huelle.path))
        let e7 = a.wachergebnisse[skript.id]
        check("Quellen claudeSkript: scheitert Claude Code hinter einem Skript, sagt ein Hinweis warum; die Liste bleibt",
              skriptFehler == nil && e7?.befunde.isEmpty == true && e7?.ohneBezug.count == 6
                  && e7?.hinweise.contains { $0.contains("über ein Skript") } == true
                  && e7?.hinweise.contains("Ohne Claude nur die Liste der Neuigkeiten") == true
                  && skriptPforte.protokoll.contains { $0.zweck == .claude && $0.ausgang == .fehlgeschlagen } && e7?.geprueft == false,
              "\(e7?.hinweise ?? [])")
        let heim = probeAgent(probeBeobachtung)
        let heimNetz = QuellenGitHub(probeQuellen(jetzt: jetzt), archiv: archiv)
        let heimPforte = Internetpforte(transport: heimNetz, erlaubnisse: [.github: .erlaubt, .claude: .erlaubt])
        let (_, heimFehler) = await laufen(heim, umgebung(heimPforte, claude: NSHomeDirectory() + "/mothership-probe-\(getpid())"))
        let e8 = a.wachergebnisse[heim.id]
        check("Quellen claudeZuWeit: läge die Sperre zu weit, sagt ein Hinweis das; keine Kopie, keine Frage an Claude",
              heimFehler == nil && e8?.hinweise.contains { $0.contains("Claude Code liegt so, dass") } == true && e8?.geprueft == false
                  && heimNetz.anzahl("codeload.github.com") == 0 && !heimPforte.protokoll.contains { $0.zweck == .claude }
                  && scheinFragen().isEmpty,
              "\(e8?.hinweise ?? [])")
    }

    /// Gewählte Pull Requests über der Grenze von 10 warten auf den nächsten Lauf (nicht „ohne Bezug“, nicht gesehen) und
    /// werden dann geprüft. Eine Kopie über den Grenzen fürs Entpacken: Hinweis, Claude prüft nichts, keine Quelle rückt vor.
    private static func quellenLaufGrenzen(model: AppModel, probeAgent: (Beobachtung?) -> Agent,
                                           umgebung: (Internetpforte, String?, Date) -> Quellenumgebung,
                                           laufen: (Agent, Quellenumgebung) async -> (Agentenantwort?, Error?),
                                           schein: String, archiv: Data, jetzt: Date) async {
        let a = model.agenten
        let zwoelf = probeAgent(Beobachtung(quellen: [Quellrepo(name: "probe/zwoelf", pullRequests: true)], projekt: "probe/projekt",
                                            schwerpunkt: "", liste: "HATS"))
        var quelle = QuellenGitHub.Quelle()
        let nummern = Array(501...512)
        quelle.seiten = [probeJSON(nummern.map { probePR("probe/zwoelf", $0, "PR \($0)", vor: 1, jetzt: jetzt) })]
        let netz = QuellenGitHub(["probe/zwoelf": quelle], archiv: archiv)
        let pforte = Internetpforte(transport: netz, erlaubnisse: [.github: .erlaubt, .claude: .erlaubt])
        let alle = nummern.map { "probe/zwoelf#\($0)" }
        scheinAntwort("vorauswahl", probeJSON(alle))
        scheinAntwort("pruefung", nil)
        let (antwort, _) = await laufen(zwoelf, umgebung(pforte, schein, .now))
        let e = a.wachergebnisse[zwoelf.id]
        let pruefung1 = scheinFragen().first { $0.kopf.hasPrefix("pruefung") }?.frage ?? ""
        let warten = Array(alle.suffix(2))
        check("Quellen ueberGrenze: 10 gewählte Pull Requests geprüft, 2 warten auf den nächsten Lauf (nicht ohne Bezug, nicht gesehen)",
              e?.geprueft == true && e?.ungeprueft.map(\.id) == warten && e?.ohneBezug.count == 10
                  && !warten.contains { pruefung1.contains($0) } && warten.allSatisfy { a.quellenStand[zwoelf.id]?.gesehen[$0] == nil }
                  && e?.hinweise.contains { $0.contains("2 davon prüft der nächste Lauf") } == true,
              "\(e?.ungeprueft.map(\.id) ?? []) \(e?.ohneBezug.count ?? -1) \(e?.hinweise ?? [])")
        let kopf = e.map { QuellenErgebnis.kopf($0, projekt: "probe/projekt") } ?? "-"
        check("Quellen ueberGrenze: Überschrift und Antwort sagen, dass 2 Neuigkeiten der nächste Lauf prüft",
              kopf == "Keine offenen Punkte für probe/projekt; 2 Neuigkeiten prüft der nächste Lauf"
                  && antwort?.text == "0 Punkte betreffen probe/projekt, 10 Neuigkeiten ohne Bezug; 2 Neuigkeiten prüft der nächste Lauf",
              "\(kopf) | \(antwort?.text ?? "-")")
        _ = await laufen(zwoelf, umgebung(pforte, schein, .now))
        let e2 = a.wachergebnisse[zwoelf.id]
        let pruefung2 = scheinFragen().first { $0.kopf.hasPrefix("pruefung") }?.frage ?? ""
        check("Quellen ueberGrenze: der nächste Lauf bietet die 2 wieder an und prüft sie; danach sind sie gesehen",
              warten.allSatisfy { pruefung2.contains($0) } && e2?.ungeprueft.isEmpty == true && e2?.ohneBezug.map(\.id) == warten
                  && warten.allSatisfy { a.quellenStand[zwoelf.id]?.gesehen[$0] != nil },
              "\(e2?.ungeprueft.map(\.id) ?? []) \(e2?.ohneBezug.map(\.id) ?? [])")

        // Kopie über den Grenzen fürs Entpacken (hier 10 Bytes).
        let gross = probeAgent(probeBeobachtung)
        let grossNetz = QuellenGitHub(probeQuellen(jetzt: jetzt), archiv: archiv)
        let grossPforte = Internetpforte(transport: grossNetz, erlaubnisse: [.github: .erlaubt, .claude: .erlaubt])
        let klein = Projektkopie.Entpackgrenzen(bytes: 10, eintraege: 50_000)
        let u = Quellenumgebung(pforte: grossPforte, kopie: { try await model.projektkopieAuffrischen($0, pforte: grossPforte, grenzen: klein) },
                                claudeOrt: { schein })
        _ = await laufen(gross, u)
        let eg = a.wachergebnisse[gross.id]
        check("Quellen kopieZuGross: ist das Archiv ausgepackt zu groß, sagt ein Hinweis das; Claude prüft nichts, keine Quelle rückt vor",
              eg?.hinweise.contains { $0.contains("zu groß für eine Kopie") } == true && eg?.geprueft == false
                  && a.quellenStand[gross.id]?.letzterLauf.isEmpty == true && scheinFragen().isEmpty,
              "\(eg?.hinweise ?? [])")
    }
}

