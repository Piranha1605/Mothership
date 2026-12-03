import Foundation

// S-089: das Wiki nach festen Regeln prüfen, ohne KI. Nachgebaut aus dem Prüfskript des Vaults (`.tools/pruefen.py`),
// nicht aufgerufen: es liegt nicht in jedem Wiki. Gleiche Regeln, gleiche Funde; was sicher geht, lässt sich beheben.

public struct Wikifund: Equatable, Hashable, Sendable, Identifiable {
    public enum Art: String, CaseIterable, Sendable {
        case toterLink, indexNenntFehlende, nameDoppelt, ausserhalbThemen, keinKebab, kopfzeileFehlt, feldFehlt, typFalsch,
             tagsFalsch, nichtImIndex, keinAusgehenderLink, keinEingehenderLink, rohOhneQuelle, leer, fremdImStamm
    }

    public let art: Art
    /// Die Datei des Funds (relativ zum Wiki-Ordner); bei Fremdem im Stamm sein Name.
    public let pfad: String
    /// Was genau: der tote Link, das fehlende Feld, die Tags, die vorn stehen sollen, die andere Datei gleichen Namens.
    public let detail: String
    public var id: String { "\(art.rawValue)|\(pfad)|\(detail)" }

    public init(art: Art, pfad: String, detail: String = "") {
        self.art = art
        self.pfad = pfad
        self.detail = detail
    }

    /// Lässt sich ohne Rückfrage beheben (Inhaltsverzeichnis ergänzen, Tags richten, Kopfzeile oder Feld ergänzen).
    public var behebbar: Bool {
        switch art {
        case .nichtImIndex, .tagsFalsch, .kopfzeileFehlt: true
        case .feldFehlt: detail != "type"
        default: false
        }
    }

    /// Die Zeile, wie sie das Prüfskript ausgibt (für den Vergleich mit ihm).
    public var skriptzeile: String {
        switch art {
        case .nameDoppelt: "Name doppelt: \(pfad) und \(detail)"
        case .toterLink, .indexNenntFehlende: "Toter Link: [[\(detail)]] in \(pfad)"
        case .ausserhalbThemen: detail.isEmpty ? "Seite außerhalb der Themenordner: \(pfad)" : "Seite außerhalb von sources/entities/concepts/analyses: \(pfad)"
        case .keinKebab: "Dateiname nicht in Kebab-Case: \(pfad)"
        case .kopfzeileFehlt: "Kopfzeile fehlt: \(pfad)"
        case .feldFehlt: "Feld '\(detail)' fehlt in der Kopfzeile: \(pfad)"
        case .typFalsch:
            if let at = detail.lastIndex(of: "@") {
                "type '\(detail[..<at])' passt nicht zum Ordner \(detail[detail.index(after: at)...])/: \(pfad)"
            } else {
                "type '\(detail)' ist keine Seitenart: \(pfad)"
            }
        case .tagsFalsch: "Tags beginnen nicht mit dem Ordnerbaum (soll [\(detail), …]): \(pfad)"
        case .nichtImIndex: "Nicht in index.md: \(pfad)"
        case .keinAusgehenderLink: "Kein ausgehender Link: \(pfad)"
        case .keinEingehenderLink: "Kein eingehender Link von einer anderen Wiki-Seite: \(pfad)"
        case .rohOhneQuelle: "Rohquelle ohne Quellseite (offen für Ingest): \(pfad)"
        case .leer: "Leere Datei: \(pfad)"
        case .fremdImStamm: "Unerwartet im Vault-Stamm: \(pfad)"
        }
    }
}

public enum Wikipruefung {
    public static let typJeOrdner = ["sources": "source", "entities": "entity", "concepts": "concept", "analyses": "analysis"]
    public static let typen: Set<String> = ["source", "entity", "concept", "analysis"]
    public static let felder = ["title", "type", "created", "updated", "tags", "sources"]
    public static let erlaubtImStamm: Set<String> = ["raw", "wiki", "files", "journal", ".claude", ".tools", "index.md", "log.md",
                                                     "CLAUDE.md", "AGENTS.md", "ARBEITSREGELN.md", "ANLEITUNG.md", ".gitignore",
                                                     ".git", ".trash", ".DS_Store"]

    public struct Ergebnis: Equatable, Sendable {
        public var funde: [Wikifund]
        public var dateien: Int
        public var seiten: Int
        public var links: Int
        public init(funde: [Wikifund], dateien: Int, seiten: Int, links: Int) {
            self.funde = funde; self.dateien = dateien; self.seiten = seiten; self.links = links
        }
    }

    // MARK: Bausteine wie im Skript

    private static let linkMuster = try! NSRegularExpression(pattern: #"\[\[([^\]|#]+)(?:#[^\]|]*)?(?:\|[^\]]*)?\]\]"#)
    private static let codeMuster = try! NSRegularExpression(pattern: #"```.*?```|`[^`\n]*`"#, options: [.dotMatchesLineSeparators])
    private static let rohMuster = try! NSRegularExpression(pattern: #"`raw/([^`]+)`"#)
    private static let kebab = try! NSRegularExpression(pattern: #"^[a-z0-9]+(-[a-z0-9]+)*$"#)
    private static let themenMuster = try! NSRegularExpression(pattern: "```themen\n(.*?)```", options: [.dotMatchesLineSeparators])

    private static func treffer(_ muster: NSRegularExpression, _ text: String) -> [String] {
        let ns = text as NSString
        return muster.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)) }
    }

    /// Alle `[[Links]]` außerhalb von Code-Stellen (Ziel ohne Abschnitt und Anzeige, ohne Leerraum außen).
    public static func links(_ text: String) -> [String] {
        let ohneCode = codeMuster.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "")
        return treffer(linkMuster, ohneCode).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    /// Der Dateiname ohne Endung (wie `Path.stem`).
    public static func stamm(_ pfad: String) -> String {
        let name = (pfad as NSString).lastPathComponent
        guard let punkt = name.lastIndex(of: "."), punkt != name.startIndex else { return name }
        return String(name[..<punkt])
    }

    /// Die Themenordner aus dem Block ```themen in AGENTS.md (leer: Aufbau nach Seitenart).
    public static func themenordner(agents: String?) -> Set<String> {
        guard let agents, let block = treffer(themenMuster, agents).first else { return [] }
        return Set(block.split(separator: "\n").map { $0.split(separator: "|", maxSplits: 1).first.map(String.init) ?? "" }
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }

    /// Die Kopfzeile wie im Skript: nur `name: wert`-Zeilen, die nicht eingerückt sind.
    public static func kopf(_ text: String) -> [String: String]? {
        guard text.hasPrefix("---\n") else { return nil }
        let rest = text.dropFirst(4)
        guard let ende = rest.range(of: "\n---") else { return nil }
        var felder: [String: String] = [:]
        for zeile in rest[..<ende.lowerBound].split(separator: "\n", omittingEmptySubsequences: false)
            where zeile.contains(":") && !zeile.hasPrefix(" ") {
            let teile = zeile.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            felder[teile[0].trimmingCharacters(in: .whitespaces)] = teile.count > 1 ? teile[1].trimmingCharacters(in: .whitespaces) : ""
        }
        return felder
    }

    /// `[a, b]` aus der Kopfzeile als Liste.
    static func tagliste(_ wert: String) -> [String]? {
        let wert = wert.trimmingCharacters(in: .whitespaces)
        guard wert.hasPrefix("["), wert.hasSuffix("]") else { return nil }
        return wert.dropFirst().dropLast().split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"'")) }
            .filter { !$0.isEmpty }
    }

    // MARK: Prüfen

    /// `dateien`: alle Dateien des Wikis (relativ, ohne versteckte Ordner und `files/`), `texte`: die Texte der Markdown-
    /// Dateien, `stamm`: die Einträge im Wiki-Ordner selbst (auch Ordner), `existiert`: ob es einen Pfad gibt (für Links
    /// mit Ordner, die auch nach `files/` zeigen dürfen).
    public static func pruefen(dateien: [String], texte: [String: String], stamm eintraege: [String], agents: String?,
                               existiert: ((String) -> Bool)? = nil) -> Ergebnis {
        // Wie Pythons read_text: Zeilenenden \r\n zählen als \n (in Swift ist \r\n ein einziges Zeichen).
        let texte = texte.mapValues(lf)
        let agents = agents.map(lf)
        var funde: [Wikifund] = []
        let alle = Set(dateien)
        let existiert = existiert ?? { alle.contains($0) }
        let md = dateien.filter { $0.hasSuffix(".md") && !$0.split(separator: "/").contains { $0.hasPrefix(".") } && !$0.hasPrefix("files/") }.sorted()
        var namen: [String: String] = [:]
        for pfad in md {
            let name = stamm(pfad)
            if let anderer = namen[name] { funde.append(Wikifund(art: .nameDoppelt, pfad: pfad, detail: anderer)) }
            namen[name] = pfad
        }
        func zielDa(_ link: String) -> Bool {
            let ziel = link.hasSuffix(".md") ? String(link.dropLast(3)) : link
            if ziel.contains("/") { return existiert(ziel) || existiert(ziel + ".md") }
            return namen[ziel] != nil
        }
        // Tote Links in allen Dateien; einer im Inhaltsverzeichnis heißt: es nennt eine Seite, die es nicht gibt.
        var linkzahl = 0
        var linksJe: [String: [String]] = [:]
        for pfad in md {
            let l = links(texte[pfad] ?? "")
            linksJe[pfad] = l
            linkzahl += l.count
            for link in l where !zielDa(link) {
                funde.append(Wikifund(art: pfad == "index.md" ? .indexNenntFehlende : .toterLink, pfad: pfad, detail: link))
            }
        }

        let wiki = md.filter { $0.hasPrefix("wiki/") }
        let indexLinks = Set((linksJe["index.md"] ?? []).map(stamm))
        var eingehend = Dictionary(wiki.map { (stamm($0), 0) }, uniquingKeysWith: { a, _ in a })
        for pfad in wiki {
            for link in linksJe[pfad] ?? [] {
                let name = stamm(link)
                if eingehend[name] != nil, name != stamm(pfad) { eingehend[name, default: 0] += 1 }
            }
        }
        let themen = themenordner(agents: agents)
        var quellLinks = Set<String>()
        for pfad in wiki {
            let teile = pfad.split(separator: "/").map(String.init)
            let text = texte[pfad] ?? ""
            let kopf = kopf(text)
            if teile.count >= 2, teile[1] == "sources" || (!themen.isEmpty && kopf?["type"] == "source") {
                quellLinks.formUnion((linksJe[pfad] ?? []).map(stamm))
                quellLinks.formUnion(treffer(rohMuster, text).map(stamm))
            }
            if !themen.isEmpty {
                guard teile.count >= 3, themen.contains(teile[1]) else {
                    funde.append(Wikifund(art: .ausserhalbThemen, pfad: pfad)); continue
                }
            } else if teile.count < 3 || typJeOrdner[teile[1]] == nil {
                funde.append(Wikifund(art: .ausserhalbThemen, pfad: pfad, detail: "art")); continue
            }
            let name = stamm(pfad)
            if kebab.firstMatch(in: name, range: NSRange(location: 0, length: (name as NSString).length)) == nil {
                funde.append(Wikifund(art: .keinKebab, pfad: pfad))
            }
            if let kopf {
                for feld in felder where kopf[feld] == nil { funde.append(Wikifund(art: .feldFehlt, pfad: pfad, detail: feld)) }
                if !themen.isEmpty {
                    if !typen.contains(kopf["type"] ?? "") { funde.append(Wikifund(art: .typFalsch, pfad: pfad, detail: kopf["type"] ?? "None")) }
                    let soll = Array(teile[1..<(teile.count - 1)])
                    let ist = tagliste(kopf["tags"] ?? "")
                    if ist == nil || Array(ist!.prefix(soll.count)) != soll {
                        funde.append(Wikifund(art: .tagsFalsch, pfad: pfad, detail: soll.joined(separator: ", ")))
                    }
                } else if kopf["type"] != typJeOrdner[teile[1]] {
                    funde.append(Wikifund(art: .typFalsch, pfad: pfad, detail: (kopf["type"] ?? "None") + "@" + teile[1]))
                }
            } else {
                funde.append(Wikifund(art: .kopfzeileFehlt, pfad: pfad))
            }
            if !indexLinks.contains(name) { funde.append(Wikifund(art: .nichtImIndex, pfad: pfad)) }
            if (linksJe[pfad] ?? []).isEmpty { funde.append(Wikifund(art: .keinAusgehenderLink, pfad: pfad)) }
            if eingehend[name] == 0 { funde.append(Wikifund(art: .keinEingehenderLink, pfad: pfad)) }
        }
        // Rohquellen: jede braucht eine Quellseite.
        for pfad in dateien.sorted() where pfad.hasPrefix("raw/") {
            let teile = pfad.split(separator: "/")
            let name = String(teile.last ?? "")
            guard name != ".gitkeep", name != ".DS_Store", !teile.contains("assets") else { continue }
            if !quellLinks.contains(stamm(pfad)) { funde.append(Wikifund(art: .rohOhneQuelle, pfad: pfad)) }
        }
        for pfad in md where (texte[pfad] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            funde.append(Wikifund(art: .leer, pfad: pfad))
        }
        for name in eintraege.sorted() where !erlaubtImStamm.contains(name) && !name.hasPrefix(".") {
            funde.append(Wikifund(art: .fremdImStamm, pfad: name))
        }
        return Ergebnis(funde: funde, dateien: md.count, seiten: wiki.count, links: linkzahl)
    }

    /// Zeilenenden wie Python beim Lesen von Text: `\r\n` und `\r` werden `\n`.
    static func lf(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    /// Die Tags der Kopfzeile wie das Skript sie liest; ein einzelner Wert ohne Klammern zählt als ein Tag.
    static func tags(_ kopf: [String: String]) -> [String] {
        guard let wert = kopf["tags"]?.trimmingCharacters(in: .whitespaces), !wert.isEmpty else { return [] }
        return tagliste(wert) ?? [wert.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))]
    }

    // MARK: Beheben

    /// Der Plan, der einen Fund behebt und sonst nichts ändert; nil, wenn er sich nicht sicher beheben lässt.
    /// `themen`: Ordner und Titel der Themen (für den Abschnitt im Inhaltsverzeichnis), `datum`: heute (yyyy-MM-dd).
    public static func beheben(_ fund: Wikifund, texte: [String: String], themen: [WikiThema], datum: String) -> Wikiplan? {
        // Eine Datei mit Windows-Zeilenenden fasst Beheben nicht an (sonst änderten sich alle Zeilen).
        guard fund.behebbar, let text = texte[fund.pfad], !text.contains("\r") else { return nil }
        let teile = fund.pfad.split(separator: "/").map(String.init)
        let soll = teile.count >= 3 ? Array(teile[1..<(teile.count - 1)]) : []
        // Die Regel noch einmal auf dem frischen Text: ist der Fund inzwischen weg, gibt es nichts zu tun.
        let felder = kopf(text)
        switch fund.art {
        case .nichtImIndex:
            if let index = texte["index.md"], links(lf(index)).map(stamm).contains(stamm(fund.pfad)) { return nil }
        case .feldFehlt:
            guard let felder, felder[fund.detail] == nil else { return nil }
        case .tagsFalsch:
            guard let felder, tagliste(felder["tags"] ?? "") == nil || Array(tags(felder).prefix(soll.count)) != soll else { return nil }
        case .kopfzeileFehlt:
            let anfang = text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
            guard felder == nil, !anfang.hasPrefix("---") else { return nil }
        default:
            return nil
        }
        var plan = Wikiplan()
        switch fund.art {
        case .nichtImIndex:
            guard let index = texte["index.md"], !index.contains("\r"), teile.count >= 2 else { return nil }
            let thema = themen.first { $0.ordner == teile[1] }?.titel ?? teile[1]
            let titel = Kopfzeile.lesen(text)?.titel ?? stamm(fund.pfad)
            let neu = Inhaltsverzeichnis.einfuegen(Inhaltsverzeichnis.zeile(name: stamm(fund.pfad), satz: titel), abschnitt: thema,
                                                   in: index, reihenfolge: themen.map(\.titel))
            guard neu != index else { return nil }
            plan.schreiben["index.md"] = neu
        case .tagsFalsch:
            let ist = felder.map(tags) ?? []
            let neu = soll + ist.filter { !soll.contains($0) }
            plan.schreiben[fund.pfad] = Kopfzeile.setzen("tags", "[\(neu.joined(separator: ", "))]", in: text)
        case .feldFehlt:
            guard let wert = vorgabe(fund.detail, pfad: fund.pfad, text: text, soll: soll, datum: datum) else { return nil }
            plan.schreiben[fund.pfad] = Kopfzeile.setzen(fund.detail, wert, in: text)
        case .kopfzeileFehlt:
            var neuerKopf = "---\n"
            for feld in Self.felder {
                if let wert = vorgabe(feld, pfad: fund.pfad, text: text, soll: soll, datum: datum) { neuerKopf += "\(feld): \(wert)\n" }
            }
            neuerKopf += "---\n\n"
            plan.schreiben[fund.pfad] = neuerKopf + text
        default:
            return nil
        }
        return plan.schreiben[fund.pfad] == text ? nil : plan
    }

    /// Der Wert eines fehlenden Felds; nil für `type` (die Art weiß nur die Person), außer der Ordner sagt sie.
    private static func vorgabe(_ feld: String, pfad: String, text: String, soll: [String], datum: String) -> String? {
        switch feld {
        case "title":
            let ueberschrift = Kopfzeile.ohneKopf(text).split(separator: "\n").first { $0.hasPrefix("# ") }.map { String($0.dropFirst(2)) }
            return Wikiseite.titelWert(ueberschrift ?? stamm(pfad))
        case "type":
            let teile = pfad.split(separator: "/").map(String.init)
            return teile.count >= 3 ? typJeOrdner[teile[1]] : nil
        case "created", "updated": return datum
        case "tags": return "[\(soll.joined(separator: ", "))]"
        case "sources": return "[]"
        default: return nil
        }
    }
}
