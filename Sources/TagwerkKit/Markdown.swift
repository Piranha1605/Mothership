import Foundation

// S-067: Eine Wiki-Seite (Markdown ohne Kopfzeile) in Blöcke, die Mothership setzt. Nur die Bausteine der Musterdatei
// von neXt; was neXt nicht darstellt (rohes HTML, Fußnoten, Hinweiskästen), bleibt Text.

public enum Ausrichtung: Equatable, Sendable { case links, mitte, rechts }

/// Ein Punkt einer Liste: Text (mit Formatierung im Satz), Einrückung, bei Aufgaben erledigt oder nicht.
public struct Listenpunkt: Equatable, Sendable {
    public let text: String
    public let ebene: Int
    public let erledigt: Bool?
    /// Die Zahl im Text bei nummerierten Listen.
    public let nummer: Int?
    public init(text: String, ebene: Int = 0, erledigt: Bool? = nil, nummer: Int? = nil) {
        self.text = text
        self.ebene = ebene
        self.erledigt = erledigt
        self.nummer = nummer
    }
}

public enum MarkdownBlock: Equatable, Sendable {
    case ueberschrift(ebene: Int, text: String)
    case absatz(String)
    case liste(geordnet: Bool, punkte: [Listenpunkt])
    case zitat(String)
    case tabelle(kopf: [String], ausrichtung: [Ausrichtung], zeilen: [[String]])
    case code(sprache: String?, text: String)
    /// Ein Codeblock mit Sprache `mermaid`.
    case diagramm(String)
    /// Ein Block `$$ … $$`.
    case formel(String)
    case trennlinie
    /// `![[bild.png]]` allein in einer Zeile.
    case bild(String)
}

public enum Markdown {
    /// Die Blöcke eines Texts (ohne Kopfzeile).
    public static func bloecke(_ text: String) -> [MarkdownBlock] {
        bloeckeMitZeilen(text).map(\.block)
    }

    /// Die Blöcke mit der Zeile (ab 0), in der jeder beginnt (S-075: Gliederung, Sprung im Editor).
    static func bloeckeMitZeilen(_ text: String) -> [(block: MarkdownBlock, zeile: Int)] {
        var zeilen = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var bloecke: [(block: MarkdownBlock, zeile: Int)] = []
        var i = 0
        var anfang = 0
        func neu(_ block: MarkdownBlock) { bloecke.append((block, anfang)) }
        func leer(_ z: String) -> Bool { z.trimmingCharacters(in: .whitespaces).isEmpty }
        while i < zeilen.count {
            let zeile = zeilen[i]
            let rein = zeile.trimmingCharacters(in: .whitespaces)
            if rein.isEmpty { i += 1; continue }
            anfang = i
            // HTML-Kommentar: unsichtbar, auch über mehrere Zeilen; nur wenn er auch schließt. Text nach `-->` bleibt.
            if rein.hasPrefix("<!--"), let ende = zeilen[i...].firstIndex(where: { $0.contains("-->") }) {
                let rest = zeilen[ende].components(separatedBy: "-->").dropFirst().joined(separator: "-->")
                    .trimmingCharacters(in: .whitespaces)
                if rest.isEmpty {
                    i = ende + 1
                } else {
                    zeilen[ende] = rest
                    i = ende
                }
                continue
            }
            // Codeblock (``` oder ~~~), mit Sprache; `mermaid` ist ein Diagramm.
            if let zaun = ["```", "~~~"].first(where: { rein.hasPrefix($0) }) {
                let sprache = String(rein.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var inhalt: [String] = []
                i += 1
                while i < zeilen.count, !zeilen[i].trimmingCharacters(in: .whitespaces).hasPrefix(zaun) {
                    inhalt.append(zeilen[i]); i += 1
                }
                i += 1
                let code = inhalt.joined(separator: "\n")
                neu(sprache.lowercased() == "mermaid" ? .diagramm(code) : .code(sprache: sprache.isEmpty ? nil : sprache, text: code))
                continue
            }
            // Formel `$$ … $$` (eine Zeile, oder `$$` öffnet und eine Zeile mit `$$` schließt).
            if let art = formelZeile(rein) {
                var inhalt: [String] = []
                let rest = String(rein.dropFirst(2))
                if art == .eineZeile {
                    neu(.formel(String(rest.dropLast(2)).trimmingCharacters(in: .whitespaces))); i += 1; continue
                }
                if !rest.isEmpty { inhalt.append(rest) }
                i += 1
                while i < zeilen.count, !zeilen[i].trimmingCharacters(in: .whitespaces).hasPrefix("$$") {
                    inhalt.append(zeilen[i]); i += 1
                }
                i += 1
                neu(.formel(inhalt.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)))
                continue
            }
            if let ebene = ueberschrift(rein) {
                neu(.ueberschrift(ebene: ebene, text: String(rein.dropFirst(ebene)).trimmingCharacters(in: .whitespaces)))
                i += 1; continue
            }
            if istTrennlinie(rein) { neu(.trennlinie); i += 1; continue }
            if istBild(rein) {
                let innen = rein.dropFirst(3).dropLast(2)
                neu(.bild(String(innen.split(separator: "|", maxSplits: 1).first ?? innen).trimmingCharacters(in: .whitespaces)))
                i += 1; continue
            }
            if rein.hasPrefix(">") {
                var teile: [String] = []
                while i < zeilen.count, zeilen[i].trimmingCharacters(in: .whitespaces).hasPrefix(">") {
                    teile.append(String(zeilen[i].trimmingCharacters(in: .whitespaces).dropFirst()).trimmingCharacters(in: .whitespaces))
                    i += 1
                }
                neu(.zitat(absatzText(teile)))
                continue
            }
            if let erster = listenpunkt(zeile) {
                // Eine Liste: gleiche Art auf oberster Ebene (Punkte, Zahlen oder Aufgaben); eingerückte gehören dazu.
                let geordnet = erster.geordnet, aufgaben = erster.punkt.erledigt != nil
                var punkte: [Listenpunkt] = []
                while i < zeilen.count, let p = listenpunkt(zeilen[i]),
                      p.punkt.ebene > 0 || (p.geordnet == geordnet && (p.punkt.erledigt != nil) == aufgaben) {
                    punkte.append(p.punkt); i += 1
                }
                neu(.liste(geordnet: geordnet, punkte: punkte))
                continue
            }
            // Tabelle: Kopfzeile, Trennzeile, Zeilen.
            if rein.hasPrefix("|"), i + 1 < zeilen.count, let ausrichtung = trennzeile(zeilen[i + 1]) {
                let kopf = zellen(rein)
                var reihen: [[String]] = []
                i += 2
                while i < zeilen.count, zeilen[i].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    reihen.append(zellen(zeilen[i].trimmingCharacters(in: .whitespaces))); i += 1
                }
                neu(.tabelle(kopf: kopf, ausrichtung: ausrichtung, zeilen: reihen))
                continue
            }
            // Absatz: bis zur Leerzeile oder zum nächsten Block.
            var teile: [String] = []
            while i < zeilen.count, !leer(zeilen[i]), teile.isEmpty || !beginntBlock(zeilen[i]) {
                teile.append(zeilen[i]); i += 1
            }
            neu(.absatz(absatzText(teile)))
        }
        return bloecke
    }

    /// Zeilen eines Absatzes: ein Umbruch mit `\\` oder zwei Leerzeichen am Ende bleibt, sonst ein Leerzeichen.
    private static func absatzText(_ teile: [String]) -> String {
        var text = ""
        for (n, roh) in teile.enumerated() {
            let umbruch = roh.hasSuffix("\\") || roh.hasSuffix("  ")
            var zeile = roh.trimmingCharacters(in: .whitespaces)
            if zeile.hasSuffix("\\") { zeile.removeLast() }
            text += zeile
            if n < teile.count - 1 { text += umbruch ? "\n" : " " }
        }
        return text
    }

    private enum Formelart { case eineZeile, beginn }

    /// `$$…$$` allein in einer Zeile, oder `$$` (ggf. mit Text) ohne zweites `$$`: Beginn eines Formelblocks.
    /// Steht nach dem schließenden `$$` noch Text, ist es ein Satz.
    private static func formelZeile(_ rein: String) -> Formelart? {
        guard rein.hasPrefix("$$") else { return nil }
        let rest = rein.dropFirst(2)
        guard let zweites = rest.range(of: "$$") else { return .beginn }
        return zweites.upperBound == rest.endIndex && rest.count > 2 ? .eineZeile : nil
    }

    /// Genau ein eingebettetes Bild allein in der Zeile.
    private static func istBild(_ rein: String) -> Bool {
        rein.hasPrefix("![[") && rein.hasSuffix("]]") && !rein.dropFirst(3).dropLast(2).contains("]]")
            && !rein.dropFirst(3).dropLast(2).contains("[[")
    }

    private static func ueberschrift(_ zeile: String) -> Int? {
        let rauten = zeile.prefix { $0 == "#" }.count
        guard (1...6).contains(rauten), zeile.dropFirst(rauten).first == " " else { return nil }
        return rauten
    }

    private static func istTrennlinie(_ zeile: String) -> Bool {
        let ohne = zeile.replacingOccurrences(of: " ", with: "")
        return ohne.count >= 3 && ["-", "*", "_"].contains { z in ohne.allSatisfy { String($0) == z } }
    }

    private static func listenpunkt(_ zeile: String) -> (punkt: Listenpunkt, geordnet: Bool)? {
        let einzug = zeile.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        let rest = zeile.drop { $0 == " " || $0 == "\t" }
        var text: Substring
        var geordnet = false
        var nummer: Int?
        if let erstes = rest.first, "-*+".contains(erstes), rest.dropFirst().first == " " {
            text = rest.dropFirst(2)
        } else if let punkt = rest.firstIndex(where: { $0 == "." || $0 == ")" }), punkt > rest.startIndex,
                  rest[..<punkt].allSatisfy(\.isNumber), rest[rest.index(after: punkt)...].first == " " {
            text = rest[rest.index(punkt, offsetBy: 2)...]
            geordnet = true
            nummer = Int(rest[..<punkt])
        } else {
            return nil
        }
        var erledigt: Bool?
        for (kasten, wert) in [("[ ] ", false), ("[x] ", true), ("[X] ", true)] where text.hasPrefix(kasten) {
            erledigt = wert
            text = text.dropFirst(4)
        }
        return (Listenpunkt(text: String(text).trimmingCharacters(in: .whitespaces), ebene: einzug / 2, erledigt: erledigt,
                            nummer: nummer), geordnet)
    }

    private static func trennzeile(_ zeile: String) -> [Ausrichtung]? {
        let rein = zeile.trimmingCharacters(in: .whitespaces)
        guard rein.hasPrefix("|") else { return nil }
        let teile = zellen(rein)
        guard !teile.isEmpty, teile.allSatisfy({ $0.count >= 3 && $0.allSatisfy { "-:".contains($0) } && $0.contains("-") }) else { return nil }
        return teile.map { t in
            switch (t.hasPrefix(":"), t.hasSuffix(":")) {
            case (true, true): .mitte
            case (false, true): .rechts
            default: .links
            }
        }
    }

    private static func zellen(_ zeile: String) -> [String] {
        var rein = zeile
        if rein.hasPrefix("|") { rein.removeFirst() }
        if rein.hasSuffix("|") { rein.removeLast() }
        // `\|` und `|` in `Code` trennen keine Zelle.
        var zellen: [String] = []
        var aktuell = ""
        var imCode = false
        var vorher: Character?
        for zeichen in rein {
            if zeichen == "`" { imCode.toggle() }
            if zeichen == "|", !imCode {
                if vorher == "\\" {
                    aktuell.removeLast()
                    aktuell.append("|")
                } else {
                    zellen.append(aktuell.trimmingCharacters(in: .whitespaces))
                    aktuell = ""
                }
            } else {
                aktuell.append(zeichen)
            }
            vorher = zeichen
        }
        zellen.append(aktuell.trimmingCharacters(in: .whitespaces))
        return zellen
    }

    /// Ob eine Zeile einen neuen Block beginnt (dann endet der Absatz davor).
    private static func beginntBlock(_ zeile: String) -> Bool {
        let rein = zeile.trimmingCharacters(in: .whitespaces)
        return ueberschrift(rein) != nil || rein.hasPrefix("```") || rein.hasPrefix("~~~") || rein.hasPrefix(">")
            || listenpunkt(zeile) != nil || formelZeile(rein) != nil || istBild(rein)
            || (istTrennlinie(rein) && !rein.contains("|"))
    }

    /// Formatierung im Satz für Apples Markdown-Leser: Wikilinks werden zu Links `wiki:ziel#abschnitt`, ihr Text bleibt
    /// sichtbar; in `Code` bleibt alles, wie es ist. Eingebettete Bilder mitten im Satz werden zu ihrem Namen.
    public static func imSatz(_ text: String) -> String {
        var ergebnis = ""
        var rest = Substring(text)
        while let start = rest.firstIndex(where: { $0 == "`" || $0 == "[" || $0 == "!" }) {
            ergebnis += rest[..<start]
            rest = rest[start...]
            if rest.hasPrefix("`"), let ende = rest.dropFirst().firstIndex(of: "`") {
                ergebnis += rest[...ende]
                rest = rest[rest.index(after: ende)...]
                continue
            }
            let eingebettet = rest.hasPrefix("![[")
            if rest.hasPrefix("[[") || eingebettet, let ende = rest.range(of: "]]") {
                let innen = rest[rest.index(rest.startIndex, offsetBy: eingebettet ? 3 : 2)..<ende.lowerBound]
                let teile = innen.split(separator: "|", maxSplits: 1)
                let ziel = String(teile.first ?? "").trimmingCharacters(in: .whitespaces)
                let sichtbar = teile.count > 1 ? String(teile[1]).trimmingCharacters(in: .whitespaces) : ziel
                if eingebettet {
                    ergebnis += ziel
                } else {
                    let erlaubt = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "()[]#"))
                    let teilZiel = ziel.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
                    var adresse = "wiki:" + (String(teilZiel[0]).addingPercentEncoding(withAllowedCharacters: erlaubt) ?? "")
                    if teilZiel.count > 1 {
                        adresse += "#" + (String(teilZiel[1]).addingPercentEncoding(withAllowedCharacters: erlaubt) ?? "")
                    }
                    let maskiert = sichtbar.replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
                    ergebnis += "[\(maskiert)](\(adresse))"
                }
                rest = rest[ende.upperBound...]
                continue
            }
            ergebnis.append(rest.removeFirst())
        }
        return ergebnis + rest
    }

    /// Ziel und Abschnitt aus einem Link `wiki:…`, den `imSatz` gemacht hat.
    public static func wikilink(aus url: URL) -> (ziel: String, abschnitt: String?)? {
        guard url.scheme == "wiki" else { return nil }
        let text = url.absoluteString.dropFirst("wiki:".count)
        let teile = text.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let abschnitt = teile.count > 1 ? String(teile[1]).removingPercentEncoding : nil
        // Ohne Ziel ein Abschnitt derselben Seite (`[[#Abschnitt]]`).
        guard let ziel = teile.first.flatMap({ String($0).removingPercentEncoding }), !ziel.isEmpty || abschnitt?.isEmpty == false
        else { return nil }
        return (ziel, abschnitt)
    }
}
