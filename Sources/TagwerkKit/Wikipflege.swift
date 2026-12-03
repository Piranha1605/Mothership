import Foundation

// S-073: Seiten umbenennen, verschieben und löschen, als Plan: welche Dateien welchen Text bekommen, welche umziehen,
// welche gehen. Der Plan lässt sich anwenden und genau zurücknehmen; links und Inhaltsverzeichnis ziehen mit.

public struct Wikiplan: Equatable, Sendable {
    /// Neue Texte (Pfad → Text), nach dem Umziehen (also unter dem neuen Pfad).
    public var schreiben: [String: String] = [:]
    /// Umzüge (von → nach).
    public var umziehen: [String: String] = [:]
    /// Dateien, die gehen (in den Papierkorb).
    public var loeschen: [String] = []
    public init() {}

    /// Alle Pfade, die der Plan anfasst (vorher und nachher).
    public var betroffen: Set<String> { Set(schreiben.keys).union(umziehen.keys).union(umziehen.values).union(loeschen) }

    /// Wendet den Plan auf Texte im Speicher an (für Tests und um den Stand danach zu kennen).
    public func angewendet(auf dateien: [String: String]) -> [String: String] {
        var neu = dateien
        for (von, nach) in umziehen { neu[nach] = neu.removeValue(forKey: von) }
        for pfad in loeschen { neu.removeValue(forKey: pfad) }
        for (pfad, text) in schreiben { neu[pfad] = text }
        return neu
    }

    /// Der Plan, der alles wieder zurücknimmt: `vorher` sind die Texte aller betroffenen Dateien vor dem Anwenden.
    public func umkehrung(vorher: [String: String]) -> Wikiplan {
        var zurueck = Wikiplan()
        for (von, nach) in umziehen { zurueck.umziehen[nach] = von }
        for (pfad, text) in vorher { zurueck.schreiben[pfad] = text }
        // Was der Plan neu angelegt hat (nicht umgezogen), geht wieder.
        zurueck.loeschen = schreiben.keys.filter { vorher[$0] == nil && !umziehen.values.contains($0) }.sorted()
        return zurueck
    }
}

public enum Wikipflege {
    public enum Fehler: Error, Equatable {
        case nameVergeben(String)
        case geschuetzt
        case gleicherName
    }

    /// Umbenennen: neuer Titel und Dateiname; alle Links im Wiki und die Zeile im Inhaltsverzeichnis ziehen nach.
    public static func umbenennen(_ pfad: String, titel: String, wiki: Wiki, index: String, datum: String) -> Result<Wikiplan, Fehler> {
        guard let text = beschreibbar(pfad, wiki) else { return .failure(.geschuetzt) }
        let titel = titel.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        let alterName = name(pfad)
        let alterTitel = Kopfzeile.lesen(text)?.titel
        // Nur Groß und klein anders: der Dateiname bleibt (die Platte des Mac unterscheidet sie nicht).
        let ausTitel = Wikiname.aus(titel)
        let neuerName = ausTitel.lowercased() == alterName.lowercased() ? alterName : ausTitel
        guard neuerName != alterName || titel != alterTitel, !titel.isEmpty else { return .failure(.gleicherName) }
        if neuerName.lowercased() != alterName.lowercased(),
           let da = wiki.dateien.first(where: { $0.hasSuffix(".md") && name($0).lowercased() == neuerName.lowercased() }) {
            return .failure(.nameVergeben(da))
        }
        let neuerPfad = ((pfad as NSString).deletingLastPathComponent as NSString).appendingPathComponent(neuerName + ".md")
        var plan = Wikiplan()
        if neuerPfad != pfad { plan.umziehen[pfad] = neuerPfad }
        // Die Seite selbst: Titel, erste Überschrift, wenn sie der alte Titel war, eigene Links.
        var eigen = Kopfzeile.setzen("title", Wikiseite.titelWert(titel), in: text)
        if let alterTitel {
            eigen = zeilenErsetzen(eigen) { $0 == "# \(alterTitel)" ? "# \(titel)" : nil }
        }
        if neuerName != alterName {
            eigen = linksErsetzen(in: eigen, von: pfad, seite: pfad, neu: neuerName, dateien: wiki.dateien)
        }
        plan.schreiben[neuerPfad] = Kopfzeile.setzen("updated", datum, in: eigen)
        // Alle anderen Seiten (und das Inhaltsverzeichnis), deren Links auf die Seite zeigen.
        if neuerName != alterName {
            var alle = wiki.texte
            alle["index.md"] = index
            for (quelle, inhalt) in alle where quelle != pfad && quelle.hasSuffix(".md") && Wikischutz.erlaubt(quelle) && quelle != "log.md" {
                let neu = linksErsetzen(in: inhalt, von: quelle, seite: pfad, neu: neuerName, dateien: wiki.dateien)
                guard neu != inhalt else { continue }
                plan.schreiben[quelle] = quelle == "index.md" ? neu : Kopfzeile.setzen("updated", datum, in: neu)
            }
        }
        return .success(plan)
    }

    /// Verschieben in ein anderes Thema: Ordner, Tags vorne, Abschnitt im Inhaltsverzeichnis.
    public static func verschieben(_ pfad: String, nach thema: WikiThema, wiki: Wiki, index: String, datum: String) -> Result<Wikiplan, Fehler> {
        guard let text = beschreibbar(pfad, wiki) else { return .failure(.geschuetzt) }
        let neuerPfad = "wiki/\(thema.ordner)/\(name(pfad)).md"
        guard neuerPfad != pfad else { return .failure(.gleicherName) }
        guard Wikischutz.erlaubt(neuerPfad) else { return .failure(.geschuetzt) }
        // Tags: vorne der Ordnerbaum (Regel 6); nur der Ordner-Teil wird ersetzt, eigene Tags bleiben dahinter.
        let alteOrdner = Array(pfad.split(separator: "/").dropFirst().dropLast().map(String.init))
        let tags = Kopfzeile.lesen(text)?.tags ?? []
        // Vorne so viele Tags weg, wie sie dem alten Ordnerbaum folgen (auch nur teilweise), dazu doppelte Ordnernamen.
        let gemeinsam = zip(tags, alteOrdner).prefix { $0 == $1 }.count
        let eigene = tags.dropFirst(gemeinsam).filter { !alteOrdner.contains($0) && $0 != thema.ordner }
        let neueTags = [thema.ordner] + eigene
        var neu = Kopfzeile.setzen("tags", "[\(neueTags.joined(separator: ", "))]", in: text)
        neu = Kopfzeile.setzen("updated", datum, in: neu)
        var plan = Wikiplan()
        plan.umziehen[pfad] = neuerPfad
        plan.schreiben[neuerPfad] = neu
        // Die Zeile im Inhaltsverzeichnis zieht in den Abschnitt des neuen Themas (mit ihrem Satz).
        if let zeile = indexZeile(name(pfad), in: index) {
            let ohne = Inhaltsverzeichnis.entfernen(zeile, aus: index)
            plan.schreiben["index.md"] = Inhaltsverzeichnis.einfuegen(zeile, abschnitt: thema.titel, in: ohne,
                                                                      reihenfolge: wiki.themen.map(\.titel))
        }
        return .success(plan)
    }

    /// Löschen: die Datei geht, ihre Zeile im Inhaltsverzeichnis auch; Links darauf werden tot.
    public static func loeschen(_ pfad: String, wiki: Wiki, index: String) -> Result<Wikiplan, Fehler> {
        guard beschreibbar(pfad, wiki) != nil else { return .failure(.geschuetzt) }
        var plan = Wikiplan()
        plan.loeschen = [pfad]
        let ohne = indexZeile(name(pfad), in: index).map { Inhaltsverzeichnis.entfernen($0, aus: index) } ?? index
        if ohne != index { plan.schreiben["index.md"] = ohne }
        return .success(plan)
    }

    /// S-080: Seite `quelle` (B) in `ziel` (A) zusammenführen: der Text von B kommt unter `## <Titel von B>` ans Ende von A
    /// (ihre Überschriften eine Ebene tiefer, ihre erste fällt weg), Quellen und eigene Tags werden vereint, alle Links auf B
    /// zeigen danach auf A (in A selbst auf den neuen Abschnitt), B geht in den Papierkorb, ihre Zeile im Inhaltsverzeichnis
    /// fällt weg. Wo der bloße Name von A woanders hinführen würde (gleicher Name in einem anderen Thema), steht der Pfad.
    public static func zusammenfuehren(_ quelle: String, in ziel: String, wiki: Wiki, index: String, datum: String) -> Result<Wikiplan, Fehler> {
        guard let b = beschreibbar(quelle, wiki), let a = beschreibbar(ziel, wiki) else { return .failure(.geschuetzt) }
        guard quelle != ziel else { return .failure(.gleicherName) }
        let ohneB = wiki.dateien.filter { $0 != quelle }
        /// Wie ein Link aus `pfad` auf A heißt: der Name, oder der Pfad, wenn der Name woandershin führt.
        func linkAufA(von pfad: String) -> String {
            Verlinkung.aufloesen(name(ziel), von: pfad, dateien: ohneB) == ziel ? name(ziel) : String(ziel.dropLast(3))
        }
        let kopfA = Kopfzeile.lesen(a), kopfB = Kopfzeile.lesen(b)
        let crlf = a.contains("\r\n")
        // Der Text von B: ohne Kopfzeile und ohne ihre erste Überschrift (sie wird zum neuen Abschnitt).
        var rumpf = zeilen(Kopfzeile.ohneKopf(b).replacingOccurrences(of: "\r\n", with: "\n"))
        var ersteUeberschrift: String?
        if let erste = rumpf.firstIndex(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
           rumpf[erste].hasPrefix("# ") {
            ersteUeberschrift = String(rumpf[erste].dropFirst(2)).trimmingCharacters(in: .whitespaces)
            rumpf.remove(at: erste)
            while let z = rumpf.first, z.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { rumpf.removeFirst() }
        }
        // Überschriften eine Ebene tiefer, nicht in Code (``` und ~~~; ein Block endet nur mit seinem eigenen Zeichen).
        var zaun: String?
        rumpf = rumpf.map { zeile in
            let ohneEinzug = zeile.trimmingCharacters(in: .whitespaces)
            for zeichen in ["```", "~~~"] where ohneEinzug.hasPrefix(zeichen) {
                if zaun == nil { zaun = zeichen } else if zaun == zeichen { zaun = nil }
                return zeile
            }
            guard zaun == nil, zeile.hasPrefix("#"), zeile.drop(while: { $0 == "#" }).first == " ", !zeile.hasPrefix("######") else { return zeile }
            return "#" + zeile
        }
        let titelB = kopfB?.titel ?? ersteUeberschrift ?? name(quelle)
        var anhang = rumpf.joined(separator: "\n")
        // Links von B, die aus dem Ordner von A woandershin führten, bekommen ihren Pfad; Links auf B zeigen auf den Abschnitt.
        anhang = linksFestmachen(in: anhang, von: quelle, nach: ziel, dateien: wiki.dateien)
        anhang = linksErsetzen(in: anhang, von: ziel, seite: quelle, neu: linkAufA(von: ziel), anker: titelB, dateien: wiki.dateien)
        var neu = linksErsetzen(in: a, von: ziel, seite: quelle, neu: linkAufA(von: ziel), anker: titelB, dateien: wiki.dateien)
        while let letztes = neu.unicodeScalars.last, letztes == "\n" || letztes == "\r" { neu.unicodeScalars.removeLast() }
        var dazu = "\n\n## \(titelB)\n\n" + anhang
        if !dazu.hasSuffix("\n") { dazu += "\n" }
        neu += crlf ? dazu.replacingOccurrences(of: "\n", with: "\r\n") : dazu
        // Kopfzeile: Quellen und eigene Tags vereint (die von A zuerst, ohne Doppel; Ordner-Tags von B nicht).
        func vereint(_ x: [String], _ y: [String]) -> [String] { (x + y).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } } }
        let quellen = vereint(kopfA?.quellen ?? [], kopfB?.quellen ?? [])
        if !quellen.isEmpty { neu = Kopfzeile.setzen("sources", "[\(quellen.joined(separator: ", "))]", in: neu) }
        let ordnerB = Set(quelle.split(separator: "/").dropFirst().dropLast().map(String.init))
        let tags = vereint(kopfA?.tags ?? [], (kopfB?.tags ?? []).filter { !ordnerB.contains($0) })
        if !tags.isEmpty { neu = Kopfzeile.setzen("tags", "[\(tags.joined(separator: ", "))]", in: neu) }
        var plan = Wikiplan()
        plan.schreiben[ziel] = Kopfzeile.setzen("updated", datum, in: neu)
        plan.loeschen = [quelle]
        for pfad in umgeschriebene(quelle, ziel, wiki) {
            let inhalt = wiki.texte[pfad] ?? ""
            let geaendert = linksErsetzen(in: inhalt, von: pfad, seite: quelle, neu: linkAufA(von: pfad), dateien: wiki.dateien)
            if geaendert != inhalt { plan.schreiben[pfad] = Kopfzeile.setzen("updated", datum, in: geaendert) }
        }
        // Inhaltsverzeichnis: die Zeile von B weg, übrige Links auf B (in Sätzen) zeigen auf A.
        var neuerIndex = indexZeile(name(quelle), in: index).map { Inhaltsverzeichnis.entfernen($0, aus: index) } ?? index
        neuerIndex = linksErsetzen(in: neuerIndex, von: "index.md", seite: quelle, neu: linkAufA(von: "index.md"), dateien: wiki.dateien)
        if neuerIndex != index { plan.schreiben["index.md"] = neuerIndex }
        return .success(plan)
    }

    /// Die Seiten, deren Links auf B ein Zusammenführen umschreibt (ohne A, B, Inhaltsverzeichnis und Protokoll).
    private static func umgeschriebene(_ quelle: String, _ ziel: String, _ wiki: Wiki) -> [String] {
        wiki.texte.keys.filter { $0 != quelle && $0 != ziel && $0.hasSuffix(".md") && Wikischutz.erlaubt($0)
            && $0 != "log.md" && $0 != "index.md" }.sorted()
    }

    /// Für die Vorschau: wie viele Seiten sich ändern (mit B) und wie viele Links danach auf A zeigen, genau wie ausgeführt.
    public static func zusammenfuehrenVorschau(_ quelle: String, in ziel: String, wiki: Wiki, index: String) -> (seiten: Int, links: Int) {
        func zahl(_ text: String, von pfad: String) -> Int {
            Verlinkung.finden(text).filter { Verlinkung.aufloesen($0.ziel, von: pfad, dateien: wiki.dateien) == quelle }.count
        }
        let andere = umgeschriebene(quelle, ziel, wiki).map { ($0, zahl(wiki.texte[$0] ?? "", von: $0)) }.filter { $0.1 > 0 }
        let ohneZeile = indexZeile(name(quelle), in: index).map { Inhaltsverzeichnis.entfernen($0, aus: index) } ?? index
        let links = andere.reduce(0) { $0 + $1.1 } + zahl(wiki.texte[ziel] ?? "", von: ziel) + zahl(ohneZeile, von: "index.md")
        return (andere.count + 2, links)
    }

    /// Wie viele Links im Wiki (mit Inhaltsverzeichnis) auf `pfad` zeigen, außer aus ihm selbst.
    public static func linksAuf(_ pfad: String, wiki: Wiki, index: String) -> Int {
        var alle = wiki.texte
        alle["index.md"] = index
        return alle.reduce(0) { summe, eintrag in
            guard eintrag.key != pfad, eintrag.key.hasSuffix(".md") else { return summe }
            return summe + Verlinkung.finden(eintrag.value).filter {
                Verlinkung.aufloesen($0.ziel, von: eintrag.key, dateien: wiki.dateien) == pfad
            }.count
        }
    }

    /// Links in einem Text, der von `alt` nach `neu` umzieht: wo ein Ziel von dort aus anders aufgelöst würde, kommt sein
    /// Pfad hinein (Abschnitt und Text bleiben, Code auch).
    static func linksFestmachen(in text: String, von alt: String, nach neu: String, dateien: [String]) -> String {
        let ns = text as NSString
        let code = Verlinkung.codeBereiche(text)
        let ergebnis = NSMutableString(string: text)
        for treffer in Verlinkung.linkMuster.matches(in: text, range: NSRange(location: 0, length: ns.length)).reversed() {
            guard !code.contains(where: { NSIntersectionRange($0, treffer.range).length > 0 }) else { continue }
            let bereich = treffer.range(at: 2)
            let ziel = ns.substring(with: bereich).trimmingCharacters(in: .whitespaces)
            guard let vorher = Verlinkung.aufloesen(ziel, von: alt, dateien: dateien),
                  Verlinkung.aufloesen(ziel, von: neu, dateien: dateien) != vorher else { continue }
            ergebnis.replaceCharacters(in: bereich, with: vorher.hasSuffix(".md") ? String(vorher.dropLast(3)) : vorher)
        }
        return ergebnis as String
    }

    /// Die Zeile einer Seite im Inhaltsverzeichnis: `- [[name]]`, `- [[name|Text]]` oder `- [[name#Abschnitt]]`.
    static func indexZeile(_ name: String, in index: String) -> String? {
        zeilen(index).map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }.first { zeile in
            let rein = zeile.trimmingCharacters(in: .whitespaces)
            guard rein.hasPrefix("- [[") || rein.hasPrefix("* [[") else { return false }
            // Das Ziel des ersten Links: der Name, auch als Pfad (`[[wiki/thema/name]]`).
            let ziel = rein.dropFirst(4).prefix { !["]", "|", "#"].contains($0) }
            let letzter = ziel.split(separator: "/").last.map(String.init) ?? ""
            return letzter == name || letzter == name + ".md"
        }
    }

    /// Nur Wiki-Seiten unter `wiki/`, die Mothership schreiben darf.
    private static func beschreibbar(_ pfad: String, _ wiki: Wiki) -> String? {
        guard pfad.hasPrefix("wiki/"), Wikischutz.erlaubt(pfad) else { return nil }
        return wiki.texte[pfad]
    }

    private static func name(_ pfad: String) -> String {
        String((pfad as NSString).lastPathComponent.dropLast(3))
    }

    private static func zeilenErsetzen(_ text: String, _ ersatz: (String) -> String?) -> String {
        var alle = zeilen(text)
        if let i = alle.firstIndex(where: { ersatz($0.hasSuffix("\r") ? String($0.dropLast()) : $0) != nil }) {
            let cr = alle[i].hasSuffix("\r") ? "\r" : ""
            alle[i] = ersatz(alle[i].hasSuffix("\r") ? String(alle[i].dropLast()) : alle[i])! + cr
        }
        return alle.joined(separator: "\n")
    }

    /// Ersetzt Links auf `alt` (die zu `seite` führen) durch `neu`; Text und Abschnitt bleiben, Code auch.
    /// Mit `anker` bekommt ein Link ohne eigenen Abschnitt diesen Abschnitt (S-080: Links in A auf B zeigen auf den neuen Teil).
    public static func linksErsetzen(in text: String, von quelle: String, seite: String, neu: String, anker: String? = nil,
                                     dateien: [String]) -> String {
        let ns = text as NSString
        let ganz = NSRange(location: 0, length: ns.length)
        let code = Verlinkung.codeBereiche(text)
        let ergebnis = NSMutableString(string: text)
        for treffer in Verlinkung.linkMuster.matches(in: text, range: ganz).reversed() {
            guard !code.contains(where: { NSIntersectionRange($0, treffer.range).length > 0 }) else { continue }
            let zielBereich = treffer.range(at: 2)
            let ziel = ns.substring(with: zielBereich).trimmingCharacters(in: .whitespaces)
            guard Verlinkung.aufloesen(ziel, von: quelle, dateien: dateien) == seite else { continue }
            let hatAbschnitt = treffer.range(at: 3).location != NSNotFound
            ergebnis.replaceCharacters(in: zielBereich, with: anker.map { hatAbschnitt ? neu : "\(neu)#\($0)" } ?? neu)
        }
        return ergebnis as String
    }
}
