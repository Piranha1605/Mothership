import Foundation
import TagwerkKit

/// Was ein Lauf von außen braucht: die Pforte, die Projektkopie und Claude.
struct Quellenumgebung {
    let pforte: Internetpforte
    /// Frischt die Kopie des Projekts auf ("besitzer/name") und gibt ihren Ordner zurück.
    let kopie: (String) async throws -> URL
    /// Wo Claude Code liegt, wenn Claude eingeschaltet und bereit ist; nil: der Lauf geht ohne Claude.
    let claudeOrt: () async -> String?
    var jetzt: Date = .now
}

/// Ein Lauf: zählt die Anfragen an api.github.com (codeload.github.com zählt nicht) und sammelt die Hinweise.
private final class Quellenlauf {
    /// GitHub erlaubt ohne Anmeldung 60 Anfragen je Stunde; ein Lauf nimmt höchstens 40.
    static let grenze = 40
    /// Mehr als zwei Seiten zu 100 Pull Requests holt ein Lauf nicht.
    static let pullSeiten = 2

    /// Die Grenze ist erreicht: nichts mehr an api.github.com.
    struct Grenze: Error {}

    let pforte: Internetpforte
    private(set) var anfragen = 0
    var hinweise: [String] = []
    private var grenzeGemeldet = false

    init(pforte: Internetpforte) { self.pforte = pforte }

    /// Eine Anfrage an api.github.com, wenn die Grenze es erlaubt.
    func api(_ url: URL, was: String) async throws -> Data {
        try zaehlen()
        return try await pforte.anfrage(url, zweck: .github, was: was)
    }

    /// Zählt eine Anfrage an api.github.com; an der Grenze einmal der Hinweis, dann `Grenze`.
    func zaehlen() throws {
        guard anfragen < Self.grenze else {
            if !grenzeGemeldet {
                hinweise.append(String(localized: "GitHub: höchstens \(Self.grenze) Anfragen je Lauf. Was fehlt, holt der nächste Lauf."))
                grenzeGemeldet = true
            }
            throw Grenze()
        }
        anfragen += 1
    }

    /// Releases und, wo gewählt, gemischte Pull Requests einer Quelle seit `seit`.
    func holen(_ quelle: Quellrepo, seit: Date) async throws -> [Neuigkeit] {
        let name = quelle.name
        var neu = GitHubQuelle.releases(try await api(GitHubQuelle.releasesURL(name), was: String(localized: "Releases von \(name)")),
                                        quelle: name, seit: seit)
        guard quelle.pullRequests else { return neu }
        for seite in 1...Self.pullSeiten {
            let daten = try await api(GitHubQuelle.pullsURL(name, seite: seite), was: String(localized: "Pull Requests von \(name)"))
            let (prs, weiter) = GitHubQuelle.pullRequests(daten, quelle: name, seit: seit)
            neu += prs
            guard weiter else { break }
            if seite == Self.pullSeiten {
                hinweise.append(String(localized: "„\(name)“: nur die neuesten 200 Pull Requests geholt."))
            }
        }
        return neu
    }
}

/// Warum ein Schritt mit Claude nicht ging: der Satz für die Person (der Lauf geht ohne Claude weiter).
private struct OhneClaude: Error { let satz: String }

/// Was die Prüfung durch Claude ergab: die Befunde, was nach den Einzelheiten die Cloudsperre aufhielt, und gewählte
/// Pull Requests über der Grenze (der nächste Lauf prüft sie).
private struct Pruefung {
    let befunde: [Befund]
    let spaeterGesperrt: [Neuigkeit]
    let spaeter: [Neuigkeit]
}

extension AgentenModell {
    /// „Ohne Claude nur die Liste der Neuigkeiten“: steht im Ergebnis, wenn Claude aus ist oder nicht prüfen konnte.
    static var ohneClaudeHinweis: String { String(localized: "Ohne Claude nur die Liste der Neuigkeiten") }

    /// Ein Lauf des Agenten „Quellen beobachten“: Neuigkeiten holen, Projektkopie auffrischen, Vorauswahl durch Claude,
    /// Einzelheiten holen, Prüfung durch Claude in der Kopie und in der Sperre, Ergebnis speichern.
    /// Ohne Claude ist das Ergebnis die Liste der Neuigkeiten. Scheitert eine Quelle, bleibt ihr letzter Stand, die
    /// anderen kommen. Scheitern Kopie oder Claude, rückt keine Quelle vor (der nächste Lauf holt alles noch einmal).
    /// Was Claude geprüft hat, kommt nicht wieder (`QuellenStand.gesehen`); gewählte Pull Requests über der Grenze
    /// warten in `Wachergebnis.ungeprueft` auf den nächsten Lauf.
    /// Wirft nur, wenn der Agent nicht eingerichtet ist, GitHub nicht erlaubt ist oder der Lauf stoppt.
    func quellenBeobachten(_ agent: Agent, umgebung u: Quellenumgebung) async throws -> Agentenantwort {
        guard let b = agent.beobachtung else { throw AgentenFehler.nichtEingerichtet }
        // Ein Agent fragt nicht nach (er läuft auch, wenn niemand da ist): ohne Erlaubnis kein Schritt ins Internet.
        guard u.pforte.erlaubnis(.github) == .erlaubt else { throw AgentenFehler.githubAus }
        let start = u.jetzt
        let lauf = Quellenlauf(pforte: u.pforte)
        let vorher = quellenStand[agent.id] ?? QuellenStand()
        var vorgeschoben: [String: Date] = [:]

        // 1. Neuigkeiten holen (ohne KI), je Quelle seit ihrem letzten gelungenen Lauf.
        var neuigkeiten: [Neuigkeit] = []
        for quelle in b.quellen {
            guard GitHubQuelle.gueltig(quelle.name) else {
                lauf.hinweise.append(String(localized: "„\(quelle.name)“ ist kein Repo auf GitHub (besitzer/name)."))
                continue
            }
            do {
                neuigkeiten += try await lauf.holen(quelle, seit: Quellenwache.seit(letzter: vorher.letzterLauf[quelle.name], jetzt: start))
                vorgeschoben[quelle.name] = start
            } catch is Quellenlauf.Grenze {
                continue
            } catch {
                try Self.weiterNachFehler(error)
                lauf.hinweise.append(String(localized: "Von „\(quelle.name)“ kam nichts (GitHub nicht erreichbar, Grenze erreicht oder Repo nicht gefunden). Der nächste Lauf holt es nach."))
            }
        }
        // Was ein früherer Lauf nicht prüfen ließ, kommt wieder dazu (es wird ja nicht neu geholt); was Claude schon
        // geprüft hat, nicht.
        let wieder = wachergebnisse[agent.id]?.ungeprueft ?? []
        var doppelt = Set<String>()
        neuigkeiten = (neuigkeiten + wieder).filter {
            !vorher.erledigt.contains($0.id) && vorher.gesehen[$0.id] == nil && doppelt.insert($0.id).inserted
        }

        // 2. bis 5. mit Claude; ohne Claude ist das Ergebnis die Liste der Neuigkeiten.
        var befunde: [Befund] = []
        var ohneBezug = neuigkeiten
        var nichtGeschickt: [Neuigkeit] = []
        var ungeprueft: [Neuigkeit] = []
        // Falsch, sobald Claude nicht prüfen konnte (aus, Sperre, Fehler, unlesbare Antwort): dann ist es nur die Liste.
        var geprueft = true
        // Kopie oder Claude gescheitert (nicht: Claude aus): dann rückt keine Quelle vor.
        var gescheitert = false
        let ort = u.pforte.erlaubnis(.claude) == .erlaubt ? await u.claudeOrt() : nil
        if let ort {
            let (ok, gesperrt) = Quellenwache.zuschicken(neuigkeiten)
            nichtGeschickt = gesperrt
            ohneBezug = ok
            if !ok.isEmpty {
                do {
                    let pruefung = try await quellenPruefen(ok, beobachtung: b, ort: ort, lauf: lauf, umgebung: u)
                    befunde = pruefung.befunde
                    nichtGeschickt += pruefung.spaeterGesperrt
                    ungeprueft = pruefung.spaeter
                    let weg = Set(befunde.map(\.neuigkeit)).union(pruefung.spaeterGesperrt.map(\.id)).union(ungeprueft.map(\.id))
                    ohneBezug = ok.filter { !weg.contains($0.id) }
                } catch let f as OhneClaude {
                    lauf.hinweise += [f.satz, Self.ohneClaudeHinweis]
                    geprueft = false
                    gescheitert = true
                }
            }
        } else {
            lauf.hinweise.append(Self.ohneClaudeHinweis)
            geprueft = false
        }
        // Ohne Prüfung warten, was schon früher wartete, weiter (nur noch dort, nicht auch in der Liste).
        if !geprueft {
            let warten = Set(wieder.map(\.id)).subtracting(nichtGeschickt.map(\.id))
            ungeprueft = neuigkeiten.filter { warten.contains($0.id) }
            ohneBezug.removeAll { warten.contains($0.id) }
        }

        // 6. Ergebnis: was die Person schon abgelehnt oder freigegeben hat (auch während des Laufs), kommt nicht wieder.
        guard self.agent(agent.id) != nil else { throw CancellationError() }
        var stand = quellenStand[agent.id] ?? QuellenStand()
        if !gescheitert { stand.letzterLauf.merge(vorgeschoben) { $1 } }
        // Geprüft hat Claude, was es bekam und nicht über der Grenze lag: mit Befund oder ohne Bezug.
        stand.gesehenMerken(geprueft ? ohneBezug.map(\.id) + befunde.map(\.neuigkeit) : [], am: start)
        quellenStand[agent.id] = stand
        befunde.removeAll { stand.erledigt.contains($0.id) }
        // Offene Befunde früherer Läufe (weder freigegeben noch abgelehnt) bleiben, bis die Person entscheidet; ihre
        // Neuigkeit holt der nächste Lauf ja nicht wieder.
        let neu = Set(befunde.map(\.id))
        befunde += (wachergebnisse[agent.id]?.befunde ?? []).filter { !stand.erledigt.contains($0.id) && !neu.contains($0.id) }
        let mitBefund = Set(befunde.map(\.neuigkeit))
        ohneBezug.removeAll { mitBefund.contains($0.id) }
        let ergebnis = Wachergebnis(zeit: start, befunde: befunde, ohneBezug: ohneBezug, nichtGeschickt: nichtGeschickt,
                                    hinweise: lauf.hinweise, geprueft: geprueft, ungeprueft: ungeprueft)
        wachergebnisMerken(ergebnis, fuer: agent.id)
        return Agentenantwort(text: QuellenErgebnis.zusammenfassung(ergebnis, projekt: b.projekt))
    }

    /// Kopie, Vorauswahl, Einzelheiten und Prüfung. Wirft `OhneClaude` mit Satz, wenn ein Schritt nicht geht; die
    /// Erlaubnis für GitHub weg oder ein Stopp brechen den Lauf ab.
    private func quellenPruefen(_ ok: [Neuigkeit], beobachtung b: Beobachtung, ort: String, lauf: Quellenlauf,
                                umgebung u: Quellenumgebung) async throws -> Pruefung {
        let home = NSHomeDirectory()
        let pfad = ClaudeAbo.umgebung(ProcessInfo.processInfo.environment, ort: ort)["PATH"]
        // Was Claude Code außer der Kopie lesen darf; liegt es so, dass zu viel frei würde, geht es nicht (vor dem Laden).
        let frei: [String]
        do { frei = try Claudesperre.erlaubtLesen(ort: ort, home: home, pfad: pfad) } catch let f as Claudesperre.Fehler {
            throw OhneClaude(satz: f.satz)
        }
        guard GitHubQuelle.gueltig(b.projekt) else {
            throw OhneClaude(satz: String(localized: "„\(b.projekt)“ ist kein Repo auf GitHub (besitzer/name). Trag beim Agenten das Projekt ein."))
        }

        // 2. Projektkopie auffrischen (eine Anfrage an api.github.com, dazu das Archiv).
        let kopie: URL
        do {
            try lauf.zaehlen()
            kopie = try await u.kopie(b.projekt)
        } catch is Quellenlauf.Grenze {
            throw OhneClaude(satz: String(localized: "Für die Kopie von „\(b.projekt)“ war keine Anfrage an GitHub mehr frei."))
        } catch ProjektkopieFehler.zuGross {
            throw OhneClaude(satz: String(localized: "„\(b.projekt)“ ist ausgepackt zu groß für eine Kopie (mehr als 1 GB oder mehr als 50 000 Dateien); Claude hat nichts geprüft."))
        } catch {
            try Self.weiterNachFehler(error)
            throw OhneClaude(satz: String(localized: "Die Kopie von „\(b.projekt)“ ließ sich nicht holen (GitHub nicht erreichbar oder das Archiv größer als 200 MB); Claude hat nichts geprüft."))
        }
        let sperre = Claudesperre.profil(kopie: kopie.path, home: home, erlaubtLesen: frei)
        func fragen(_ frage: String, argumente: [String], zeit: Duration, was: String) async throws -> String {
            try await Self.claudeFragen(frage, ort: ort, pfad: pfad, argumente: argumente, zeit: zeit, kopie: kopie, sperre: sperre,
                                        pforte: u.pforte, was: was)
        }

        // 3. Vorauswahl (ohne Werkzeuge): Titel aller Neuigkeiten und der Anfang der README.
        let auswahl = try await fragen(Quellenwache.vorauswahlFrage(ok, projekt: b.projekt, beschreibung: Self.projektbeschreibung(kopie, projekt: b.projekt)),
                                       argumente: ClaudeAbo.auswahlArgumente, zeit: .seconds(180),
                                       was: String(localized: "Claude: Quellen vorauswählen"))
        let ids: (pruefen: [String], spaeter: [String])
        if Quellenwache.vorauswahlLesbar(auswahl) {
            ids = Quellenwache.vorauswahl(auswahl, aus: ok)
        } else {
            // Sonst blieben alle Pull Requests ungeprüft, und der nächste Lauf holt sie nicht wieder.
            ids = Quellenwache.vorauswahlErsatz(ok)
            lauf.hinweise.append(String(localized: "Die Vorauswahl von Claude war nicht lesbar; geprüft wurden die Releases und die \(Quellenwache.hoechstensPullRequests) neuesten Pull Requests."))
        }
        var gewaehlt = ids.pruefen.compactMap { id in ok.first { $0.id == id } }
        let spaeter = ids.spaeter.compactMap { id in ok.first { $0.id == id } }
        if !spaeter.isEmpty {
            lauf.hinweise.append(String(localized: "Mehr als \(Quellenwache.hoechstensPullRequests) Pull Requests kamen in Frage; \(spaeter.count) davon prüft der nächste Lauf."))
        }

        // 4. Einzelheiten der gewählten Pull Requests (Beschreibung, geänderte Dateien); Releases haben ihren Text schon.
        einzeln: for i in gewaehlt.indices {
            guard gewaehlt[i].art == .pullRequest, let nr = gewaehlt[i].nummer else { continue }
            let quelle = gewaehlt[i].quelle
            do {
                let text = GitHubQuelle.pullText(try await lauf.api(GitHubQuelle.pullURL(quelle, nummer: nr),
                                                                   was: String(localized: "Pull Request \(quelle)#\(nr)")))
                if !text.isEmpty { gewaehlt[i].text = text }
                gewaehlt[i].dateien = GitHubQuelle.dateien(try await lauf.api(GitHubQuelle.pullDateienURL(quelle, nummer: nr),
                                                                              was: String(localized: "Dateien von \(quelle)#\(nr)")))
            } catch is Quellenlauf.Grenze {
                break einzeln
            } catch {
                try Self.weiterNachFehler(error)
                lauf.hinweise.append(String(localized: "Zu „\(quelle)#\(nr)“ fehlen die Einzelheiten; Claude prüft nur den Titel und den Text."))
            }
        }
        // Die Einzelheiten sind neuer Text: noch einmal durch die Cloudsperre.
        let (geprueft, spaeterGesperrt) = Quellenwache.zuschicken(gewaehlt)
        guard !geprueft.isEmpty else { return Pruefung(befunde: [], spaeterGesperrt: spaeterGesperrt, spaeter: spaeter) }

        // 5. Prüfung mit Read, Grep und Glob in der Kopie, in der Sperre.
        let antwort = try await fragen(Quellenwache.pruefungsFrage(geprueft, projekt: b.projekt, schwerpunkt: b.schwerpunkt),
                                       argumente: ClaudeAbo.leseArgumente, zeit: .seconds(600),
                                       was: String(localized: "Claude: Quellen prüfen"))
        do {
            return Pruefung(befunde: try Quellenwache.befunde(antwort, neuigkeiten: geprueft, kopie: kopie),
                            spaeterGesperrt: spaeterGesperrt, spaeter: spaeter)
        } catch {
            throw OhneClaude(satz: String(localized: "Die Antwort von Claude war nicht lesbar; nichts davon wurde übernommen."))
        }
    }

    /// Eine Frage an Claude Code in der Kopie und in der Sperre, mit Eintrag im Protokoll (Zweck Claude). Der Text der
    /// Antwort; scheitert es, `OhneClaude` mit Satz.
    private static func claudeFragen(_ frage: String, ort: String, pfad: String?, argumente: [String], zeit: Duration, kopie: URL,
                                     sperre: String, pforte: Internetpforte, was: String) async throws -> String {
        // Erst die Anmeldung ohne Sperre auffrischen (siehe `ClaudeAbo.auffrischArgumente`); geht das nicht, keine Frage in
        // der Sperre.
        guard try await anmeldungAuffrischen(ort: ort, pforte: pforte) else {
            throw OhneClaude(satz: String(localized: "Claude Code ist nicht angemeldet oder antwortet nicht; Claude hat nichts geprüft. Unter Einstellungen > KI kannst du dich anmelden."))
        }
        let id: UUID
        do {
            id = try await pforte.verbindungBeginnen(.claude, ziel: ClaudeAbo.ziel, adresse: "Claude Code", was: was, fragen: false)
        } catch {
            throw OhneClaude(satz: KIFehler.claudeAus.satz)
        }
        var ausgabe = ""
        do {
            for try await zeile in ClaudeLauf.zeilen(ort: ort, argumente: argumente, eingabe: frage, zeit: zeit, arbeitsordner: kopie,
                                                     sperre: sperre) {
                ausgabe += zeile + "\n"
            }
            try Task.checkCancellation()
        } catch {
            pforte.verbindungBeenden(id, Task.isCancelled ? .abgebrochen : .fehlgeschlagen)
            if Task.isCancelled || error is CancellationError { throw CancellationError() }
            throw OhneClaude(satz: fehlschlagSatz(ort: ort, pfad: pfad))
        }
        guard let text = ClaudeAbo.antwortText(Data(ausgabe.utf8)) else {
            pforte.verbindungBeenden(id, .fehlgeschlagen)
            throw OhneClaude(satz: fehlschlagSatz(ort: ort, pfad: pfad))
        }
        pforte.verbindungBeenden(id, .fertig)
        return text
    }

    /// Ein kurzer Lauf ohne Sperre, ohne Werkzeuge, in einem leeren Ordner: erneuert Claude Code dabei die Anmeldung,
    /// speichert es sie richtig im Schlüsselbund. true, wenn Claude geantwortet hat. Eigener Eintrag im Protokoll.
    /// Ist Claude nicht erlaubt (ausgeschaltet), `OhneClaude` mit dem Satz dazu.
    private static func anmeldungAuffrischen(ort: String, pforte: Internetpforte) async throws -> Bool {
        let id: UUID
        do {
            id = try await pforte.verbindungBeginnen(.claude, ziel: ClaudeAbo.ziel, adresse: "Claude Code",
                                                     was: String(localized: "Claude: Anmeldung auffrischen"), fragen: false)
        } catch {
            throw OhneClaude(satz: KIFehler.claudeAus.satz)
        }
        var ausgabe = ""
        do {
            for try await zeile in ClaudeLauf.zeilen(ort: ort, argumente: ClaudeAbo.auffrischArgumente, eingabe: ClaudeAbo.auffrischFrage,
                                                     zeit: .seconds(60)) {
                ausgabe += zeile + "\n"
            }
        } catch {
            pforte.verbindungBeenden(id, Task.isCancelled ? .abgebrochen : .fehlgeschlagen)
            if Task.isCancelled || error is CancellationError { throw CancellationError() }
            return false
        }
        let ok = ClaudeAbo.antwortText(Data(ausgabe.utf8)) != nil
        pforte.verbindungBeenden(id, ok ? .fertig : .fehlgeschlagen)
        return ok
    }

    /// Warum Claude nicht geantwortet hat. Startet Claude Code über ein Skript, sieht die Sperre das eigentliche Programm
    /// nicht: das sagt der Satz dann ausdrücklich.
    private static func fehlschlagSatz(ort: String, pfad: String?) -> String {
        guard Claudesperre.startetUeberSkript(ort, pfad: pfad) else { return KIFehler.claudeAntwortetNicht.satz }
        return String(localized: "Claude hat in der Sperre nicht geantwortet. Claude Code startet hier über ein Skript; die Sperre sieht nicht, wohin es springt. Installiere Claude Code von claude.com/code (Ort ~/.local/bin/claude).")
    }

    /// Die ersten 2000 Zeichen von README.md der Kopie; fehlt sie, nur der Name des Projekts.
    static func projektbeschreibung(_ kopie: URL, projekt: String) -> String {
        guard let text = try? String(contentsOf: kopie.appendingPathComponent("README.md"), encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return projekt }
        return String(text.prefix(2000))
    }

    /// Nach einem Fehler beim Holen: ein Stopp oder die zurückgenommene Erlaubnis brechen den Lauf ab, sonst geht es weiter.
    private static func weiterNachFehler(_ error: Error) throws {
        if error is CancellationError || Task.isCancelled { throw CancellationError() }
        switch error as? InternetFehler {
        case .abgebrochen: throw CancellationError()
        case .nichtErlaubt(.github): throw AgentenFehler.githubAus
        default: return
        }
    }
}

extension AppModel {
    /// Die Umgebung eines echten Laufs: die Pforte der App, die Kopie unter Application Support und Claude über das Abo,
    /// nur wenn es unter Einstellungen > KI eingeschaltet und bereit ist.
    func quellenUmgebung() -> Quellenumgebung {
        let pforte = internet.pforte
        return Quellenumgebung(pforte: pforte, kopie: { [weak self] repo in
            guard let self else { throw CancellationError() }
            return try await projektkopieAuffrischen(repo, pforte: pforte)
        }, claudeOrt: { [weak self] in
            guard let self, ki.verwaltung.claudeAn else { return nil }
            return await claude.bereiterOrt()
        })
    }
}
