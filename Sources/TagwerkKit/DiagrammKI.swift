import Foundation

/// Warum ein Mermaid-Text der KI nicht übernommen wird (S-027).
public enum MermaidFehler: Error, Equatable, Sendable {
    /// Kein `flowchart` oder `graph` am Anfang: Prosa oder etwas anderes.
    case keinDiagramm
    /// Kein einziges Kästchen.
    case leer
    /// Eine Zeile, die Mothership nicht sicher lesen kann; nichts wird übernommen.
    case unbekannteZeile(String)
    /// Mehr Kästchen, als sich in einer Notiz lesen lassen.
    case zuGross
}

extension Mermaid {
    /// So viele Kästchen nimmt Mothership von der KI höchstens.
    public static let hoechstens = 30

    /// Streng lesen, was die KI schreibt: jede Zeile muss ein Kästchen, ein Pfeil (auch mit Kästchen darin, als Kette
    /// oder beschriftet) oder eine Darstellungsangabe sein. Sonst wird nichts übernommen. Die Kennungen werden k1, k2 …
    public static func pruefen(_ text: String) throws(MermaidFehler) -> Diagramm {
        let zeilen = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("```") && !$0.hasPrefix("%%") }
        guard let kopf = zeilen.first, kopf.hasPrefix("flowchart") || kopf.hasPrefix("graph") else { throw .keinDiagramm }
        var kennung: [String: String] = [:]
        var diagramm = Diagramm()
        func kasten(_ teil: Knoten) -> String {
            if let id = kennung[teil.id] {
                if let text = teil.text, let i = diagramm.kaesten.firstIndex(where: { $0.id == id }) {
                    diagramm.kaesten[i].text = Diagramm.bereinigt(text)
                }
                return id
            }
            let id = "k\(kennung.count + 1)"
            kennung[teil.id] = id
            diagramm.kaesten.append(Kasten(id: id, text: Diagramm.bereinigt(teil.text ?? teil.id)))
            return id
        }
        for zeile in zeilen.dropFirst() {
            // „end“ schließt eine Untergruppe; ein Kästchen hieße nie so ohne Text.
            if zeile == "end" { continue }
            // Ein Strichpunkt am Ende ist in Mermaid erlaubt.
            let ohne = zeile.hasSuffix(";") ? String(zeile.dropLast()).trimmingCharacters(in: .whitespaces) : zeile
            guard let abschnitte = abschnitte(ohne) else {
                // Darstellungsangaben (Farben, Untergruppen) zeichnet Mothership selbst; alles andere ist unbekannt.
                if darstellung.contains(where: { zeile == $0 || zeile.hasPrefix($0 + " ") }) { continue }
                throw .unbekannteZeile(zeile)
            }
            let ids = abschnitte.map { $0.map(kasten) }
            for (von, nach) in zip(ids, ids.dropFirst()) {
                for a in von { for b in nach { diagramm.verbinden(a, b) } }
            }
            if diagramm.kaesten.count > hoechstens { throw .zuGross }
        }
        guard !diagramm.kaesten.isEmpty else { throw .leer }
        return diagramm
    }

    /// Zeilen, die nur das Aussehen betreffen; Mothership zeichnet selbst und lässt sie weg.
    static let darstellung = ["style", "classDef", "class", "linkStyle", "direction", "subgraph", "end"]

    /// `-->`, `---`, `-.->`, `-->|ja|` und `-- nein -->`.
    static var pfeilMuster: Regex<Substring> { /\s*(?:--\s+[^->|]+?\s+-->|(?:-->|---|-\.+->)(?:\s*\|[^|]*\|)?)\s*/ }

    /// Platzhalter für Text in Anführungszeichen, damit Pfeile und Klammern darin nicht mitzählen.
    static let zitatAnfang: Character = "\u{E000}", zitatEnde: Character = "\u{E001}"

    /// Die Kästchen einer Zeile, je Abschnitt zwischen Pfeilen eins oder mehrere („B & C“); nil, wenn etwas nicht passt.
    static func abschnitte(_ zeile: String) -> [[Knoten]]? {
        var zitate: [String] = []
        var maskiert = ""
        var imZitat: String?
        for c in zeile {
            if c == "\"" {
                if let z = imZitat { zitate.append(z); maskiert += "\(zitatAnfang)\(zitate.count - 1)\(zitatEnde)"; imZitat = nil }
                else { imZitat = "" }
            } else if imZitat != nil {
                imZitat?.append(c)
            } else {
                maskiert.append(c)
            }
        }
        guard imZitat == nil else { return nil }
        var ergebnis: [[Knoten]] = []
        for abschnitt in maskiert.split(separator: pfeilMuster, omittingEmptySubsequences: false) {
            var gruppe: [Knoten] = []
            for teil in abschnitt.split(separator: "&", omittingEmptySubsequences: false) {
                guard let k = knoten(teil.trimmingCharacters(in: .whitespaces), zitate: zitate) else { return nil }
                gruppe.append(k)
            }
            ergebnis.append(gruppe)
        }
        return ergebnis
    }

    struct Knoten: Equatable {
        let id: String
        let text: String?
    }

    /// `A`, `A[Text]`, `A["Text"]`, `A(Text)`, `A{Text}`, `A([Text])`, `A[[Text]]`, `A[/Text/]`; nil für alles andere.
    static func knoten(_ teil: String, zitate: [String]) -> Knoten? {
        guard let ende = teil.firstIndex(where: { "[({".contains($0) }) else {
            return istKennung(teil) ? Knoten(id: teil, text: nil) : nil
        }
        let id = String(teil[..<ende]).trimmingCharacters(in: .whitespaces)
        let form = teil[ende...]
        let auf = form.prefix { "[({".contains($0) }
        let zu = String(auf.reversed().map { c -> Character in c == "[" ? "]" : c == "(" ? ")" : "}" })
        guard istKennung(id), form.hasSuffix(zu), form.count >= auf.count + zu.count else { return nil }
        var inhalt = String(form.dropFirst(auf.count).dropLast(zu.count)).trimmingCharacters(in: .whitespaces)
        // Text in Anführungszeichen: genau so, wie er war.
        if inhalt.first == zitatAnfang, inhalt.last == zitatEnde,
           let i = Int(inhalt.dropFirst().dropLast()), zitate.indices.contains(i) {
            return Knoten(id: id, text: demaskieren(zitate[i]))
        }
        // Ohne Anführungszeichen: keine weiteren Klammern (sonst ist die Zeile anders gebaut), Schrägstriche der Form weg.
        guard !inhalt.contains(where: { "[](){}".contains($0) || $0 == zitatAnfang }) else { return nil }
        inhalt = inhalt.trimmingCharacters(in: CharacterSet(charactersIn: "/\\"))
        return Knoten(id: id, text: demaskieren(inhalt))
    }
}

/// Was die KI braucht, um ein Diagramm aus Worten zu zeichnen oder zu ändern (S-027).
public enum DiagrammKI {
    public static var anweisungen: String { """
    Du zeichnest Abläufe als Mermaid-Flussdiagramm für ein Notizprogramm.
    Antworte nur mit dem Mermaid-Text, ohne Erklärung und ohne Codeblock.
    Die erste Zeile ist „flowchart TD“. Dann je Kästchen eine Zeile wie k1["Anfrage"] und je Pfeil eine Zeile wie k1 --> k2.
    Kurze \(Textsprache.englisch ? "englische" : "deutsche") Texte, höchstens \(Mermaid.hoechstens) Kästchen, keine Farben, keine Untergruppen.
    Soll ein bisheriges Diagramm geändert werden, gib das ganze neue Diagramm zurück und behalte, was nicht geändert werden soll.
    \(Textsprache.antwortSprache)
    """ }

    /// Die Anfrage: die Beschreibung, oder das bisherige Diagramm mit der gewünschten Änderung.
    public static func anfrage(wunsch: String, bisher: Diagramm) -> String {
        let wunsch = wunsch.trimmingCharacters(in: .whitespacesAndNewlines)
        if bisher == .neu() { return "Beschreibung: \(wunsch)" }
        return "Bisheriges Diagramm:\n\(Mermaid.text(bisher))\n\nÄnderung: \(wunsch)"
    }

    /// Der Satz, wenn die KI gar nicht antworten konnte (nicht bereit, zu lang, abgelehnt).
    public static var keineAntwort: String { String(localized: "Die KI konnte gerade nicht antworten. Das Diagramm bleibt, wie es war.") }

    /// Der Satz für die Person, wenn die KI kein brauchbares Diagramm geliefert hat.
    public static func satz(_ fehler: MermaidFehler) -> String {
        switch fehler {
        case .zuGross: String(localized: "Das Diagramm der KI war zu groß (mehr als \(Mermaid.hoechstens) Kästchen). Das Diagramm bleibt, wie es war.")
        default: String(localized: "Die KI hat kein brauchbares Diagramm geliefert. Das Diagramm bleibt, wie es war. Versuch es mit anderen Worten.")
        }
    }
}
