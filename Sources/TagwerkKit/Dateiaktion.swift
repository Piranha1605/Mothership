import Foundation

// S-099, S-100: was die Seite Dateien mit Objekten tut (anlegen, umbenennen, duplizieren, in den Papierkorb, kopieren,
// verschieben), welche Namen sie bei einer Kollision nimmt und wie jede Aktion rückgängig geht. Ohne SwiftUI.

/// Eine Aktion, die schon passiert ist, mit allem, was ⌘Z braucht.
public enum Dateiaktion: Equatable, Sendable {
    case angelegt(URL)
    case umbenannt(von: URL, nach: URL)
    case dupliziert([URL])
    /// Je Objekt: wo es war, wo es im Papierkorb liegt.
    case papierkorb([Verschiebung])
    case kopiert([URL])
    case verschoben([Verschiebung])

    public struct Verschiebung: Equatable, Sendable {
        public let von: URL
        public let nach: URL
        public init(von: URL, nach: URL) {
            self.von = von
            self.nach = nach
        }
    }

    /// Ein Schritt, den ⌘Z ausführt.
    public enum Schritt: Equatable, Sendable {
        case verschieben(von: URL, nach: URL)
        case inDenPapierkorb(URL)
    }

    /// Der Rückgängig-Plan: Neues (angelegt, dupliziert, kopiert) geht in den Papierkorb, nie endgültig weg;
    /// Umbenanntes, Verschobenes und Weggeworfenes kommt an seinen alten Ort, in umgekehrter Reihenfolge.
    public var rueckgaengig: [Schritt] {
        switch self {
        case .angelegt(let url): [.inDenPapierkorb(url)]
        case .umbenannt(let von, let nach): [.verschieben(von: nach, nach: von)]
        case .dupliziert(let urls), .kopiert(let urls): urls.reversed().map { .inDenPapierkorb($0) }
        case .papierkorb(let liste), .verschoben(let liste): liste.reversed().map { .verschieben(von: $0.nach, nach: $0.von) }
        }
    }

    /// Der Name für Bearbeiten > „… widerrufen“.
    public var name: String {
        switch self {
        case .angelegt: String(localized: "Neuer Ordner")
        case .umbenannt: String(localized: "Umbenennen")
        case .dupliziert: String(localized: "Duplizieren")
        case .papierkorb: String(localized: "In den Papierkorb legen")
        case .kopiert: String(localized: "Kopieren")
        case .verschoben: String(localized: "Bewegen")
        }
    }
}

extension Dateimanager {
    /// Name und Endung getrennt („Rechnung“, „pdf“); Ordner und Namen ohne Punkt haben keine Endung, „.profil“ auch nicht.
    public static func teile(_ name: String, ordner: Bool) -> (stamm: String, endung: String?) {
        guard !ordner, let punkt = name.lastIndex(of: "."), punkt != name.startIndex, name.index(after: punkt) != name.endIndex else {
            return (name, nil)
        }
        return (String(name[..<punkt]), String(name[name.index(after: punkt)...]))
    }

    /// Ein freier Name wie im Finder: der Name selbst, sonst „Name 2“, „Name 3“ … (vor der Endung). Groß und klein zählen
    /// gleich (wie auf dem Laufwerk des Macs).
    public static func freierName(_ name: String, ordner: Bool = false, vorhanden: Set<String>) -> String {
        let belegt = Set(vorhanden.map { $0.lowercased() })
        guard belegt.contains(name.lowercased()) else { return name }
        let (stamm, endung) = teile(name, ordner: ordner)
        var nummer = 2
        while true {
            let kandidat = "\(stamm) \(nummer)" + (endung.map { ".\($0)" } ?? "")
            if !belegt.contains(kandidat.lowercased()) { return kandidat }
            nummer += 1
        }
    }

    /// Der Name einer Kopie wie im Finder: „Rechnung Kopie.pdf“, dann „Rechnung Kopie 2.pdf“ …
    public static func kopieName(_ name: String, ordner: Bool = false, vorhanden: Set<String>) -> String {
        let (stamm, endung) = teile(name, ordner: ordner)
        return freierName("\(stamm) " + String(localized: "Kopie") + (endung.map { ".\($0)" } ?? ""), ordner: ordner, vorhanden: vorhanden)
    }

    /// Warum ein neuer Name nicht geht; nil, wenn er geht.
    public enum Namensfehler: Equatable, Sendable {
        case leer, schraegstrich, punktAmAnfang, vergeben(String)

        public var text: String {
            switch self {
            case .leer: String(localized: "Ein Name darf nicht leer sein.")
            case .schraegstrich: String(localized: "Ein Name darf keinen Doppelpunkt „:“ und keinen Schrägstrich „/“ enthalten.")
            case .punktAmAnfang: String(localized: "Namen, die mit einem Punkt „.“ beginnen, sind für das System reserviert und wären unsichtbar.")
            case .vergeben(let name): String(localized: "Der Name „\(name)“ ist bereits vergeben. Wähle einen anderen Namen.")
            }
        }
    }

    public static func namensfehler(_ neu: String, alt: String, vorhanden: Set<String>) -> Namensfehler? {
        let name = neu.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return .leer }
        if name.contains("/") || name.contains(":") { return .schraegstrich }
        if name.hasPrefix(".") { return .punktAmAnfang }
        // Nur groß und klein anders: das ist dasselbe Objekt, umbenennen geht.
        if name.lowercased() != alt.lowercased(), vorhanden.contains(where: { $0.lowercased() == name.lowercased() }) {
            return .vergeben(name)
        }
        return nil
    }

    /// Ob ein Umbenennen die Endung einer Datei ändert (dann fragt Mothership nach, wie der Finder).
    public static func endungGeaendert(alt: String, neu: String, ordner: Bool) -> Bool {
        guard !ordner else { return false }
        return teile(alt, ordner: false).endung?.lowercased() != teile(neu, ordner: false).endung?.lowercased()
    }
}

// S-100: Kopieren und Bewegen wie im Finder.
extension Dateimanager {
    public enum Uebertragungsart: Equatable, Sendable {
        case kopieren, bewegen
    }

    /// Ziehen in einen Ordner: auf demselben Laufwerk bewegen, auf ein anderes kopieren; mit ⌥ immer kopieren.
    public static func artBeimZiehen(gleichesLaufwerk: Bool, wahltaste: Bool) -> Uebertragungsart {
        wahltaste || !gleichesLaufwerk ? .kopieren : .bewegen
    }

    /// Ob `ziel` der Ordner `quelle` selbst ist oder darin liegt (ein Ordner kann nicht in sich selbst).
    /// Verknüpfungen zählen dabei wie ihr Ziel (der Ordner kann über einen anderen Pfad geöffnet sein).
    public static func inSichSelbst(_ quelle: URL, ziel: URL) -> Bool {
        let q = echterPfad(quelle), z = echterPfad(ziel)
        return z == q || z.hasPrefix(q == "/" ? q : q + "/")
    }

    /// Der Pfad mit aufgelösten Verknüpfungen (macOS schreibt /private/tmp dabei als /tmp), klein geschrieben, ohne „/“ am Ende:
    /// so vergleicht Mothership Orte (macOS-Laufwerke unterscheiden groß und klein nicht).
    public static func echterPfad(_ url: URL) -> String {
        let pfad = url.standardizedFileURL.resolvingSymlinksInPath().path(percentEncoded: false).lowercased()
        return pfad.count > 1 && pfad.hasSuffix("/") ? String(pfad.dropLast()) : pfad
    }

    /// Ersetzen darf nie wegwerfen, was gerade kopiert oder bewegt wird (oder einen Ordner, der es enthält):
    /// das Ersetzte, bei dem das so wäre, sonst nil.
    public static func ersetztEigeneQuelle(_ plan: [Uebertragung]) -> URL? {
        plan.compactMap(\.ersetzt).first { alt in plan.contains { inSichSelbst(alt, ziel: $0.quelle) } }
    }

    /// Die Antwort auf „Ein Objekt mit diesem Namen gibt es schon“.
    public enum Kollisionsantwort: Equatable, Sendable {
        case ersetzen, beideBehalten, stoppen
    }

    /// Ein Objekt, das kopiert oder bewegt wird: woher, wohin, und was dort ersetzt wird (das geht in den Papierkorb).
    public struct Uebertragung: Equatable, Sendable {
        public let quelle: URL
        public let ziel: URL
        public let ersetzt: URL?
    }

    /// Die Namen, die es im Zielordner schon gibt (dann fragt Mothership: Ersetzen, Beide behalten, Stoppen). Kopieren in
    /// den eigenen Ordner macht „Name Kopie“ und fragt nicht; Bewegen in den eigenen Ordner tut nichts.
    public static func kollisionen(_ quellen: [URL], nach ordner: URL, art: Uebertragungsart, vorhanden: Set<String>) -> [String] {
        let belegt = Set(vorhanden.map { $0.lowercased() })
        return quellen.filter { !imSelbenOrdner($0, ordner) && belegt.contains($0.lastPathComponent.lowercased()) }.map(\.lastPathComponent)
    }

    /// Was mit jedem Objekt geschieht; nil bei „Stoppen“ (oder ohne Antwort, wenn es eine Kollision gibt).
    public static func plan(_ quellen: [URL], nach ordner: URL, art: Uebertragungsart, vorhanden: Set<String>,
                            antwort: Kollisionsantwort? = nil, istOrdner: (URL) -> Bool = { $0.hasDirectoryPath }) -> [Uebertragung]? {
        let kollidiert = !kollisionen(quellen, nach: ordner, art: art, vorhanden: vorhanden).isEmpty
        if kollidiert, antwort == nil || antwort == .stoppen { return nil }
        var namen = vorhanden
        var plan: [Uebertragung] = []
        for quelle in quellen {
            let name = quelle.lastPathComponent
            let ordnerArt = istOrdner(quelle)
            if imSelbenOrdner(quelle, ordner) {
                guard art == .kopieren else { continue }
                let kopie = kopieName(name, ordner: ordnerArt, vorhanden: namen)
                namen.insert(kopie)
                plan.append(Uebertragung(quelle: quelle, ziel: ordner.appending(path: kopie), ersetzt: nil))
                continue
            }
            let schonDa = vorhanden.first { $0.lowercased() == name.lowercased() }
            // Zwei Objekte gleichen Namens aus verschiedenen Ordnern: das zweite bekommt eine Nummer.
            let imPlan = plan.contains { $0.ziel.lastPathComponent.lowercased() == name.lowercased() }
            if let schonDa, antwort == .ersetzen, !imPlan {
                plan.append(Uebertragung(quelle: quelle, ziel: ordner.appending(path: name), ersetzt: ordner.appending(path: schonDa)))
            } else if schonDa != nil || imPlan {
                let frei = freierName(name, ordner: ordnerArt, vorhanden: namen)
                namen.insert(frei)
                plan.append(Uebertragung(quelle: quelle, ziel: ordner.appending(path: frei), ersetzt: nil))
            } else {
                namen.insert(name)
                plan.append(Uebertragung(quelle: quelle, ziel: ordner.appending(path: name), ersetzt: nil))
            }
        }
        return plan
    }

    static func imSelbenOrdner(_ quelle: URL, _ ordner: URL) -> Bool {
        echterPfad(quelle.deletingLastPathComponent()) == echterPfad(ordner)
    }
}
