import CoreGraphics
import Foundation

/// Ein Kästchen in einem Diagramm.
public struct Kasten: Equatable, Identifiable, Sendable {
    public var id: String
    public var text: String

    public init(id: String, text: String) {
        self.id = id
        self.text = text
    }
}

/// Ein Pfeil von einem Kästchen zu einem anderen.
public struct Pfeil: Equatable, Hashable, Sendable {
    public var von: String
    public var nach: String

    public init(von: String, nach: String) {
        self.von = von
        self.nach = nach
    }
}

/// Ein Diagramm aus Kästchen und Pfeilen, wie die Person es von Hand zeichnet.
public struct Diagramm: Equatable, Sendable {
    public var kaesten: [Kasten]
    public var pfeile: [Pfeil]

    public init(kaesten: [Kasten] = [], pfeile: [Pfeil] = []) {
        self.kaesten = kaesten
        self.pfeile = pfeile
    }

    /// Ein neues Diagramm mit einem ersten Kästchen.
    public static func neu() -> Diagramm { Diagramm(kaesten: [Kasten(id: "k1", text: bereinigt(""))]) }

    /// Legt ein Kästchen an, unter `nach` mit einem Pfeil verbunden, wenn angegeben; gibt seine Kennung zurück.
    @discardableResult
    public mutating func kastenHinzufuegen(text: String = "", unter vorgaenger: String? = nil) -> String {
        var nummer = kaesten.count + 1
        while kaesten.contains(where: { $0.id == "k\(nummer)" }) { nummer += 1 }
        let id = "k\(nummer)"
        kaesten.append(Kasten(id: id, text: Self.bereinigt(text)))
        if let vorgaenger { verbinden(vorgaenger, id) }
        return id
    }

    /// Ein Pfeil; nie auf sich selbst, nie doppelt.
    public mutating func verbinden(_ von: String, _ nach: String) {
        let neu = Pfeil(von: von, nach: nach)
        guard von != nach, !pfeile.contains(neu), kaesten.contains(where: { $0.id == von }),
              kaesten.contains(where: { $0.id == nach }) else { return }
        pfeile.append(neu)
    }

    /// Entfernt ein Kästchen mit seinen Pfeilen; das letzte bleibt.
    public mutating func entfernen(_ id: String) {
        guard kaesten.count > 1 else { return }
        kaesten.removeAll { $0.id == id }
        pfeile.removeAll { $0.von == id || $0.nach == id }
    }

    /// Text für ein Kästchen: eine Zeile, ohne Ränder; leer heißt „Kästchen“.
    public static func bereinigt(_ text: String) -> String {
        let eineZeile = text.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return eineZeile.isEmpty ? String(localized: "Kästchen") : eineZeile
    }

    /// Gibt einem Kästchen neuen Text.
    public mutating func umbenennen(_ id: String, _ text: String) {
        if let i = kaesten.firstIndex(where: { $0.id == id }) { kaesten[i].text = Self.bereinigt(text) }
    }

    /// Kästchen, zu denen von `id` aus noch ein Pfeil gehen kann.
    public func moeglicheZiele(von id: String) -> [Kasten] {
        kaesten.filter { $0.id != id && !pfeile.contains(Pfeil(von: id, nach: $0.id)) }
    }

    /// „Plan, führt zu Umsetzung und Test“, für VoiceOver im Blatt.
    public func beschreibung(von id: String) -> String {
        let ziele = pfeile.filter { $0.von == id }.map { text($0.nach) }
        guard !ziele.isEmpty else { return text(id) }
        let liste = ziele.formatted(.list(type: .and).locale(Textsprache.locale))
        return String(localized: "\(text(id)), führt zu \(liste)")
    }

    private func text(_ id: String) -> String { kaesten.first { $0.id == id }?.text ?? String(localized: "Kästchen") }

    /// „Idee führt zu Plan, Plan führt zu Umsetzung“, für VoiceOver.
    public var beschreibung: String {
        let saetze = pfeile.map { String(localized: "\(text($0.von)) führt zu \(text($0.nach))") }
        return saetze.isEmpty ? kaesten.map(\.text).joined(separator: ", ") : saetze.joined(separator: ", ")
    }
}

public enum DiagrammFehler: Error, Equatable {
    case keinDiagramm
}

/// Mermaid als Speicherform: `flowchart TD`, je Kästchen `k1["Text"]`, je Pfeil `k1 --> k2`. Die Person sieht den Text nie.
public enum Mermaid {
    public static func text(_ diagramm: Diagramm) -> String {
        var zeilen = ["flowchart TD"]
        zeilen += diagramm.kaesten.map { "    \($0.id)[\"\(maskieren(Diagramm.bereinigt($0.text)))\"]" }
        zeilen += diagramm.pfeile.map { "    \($0.von) --> \($0.nach)" }
        return zeilen.joined(separator: "\n")
    }

    /// Liest Motherships Form und einfache Mermaid-Diagramme von anderswo (`graph TD`, `a-->b`).
    public static func lesen(_ text: String) throws -> Diagramm {
        let zeilen = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let kopf = zeilen.first(where: { !$0.isEmpty && !$0.hasPrefix("%%") }),
              kopf.hasPrefix("flowchart") || kopf.hasPrefix("graph") else { throw DiagrammFehler.keinDiagramm }
        var diagramm = Diagramm()
        func kasten(_ id: String, _ text: String? = nil) {
            if let i = diagramm.kaesten.firstIndex(where: { $0.id == id }) {
                if let text { diagramm.kaesten[i].text = text }
            } else {
                diagramm.kaesten.append(Kasten(id: id, text: text ?? id))
            }
        }
        for zeile in zeilen.dropFirst() where !zeile.isEmpty && !zeile.hasPrefix("%%") {
            // Wie `pruefen`, aber nachsichtig: Darstellungsangaben und unbekannte Zeilen fallen weg (S-067: Diagramme aus
            // dem Wiki). Eine Zeile ist ein Kästchen oder eine Kette `a["…"] --> b & c`, auch mit Text am Pfeil.
            let ohne = zeile.hasSuffix(";") ? String(zeile.dropLast()).trimmingCharacters(in: .whitespaces) : zeile
            if darstellung.contains(where: { ohne == $0 || ohne.hasPrefix($0 + " ") }) { continue }
            guard let gruppen = abschnitte(ohne), !gruppen.isEmpty else { continue }
            for gruppe in gruppen { for k in gruppe { kasten(k.id, k.text) } }
            for (von, nach) in zip(gruppen, gruppen.dropFirst()) {
                for a in von { for b in nach { diagramm.verbinden(a.id, b.id) } }
            }
        }
        return diagramm
    }

    /// Mermaid-Zeichencodes: „#“ als `#35;`, Anführungszeichen als `#quot;`.
    static func maskieren(_ text: String) -> String {
        text.replacingOccurrences(of: "#", with: "#35;").replacingOccurrences(of: "\"", with: "#quot;")
    }

    static func demaskieren(_ text: String) -> String {
        text.replacingOccurrences(of: "#quot;", with: "\"").replacingOccurrences(of: "#35;", with: "#")
    }

    static func istKennung(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }
}

/// Ordnet ein Diagramm von oben nach unten in Ebenen: jedes Kästchen eine Ebene unter dem tiefsten, das zu ihm zeigt.
public enum Diagrammlayout {
    public static let kasten = CGSize(width: 160, height: 44)
    public static let abstand = CGSize(width: 32, height: 48)

    /// Die Ebene jedes Kästchens: 0 ohne Vorgänger, sonst eins unter dem tiefsten Vorgänger. Pfeile, die einen Kreis
    /// schließen, zählen nicht (sonst gäbe es kein Ende).
    static func ebenen(_ diagramm: Diagramm) -> [String: Int] {
        var ebene: [String: Int] = [:]
        var aufDemWeg: Set<String> = []
        func tiefe(_ id: String) -> Int {
            if let e = ebene[id] { return e }
            if aufDemWeg.contains(id) { return -1 }
            aufDemWeg.insert(id)
            let vorgaenger = diagramm.pfeile.filter { $0.nach == id && $0.von != id }.map(\.von)
            let e = vorgaenger.map(tiefe).filter { !($0 < 0) }.map { $0 + 1 }.max() ?? 0
            aufDemWeg.remove(id)
            ebene[id] = e
            return e
        }
        for kasten in diagramm.kaesten { _ = tiefe(kasten.id) }
        return ebene
    }

    /// Lage aller Kästchen und Größe des Ganzen, in einem Durchgang.
    public struct Anordnung: Equatable, Sendable {
        /// Die Mitte jedes Kästchens; die linke obere Ecke des Ganzen liegt bei (0, 0).
        public var lage: [String: CGPoint]
        public var groesse: CGSize
    }

    /// In einer Ebene nebeneinander, in der Reihenfolge des Anlegens, mittig unter der breitesten Ebene.
    public static func anordnung(_ diagramm: Diagramm) -> Anordnung {
        let ebene = ebenen(diagramm)
        let reihen = Dictionary(grouping: diagramm.kaesten.map(\.id)) { ebene[$0] ?? 0 }
        let breiteste = reihen.values.map(\.count).max() ?? 0
        let spalte = kasten.width + abstand.width
        let zeile = kasten.height + abstand.height
        var lage: [String: CGPoint] = [:]
        for (e, ids) in reihen {
            let einzug = CGFloat(breiteste - ids.count) * spalte / 2
            for (i, id) in ids.enumerated() {
                lage[id] = CGPoint(x: einzug + CGFloat(i) * spalte + kasten.width / 2, y: CGFloat(e) * zeile + kasten.height / 2)
            }
        }
        let tiefe = CGFloat(reihen.count), breite = CGFloat(breiteste)
        let groesse = breiteste == 0 ? .zero : CGSize(width: breite * kasten.width + (breite - 1) * abstand.width,
                                                     height: tiefe * kasten.height + (tiefe - 1) * abstand.height)
        return Anordnung(lage: lage, groesse: groesse)
    }

    public static func anordnen(_ diagramm: Diagramm) -> [String: CGPoint] { anordnung(diagramm).lage }

    public static func groesse(_ diagramm: Diagramm) -> CGSize { anordnung(diagramm).groesse }

    /// Das Kästchen unter einem Punkt (Ziel beim Ziehen eines Pfeils).
    public static func kasten(bei punkt: CGPoint, in lage: [String: CGPoint]) -> String? {
        lage.first { abs($0.value.x - punkt.x) < kasten.width / 2 && abs($0.value.y - punkt.y) < kasten.height / 2 }?.key
    }

    /// Der Weg eines Pfeils: von Unterkante zu Oberkante (seitlich in derselben Ebene). Überspringt er eine Ebene,
    /// biegt er seitlich aus, damit er nicht durch ein Kästchen dazwischen läuft.
    public struct Pfeilweg: Equatable, Sendable {
        public var start: CGPoint
        public var ende: CGPoint
        /// Nil: gerade Linie; sonst der Punkt, zu dem die Kurve ausbiegt.
        public var biegung: CGPoint?
    }

    public static func weg(von a: CGPoint, nach b: CGPoint) -> Pfeilweg {
        let h = kasten.height / 2, w = kasten.width / 2
        if a.y == b.y {
            let rechts = a.x < b.x
            return Pfeilweg(start: CGPoint(x: a.x + (rechts ? w : -w), y: a.y), ende: CGPoint(x: b.x + (rechts ? -w : w), y: b.y))
        }
        let runter = a.y < b.y
        let start = CGPoint(x: a.x, y: a.y + (runter ? h : -h))
        let ende = CGPoint(x: b.x, y: b.y + (runter ? -h : h))
        let ebenen = abs(b.y - a.y) / (kasten.height + abstand.height)
        guard ebenen > 1.5 else { return Pfeilweg(start: start, ende: ende) }
        // Rechts an den Kästchen dazwischen vorbei.
        let mitte = CGPoint(x: Swift.max(a.x, b.x) + kasten.width * 0.75, y: (start.y + ende.y) / 2)
        return Pfeilweg(start: start, ende: ende, biegung: mitte)
    }
}
