import Foundation

// S-090: eine Quelle aus dem Eingang einarbeiten, wie der Skill `ingest` des Wikis: Kernaussagen, eine Quellseite im
// passenden Thema, bestehende Seiten ergänzen statt doppelt anlegen, Widersprüche auf beiden Seiten vermerken, Links,
// Inhaltsverzeichnis, Log. Die KI schreibt nur Text in einem festen Format; Mothership richtet ihn nach den Regeln
// (Titel, Dateiname, Kopfzeile, Tags, Inhaltsverzeichnis), prüft mit S-089 und legt alles als Vorschlag ab (S-088).

public enum Wikiingest {
    /// So viele Zeichen der Quelle gehen höchstens in eine Anfrage; längere Quellen kommen in Stücken.
    public static let stueckGroesse = 12_000

    public struct Seite: Equatable, Sendable {
        public var pfad: String
        public var text: String
        public init(pfad: String, text: String) { self.pfad = pfad; self.text = text }
    }

    /// Was die KI geantwortet hat, gelesen (noch nicht gerichtet).
    /// Die Befehle des Antwortformats.
    static let befehle: Set<String> = ["TITEL", "WARUM", "BEFUND", "NEU", "ERGAENZEN", "ERGÄNZEN", "ENDE"]

    public struct Antwort: Equatable, Sendable {
        public var titel = ""
        public var warum = ""
        public var neu: [Seite] = []
        public var ergaenzen: [Seite] = []
        /// S-091: was die KI beim Prüfen fand (ein Satz je Befund, mit Art davor).
        public var befunde: [String] = []
        public init(titel: String = "", warum: String = "", neu: [Seite] = [], ergaenzen: [Seite] = [], befunde: [String] = []) {
            self.titel = titel; self.warum = warum; self.neu = neu; self.ergaenzen = ergaenzen; self.befunde = befunde
        }
        public var istLeer: Bool { neu.isEmpty && ergaenzen.isEmpty && befunde.isEmpty }
    }

    // MARK: Anfrage

    /// Die Anweisungen an die KI: die Regeln des Wikis (AGENTS.md), die Themen, das Inhaltsverzeichnis und das Format.
    public static func anweisungen(agents: String?, index: String, themen: [WikiThema], heute: String) -> String {
        let themenListe = themen.map { "- wiki/\($0.ordner)/ — \($0.titel)" }.joined(separator: "\n")
        return """
        Du pflegst ein Wiki aus Markdown-Dateien. Heute ist \(heute). Arbeite eine neue Quelle ein, wie es die Regeln des Wikis sagen:
        1. Lies die Quelle und fasse ihre Kernaussagen in drei bis fünf Punkten zusammen.
        2. Lege eine Quellseite an (type: source) im passenden Themenordner. Darauf: die Rohdatei in Backticks, die Kernaussagen, Links auf die betroffenen Seiten.
        3. Sieh im Inhaltsverzeichnis nach, welche Seiten es schon gibt. Ergänze bestehende Seiten, statt neue mit gleichem Inhalt anzulegen. Lege nur fehlende Seiten an.
        4. Widerspricht die Quelle einer bestehenden Seite, vermerke den Widerspruch auf beiden Seiten (Zeile beginnt mit „> Widerspruch:“).
        5. Verlinke Seiten mit [[dateiname]] (ohne .md). Jede neue Seite verlinkt mindestens eine andere.
        6. Dateinamen: Kleinbuchstaben, Wörter mit Bindestrich, ohne Umlaute. Titel: so, wie ein Mensch die Sache nennt (nie der Dateiname).

        Antworte nur in diesem Format, ohne weiteren Text davor oder danach:
        === TITEL <kurzer Titel der Quelle>
        === WARUM <ein Satz, was du ändern willst und warum>
        === NEU wiki/<themenordner>/<dateiname>.md
        <ganzer Text der neuen Seite, mit Kopfzeile zwischen --- und ---: title, type, tags>
        === ERGAENZEN wiki/<themenordner>/<dateiname>.md
        <nur der Text, der unten an die bestehende Seite angehängt wird>
        === ENDE

        Themenordner:
        \(themenListe.isEmpty ? "- (keine; nimm wiki/concepts/, wiki/entities/ oder wiki/sources/)" : themenListe)

        Regeln des Wikis (Auszug):
        \(gekuerzt(agents ?? "", 6000))

        Inhaltsverzeichnis (die Seiten, die es schon gibt):
        \(gekuerzt(index, 8000))
        """
    }

    /// Die Frage zu einem Stück der Quelle.
    public static func frage(quelle pfad: String, text: String, teil: Int, von: Int) -> String {
        let stueck = von > 1 ? " (Teil \(teil) von \(von); arbeite nur diesen Teil ein, die Quellseite nur im ersten Teil)" : ""
        return "Neue Quelle `\(pfad)`\(stueck):\n\n\(text)"
    }

    /// Eine lange Quelle in Stücken, an Absätzen getrennt (ein überlanger Absatz wird hart geteilt).
    public static func stuecke(_ text: String, groesse: Int = stueckGroesse) -> [String] {
        guard text.count > groesse else { return [text] }
        var stuecke: [String] = []
        var jetzt = ""
        for absatz in text.components(separatedBy: "\n\n") {
            var absatz = absatz
            while absatz.count > groesse {
                if !jetzt.isEmpty { stuecke.append(jetzt); jetzt = "" }
                stuecke.append(String(absatz.prefix(groesse)))
                absatz = String(absatz.dropFirst(groesse))
            }
            if jetzt.count + absatz.count + 2 > groesse, !jetzt.isEmpty { stuecke.append(jetzt); jetzt = "" }
            jetzt += jetzt.isEmpty ? absatz : "\n\n" + absatz
        }
        if !jetzt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { stuecke.append(jetzt) }
        return stuecke
    }

    static func gekuerzt(_ text: String, _ hoechstens: Int) -> String {
        text.count > hoechstens ? String(text.prefix(hoechstens)) + "\n…" : text
    }

    // MARK: Antwort lesen

    /// Liest die Antwort der KI. Was nicht ins Format passt, fällt weg; ein Codeblock um die ganze Antwort stört nicht.
    public static func lesen(_ antwort: String) -> Antwort {
        var ergebnis = Antwort()
        var art: String?
        var pfad = ""
        var zeilen: [String] = []
        func abschliessen() {
            defer { art = nil; zeilen = [] }
            guard let art, !pfad.isEmpty else { return }
            var text = zeilen.joined(separator: "\n")
            // Ein Codeblock um die Seite („```markdown … ```“) gehört nicht dazu.
            let rein = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if rein.hasPrefix("```"), rein.hasSuffix("```"), let erste = rein.firstIndex(of: "\n") {
                text = String(rein[rein.index(after: erste)...].dropLast(3))
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            let seite = Seite(pfad: pfad, text: text + "\n")
            if art == "NEU" { ergebnis.neu.append(seite) } else { ergebnis.ergaenzen.append(seite) }
        }
        for roh in antwort.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let zeile = roh.trimmingCharacters(in: .whitespaces)
            // Nur „=== BEFEHL“ trennt; eine Unterstreichung (=====) oder „===“ im Code gehört zum Text.
            let rest = zeile.hasPrefix("=== ") || zeile == "===" ? zeile.dropFirst(3).trimmingCharacters(in: .whitespaces) : ""
            let teile = rest.split(separator: " ", maxSplits: 1).map(String.init)
            guard let befehl = teile.first?.uppercased(), Self.befehle.contains(befehl) else {
                if art != nil { zeilen.append(roh) }
                continue
            }
            abschliessen()
            let wert = teile.count > 1 ? teile[1].trimmingCharacters(in: .whitespaces) : ""
            switch befehl {
            case "TITEL": ergebnis.titel = wert
            case "WARUM": ergebnis.warum = wert
            case "BEFUND": if !wert.isEmpty { ergebnis.befunde.append(wert) }
            case "NEU", "ERGAENZEN", "ERGÄNZEN":
                art = befehl == "NEU" ? "NEU" : "ERGAENZEN"
                pfad = wert.trimmingCharacters(in: CharacterSet(charactersIn: "`<> "))
            default: break
            }
        }
        abschliessen()
        return ergebnis
    }

    /// Die Antworten mehrerer Stücke zu einer: gleiche neue Seite zweimal heißt, das zweite Mal ergänzen.
    public static func zusammen(_ antworten: [Antwort]) -> Antwort {
        var ergebnis = Antwort()
        var neuePfade = Set<String>()
        for a in antworten {
            if ergebnis.titel.isEmpty { ergebnis.titel = a.titel }
            if ergebnis.warum.isEmpty { ergebnis.warum = a.warum }
            for seite in a.neu {
                if neuePfade.insert(seite.pfad.lowercased()).inserted { ergebnis.neu.append(seite) } else {
                    ergebnis.ergaenzen.append(Seite(pfad: seite.pfad, text: Kopfzeile.ohneKopf(seite.text)))
                }
            }
            // Dasselbe aus zwei Stücken (die KI sah dieselbe Seite zweimal) nur einmal.
            for seite in a.ergaenzen where !ergebnis.ergaenzen.contains(seite) { ergebnis.ergaenzen.append(seite) }
            for befund in a.befunde where !ergebnis.befunde.contains(befund) { ergebnis.befunde.append(befund) }
        }
        return ergebnis
    }

    // MARK: Richten und Vorschlag

    /// Die Lage des Wikis beim Einarbeiten.
    public struct Lage: Sendable {
        public var dateien: [String]
        public var texte: [String: String]
        public var themen: [WikiThema]
        public var stamm: [String]
        public var agents: String?
        public init(dateien: [String], texte: [String: String], themen: [WikiThema], stamm: [String], agents: String?) {
            self.dateien = dateien; self.texte = texte; self.themen = themen; self.stamm = stamm; self.agents = agents
        }
    }

    /// Richtet die Antwort nach den Regeln, prüft sie (S-089), behebt, was sicher geht, und baut den Vorschlag.
    /// nil, wenn die Antwort nichts Brauchbares enthält. Ohne `quelle` (S-091, Prüfen mit KI): keine Quellseite, Log `lint`.
    /// `logArt`: ohne Quelle die Art der Log-Zeile (`lint` beim Prüfen, `query` für eine gesicherte Antwort, S-092).
    public static func vorschlag(_ antwort: Antwort, quelle: String?, quellTitel: String, lage: Lage, heute: String,
                                 logArt: String = "lint") -> Wikivorschlag? {
        guard !antwort.istLeer else { return nil }
        guard quelle != nil || !antwort.neu.isEmpty || !antwort.ergaenzen.isEmpty || !antwort.befunde.isEmpty else { return nil }
        var texte = lage.texte
        var index = texte["index.md"] ?? "# Index\n"
        var hinweise: [String] = []
        let seitenPfade = lage.dateien.filter { $0.hasPrefix("wiki/") && $0.hasSuffix(".md") }
        var namen = Set((lage.dateien.filter { $0.hasSuffix(".md") }).map { Wikipruefung.stamm($0).lowercased() })
        let themaFuerQuelle = lage.themen.first { ["quellen", "sources", "source"].contains($0.ordner.lowercased()) }
        func thema(aus pfad: String, quellseite: Bool) -> (thema: WikiThema, unterordner: [String]) {
            let teile = pfad.split(separator: "/").map(String.init)
            if teile.count >= 3, teile[0] == "wiki", let t = lage.themen.first(where: { $0.ordner.lowercased() == teile[1].lowercased() }) {
                let unter = Array(teile[2..<(teile.count - 1)]).filter { Wikiname.aus($0) == $0 }
                return (t, unter)
            }
            if lage.themen.isEmpty {
                return (WikiThema(ordner: quellseite ? "sources" : "concepts", titel: quellseite ? "Sources" : "Concepts"), [])
            }
            return ((quellseite ? themaFuerQuelle : nil) ?? lage.themen[0], [])
        }

        var neueNamen: [String] = []
        var ergaenzt: [String] = []
        var quellseite: (pfad: String, name: String)?
        var ergaenzungen = antwort.ergaenzen

        // Neue Seiten: richten. Gibt es die Seite (oder ihren Namen) schon, wird ergänzt statt doppelt angelegt.
        let alleNeuen = antwort.neu.map { seite -> (seite: Seite, istQuelle: Bool) in
            let art = Wikipruefung.kopf(Wikipruefung.lf(seite.text))?["type"]?.trimmingCharacters(in: .whitespaces)
            guard let quelle else { return (seite, false) }
            let nenntRoh = Wikieingang.inBackticks(seite.text).contains(Wikieingang.normal(quelle))
            return (seite, art == "source" || nenntRoh)
        }
        let quelleIndex = alleNeuen.firstIndex { $0.istQuelle }
        for (i, eintrag) in alleNeuen.enumerated() {
            let seite = eintrag.seite
            let istQuelle = i == quelleIndex
            let text = Wikipruefung.lf(seite.text)
            let kopf = Wikipruefung.kopf(text) ?? [:]
            let rumpf = Kopfzeile.ohneKopf(text).trimmingCharacters(in: .whitespacesAndNewlines)
            let titel = titelGerichtet(kopf: kopf, rumpf: rumpf, pfad: seite.pfad, quellTitel: istQuelle ? quellTitel : nil)
            var name = Wikiname.aus(titel)
            if name.isEmpty { name = Wikiname.aus(Wikipruefung.stamm(seite.pfad)) }
            if namen.contains(name.lowercased()) {
                if let da = seitenPfade.first(where: { Wikipruefung.stamm($0).lowercased() == name.lowercased() }), !istQuelle {
                    ergaenzungen.append(Seite(pfad: da, text: ohneErsteUeberschrift(rumpf)))
                    continue
                }
                name = Wikiname.aus(name, vergeben: namen)
            }
            namen.insert(name.lowercased())
            let (t, unter) = thema(aus: seite.pfad, quellseite: istQuelle)
            let ordner = ([t.ordner] + unter).joined(separator: "/")
            let pfad = "wiki/\(ordner)/\(name).md"
            let art: WikiArt = istQuelle ? .source : (kopf["type"].flatMap { WikiArt(rawValue: $0.trimmingCharacters(in: .whitespaces)) }
                .flatMap { $0 == .source ? nil : $0 } ?? .concept)
            var neuerText = Wikiseite.neu(titel: titel, art: art, ordner: ordner, datum: heute,
                                          text: "# \(titel)\n\n" + ohneErsteUeberschrift(rumpf) + "\n")
            // Tags: die Ordner vorn, die eigenen Tags der KI dahinter.
            let eigene = Wikipruefung.tags(kopf).map { Wikiname.aus($0) }.filter { !$0.isEmpty }
            let tags = ordner.split(separator: "/").map(String.init)
            let alle = tags + eigene.filter { !tags.contains($0) }
            neuerText = Kopfzeile.setzen("tags", "[\(alle.joined(separator: ", "))]", in: neuerText)
            if istQuelle, let quelle {
                neuerText = Kopfzeile.setzen("sources", "[\(Wikieingang.quellenEintrag(quelle))]", in: neuerText)
                if !Wikieingang.inBackticks(neuerText).contains(Wikieingang.normal(quelle)) {
                    neuerText += "\n" + Wikieingang.quellenText(pfad: quelle)
                }
                quellseite = (pfad, name)
            }
            texte[pfad] = neuerText
            neueNamen.append(name)
            index = Inhaltsverzeichnis.einfuegen(Inhaltsverzeichnis.zeile(name: name, satz: titel), abschnitt: t.titel, in: index,
                                                 reihenfolge: lage.themen.map(\.titel))
        }

        // Ohne Quellseite der KI: eine schlichte von Mothership (die Rohdatei soll nicht im Eingang bleiben).
        if quellseite == nil, let quelle {
            let t = thema(aus: "", quellseite: true).thema
            let name = Wikiname.aus(Wikiname.aus(quellTitel).isEmpty ? Wikipruefung.stamm(quelle) : quellTitel, vergeben: namen)
            namen.insert(name)
            let pfad = "wiki/\(t.ordner)/\(name).md"
            var text = Wikiseite.neu(titel: quellTitel, art: .source, ordner: t.ordner, datum: heute,
                                     text: "# \(quellTitel)\n\n" + Wikieingang.quellenText(pfad: quelle))
            text = Kopfzeile.setzen("sources", "[\(Wikieingang.quellenEintrag(quelle))]", in: text)
            texte[pfad] = text
            neueNamen.append(name)
            quellseite = (pfad, name)
            index = Inhaltsverzeichnis.einfuegen(Inhaltsverzeichnis.zeile(name: name, satz: quellTitel), abschnitt: t.titel, in: index,
                                                 reihenfolge: lage.themen.map(\.titel))
        }

        // Ergänzungen: an bestehende Seiten unten anhängen (Datum der Änderung setzen). Unbekannte Ziele: ein Hinweis.
        for ergaenzung in ergaenzungen {
            let ziel = seitenPfade.first { $0.lowercased() == ergaenzung.pfad.lowercased() }
                ?? seitenPfade.first { Wikipruefung.stamm($0).lowercased() == Wikipruefung.stamm(ergaenzung.pfad).lowercased() }
                ?? texte.keys.first { $0.hasPrefix("wiki/") && Wikipruefung.stamm($0).lowercased() == Wikipruefung.stamm(ergaenzung.pfad).lowercased() }
            guard let ziel, let alt = texte[ziel], !alt.contains("\r") else {
                hinweise.append(String(localized: "Die KI wollte \(ergaenzung.pfad) ergänzen; die Seite gibt es nicht."))
                continue
            }
            let zusatz = Kopfzeile.ohneKopf(Wikipruefung.lf(ergaenzung.text)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !zusatz.isEmpty, !alt.contains(zusatz) else { continue }
            var neu = (alt.hasSuffix("\n") ? alt : alt + "\n") + "\n" + zusatz + "\n"
            if Wikipruefung.kopf(neu)?["updated"] != nil { neu = Kopfzeile.setzen("updated", heute, in: neu) }
            texte[ziel] = neu
            if !ergaenzt.contains(ziel), !neueNamen.contains(Wikipruefung.stamm(ziel)) { ergaenzt.append(ziel) }
        }

        // Die Quellseite nennt die betroffenen Seiten; jede neue Seite verlinkt mindestens eine andere.
        if let q = quellseite, var text = texte[q.pfad] {
            let verlinkt = Set(Wikipruefung.links(text).map { Wikipruefung.stamm($0).lowercased() })
            let fehlen = (neueNamen.filter { $0 != q.name } + ergaenzt.map(Wikipruefung.stamm)).filter { !verlinkt.contains($0.lowercased()) }
            if !fehlen.isEmpty {
                text += "\n## " + String(localized: "Betroffene Seiten") + "\n\n" + fehlen.map { "- [[\($0)]]" }.joined(separator: "\n") + "\n"
                texte[q.pfad] = text
            }
            for name in neueNamen where name != q.name {
                guard let pfad = texte.keys.first(where: { $0.hasPrefix("wiki/") && Wikipruefung.stamm($0) == name }),
                      let seite = texte[pfad], Wikipruefung.links(seite).isEmpty else { continue }
                texte[pfad] = seite + "\n" + String(localized: "Quelle:") + " [[\(q.name)]]\n"
            }
        }
        texte["index.md"] = index

        // Prüfen (S-089) und beheben, was sicher geht; nur an den Dateien dieses Vorschlags.
        let geaendert = { Set(texte.keys.filter { lage.texte[$0] != texte[$0] }) }
        var dateien = Set(lage.dateien).union(texte.keys)
        func funde() -> [Wikifund] {
            Wikipruefung.pruefen(dateien: Array(dateien), texte: texte, stamm: lage.stamm, agents: lage.agents).funde
        }
        for fund in funde() where geaendert().contains(fund.pfad) && fund.behebbar {
            if let plan = Wikipruefung.beheben(fund, texte: texte, themen: lage.themen, datum: heute) {
                texte = plan.angewendet(auf: texte)
                dateien.formUnion(texte.keys)
            }
        }
        let vorher = Set(Wikipruefung.pruefen(dateien: lage.dateien, texte: lage.texte, stamm: lage.stamm, agents: lage.agents).funde)
        let jetzt = geaendert()
        for fund in funde() where !vorher.contains(fund) && (jetzt.contains(fund.pfad) || fund.pfad == "index.md") {
            hinweise.append(fund.skriptzeile)
        }

        let titel = antwort.titel.trimmingCharacters(in: .whitespaces).isEmpty || quelle == nil ? quellTitel : antwort.titel
        let warum = !antwort.warum.trimmingCharacters(in: .whitespaces).isEmpty ? antwort.warum
            : quelle != nil ? String(localized: "Die Quelle „\(quellTitel)“ aus dem Eingang, eingearbeitet in \(jetzt.count) Dateien.")
            : antwort.befunde.count == 1 ? String(localized: "Die KI hat das Wiki geprüft und einen Befund gemeldet.")
            : String(localized: "Die KI hat das Wiki geprüft und \(antwort.befunde.count) Befunde gemeldet.")
        var log: String
        if let quelle {
            log = "## [\(heute)] ingest | \(titel)\n\n- " + String(localized: "Rohquelle:") + " `\(quelle)`"
        } else {
            log = "## [\(heute)] \(logArt) | \(titel)"
            if !antwort.befunde.isEmpty { log += "\n\n" + antwort.befunde.map { "- \($0)" }.joined(separator: "\n") }
        }
        if !neueNamen.isEmpty { log += "\n- " + String(localized: "Neu:") + " " + neueNamen.map { "[[\($0)]]" }.joined(separator: ", ") }
        if !ergaenzt.isEmpty { log += "\n- " + String(localized: "Ergänzt:") + " " + ergaenzt.map { "[[\(Wikipruefung.stamm($0))]]" }.joined(separator: ", ") }
        let reihenfolge = jetzt.sorted { a, b in
            let rang = { (p: String) in p == quellseite?.pfad ? 0 : (p == "index.md" ? 3 : (lage.texte[p] == nil ? 1 : 2)) }
            return (rang(a), a) < (rang(b), b)
        }
        let aenderungen = reihenfolge.map { Wikivorschlag.Aenderung(pfad: $0, vorher: lage.texte[$0], nachher: texte[$0] ?? "") }
        guard !aenderungen.isEmpty || !hinweise.isEmpty || !antwort.befunde.isEmpty else { return nil }
        return Wikivorschlag(titel: quelle != nil ? String(localized: "Quelle „\(titel)“ eingearbeitet") : titel, warum: warum, aenderungen: aenderungen,
                             log: log, quelle: quelle, hinweise: hinweise, befunde: antwort.befunde)
    }

    /// Der Titel einer Seite: aus der Kopfzeile, wenn er nicht nach Dateiname aussieht; sonst die erste Überschrift; sonst
    /// der Dateiname lesbar gemacht. Eine Quellseite heißt wie ihre Quelle, wenn die KI nur den Dateinamen nannte.
    static func titelGerichtet(kopf: [String: String], rumpf: String, pfad: String, quellTitel: String?) -> String {
        let ausKopf = kopf["title"].map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"' ")) }
        let ueberschrift = rumpf.components(separatedBy: "\n").first { $0.hasPrefix("# ") }.map { String($0.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
        for kandidat in [ausKopf, ueberschrift] {
            if let k = kandidat, !k.isEmpty, !siehtAusWieDateiname(k) { return k }
        }
        if let quellTitel, !quellTitel.isEmpty, !siehtAusWieDateiname(quellTitel) { return quellTitel }
        let stamm = Wikipruefung.stamm(ausKopf.flatMap { $0.isEmpty ? nil : $0 } ?? pfad)
        let woerter = stamm.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
        return woerter.prefix(1).uppercased() + woerter.dropFirst()
    }

    /// Ein Titel, der ein Dateiname ist: mit Endung oder Kleinbuchstaben mit Bindestrichen/Unterstrichen ohne Leerzeichen.
    static func siehtAusWieDateiname(_ titel: String) -> Bool {
        let t = titel.lowercased()
        if [".md", ".pdf", ".txt", ".html", ".docx"].contains(where: { t.hasSuffix($0) }) { return true }
        return !titel.contains(" ") && titel == titel.lowercased() && (titel.contains("-") || titel.contains("_"))
    }

    /// Ohne die erste Überschrift (`# …`) am Anfang; Mothership setzt sie aus dem gerichteten Titel neu.
    static func ohneErsteUeberschrift(_ rumpf: String) -> String {
        var zeilen = rumpf.components(separatedBy: "\n")
        if let erste = zeilen.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }), zeilen[erste].hasPrefix("# ") {
            zeilen.remove(at: erste)
        }
        return zeilen.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
