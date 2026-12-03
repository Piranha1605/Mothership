import SwiftUI
import TagwerkKit

/// Feintuning 2: was der Graph zeigt, wie in neXt. Die Ordner gelten für dieses Wiki.
struct WikiGraphEinstellung: Codable, Equatable {
    var nurWiki = true
    var anhaenge = false
    var waisen = true
    var toteLinks = false
    var namen = true
    var bruecken = true
    /// Ordner, die der Graph nicht zeigt.
    var ausgeblendet: [String] = []
    /// Ordner außerhalb von `wiki/`, deren Dateien wie der Eingang zählen (die KI arbeitet sie als Vorschläge ein).
    var angebunden: [String] = []

    var optionen: Wikigraph.Optionen {
        .init(nurWiki: nurWiki, anhaenge: anhaenge, waisen: waisen, toteLinks: toteLinks, bruecken: bruecken, ohne: ausgeblendet)
    }
}

/// S-078: der Zustand des Graphen: welcher Ausschnitt, wo die Punkte liegen, Zoom und Verschiebung.
/// Die Anordnung rechnet nach dem Öffnen kurz (höchstens drei Sekunden) und steht dann still: danach keine Rechenzeit mehr.
@MainActor @Observable
final class WikiGraphZustand {
    /// Die Mitte zeigt den Graphen statt der Seite.
    var offen = false
    /// „Umgebung dieser Seite“ statt „Ganzes Wiki“.
    var umgebung = false {
        didSet { MenuState.shared.wikiGraphUmgebung = umgebung }
    }
    private(set) var graph = Wikigraph(knoten: [], kanten: [])
    /// Feintuning 2 (wie in neXt): die Schalter der rechten Spalte, dazu ausgeblendete und angebundene Ordner. Gemerkt.
    var einstellung: WikiGraphEinstellung = Preferences.json(.wikiGraph) ?? WikiGraphEinstellung() {
        didSet { if einstellung != oldValue { Preferences.saveJSON(einstellung, for: .wikiGraph) } }
    }
    /// Der Punkt unter dem Zeiger: er und seine Nachbarn bleiben hell, die Linien zu ihm in der Akzentfarbe.
    var ueber: String?
    /// Teile, die über Links nicht am Rest hängen (nur im ganzen Wiki), nach Ordnern.
    private(set) var inseln: [Wikigraph.Insel] = []
    private(set) var positionen: [String: Kraftlayout.Punkt] = [:]
    /// Wie weit die Anordnung reicht. Folgt der Anordnung, nicht dem Ziehen eines Punkts: sonst rutschte beim Ziehen
    /// an den Rand die ganze Ansicht mit (Feintuning 17).
    private(set) var ausdehnung = Ausdehnung(positionen: [:])
    private(set) var rechnet = false
    /// Wie viele Schritte die Anordnung gerechnet hat (für den Selbsttest: steht sie still?).
    private(set) var schritte = 0
    var zoom: CGFloat = 1
    var versatz: CGSize = .zero
    /// Wo die Zeichenfläche im Fenster liegt (oben links als Ursprung); für die Klickprobe.
    @ObservationIgnored var flaeche: CGRect = .zero
    /// Wo der Zeiger über der Zeichenfläche steht (dort zoomt das Mausrad hin). Nicht beobachtet: jede Mausbewegung
    /// zeichnete sonst die Seite neu.
    @ObservationIgnored var zeiger: CGPoint?
    @ObservationIgnored private var aufgabe: Task<Void, Never>?

    /// Neu aufbauen (beim Öffnen, beim Umschalten, wenn sich das Wiki ändert) und die Anordnung laufen lassen.
    /// Mit `ohneBewegung` (Bewegung reduzieren, Bildschirmfotos) gleich fertig angeordnet, ohne Zwischenbilder.
    func neu(wiki: Wiki?, um pfad: String?, ohneBewegung: Bool = false) {
        aufgabe?.cancel()
        rechnet = false
        guard let wiki else { graph = Wikigraph(knoten: [], kanten: []); positionen = [:]; return }
        themen = wiki.themen
        let ganz = Wikigraph.bauen(wiki, einstellung.optionen)
        inseln = umgebung ? inseln : ganz.inseln()
        if let u = ueber, !ganz.knoten.contains(where: { $0.pfad == u }) { ueber = nil }
        let vorher = Set(graph.knoten.map(\.pfad))
        graph = umgebung ? pfad.map { ganz.umgebung(von: $0) } ?? Wikigraph(knoten: [], kanten: []) : ganz
        var anordnung = Kraftlayout(graph: graph, groesse: 600)
        setzen(anordnung.positionen)
        // Dieselben Seiten (nur ein Text hat sich geändert): Zoom und Verschiebung bleiben.
        if Set(graph.knoten.map(\.pfad)) != vorher {
            zoom = 1
            versatz = .zero
        }
        if ohneBewegung {
            var n = 0
            while anordnung.schritt() >= 0.5, n < 400 { n += 1 }
            setzen(anordnung.positionen)
            schritte += n
            return
        }
        rechnet = true
        aufgabe = Task { [weak self] in
            let anfang = Date()
            while !Task.isCancelled {
                var bewegung = 0.0
                for _ in 0..<4 { bewegung = anordnung.schritt() }
                guard let self else { return }
                self.setzen(anordnung.positionen)
                self.schritte += 4
                if bewegung < 0.5 || Date().timeIntervalSince(anfang) > 3 { break }
                try? await Task.sleep(for: .milliseconds(16))
            }
            if !Task.isCancelled { self?.rechnet = false }
        }
    }

    func schliessen() {
        anhalten()
        offen = false
    }

    private func setzen(_ neu: [String: Kraftlayout.Punkt]) {
        positionen = neu
        ausdehnung = Ausdehnung(positionen: neu)
    }

    static let zoomBereich: ClosedRange<CGFloat> = 0.3...6

    func zoomen(_ faktor: CGFloat) { zoom = min(max(zoom * faktor, Self.zoomBereich.lowerBound), Self.zoomBereich.upperBound) }

    /// Feintuning 17: zoomen, ohne dass sich der Ort unter dem Zeiger bewegt (Mausrad, wie in Karten).
    func zoomen(_ faktor: CGFloat, um ort: CGPoint, groesse: CGSize) {
        let vorher = zoom
        zoomen(faktor)
        let wirklich = zoom / vorher
        // Abstand des Orts von der Mitte der Zeichnung (ohne Verschiebung) wächst mit dem Zoom; die Verschiebung gleicht das aus.
        let qx = ort.x - groesse.width / 2 - versatz.width, qy = ort.y - groesse.height / 2 - versatz.height
        versatz = CGSize(width: ort.x - groesse.width / 2 - qx * wirklich, height: ort.y - groesse.height / 2 - qy * wirklich)
    }

    /// Feintuning 17: einen Punkt mit der Maus verschieben. Hält die Anordnung an, damit sie ihn nicht zurückzieht.
    func verschieben(_ pfad: String, nach punkt: Kraftlayout.Punkt) {
        guard positionen[pfad] != nil else { return }
        anhalten()
        positionen[pfad] = punkt
    }

    func ganzZeigen() {
        zoom = 1
        versatz = .zero
    }

    /// Die Anordnung nicht weiterrechnen (die Ansicht ist weg).
    func anhalten() {
        aufgabe?.cancel()
        rechnet = false
    }

    /// Themen, wie das Wiki sie kennt (für die Beschreibung der Punkte).
    @ObservationIgnored var themen: [WikiThema] = []

    /// Feintuning 2: Farbe nach Bereich, wie in neXt; Anhänge grau, Links ohne Ziel rot.
    static func farbe(_ bereich: Wikigraph.Bereich) -> Color {
        switch bereich {
        case .eingang: .teal
        case .quellen: .blue
        case .entitaeten: .orange
        case .konzepte: .green
        case .analysen: .purple
        case .andere: .gray
        }
    }

    static func farbe(_ knoten: Wikigraph.Knoten) -> Color {
        knoten.istTot ? .red : knoten.istSeite ? farbe(knoten.bereich) : .gray
    }

    static func titel(_ bereich: Wikigraph.Bereich) -> String {
        switch bereich {
        case .eingang: String(localized: "Eingang")
        case .quellen: String(localized: "Quellen")
        case .entitaeten: String(localized: "Entitäten")
        case .konzepte: String(localized: "Konzepte")
        case .analysen: String(localized: "Analysen")
        case .andere: String(localized: "Andere Dateien")
        }
    }

    /// Die Nachbarn des Punkts unter dem Zeiger.
    var nachbarnUeber: Set<String> {
        guard let u = ueber else { return [] }
        return Set(graph.kanten.flatMap { k in k.von == u ? [k.nach] : k.nach == u ? [k.von] : [] })
    }

    static func radius(_ knoten: Wikigraph.Knoten) -> CGFloat { 4 + CGFloat(knoten.grad).squareRoot() * 2.5 }
}

/// S-078: das Wiki als Graph: Seiten als Punkte, Links als Linien, Farbe je Thema, Größe nach Verbindungen.
/// Ziehen verschiebt die Ansicht oder einen Punkt, Mausrad, Zusammenziehen (Trackpad) oder die Knöpfe zoomen,
/// ein Klick auf einen Punkt öffnet die Seite, ein Doppelklick auf freie Fläche zeigt den ganzen Graphen.
struct WikiGraphAnsicht: View {
    @Environment(AppModel.self) private var model
    @State private var zoomAmAnfang: CGFloat?
    @State private var versatzAmAnfang: CGSize?
    /// Feintuning 17: beim Ziehen eines Punkts der Punkt und wo er anfing.
    @State private var gezogen: (pfad: String, anfang: Kraftlayout.Punkt)?
    @State private var radWache: Any?
    @Environment(\.accessibilityReduceMotion) private var wenigBewegung

    var body: some View {
        let wiki = model.wiki
        let zustand = wiki.graph
        VStack(spacing: 0) {
            HStack {
                Picker("Ausschnitt", selection: Binding(get: { zustand.umgebung }, set: { zustand.umgebung = $0 })) {
                    Text("Ganzes Wiki").tag(false)
                    Text("Umgebung dieser Seite").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
            }
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.sm)
            Divider()
            if zustand.graph.knoten.isEmpty {
                ContentUnavailableView(zustand.umgebung ? "Wähle links eine Wiki-Seite" : "Das Wiki hat noch keine Seiten",
                                       systemImage: "point.3.connected.trianglepath.dotted")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { rahmen in
                    let abbildung = Abbildung(positionen: zustand.positionen, ausdehnung: zustand.ausdehnung,
                                              groesse: rahmen.size, zoom: zustand.zoom, versatz: zustand.versatz)
                    Canvas { kontext, _ in
                        zeichnen(in: &kontext, abbildung: abbildung)
                    }
                    .contentShape(Rectangle())
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { zustand.flaeche = $0 }
                    // Feintuning 17: Ziehen auf einem Punkt verschiebt den Punkt, auf freier Fläche die ganze Ansicht.
                    .gesture(DragGesture(minimumDistance: 4)
                        .onChanged { zug in
                            if gezogen == nil, versatzAmAnfang == nil,
                               let knoten = abbildung.knoten(bei: zug.startLocation, in: zustand.graph),
                               let p = zustand.positionen[knoten.pfad] {
                                gezogen = (knoten.pfad, p)
                            }
                            if let gezogen {
                                let s = abbildung.skala
                                zustand.verschieben(gezogen.pfad, nach: Kraftlayout.Punkt(
                                    x: gezogen.anfang.x + zug.translation.width / s, y: gezogen.anfang.y + zug.translation.height / s))
                                return
                            }
                            let anfang = versatzAmAnfang ?? zustand.versatz
                            versatzAmAnfang = anfang
                            zustand.versatz = CGSize(width: anfang.width + zug.translation.width, height: anfang.height + zug.translation.height)
                        }
                        .onEnded { _ in versatzAmAnfang = nil; gezogen = nil })
                    .simultaneousGesture(MagnifyGesture()
                        .onChanged { wert in
                            let anfang = zoomAmAnfang ?? zustand.zoom
                            zoomAmAnfang = anfang
                            zustand.zoom = min(max(anfang * wert.magnification, 0.3), 6)
                        }
                        .onEnded { _ in zoomAmAnfang = nil })
                    .onTapGesture { ort in
                        if let knoten = abbildung.knoten(bei: ort, in: zustand.graph) {
                            if knoten.istSeite { oeffnen(knoten) }
                        } else if NSApp.currentEvent?.clickCount == 2 {
                            // Feintuning 17: Doppelklick auf freie Fläche zeigt wieder den ganzen Graphen.
                            withAnimation(wenigBewegung ? nil : .snappy) { zustand.ganzZeigen() }
                        }
                    }
                    // Feintuning 2: Darüberfahren hebt den Punkt und seine Nachbarn hervor.
                    .onContinuousHover { phase in
                        if case .active(let ort) = phase {
                            zustand.zeiger = ort
                            let neu = abbildung.knoten(bei: ort, in: zustand.graph)?.pfad
                            if neu != zustand.ueber { zustand.ueber = neu }
                        } else {
                            zustand.zeiger = nil
                            if zustand.ueber != nil { zustand.ueber = nil }
                        }
                    }
                    .pointerStyle(zustand.ueber != nil ? .link : gezogen != nil || versatzAmAnfang != nil ? .grabActive : .grabIdle)
                    .onAppear { radBeobachten() }
                    .onDisappear { radBeenden() }
                    .help(zustand.ueber.flatMap { u in zustand.graph.knoten.first { $0.pfad == u }?.titel } ?? "")
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Graph des Wikis")
                    .accessibilityChildren {
                        ForEach(zustand.graph.knoten) { knoten in
                            Button(knoten.titel) { oeffnen(knoten) }
                                .accessibilityValue(Self.beschreibung(knoten, themen: wiki.wiki?.themen ?? []))
                        }
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    HStack(spacing: Space.xs) {
                        Button("Verkleinern", systemImage: "minus.magnifyingglass") { zustand.zoomen(1 / 1.4) }
                            .help("Verkleinern (⌘−)")
                        Button("Vergrößern", systemImage: "plus.magnifyingglass") { zustand.zoomen(1.4) }
                            .help("Vergrößern (⌘+)")
                        Button("Ganzen Graphen zeigen", systemImage: "arrow.up.left.and.down.right.magnifyingglass") {
                            zustand.ganzZeigen()
                        }
                        .help("Ganzen Graphen zeigen (⌘0)")
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .padding(Space.sm)
                    .glassEffect()
                    .padding(Space.md)
                }
            }
            Divider()
            WikiGraphFusszeile()
        }
        .task(id: GraphSchluessel(texte: wiki.wiki?.texte.hashValue ?? 0, umgebung: zustand.umgebung,
                                  mitte: zustand.umgebung ? wiki.gewaehlt : nil, optionen: zustand.einstellung.optionen)) {
            zustand.neu(wiki: wiki.wiki, um: wiki.gewaehlt, ohneBewegung: wenigBewegung)
        }
        .onDisappear { zustand.anhalten() }
    }

    static func beschreibung(_ knoten: Wikigraph.Knoten, themen: [WikiThema]) -> String {
        let thema = knoten.istTot ? String(localized: "Link ohne Ziel")
            : knoten.istSeite ? (themen.first { $0.ordner == knoten.thema }?.titel ?? WikiGraphZustand.titel(knoten.bereich))
            : String(localized: "Anhang")
        let verbindungen = knoten.grad == 1 ? String(localized: "1 Verbindung") : String(localized: "\(knoten.grad) Verbindungen")
        return thema.isEmpty ? verbindungen : "\(thema), \(verbindungen)"
    }

    /// Feintuning 17: das Mausrad (und zwei Finger auf dem Trackpad) zoomt zum Zeiger, solange er über dem Graphen steht.
    /// SwiftUI hat dafür keinen eigenen Weg; die Wache sieht nur Ereignisse dieses Programms und gibt andere weiter.
    private func radBeobachten() {
        radBeenden()
        let zustand = model.wiki.graph
        radWache = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { ereignis in
            guard let ort = zustand.zeiger, ereignis.window == NSApp.keyWindow || ereignis.window?.isMainWindow == true else { return ereignis }
            let delta = ereignis.hasPreciseScrollingDeltas ? ereignis.scrollingDeltaY : ereignis.scrollingDeltaY * 8
            guard delta != 0 else { return nil }
            zustand.zoomen(exp(delta / 200), um: ort, groesse: zustand.flaeche.size)
            return nil
        }
    }

    private func radBeenden() {
        if let radWache { NSEvent.removeMonitor(radWache) }
        radWache = nil
    }

    private func oeffnen(_ knoten: Wikigraph.Knoten) {
        model.wiki.graphOeffnen(knoten.pfad)
    }

    /// Feintuning 2, wie in neXt: Linien zuerst (Brücken gestrichelt), darüber die Punkte; beim Darüberfahren bleiben
    /// der Punkt und seine Nachbarn hell. Namen ohne Überlappung: zuerst der Punkt unter dem Zeiger, seine Nachbarn,
    /// dann nach Zahl der Verbindungen; passt ein Name unter dem Punkt nicht, dann darüber, sonst fällt er weg.
    private func zeichnen(in kontext: inout GraphicsContext, abbildung: Abbildung) {
        let wiki = model.wiki
        let zustand = wiki.graph
        let ueber = zustand.ueber
        let nachbarn = zustand.nachbarnUeber
        for kante in zustand.graph.kanten {
            guard let a = abbildung.punkt(kante.von), let b = abbildung.punkt(kante.nach) else { continue }
            var linie = Path()
            linie.move(to: a)
            linie.addLine(to: b)
            let hervor = ueber != nil && (kante.von == ueber || kante.nach == ueber)
            if kante.verweis {
                kontext.stroke(linie, with: .color(hervor ? .accentColor : Color.accentColor.opacity(ueber == nil ? 0.45 : 0.15)),
                               style: StrokeStyle(lineWidth: hervor ? 1.6 : 1, dash: [5, 4]))
            } else {
                kontext.stroke(linie, with: hervor ? .color(.accentColor) : .style(.secondary.opacity(ueber == nil ? 0.5 : 0.15)),
                               lineWidth: hervor ? 1.6 : 1)
            }
        }
        let gewaehlt = wiki.gewaehlt
        var kandidaten: [Wikigraph.Knoten] = []
        for knoten in zustand.graph.knoten {
            guard let mitte = abbildung.punkt(knoten.pfad) else { continue }
            let r = WikiGraphZustand.radius(knoten)
            let blass = ueber != nil && ueber != knoten.pfad && !nachbarn.contains(knoten.pfad)
            let farbe = WikiGraphZustand.farbe(knoten).opacity(blass ? 0.25 : 1)
            let kreis = Path(ellipseIn: CGRect(x: mitte.x - r, y: mitte.y - r, width: 2 * r, height: 2 * r))
            if knoten.istTot { kontext.stroke(kreis, with: .color(farbe), lineWidth: 2) } else { kontext.fill(kreis, with: .color(farbe)) }
            if knoten.pfad == gewaehlt {
                kontext.stroke(Path(ellipseIn: CGRect(x: mitte.x - r - 3, y: mitte.y - r - 3, width: 2 * r + 6, height: 2 * r + 6)),
                               with: .style(.primary), lineWidth: 2)
            }
            let zeigen = zustand.einstellung.namen && !blass
                && (zustand.umgebung || zustand.graph.knoten.count <= 40 || knoten.pfad == gewaehlt || knoten.grad >= 3
                    || zustand.zoom >= 1.6 || knoten.pfad == ueber || nachbarn.contains(knoten.pfad))
            if zeigen || knoten.pfad == ueber { kandidaten.append(knoten) }
        }
        func rang(_ k: Wikigraph.Knoten) -> Int { k.pfad == ueber ? 3 : k.pfad == gewaehlt ? 2 : nachbarn.contains(k.pfad) ? 1 : 0 }
        kandidaten.sort { a, b in rang(a) != rang(b) ? rang(a) > rang(b) : a.grad != b.grad ? a.grad > b.grad : a.pfad < b.pfad }
        var belegt: [CGRect] = []
        for knoten in kandidaten {
            guard let mitte = abbildung.punkt(knoten.pfad) else { continue }
            let r = WikiGraphZustand.radius(knoten)
            let text = kontext.resolve(Text(knoten.titel).font(.caption).foregroundStyle(knoten.pfad == ueber ? .primary : .secondary))
            let g = text.measure(in: CGSize(width: 400, height: 40))
            let unten = CGRect(x: mitte.x - g.width / 2, y: mitte.y + r + 4, width: g.width, height: g.height)
            let oben = CGRect(x: mitte.x - g.width / 2, y: mitte.y - r - 4 - g.height, width: g.width, height: g.height)
            let frei = [unten, oben].first { f in !belegt.contains { $0.insetBy(dx: -3, dy: -1).intersects(f) } }
            guard let platz = frei ?? (knoten.pfad == ueber ? unten : nil) else { continue }
            belegt.append(platz)
            kontext.draw(text, at: CGPoint(x: platz.midX, y: platz.midY))
        }
    }
}

/// Damit der Graph neu entsteht, wenn sich das Wiki ändert oder in der Umgebung eine andere Seite gewählt wird.
private struct GraphSchluessel: Equatable {
    let texte: Int
    let umgebung: Bool
    let mitte: String?
    let optionen: Wikigraph.Optionen
}

/// Wie weit eine Anordnung reicht: Mitte, Breite und Höhe.
struct Ausdehnung: Equatable {
    let mitteX: Double, mitteY: Double, breite: Double, hoehe: Double

    init(positionen: [String: Kraftlayout.Punkt]) {
        let xs = positionen.values.map(\.x), ys = positionen.values.map(\.y)
        breite = max((xs.max() ?? 0) - (xs.min() ?? 0), 1)
        hoehe = max((ys.max() ?? 0) - (ys.min() ?? 0), 1)
        mitteX = ((xs.max() ?? 0) + (xs.min() ?? 0)) / 2
        mitteY = ((ys.max() ?? 0) + (ys.min() ?? 0)) / 2
    }
}

/// Von den Koordinaten der Anordnung in die Ansicht: eingepasst, dazu Zoom und Verschiebung.
struct Abbildung {
    let positionen: [String: Kraftlayout.Punkt]
    let groesse: CGSize
    let zoom: CGFloat
    let versatz: CGSize
    private let mass: CGFloat
    private let mitteX: Double
    private let mitteY: Double

    init(positionen: [String: Kraftlayout.Punkt], ausdehnung: Ausdehnung? = nil, groesse: CGSize, zoom: CGFloat, versatz: CGSize) {
        self.positionen = positionen
        self.groesse = groesse
        self.zoom = zoom
        self.versatz = versatz
        let a = ausdehnung ?? Ausdehnung(positionen: positionen)
        mitteX = a.mitteX
        mitteY = a.mitteY
        // Rand für Punkte und Namen.
        mass = min((groesse.width - 120) / a.breite, (groesse.height - 80) / a.hoehe, 2)
    }

    /// Ansichtspunkte je Einheit der Anordnung.
    var skala: CGFloat { mass * zoom }

    func punkt(_ pfad: String) -> CGPoint? {
        guard let p = positionen[pfad] else { return nil }
        return CGPoint(x: groesse.width / 2 + (p.x - mitteX) * mass * zoom + versatz.width,
                       y: groesse.height / 2 + (p.y - mitteY) * mass * zoom + versatz.height)
    }

    /// Der Punkt unter dem Klick (mit etwas Spielraum), der nächste zuerst.
    func knoten(bei ort: CGPoint, in graph: Wikigraph) -> Wikigraph.Knoten? {
        graph.knoten.compactMap { knoten -> (Wikigraph.Knoten, CGFloat)? in
            guard let p = punkt(knoten.pfad) else { return nil }
            let abstand = hypot(p.x - ort.x, p.y - ort.y)
            return abstand <= WikiGraphZustand.radius(knoten) + 6 ? (knoten, abstand) : nil
        }
        .min { $0.1 < $1.1 }?.0
    }
}
