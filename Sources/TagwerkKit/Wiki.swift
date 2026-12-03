import Foundation

// S-065: Die Regeln eines Wiki-Ordners nach der Wiki-Anweisung von neXt, ohne Oberfläche.
// Alles hier arbeitet auf Texten und relativen Pfaden; nur `Wiki.lesen` fasst die Platte an.

/// Ein Thema: ein Ordner unter `wiki/` und ein Abschnitt `## <Titel>` im Inhaltsverzeichnis.
public struct WikiThema: Equatable, Hashable, Sendable {
    public let ordner: String
    public let titel: String
    public init(ordner: String, titel: String) {
        self.ordner = ordner
        self.titel = titel
    }
}

/// Die Art einer Wiki-Seite, aus `type:` der Kopfzeile.
public enum WikiArt: String, Sendable {
    case source, entity, concept, analysis
}

/// Zeilen eines Texts, ohne etwas zu verlieren: `zeilen(t).joined(separator: "\n") == t`.
/// Getrennt wird an den Zeichencodes, nicht an Schriftzeichen: Swift zählt `\r\n` als ein Zeichen, das kein `\n` ist.
func zeilen(_ text: String) -> [String] {
    text.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map { String(String.UnicodeScalarView($0)) }
}

/// Eine Zeile ohne `\r` am Ende (Dateien mit Windows-Zeilenenden).
private func ohneCR(_ zeile: String) -> String {
    zeile.hasSuffix("\r") ? String(zeile.dropLast()) : zeile
}

public enum Wikiaufbau {
    /// Die Themen aus dem Block ```themen der Wiki-Anweisung, in seiner Reihenfolge.
    /// Ohne Block ist jeder Unterordner von `wiki/` ein Thema, Titel = Ordnername.
    public static func themen(anweisung: String?, ordner: [String]) -> [WikiThema] {
        if let block = anweisung.flatMap(themenBlock) {
            return block.split(separator: "\n").compactMap { zeile in
                let teile = zeile.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                guard let name = teile.first, !name.isEmpty else { return nil }
                return WikiThema(ordner: name, titel: teile.count > 1 && !teile[1].isEmpty ? teile[1] : name)
            }
        }
        return ordner.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { WikiThema(ordner: $0, titel: $0) }
    }

    /// Der Inhalt des Blocks ```themen … ```, wie ihn neXt in die Wiki-Anweisung schreibt.
    static func themenBlock(_ anweisung: String) -> String? {
        let text = anweisung.replacingOccurrences(of: "\r\n", with: "\n")
        guard let anfang = text.range(of: "```themen\n"),
              let ende = text.range(of: "```", range: anfang.upperBound..<text.endIndex) else { return nil }
        return String(text[anfang.upperBound..<ende.lowerBound])
    }
}

/// Die Kopfzeile einer Wiki-Seite (YAML zwischen zwei `---`).
public struct WikiKopf: Equatable, Sendable {
    public var titel: String?
    public var art: WikiArt?
    public var erstellt: String?
    public var geaendert: String?
    public var tags: [String]
    public var quellen: [String]
}

/// Lesen und Ändern der Kopfzeile.
public enum Kopfzeile {
    public static func lesen(_ text: String) -> WikiKopf? {
        guard let felder = felder(text) else { return nil }
        return WikiKopf(titel: felder["title"].map(titelLesen), art: felder["type"].flatMap { WikiArt(rawValue: $0) },
                        erstellt: felder["created"], geaendert: felder["updated"],
                        tags: liste(felder["tags"]), quellen: liste(felder["sources"]))
    }

    /// Die Felder der Kopfzeile wie im Prüfskript: `name: wert`; eingerückte `- a` darunter bilden eine Liste.
    static func felder(_ text: String) -> [String: String]? {
        let alle = zeilen(text)
        guard let ende = ende(alle) else { return nil }
        var felder: [String: String] = [:]
        var letztes: String?
        for zeile in alle[1..<ende].map(ohneCR) {
            if istEingerueckt(zeile) {
                let eintrag = zeile.trimmingCharacters(in: .whitespaces)
                if let feld = letztes, eintrag.hasPrefix("- ") {
                    let alt = felder[feld] ?? ""
                    let wert = String(eintrag.dropFirst(2))
                    felder[feld] = alt.isEmpty || alt == "[]" ? "[\(wert)]" : String(alt.dropLast()) + ", \(wert)]"
                }
                continue
            }
            guard let doppelpunkt = zeile.firstIndex(of: ":") else { continue }
            let name = zeile[..<doppelpunkt].trimmingCharacters(in: .whitespaces)
            felder[name] = zeile[zeile.index(after: doppelpunkt)...].trimmingCharacters(in: .whitespaces)
            letztes = name
        }
        return felder
    }

    /// Setzt ein Feld der Kopfzeile; ändert nur dieses Feld (mit seiner Block-Liste darunter).
    /// Fehlt das Feld, kommt es ans Ende der Kopfzeile. Ohne Kopfzeile bleibt der Text, wie er ist.
    public static func setzen(_ feld: String, _ wert: String, in text: String) -> String {
        var alle = zeilen(text)
        guard let ende = ende(alle) else { return text }
        let neu = "\(feld): \(wert)" + (alle[0].hasSuffix("\r") ? "\r" : "")
        guard let i = (1..<ende).first(where: { alle[$0].hasPrefix("\(feld):") }) else {
            alle.insert(neu, at: ende)
            return alle.joined(separator: "\n")
        }
        let bis = ((i + 1)..<ende).first { !istEingerueckt(alle[$0]) } ?? ende
        alle.replaceSubrange(i..<bis, with: [neu])
        return alle.joined(separator: "\n")
    }

    /// Der Text nach der Kopfzeile, ohne die Leerzeilen davor; ohne Kopfzeile der ganze Text (S-066).
    public static func ohneKopf(_ text: String) -> String {
        let alle = zeilen(text)
        guard let ende = ende(alle) else { return text }
        return alle[(ende + 1)...].drop { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.joined(separator: "\n")
    }

    /// Index der schließenden `---`-Zeile, wenn der Text mit einer Kopfzeile beginnt.
    private static func ende(_ alle: [String]) -> Int? {
        let strich = { (z: String) in z.trimmingCharacters(in: .whitespacesAndNewlines) == "---" }
        guard let erste = alle.first, ohneCR(erste) == "---" else { return nil }
        return alle.indices.dropFirst().first { strich(alle[$0]) }
    }

    private static func istEingerueckt(_ zeile: String) -> Bool {
        zeile.first == " " || zeile.first == "\t"
    }

    /// Ein Wert in "…" oder '…' ohne die Zeichen; bei "…" werden `\"` und `\\` zurückverwandelt.
    private static func titelLesen(_ wert: String) -> String {
        guard let innen = innen(wert, "\"") else { return innen(wert, "'") ?? wert }
        var text = ""
        var maskiert = false
        for zeichen in innen {
            if maskiert || zeichen != "\\" {
                text.append(zeichen)
                maskiert = false
            } else {
                maskiert = true
            }
        }
        return text
    }

    private static func innen(_ wert: String, _ zeichen: String) -> String? {
        wert.count >= 2 && wert.hasPrefix(zeichen) && wert.hasSuffix(zeichen) ? String(wert.dropFirst().dropLast()) : nil
    }

    /// `[a, "b"]` als Liste; leer oder kein Feld: leere Liste.
    private static func liste(_ wert: String?) -> [String] {
        guard let wert, wert.hasPrefix("["), wert.hasSuffix("]") else { return [] }
        return wert.dropFirst().dropLast().split(separator: ",")
            .map { eintrag in
                let t = eintrag.trimmingCharacters(in: .whitespaces)
                return innen(t, "\"") ?? innen(t, "'") ?? t
            }
            .filter { !$0.isEmpty }
    }
}

public enum Wikiname {
    /// Dateiname (ohne `.md`) aus einem Titel: Kebab-Case, ohne Umlaute; ist er vergeben, mit `-2`, `-3` …
    public static func aus(_ titel: String, vergeben: Set<String> = []) -> String {
        var text = titel.lowercased()
        for (alt, neu) in [("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss"), ("&", " und ")] {
            text = text.replacingOccurrences(of: alt, with: neu)
        }
        text = text.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        var name = ""
        var trenner = false
        for zeichen in text.unicodeScalars {
            if ("a"..."z").contains(zeichen) || ("0"..."9").contains(zeichen) {
                if trenner, !name.isEmpty { name += "-" }
                name.unicodeScalars.append(zeichen)
                trenner = false
            } else if CharacterSet.whitespacesAndNewlines.contains(zeichen) || "-_/:.,;|+–—".unicodeScalars.contains(zeichen) {
                trenner = true
            }
            // Alles andere (Satzzeichen wie ! ? ' oder Klammern) fällt weg, ohne die Wörter zu trennen.
        }
        if name.isEmpty { name = "seite" }
        guard vergeben.contains(name) else { return name }
        var zahl = 2
        while vergeben.contains("\(name)-\(zahl)") { zahl += 1 }
        return "\(name)-\(zahl)"
    }
}

public enum Wikischutz {
    public enum Schreibart: Sendable { case ersetzen, anhaengen }

    /// Ob Mothership eine Datei (Pfad relativ zum Wiki-Ordner) so schreiben darf.
    /// Groß und klein zählen gleich, weil die Platte des Mac sie nicht unterscheidet.
    public static func erlaubt(_ pfad: String, _ art: Schreibart = .ersetzen) -> Bool {
        guard !pfad.hasPrefix("/") else { return false }
        var teile: [String] = []
        for teil in pfad.lowercased().split(separator: "/") where teil != "." {
            if teil == ".." {
                // Ein Weg aus dem Wiki-Ordner hinaus ist nie erlaubt.
                guard teile.popLast() != nil else { return false }
            } else {
                teile.append(String(teil))
            }
        }
        guard let erstes = teile.first else { return false }
        if erstes == "raw" || erstes == "files" { return false }
        if teile == ["log.md"] { return art == .anhaengen }
        return true
    }
}

/// Ein Wikilink: `[[ziel]]`, `[[ziel|Text]]`, `[[ziel#Abschnitt]]` oder eingebettet `![[bild.png]]`.
public struct WikiLink: Equatable, Hashable, Sendable {
    public let ziel: String
    public let abschnitt: String?
    public let text: String?
    public let eingebettet: Bool
    public init(ziel: String, abschnitt: String? = nil, text: String? = nil, eingebettet: Bool = false) {
        self.ziel = ziel
        self.abschnitt = abschnitt
        self.text = text
        self.eingebettet = eingebettet
    }
}

/// Wikilinks finden und auflösen.
public enum Verlinkung {
    /// Alle Wikilinks außerhalb von Code (Codeblöcke und `Code im Satz` zählen nicht).
    /// Ein leerer Link `[[ ]]` bleibt drin: er ist tot, wie im Prüfskript.
    public static func finden(_ text: String) -> [WikiLink] {
        let rein = ohneCode(text) as NSString
        return muster.matches(in: rein as String, range: NSRange(location: 0, length: rein.length)).map { treffer in
            func teil(_ i: Int) -> String? {
                let r = treffer.range(at: i)
                return r.location == NSNotFound ? nil : rein.substring(with: r).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return WikiLink(ziel: teil(2) ?? "", abschnitt: teil(3), text: teil(4), eingebettet: teil(1) == "!")
        }
    }

    private static let muster = try! NSRegularExpression(pattern: #"(!?)\[\[([^\]|#]+)(?:#([^\]|]*))?(?:\|([^\]]*))?\]\]"#)
    private static let code = try! NSRegularExpression(pattern: "```.*?```|~~~.*?~~~|`[^`\\n]*`", options: .dotMatchesLineSeparators)
    /// S-073: das Muster der Wikilinks (Gruppe 2 = Ziel) für Werkzeuge, die Links an ihrer Stelle ersetzen.
    static var linkMuster: NSRegularExpression { muster }

    /// S-073: die Stellen mit Code (Codeblöcke und `Code im Satz`), in denen Links nicht zählen.
    static func codeBereiche(_ text: String) -> [NSRange] {
        code.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)).map(\.range)
    }

    /// Der Text ohne Codeblöcke und ohne `Code im Satz`, wie im Prüfskript.
    static func ohneCode(_ text: String) -> String {
        code.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "")
    }

    /// Der Pfad (relativ zum Wiki-Ordner), auf den ein Link aus `quelle` zeigt; nil bei einem toten Link.
    /// Ein Name kann mehrfach vorkommen: dann gewinnt die Datei, die mit `quelle` die meisten Ordner teilt,
    /// danach eine Seite unter `wiki/`, danach die mit den wenigsten Ordnern darunter, danach die alphabetisch erste.
    public static func aufloesen(_ ziel: String, von quelle: String, dateien: [String]) -> String? {
        let name = ziel.hasSuffix(".md") ? String(ziel.dropLast(3)) : ziel
        guard !name.isEmpty else { return nil }
        if name.contains("/") {
            return dateien.first { $0 == name || $0 == name + ".md" }
        }
        let alsSeite = dateien.filter { $0.hasSuffix(".md") && ($0 as NSString).lastPathComponent.dropLast(3) == name }
        let alsAnhang = dateien.filter { ($0 as NSString).lastPathComponent == name && !$0.hasSuffix(".md") }
        let mitEndung = !ziel.hasSuffix(".md") && !(name as NSString).pathExtension.isEmpty
        let kandidaten = mitEndung ? (alsAnhang.isEmpty ? alsSeite : alsAnhang) : alsSeite
        let ordner = quelle.split(separator: "/").dropLast()
        /// Gemeinsame Ordner mit `quelle` und wie viele Ordner unter dem gemeinsamen noch folgen.
        func lage(_ pfad: String) -> (gemeinsam: Int, tiefer: Int) {
            let ziel = pfad.split(separator: "/").dropLast()
            let gemeinsam = zip(ordner, ziel).prefix { $0 == $1 }.count
            return (gemeinsam, ziel.count - gemeinsam)
        }
        return kandidaten.min { a, b in
            let (la, lb) = (lage(a), lage(b))
            if la.gemeinsam != lb.gemeinsam { return la.gemeinsam > lb.gemeinsam }
            let (wa, wb) = (a.hasPrefix("wiki/"), b.hasPrefix("wiki/"))
            if wa != wb { return wa }
            if la.tiefer != lb.tiefer { return la.tiefer < lb.tiefer }
            return a < b
        }
    }
}

public enum Inhaltsverzeichnis {
    /// Die Zeile einer Seite im Inhaltsverzeichnis.
    public static func zeile(name: String, satz: String) -> String { "- [[\(name)]] — \(satz)" }

    /// Fügt die Zeile am Ende des Abschnitts `## <titel>` ein. Fehlt der Abschnitt, kommt er vor den ersten
    /// Abschnitt, der in `reihenfolge` (Titel der Themen) später steht, sonst ans Ende. Der Rest bleibt gleich.
    public static func einfuegen(_ zeile: String, abschnitt titel: String, in index: String,
                                 reihenfolge: [String] = []) -> String {
        var alle = zeilen(index)
        let istKopf = { (z: String) in z.hasPrefix("## ") || z.hasPrefix("# ") }
        let titelVon = { (z: String) in String(ohneCR(z).dropFirst(3)).trimmingCharacters(in: .whitespaces) }
        if let i = alle.firstIndex(where: { $0.hasPrefix("## ") && titelVon($0) == titel }) {
            let ende = alle[(i + 1)...].firstIndex(where: istKopf) ?? alle.count
            let letzte = alle[(i + 1)..<ende].lastIndex { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? i
            alle.insert(zeile, at: letzte + 1)
            return alle.joined(separator: "\n")
        }
        if let platz = reihenfolge.firstIndex(of: titel),
           let danach = alle.firstIndex(where: { z in
               z.hasPrefix("## ") && reihenfolge.firstIndex(of: titelVon(z)).map { $0 > platz } == true
           }) {
            alle.insert(contentsOf: ["## \(titel)", zeile, ""], at: danach)
            return alle.joined(separator: "\n")
        }
        var text = index.hasSuffix("\n") ? index : index + "\n"
        if !text.hasSuffix("\n\n") { text += "\n" }
        return text + "## \(titel)\n\(zeile)\n"
    }
}

public enum Wikiseite {
    /// Ein Titel als Wert der Kopfzeile: einzeilig, in Anführungszeichen, `\` und `"` maskiert.
    public static func titelWert(_ titel: String) -> String {
        let einzeilig = titel.components(separatedBy: .newlines).filter { !$0.isEmpty }.joined(separator: " ")
        return "\"" + einzeilig.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Text einer neuen Seite nach der Wiki-Anweisung: Kopfzeile, dann der Text.
    /// `ordner` ist der Pfad unter `wiki/` (Thema und Unterordner); er gibt die ersten Tags vor.
    public static func neu(titel: String, art: WikiArt, ordner: String, datum: String, text: String = "") -> String {
        let tags = ordner.split(separator: "/").joined(separator: ", ")
        return """
        ---
        title: \(titelWert(titel))
        type: \(art.rawValue)
        created: \(datum)
        updated: \(datum)
        tags: [\(tags)]
        sources: []
        ---

        """ + text
    }
}

/// Ein Wiki-Ordner, wie er auf der Platte liegt: Themen, Seiten und die Texte, die Links auflösen.
public struct Wiki: Sendable {
    public let themen: [WikiThema]
    /// Alle Dateien (relativ), ohne versteckte und ohne `files/`.
    public let dateien: [String]
    /// Die Texte der Markdown-Dateien aus `dateien`, die sich als UTF-8 lesen lassen.
    public let texte: [String: String]

    public init(themen: [WikiThema], dateien: [String], texte: [String: String]) {
        self.themen = themen
        self.dateien = dateien
        self.texte = texte
    }

    /// S-069: dasselbe Wiki mit einem neuen Text für eine Datei (nach dem Sichern, ohne den Ordner neu zu lesen).
    public func mitText(_ pfad: String, _ text: String) -> Wiki {
        var neu = texte
        neu[pfad] = text
        return Wiki(themen: themen, dateien: dateien.contains(pfad) ? dateien : (dateien + [pfad]).sorted(), texte: neu)
    }

    /// Die Wiki-Seiten: Markdown unter `wiki/`.
    /// Konfliktfassungen von Syncthing zählen nicht als Seiten (S-070).
    public var seiten: [String] {
        dateien.filter { $0.hasPrefix("wiki/") && $0.hasSuffix(".md") && !Syncthing.istKonfliktfassung($0) }.sorted()
    }

    /// Die Wiki-Seiten, die auf `seite` verlinken, ohne sie selbst (wie „eingehender Link“ im Prüfskript).
    public func backlinks(_ seite: String) -> [String] {
        seiten.filter { quelle in
            quelle != seite && Verlinkung.finden(texte[quelle] ?? "").contains {
                Verlinkung.aufloesen($0.ziel, von: quelle, dateien: dateien) == seite
            }
        }
    }

    /// Links einer Seite, deren Ziel es nicht gibt. Eingebettete Bilder zählen nicht: ein fehlendes Bild
    /// zeigt die Seite als Platzhalter.
    public func toteLinks(_ seite: String) -> [WikiLink] {
        Verlinkung.finden(texte[seite] ?? "").filter {
            !$0.eingebettet && Verlinkung.aufloesen($0.ziel, von: seite, dateien: dateien) == nil
        }
    }

    /// Liest einen Wiki-Ordner: Themen aus der Wiki-Anweisung (`AGENTS.md`), alle Dateien ohne versteckte
    /// (etwa `.stversions` von Syncthing), ohne `files/` und ohne Verknüpfungen, dazu die Markdown-Texte.
    public static func lesen(ordner: URL) throws -> Wiki {
        let fm = FileManager.default
        guard let liste = fm.enumerator(atPath: ordner.path) else { throw CocoaError(.fileReadNoSuchFile) }
        var dateien: [String] = []
        var texte: [String: String] = [:]
        var themenordner: [String] = []
        while let pfad = liste.nextObject() as? String {
            let teile = pfad.split(separator: "/")
            let art = liste.fileAttributes?[.type] as? FileAttributeType
            if teile.contains(where: { $0.hasPrefix(".") }) || teile.first == "files" {
                if art == .typeDirectory { liste.skipDescendants() }
                continue
            }
            if art == .typeDirectory {
                if teile.count == 2, teile[0] == "wiki" { themenordner.append(String(teile[1])) }
                continue
            }
            guard art == .typeRegular else { continue }
            dateien.append(pfad)
            if pfad.hasSuffix(".md") {
                texte[pfad] = try? String(contentsOf: ordner.appendingPathComponent(pfad), encoding: .utf8)
            }
        }
        let anweisung = try? String(contentsOf: ordner.appendingPathComponent("AGENTS.md"), encoding: .utf8)
        return Wiki(themen: Wikiaufbau.themen(anweisung: anweisung, ordner: themenordner),
                    dateien: dateien.sorted(), texte: texte)
    }
}
