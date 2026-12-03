import Foundation

// S-069: Eine Wiki-Seite bearbeiten, ohne Oberfläche: Kopfzeile und Text trennen, sichern mit `updated` = heute,
// fremde Änderungen erkennen, Seiten nach `[[` vorschlagen.
public enum Wikibearbeitung {
    /// Kopfzeile (mit der schließenden `---`-Zeile und ihrem Zeilenende) und der Rest: `kopf + rumpf == text`.
    public static func teilen(_ text: String) -> (kopf: String, rumpf: String) {
        let alle = zeilen(text)
        guard let erste = alle.first, erste == "---" || erste == "---\r",
              let ende = alle.indices.dropFirst().first(where: { alle[$0].trimmingCharacters(in: .whitespacesAndNewlines) == "---" })
        else { return ("", text) }
        // Die Kopfzeile endet mit dem Zeilenende nach `---`; was danach kommt, ist der Text.
        let kopf = alle[...ende].joined(separator: "\n") + (ende < alle.count - 1 ? "\n" : "")
        return (kopf, String(text.unicodeScalars.dropFirst(kopf.unicodeScalars.count)))
    }

    /// Der neue Dateitext: die Kopfzeile wie gelesen, nur mit `updated` = `datum`, dahinter der neue Text.
    /// Ohne Kopfzeile nur der neue Text.
    public static func sichern(original: String, rumpf: String, datum: String) -> String {
        let kopf = teilen(original).kopf
        guard !kopf.isEmpty else { return rumpf }
        // Hat die Datei Windows-Zeilenenden, bekommen neue Zeilen aus dem Editor sie auch (keine gemischten Enden).
        var rumpf = rumpf
        if kopf.unicodeScalars.contains("\r") {
            rumpf = zeilen(rumpf).map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }.joined(separator: "\r\n")
        }
        // `setzen` braucht etwas nach der Kopfzeile, um sie zu erkennen; der Rest bleibt unberührt.
        return Kopfzeile.setzen("updated", datum, in: kopf) + rumpf
    }

    /// Heute als `JJJJ-MM-TT` im Kalender des Mac.
    public static func heute(_ jetzt: Date = .now, kalender: Calendar = .current) -> String {
        let teile = kalender.dateComponents([.year, .month, .day], from: jetzt)
        return String(format: "%04d-%02d-%02d", teile.year ?? 0, teile.month ?? 0, teile.day ?? 0)
    }

    /// Eine fremde Änderung: auf der Platte steht nicht mehr, was Mothership zuletzt gelesen oder geschrieben hat
    /// (auch: die Datei ist weg).
    public static func konflikt(bekannt: String, aufPlatte: String?) -> Bool { aufPlatte != bekannt }

    /// Ob vor der Schreibstelle (UTF-16-Stelle) ein offenes `[[` steht, und was seitdem getippt ist.
    public static func offenerLink(_ text: String, bis stelle: Int) -> (anfang: Int, eingabe: String)? {
        let ns = text as NSString
        guard stelle <= ns.length else { return nil }
        let davor = ns.substring(to: stelle) as NSString
        let auf = davor.range(of: "[[", options: .backwards)
        guard auf.location != NSNotFound else { return nil }
        let anfang = auf.location + 2
        let eingabe = davor.substring(from: anfang)
        // Schon geschlossen, über eine Zeile hinweg oder ein anderer Link dazwischen: kein offener Link.
        guard !eingabe.contains("]"), !eingabe.contains("["), !eingabe.contains(where: \.isNewline), eingabe.count <= 80
        else { return nil }
        return (anfang, eingabe)
    }

    /// Seiten für die Eingabe nach `[[`: Name oder Titel passt, Groß/klein und Umlaute egal; Anfang vor Wortanfang
    /// vor Teil, dann nach Titel. Leere Eingabe: die ersten Seiten nach Titel.
    public static func vorschlaege(_ eingabe: String, seiten: [WikiEintrag], hoechstens: Int = 12) -> [WikiEintrag] {
        let gesucht = Suche.einfach(eingabe)
        let nachTitel = seiten.sorted { $0.titel.localizedStandardCompare($1.titel) == .orderedAscending }
        guard !gesucht.isEmpty else { return Array(nachTitel.prefix(hoechstens)) }
        func rang(_ seite: WikiEintrag) -> Int? {
            let name = Suche.einfach(String((seite.pfad as NSString).lastPathComponent.dropLast(3)))
            let titel = Suche.einfach(seite.titel)
            if name.hasPrefix(gesucht) || titel.hasPrefix(gesucht) { return 0 }
            let wortanfang = { (t: String) in t.components(separatedBy: CharacterSet.alphanumerics.inverted).contains { $0.hasPrefix(gesucht) } }
            if wortanfang(name) || wortanfang(titel) { return 1 }
            if name.contains(gesucht) || titel.contains(gesucht) { return 2 }
            return nil
        }
        let treffer = nachTitel.compactMap { seite in rang(seite).map { (seite, $0) } }
        // Stabil nach Rang: innerhalb eines Rangs bleibt die Reihenfolge nach Titel.
        return Array(treffer.enumerated().sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }.map(\.element.0).prefix(hoechstens))
    }
}

/// S-071: eine neue Wiki-Seite nach den Regeln des Wikis planen: Datei, Text und die neue Zeile im Inhaltsverzeichnis.
public enum Wikineu {
    public enum Plan: Equatable, Sendable {
        /// Eine Seite mit diesem Namen gibt es schon (Namen sind im ganzen Wiki eindeutig).
        case vergeben(String)
        /// `abschnittNeu`: der Abschnitt des Themas entstand erst für diese Seite (beim Zurücknehmen geht er mit).
        case anlegen(pfad: String, text: String, indexZeile: String, index: String, abschnittNeu: Bool)
    }

    /// `name` legt den Dateinamen fest (etwa der Name aus einem toten Link); sonst kommt er aus dem Titel.
    /// `quelle` (S-085): die Rohdatei aus dem Eingang, die diese Seite übernimmt; sie steht in `sources` und im Text.
    /// `rumpf`: der Text unter der Überschrift (Feintuning 12, die Überblicksseite eines Projekts); sonst leer.
    public static func plan(titel: String, thema: WikiThema, art: WikiArt, satz: String, datum: String, name: String? = nil,
                            quelle: String? = nil, rumpf: String? = nil, wiki: Wiki, index: String) -> Plan {
        let titel = titel.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        var name = name ?? Wikiname.aus(titel)
        // Namen sind im ganzen Wiki eindeutig (Regel 2): auch eine gleichnamige Datei im Eingang belegt ihn.
        // Groß und klein zählen gleich: die Platte des Mac unterscheidet sie nicht.
        let belegt = { (n: String) in wiki.dateien.first(where: {
            $0.hasSuffix(".md") && ($0 as NSString).lastPathComponent.dropLast(3).lowercased() == n.lowercased()
        }) }
        if let da = belegt(name) {
            // Eine Quellseite heißt oft wie ihre Rohdatei: sie bekommt dann den nächsten freien Namen (`-2`).
            guard quelle != nil else { return .vergeben(da) }
            let namen = Set(wiki.dateien.filter { $0.hasSuffix(".md") }.map { ($0 as NSString).lastPathComponent.dropLast(3).lowercased() })
            name = Wikiname.aus(name, vergeben: namen)
        }
        let pfad = "wiki/\(thema.ordner)/\(name).md"
        var text = Wikiseite.neu(titel: titel, art: art, ordner: thema.ordner, datum: datum,
                                 text: "# \(titel)\n\n" + (rumpf ?? quelle.map(Wikieingang.quellenText) ?? ""))
        if let quelle { text = Kopfzeile.setzen("sources", "[\(Wikieingang.quellenEintrag(quelle))]", in: text) }
        let rein = satz.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        let zeile = Inhaltsverzeichnis.zeile(name: name, satz: rein.isEmpty ? titel : rein)
        let neuerIndex = Inhaltsverzeichnis.einfuegen(zeile, abschnitt: thema.titel, in: index, reihenfolge: wiki.themen.map(\.titel))
        let abschnittNeu = !zeilen(index).contains { $0.hasPrefix("## ") && $0.dropFirst(3).trimmingCharacters(in: .whitespacesAndNewlines) == thema.titel }
        return .anlegen(pfad: pfad, text: text, indexZeile: zeile, index: neuerIndex, abschnittNeu: abschnittNeu)
    }
}

extension Inhaltsverzeichnis {
    /// S-071: nimmt eine Zeile wieder heraus (beim Zurücknehmen des Anlegens); der Rest bleibt gleich.
    /// Hat jemand den Satz geändert, wird die Zeile am Link (`- [[name]]`) erkannt. `abschnittMitnehmen`: war es die
    /// einzige Zeile und entstand der Abschnitt für sie, geht er mit.
    public static func entfernen(_ zeile: String, aus index: String, abschnittMitnehmen: Bool = false) -> String {
        var alle = zeilen(index)
        let rein = { (z: String) in z.hasSuffix("\r") ? String(z.dropLast()) : z }
        let anfang = zeile.components(separatedBy: "]]").first.map { $0 + "]]" } ?? zeile
        guard let stelle = alle.firstIndex(where: { rein($0) == zeile }) ?? alle.firstIndex(where: { rein($0).hasPrefix(anfang) })
        else { return index }
        alle.remove(at: stelle)
        let leer = { (z: String) in z.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if abschnittMitnehmen, let kopf = alle[..<min(stelle, alle.count)].lastIndex(where: { $0.hasPrefix("## ") || $0.hasPrefix("# ") }),
           alle[kopf].hasPrefix("## ") {
            let ende = alle[(kopf + 1)...].firstIndex(where: { $0.hasPrefix("## ") || $0.hasPrefix("# ") }) ?? alle.count
            if alle[(kopf + 1)..<ende].allSatisfy(leer) {
                let amEnde = ende == alle.count
                alle.removeSubrange(kopf..<ende)
                // Am Ende: die Leerzeile davor auch, aber das letzte Zeilenende bleibt.
                if amEnde {
                    while alle.count >= 2, leer(alle[alle.count - 1]), leer(alle[alle.count - 2]) { alle.removeLast() }
                    if let letzte = alle.last, !leer(letzte) { alle.append("") }
                }
            }
        }
        return alle.joined(separator: "\n")
    }
}

/// S-074: „Schnell öffnen“: Seiten zu einer Eingabe, Anfang des Titels vor Wortanfang vor Teil vor Buchstaben in Folge
/// (nah an Tippfehlern); leere Eingabe: die zuletzt geöffneten, dann die übrigen nach Titel.
public enum Schnelloeffnen {
    public static func treffer(_ eingabe: String, seiten: [WikiEintrag], zuletzt: [String], hoechstens: Int = 20) -> [WikiEintrag] {
        let nachTitel = seiten.sorted { $0.titel.localizedStandardCompare($1.titel) == .orderedAscending }
        let gesucht = Suche.einfach(eingabe)
        guard !gesucht.isEmpty else {
            let vorne = zuletzt.compactMap { pfad in seiten.first { $0.pfad == pfad } }
            return Array((vorne + nachTitel.filter { s in !vorne.contains(s) }).prefix(hoechstens))
        }
        /// Rang und Feinsortierung: 0 Anfang, 1 Wortanfang, 2 Teil, 3 Buchstaben in Folge (je kürzer die Spanne, desto besser).
        func wertung(_ seite: WikiEintrag) -> (Int, Int)? {
            let titel = Suche.einfach(seite.titel)
            let name = Suche.einfach(String((seite.pfad as NSString).lastPathComponent.dropLast(3)))
            if titel.hasPrefix(gesucht) || name.hasPrefix(gesucht) { return (0, 0) }
            let woerter = { (t: String) in t.components(separatedBy: CharacterSet.alphanumerics.inverted) }
            // Wortanfang, auch für mehrere Wörter („im flur“).
            if (woerter(titel) + woerter(name)).contains(where: { $0.hasPrefix(gesucht) })
                || titel.contains(" " + gesucht) || name.contains("-" + gesucht.replacingOccurrences(of: " ", with: "-")) { return (1, 0) }
            if titel.contains(gesucht) || name.contains(gesucht) { return (2, 0) }
            // Kürzere Spanne zuerst, bei gleicher die weiter vorn beginnende.
            return [spanne(gesucht, in: titel), spanne(gesucht, in: name)].compactMap { $0 }
                .min { ($0.laenge, $0.anfang) < ($1.laenge, $1.anfang) }.map { (3, $0.laenge * 1000 + $0.anfang) }
        }
        let treffer = nachTitel.compactMap { seite in wertung(seite).map { (seite, $0) } }
        return Array(treffer.enumerated().sorted { ($0.element.1.0, $0.element.1.1, $0.offset) < ($1.element.1.0, $1.element.1.1, $1.offset) }
            .map(\.element.0).prefix(hoechstens))
    }

    /// Kürzeste Spanne, in der die Buchstaben der Eingabe in dieser Reihenfolge vorkommen; nil, wenn nicht alle da sind.
    static func spanne(_ eingabe: String, in text: String) -> (laenge: Int, anfang: Int)? {
        let zeichen = Array(text), suche = Array(eingabe)
        guard !suche.isEmpty else { return (0, 0) }
        var beste: (laenge: Int, anfang: Int)?
        for start in zeichen.indices where zeichen[start] == suche[0] {
            var i = start, k = 0
            while i < zeichen.count, k < suche.count {
                if zeichen[i] == suche[k] { k += 1 }
                i += 1
            }
            if k == suche.count, i - start < (beste?.laenge ?? .max) { beste = (i - start, start) }
        }
        return beste
    }
}

/// S-075: eine Überschrift der Gliederung: `zeile` im ganzen Text (mit Kopfzeile, ab 0) für den Editor,
/// `block` in `Markdown.bloecke(Kopfzeile.ohneKopf(text))` für das Lesen.
public struct Gliederungspunkt: Equatable, Sendable, Identifiable {
    public let ebene: Int
    public let text: String
    public let zeile: Int
    public let block: Int
    public var id: Int { block }
}

public enum Gliederung {
    /// Die Überschriften eines Texts, wie das Lesen sie zeigt: ohne die in Code, Formeln und Kommentaren.
    /// `mitKopf: false` für Text, dem die Kopfzeile schon fehlt (Entwurf, gelesene Seite): nie zweimal abschneiden.
    public static func punkte(_ text: String, mitKopf: Bool = true) -> [Gliederungspunkt] {
        let ohne = mitKopf ? Kopfzeile.ohneKopf(text) : text
        let versatz = zeilen(text).count - zeilen(ohne).count
        return Markdown.bloeckeMitZeilen(ohne).enumerated().compactMap { nummer, eintrag in
            guard case .ueberschrift(let ebene, let titel) = eintrag.block else { return nil }
            return Gliederungspunkt(ebene: ebene, text: titel, zeile: eintrag.zeile + versatz, block: nummer)
        }
    }
}

/// S-075: Wörter und Zeichen einer Seite, ohne Kopfzeile; Zeichen ohne Zeilenumbrüche.
public struct Textmenge: Equatable, Sendable {
    public let woerter: Int
    public let zeichen: Int

    public init(woerter: Int, zeichen: Int) {
        self.woerter = woerter
        self.zeichen = zeichen
    }

    public static func zaehlen(_ text: String, mitKopf: Bool = true) -> Textmenge {
        let ohne = mitKopf ? Kopfzeile.ohneKopf(text) : text
        var woerter = 0
        ohne.enumerateSubstrings(in: ohne.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in woerter += 1 }
        let zeichen = ohne.unicodeScalars.split(whereSeparator: { $0 == "\n" || $0 == "\r" }).reduce(0) { $0 + String(String.UnicodeScalarView($1)).count }
        return Textmenge(woerter: woerter, zeichen: zeichen)
    }
}
