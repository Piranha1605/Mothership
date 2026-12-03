import Foundation

/// S-078, Feintuning 2 (wie in neXt): das Wiki als Graph. Punkte sind Seiten (Markdown), auf Wunsch auch Anhänge und Links
/// ohne Ziel; Linien sind Links zwischen zwei Punkten (ungerichtet, einmal) und Brücken: Pfade in Backticks, die auf eine
/// Datei oder einen Ordner im Graphen zeigen. Der Ordner `files/` gehört nie dazu (das Wiki liest ihn nicht).
public struct Wikigraph: Equatable, Sendable {
    /// Wofür ein Punkt steht, für die Farbe (wie in neXt nach `type:` der Kopfzeile, der Eingang nach Ordner).
    public enum Bereich: String, CaseIterable, Sendable {
        case eingang, quellen, entitaeten, konzepte, analysen, andere
    }

    public struct Knoten: Equatable, Identifiable, Sendable {
        /// Pfad im Wiki-Ordner; bei Links ohne Ziel `tot:<ziel>`.
        public let pfad: String
        public let titel: String
        /// Ordner unter `wiki/` (das Thema); leer für Seiten ohne Thema.
        public let thema: String
        public let bereich: Bereich
        /// Eine Markdown-Seite (öffnet mit einem Klick); sonst Anhang oder Link ohne Ziel.
        public let istSeite: Bool
        public let istTot: Bool
        /// Zahl der Verbindungen, für die Größe.
        public let grad: Int
        public var id: String { pfad }

        public init(pfad: String, titel: String, thema: String, bereich: Bereich = .andere, istSeite: Bool = true,
                    istTot: Bool = false, grad: Int) {
            self.pfad = pfad; self.titel = titel; self.thema = thema; self.bereich = bereich
            self.istSeite = istSeite; self.istTot = istTot; self.grad = grad
        }
    }

    public struct Kante: Equatable, Hashable, Sendable {
        public let von: String
        public let nach: String
        /// Brücke über einen Pfad in Backticks, kein Link: gestrichelt.
        public let verweis: Bool
        public init(von: String, nach: String, verweis: Bool = false) { self.von = von; self.nach = nach; self.verweis = verweis }
    }

    /// Was der Graph zeigt (die Schalter der rechten Spalte).
    public struct Optionen: Equatable, Sendable {
        /// Nur `wiki/`, den Eingang `raw/`, `index.md` und `log.md`; sonst jedes Markdown im Ordner.
        public var nurWiki = true
        /// Dateien, auf die Seiten verlinken (Bilder, PDF …).
        public var anhaenge = false
        /// Seiten ohne Links.
        public var waisen = true
        /// Links, deren Ziel es nicht gibt.
        public var toteLinks = false
        public var bruecken = true
        /// Ordner, die nicht gezeigt werden (in der rechten Spalte ausgeblendet).
        public var ohne: [String] = []

        public init(nurWiki: Bool = true, anhaenge: Bool = false, waisen: Bool = true, toteLinks: Bool = false,
                    bruecken: Bool = true, ohne: [String] = []) {
            self.nurWiki = nurWiki; self.anhaenge = anhaenge; self.waisen = waisen; self.toteLinks = toteLinks
            self.bruecken = bruecken; self.ohne = ohne
        }

        func erlaubt(_ pfad: String) -> Bool {
            if ohne.contains(where: { pfad == $0 || pfad.hasPrefix($0 + "/") }) { return false }
            guard nurWiki else { return true }
            let klein = pfad.lowercased()
            return klein.hasPrefix("wiki/") || klein.hasPrefix("raw/") || klein == "index.md" || klein == "log.md"
        }
    }

    public let knoten: [Knoten]
    public let kanten: [Kante]

    public init(knoten: [Knoten], kanten: [Kante]) {
        self.knoten = knoten
        self.kanten = kanten
    }

    public static let leer = Wikigraph(knoten: [], kanten: [])

    public static func bauen(_ wiki: Wiki, _ o: Optionen = Optionen()) -> Wikigraph {
        let liste = Wikiliste.gruppen(wiki).flatMap(\.eintraege)
        let titelListe = Dictionary(liste.map { ($0.pfad, $0.titel) }, uniquingKeysWith: { a, _ in a })
        var reihe: [String] = []
        var info: [String: (titel: String, bereich: Bereich, seite: Bool, tot: Bool)] = [:]
        func hinzu(_ pfad: String, _ titel: String, _ bereich: Bereich, seite: Bool, tot: Bool = false) {
            guard info[pfad] == nil else { return }
            reihe.append(pfad)
            info[pfad] = (titel, bereich, seite, tot)
        }
        let seiten = wiki.texte.keys.filter { $0.hasSuffix(".md") && !Syncthing.istKonfliktfassung($0) && o.erlaubt($0) }.sorted()
        let istSeite = Set(seiten)
        for pfad in seiten {
            let kopf = Kopfzeile.lesen(wiki.texte[pfad] ?? "")
            let titel = titelListe[pfad] ?? kopf?.titel ?? String((pfad as NSString).lastPathComponent.dropLast(3))
            hinzu(pfad, titel, bereich(pfad, kopf?.art), seite: true)
        }
        var kanten = Set<Kante>()
        func verbinden(_ a: String, _ b: String, verweis: Bool = false) {
            guard a != b else { return }
            let paar = [a, b].sorted()
            if verweis && kanten.contains(Kante(von: paar[0], nach: paar[1])) { return }
            kanten.insert(Kante(von: paar[0], nach: paar[1], verweis: verweis))
        }
        for quelle in seiten {
            for link in Verlinkung.finden(wiki.texte[quelle] ?? "") {
                if let ziel = Verlinkung.aufloesen(link.ziel, von: quelle, dateien: wiki.dateien) {
                    if istSeite.contains(ziel) { verbinden(quelle, ziel); continue }
                    // Eine Seite außerhalb des Gezeigten: weglassen (kein Anhang, kein toter Link).
                    if ziel.hasSuffix(".md") || !o.anhaenge || !o.erlaubt(ziel) || ziel.lowercased().hasPrefix("files/") { continue }
                    hinzu(ziel, (ziel as NSString).lastPathComponent, .andere, seite: false)
                    verbinden(quelle, ziel)
                } else if o.toteLinks && !link.eingebettet {
                    let pfad = "tot:" + link.ziel.lowercased()
                    hinzu(pfad, link.ziel, .andere, seite: false, tot: true)
                    verbinden(quelle, pfad)
                }
            }
        }
        // Grad aus den Links: er bestimmt, welcher Punkt einen Ordner bei einer Brücke vertritt.
        var grad: [String: Int] = [:]
        for k in kanten { grad[k.von, default: 0] += 1; grad[k.nach, default: 0] += 1 }
        if o.bruecken {
            let klein = Dictionary(reihe.filter { !(info[$0]?.tot ?? false) }.map { ($0.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
            for quelle in seiten {
                for ziel in pfadVerweise(wiki.texte[quelle] ?? "") {
                    let kandidaten = klein[ziel].map { [$0] } ?? klein.filter { $0.key.hasPrefix(ziel + "/") }.map(\.value)
                    guard let bester = kandidaten.max(by: { (grad[$0] ?? 0, $1) < (grad[$1] ?? 0, $0) }) else { continue }
                    verbinden(quelle, bester, verweis: true)
                }
            }
        }
        var endgrad: [String: Int] = [:]
        for k in kanten { endgrad[k.von, default: 0] += 1; endgrad[k.nach, default: 0] += 1 }
        var knoten = reihe.map { pfad -> Knoten in
            let i = info[pfad]!
            let teile = pfad.split(separator: "/")
            let thema = teile.first == "wiki" && teile.count >= 3 ? String(teile[1]) : ""
            return Knoten(pfad: pfad, titel: i.titel, thema: thema, bereich: i.bereich, istSeite: i.seite, istTot: i.tot,
                          grad: endgrad[pfad] ?? 0)
        }
        if !o.waisen { knoten = knoten.filter { $0.grad > 0 } }
        return Wikigraph(knoten: knoten, kanten: kanten.sorted { ($0.von, $0.nach) < ($1.von, $1.nach) })
    }

    /// Der Bereich einer Seite: der Eingang nach Ordner, sonst nach `type:`.
    static func bereich(_ pfad: String, _ art: WikiArt?) -> Bereich {
        if Wikieingang.istRoh(pfad) { return .eingang }
        switch art {
        case .source: return .quellen
        case .entity: return .entitaeten
        case .concept: return .konzepte
        case .analysis: return .analysen
        case nil: return .andere
        }
    }

    /// Pfade in einfachen Backticks auf einer Zeile (`raw/x.md`, `wiki/thema`), klein und ohne `./`, `/` am Anfang
    /// und am Ende. Nur, was nach einem Pfad aussieht (mit `/` oder einer Endung, ohne Leerzeichen am Rand).
    static func pfadVerweise(_ text: String) -> Set<String> {
        var pfade = Set<String>()
        text.enumerateLines { zeile, _ in
            guard zeile.contains("`") else { return }
            let teile = zeile.split(separator: "`", omittingEmptySubsequences: false)
            for i in stride(from: 1, to: teile.count - 1, by: 2) {
                var p = Wikieingang.normal(String(teile[i]))
                while p.hasSuffix("/") { p.removeLast() }
                guard !p.isEmpty, p.contains("/") || !(p as NSString).pathExtension.isEmpty, !p.hasPrefix("files/") else { continue }
                pfade.insert(p)
            }
        }
        return pfade
    }

    /// Die Seite und ihre direkten Nachbarn (Tiefe 1), mit den Kanten zwischen ihnen.
    public func umgebung(von pfad: String) -> Wikigraph {
        var drin: Set<String> = [pfad]
        for kante in kanten where kante.von == pfad || kante.nach == pfad { drin.insert(kante.von); drin.insert(kante.nach) }
        return Wikigraph(knoten: knoten.filter { drin.contains($0.pfad) },
                         kanten: kanten.filter { drin.contains($0.von) && drin.contains($0.nach) })
    }

    /// Eine Insel: Punkte, die über Links nicht mit dem größten Teil des Graphen verbunden sind.
    public struct Insel: Equatable, Identifiable, Sendable {
        /// Ordner, in dem mehr als die Hälfte ihrer Punkte liegt, so tief wie möglich; an der Wurzel leer.
        public let ordner: String
        public let pfade: [String]
        /// Über eine Brücke mit dem größten Teil verbunden.
        public let ueberbrueckt: Bool
        public var id: String { ordner }
    }

    /// Inseln nach Ordnern (ohne Links ohne Ziel); Teile im selben Ordner zusammen, die größte zuerst.
    public func inseln() -> [Insel] {
        let index = Dictionary(uniqueKeysWithValues: knoten.enumerated().map { ($1.pfad, $0) })
        var nachbarn = Array(repeating: [Int](), count: knoten.count), bruecke = nachbarn
        for k in kanten {
            guard let a = index[k.von], let b = index[k.nach] else { continue }
            if k.verweis { bruecke[a].append(b); bruecke[b].append(a) } else { nachbarn[a].append(b); nachbarn[b].append(a) }
        }
        var teil = Array(repeating: -1, count: knoten.count), teile: [[Int]] = []
        for i in knoten.indices where teil[i] < 0 && !knoten[i].istTot {
            var stapel = [i], gruppe: [Int] = []
            teil[i] = teile.count
            while let x = stapel.popLast() {
                gruppe.append(x)
                for y in nachbarn[x] where teil[y] < 0 && !knoten[y].istTot { teil[y] = teile.count; stapel.append(y) }
            }
            teile.append(gruppe)
        }
        guard let haupt = teile.indices.max(by: { (teile[$0].count, $1) < (teile[$1].count, $0) }) else { return [] }
        var nachOrdner: [String: (pfade: [String], ueber: Bool)] = [:]
        for (n, gruppe) in teile.enumerated() where n != haupt {
            let pfade = gruppe.map { knoten[$0].pfad }
            let ordner = Self.ordner(von: pfade)
            let ueber = gruppe.contains { x in bruecke[x].contains { teil[$0] == haupt } }
            nachOrdner[ordner, default: ([], false)].pfade += pfade
            nachOrdner[ordner]!.ueber = nachOrdner[ordner]!.ueber || ueber
        }
        return nachOrdner.map { Insel(ordner: $0.key, pfade: $0.value.pfade.sorted(), ueberbrueckt: $0.value.ueber) }
            .sorted { ($0.pfade.count, $1.ordner) > ($1.pfade.count, $0.ordner) }
    }

    /// Tiefster Ordner, in dem mehr als die Hälfte der Pfade liegt; an der Wurzel "".
    static func ordner(von pfade: [String]) -> String {
        var zaehler: [String: Int] = [:]
        for p in pfade {
            var teile = p.split(separator: "/").dropLast()
            while !teile.isEmpty { zaehler[teile.joined(separator: "/"), default: 0] += 1; teile = teile.dropLast() }
        }
        let haelfte = Double(pfade.count) / 2
        return zaehler.filter { Double($0.value) > haelfte }.keys
            .max { ($0.split(separator: "/").count, $1) < ($1.split(separator: "/").count, $0) } ?? ""
    }
}

/// S-078: eine ruhige Kraft-Anordnung: Knoten stoßen sich ab, Kanten ziehen, alles zieht leicht zur Mitte.
/// Ohne Zufall (Startpunkte auf einer Spirale), damit dieselbe Eingabe dieselbe Anordnung gibt. `schritt()` gibt die
/// größte Bewegung zurück; unter einem halben Punkt steht die Anordnung still, und es wird nicht weiter gerechnet.
public struct Kraftlayout: Sendable {
    public struct Punkt: Equatable, Sendable {
        public var x: Double
        public var y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    public private(set) var positionen: [String: Punkt] = [:]
    private let pfade: [String]
    private let kanten: [(Int, Int)]
    private var lage: [Punkt]
    private var temperatur: Double
    private let abstand: Double

    public init(graph: Wikigraph, groesse: Double) {
        pfade = graph.knoten.map(\.pfad)
        let index = Dictionary(uniqueKeysWithValues: pfade.enumerated().map { ($1, $0) })
        kanten = graph.kanten.compactMap { k in index[k.von].flatMap { a in index[k.nach].map { (a, $0) } } }
        let n = max(pfade.count, 1)
        let abstand = groesse / (Double(n).squareRoot() + 1)
        self.abstand = abstand
        // Goldener Winkel: gleichmäßig verteilt, ohne Zufall.
        lage = (0..<pfade.count).map { i in
            let r = abstand * Double(i).squareRoot() * 0.8
            let w = Double(i) * 2.399963
            return Punkt(x: r * cos(w), y: r * sin(w))
        }
        temperatur = groesse / 10
        uebernehmen()
    }

    @discardableResult
    public mutating func schritt() -> Double {
        let n = lage.count
        guard n > 0, temperatur > 0.01 else { return 0 }
        var kraft = [Punkt](repeating: Punkt(x: 0, y: 0), count: n)
        let k2 = abstand * abstand
        let reichweite2 = k2 * 4
        for i in 0..<n {
            for j in (i + 1)..<n {
                var dx = lage[i].x - lage[j].x, dy = lage[i].y - lage[j].y
                var d2 = dx * dx + dy * dy
                if d2 < 0.01 { dx = 0.1; dy = 0.1 * Double(i - j); d2 = dx * dx + dy * dy }
                // Abstoßung nur in der Nähe (wie distanceMax in d3, das neXt nutzt): sonst treiben lose Seiten weit weg.
                if d2 > reichweite2 { continue }
                let f = k2 / d2
                kraft[i].x += dx * f; kraft[i].y += dy * f
                kraft[j].x -= dx * f; kraft[j].y -= dy * f
            }
        }
        for (a, b) in kanten {
            let dx = lage[a].x - lage[b].x, dy = lage[a].y - lage[b].y
            let d = max((dx * dx + dy * dy).squareRoot(), 0.01)
            let f = d / abstand
            kraft[a].x -= dx * f; kraft[a].y -= dy * f
            kraft[b].x += dx * f; kraft[b].y += dy * f
        }
        var groesste = 0.0
        for i in 0..<n {
            // Sanft zur Mitte, damit lose Seiten nicht davontreiben.
            kraft[i].x -= lage[i].x * 0.05; kraft[i].y -= lage[i].y * 0.05
            let laenge = (kraft[i].x * kraft[i].x + kraft[i].y * kraft[i].y).squareRoot()
            guard laenge > 0 else { continue }
            let weg = min(laenge, temperatur)
            lage[i].x += kraft[i].x / laenge * weg
            lage[i].y += kraft[i].y / laenge * weg
            groesste = max(groesste, weg)
        }
        temperatur *= 0.95
        uebernehmen()
        return groesste
    }

    private mutating func uebernehmen() {
        positionen = Dictionary(uniqueKeysWithValues: zip(pfade, lage))
    }
}
