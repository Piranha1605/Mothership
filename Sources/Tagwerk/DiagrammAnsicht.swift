import AppKit
import SwiftUI
import TagwerkKit

/// Diagramme in Notizen (S-019): in der Notiz als Bild, gespeichert als Mermaid in einem Anhang „Diagramm.mmd“.
enum DiagrammAnhang {
    static let endung = "mmd"

    /// Ein Anhang mit dem Mermaid-Text; die Zelle zeichnet ihn als Bild.
    static func anhang(_ diagramm: Diagramm) -> NSTextAttachment {
        let huelle = FileWrapper(regularFileWithContents: Data(Mermaid.text(diagramm).utf8))
        huelle.preferredFilename = "Diagramm.\(endung)"
        let anhang = NSTextAttachment(fileWrapper: huelle)
        anhang.attachmentCell = DiagrammZelle(diagramm: diagramm)
        return anhang
    }

    /// Das Diagramm in einem Anhang; nil, wenn er keins ist.
    static func diagramm(_ anhang: NSTextAttachment) -> Diagramm? {
        let name = anhang.fileWrapper?.preferredFilename ?? anhang.fileWrapper?.filename ?? ""
        guard (name as NSString).pathExtension == endung, let daten = anhang.fileWrapper?.regularFileContents,
              let text = String(data: daten, encoding: .utf8) else { return nil }
        return try? Mermaid.lesen(text)
    }

    /// Nach dem Laden: Diagramme bekommen ihre Zelle, damit sie als Bild erscheinen.
    static func zeichnen(_ text: NSMutableAttributedString) {
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { wert, _, _ in
            guard let anhang = wert as? NSTextAttachment, let diagramm = diagramm(anhang) else { return }
            anhang.attachmentCell = DiagrammZelle(diagramm: diagramm)
        }
    }

    /// Das Diagramm als Bild, hell oder dunkel. ImageRenderer kennt die Darstellung des Fensters nicht; sie kommt mit.
    static func bild(_ diagramm: Diagramm, dunkel: Bool) -> NSImage {
        let renderer = ImageRenderer(content: DiagrammBild(diagramm: diagramm)
            .padding(Space.lg)
            .environment(\.colorScheme, dunkel ? .dark : .light))
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        return renderer.nsImage ?? NSImage(size: NSSize(width: 1, height: 1))
    }

    static func istDunkel(_ darstellung: NSAppearance) -> Bool {
        darstellung.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
}

/// Zeichnet ein Diagramm in der Notiz. VoiceOver liest „Diagramm: Idee führt zu Plan“.
/// Zeichnet sich neu, wenn das Fenster zwischen hell und dunkel wechselt.
final class DiagrammZelle: NSTextAttachmentCell {
    let diagramm: Diagramm
    private var dunkel: Bool

    init(diagramm: Diagramm) {
        self.diagramm = diagramm
        dunkel = DiagrammAnhang.istDunkel(NSApp.effectiveAppearance)
        super.init(imageCell: DiagrammAnhang.bild(diagramm, dunkel: dunkel))
        setAccessibilityLabel(String(localized: "Diagramm: \(diagramm.beschreibung)"))
    }

    required init(coder: NSCoder) { fatalError("Diagramme kommen nie aus einem Archiv") }

    override func draw(withFrame rahmen: NSRect, in ansicht: NSView?) {
        let jetzt = DiagrammAnhang.istDunkel(ansicht?.effectiveAppearance ?? NSApp.effectiveAppearance)
        if jetzt != dunkel {
            dunkel = jetzt
            image = DiagrammAnhang.bild(diagramm, dunkel: jetzt)
        }
        super.draw(withFrame: rahmen, in: ansicht)
    }
}

/// Das Diagramm als Bild: Kästchen mit Text, Pfeile von oben nach unten. Mothership ordnet selbst an.
struct DiagrammBild: View {
    let diagramm: Diagramm
    var gewaehlt: String?
    /// Beim Ziehen eines Pfeils: von welchem Kästchen bis wohin.
    var zieht: (von: String, bis: CGPoint)?

    var body: some View {
        let anordnung = Diagrammlayout.anordnung(diagramm)
        let lage = anordnung.lage, groesse = anordnung.groesse
        ZStack(alignment: .topLeading) {
            Canvas { kontext, _ in
                for pfeil in diagramm.pfeile {
                    guard let a = lage[pfeil.von], let b = lage[pfeil.nach] else { continue }
                    Self.pfeil(in: &kontext, von: a, nach: b)
                }
                if let zieht, let a = lage[zieht.von] {
                    var linie = Path()
                    linie.move(to: a)
                    linie.addLine(to: zieht.bis)
                    kontext.stroke(linie, with: .color(.accentColor), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                }
            }
            .frame(width: groesse.width, height: groesse.height)
            ForEach(diagramm.kaesten) { kasten in
                if let mitte = lage[kasten.id] {
                    KastenBild(text: kasten.text, gewaehlt: kasten.id == gewaehlt)
                        .position(mitte) // grid: ok Lage aus Diagrammlayout
                }
            }
        }
        .frame(width: groesse.width, height: groesse.height, alignment: .topLeading)
    }

    /// Ein Pfeil auf dem Weg aus TagwerkKit, gerade oder ausgebogen, mit Spitze.
    static func pfeil(in kontext: inout GraphicsContext, von a: CGPoint, nach b: CGPoint) {
        let weg = Diagrammlayout.weg(von: a, nach: b)
        var linie = Path()
        linie.move(to: weg.start)
        if let biegung = weg.biegung {
            linie.addQuadCurve(to: weg.ende, control: biegung)
        } else {
            linie.addLine(to: weg.ende)
        }
        kontext.stroke(linie, with: .color(.secondary), lineWidth: 1.5) // grid: ok Strichstärke, kein Abstand
        // Die Spitze zeigt in die Richtung, aus der die Linie ankommt.
        let her = weg.biegung ?? weg.start
        let winkel = atan2(weg.ende.y - her.y, weg.ende.x - her.x)
        var spitze = Path()
        spitze.move(to: weg.ende)
        spitze.addLine(to: CGPoint(x: weg.ende.x - 9 * cos(winkel - .pi / 7), y: weg.ende.y - 9 * sin(winkel - .pi / 7)))
        spitze.addLine(to: CGPoint(x: weg.ende.x - 9 * cos(winkel + .pi / 7), y: weg.ende.y - 9 * sin(winkel + .pi / 7)))
        spitze.closeSubpath()
        kontext.fill(spitze, with: .color(.secondary))
    }
}

/// Ein Kästchen: abgerundet, Text in der Mitte, gewählt mit Rahmen in der Akzentfarbe.
private struct KastenBild: View {
    let text: String
    let gewaehlt: Bool

    var body: some View {
        Text(text)
            .font(.callout)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Space.sm)
            .frame(width: Diagrammlayout.kasten.width, height: Diagrammlayout.kasten.height)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(gewaehlt ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.accentColor.opacity(0.5)),
                                  lineWidth: gewaehlt ? 2.5 : 1)
            }
    }
}

/// Was gerade im Blatt „Diagramm“ bearbeitet wird: ein neues Diagramm oder eines aus der Notiz (mit seiner Stelle).
struct DiagrammBearbeitung: Identifiable {
    let id = UUID()
    var diagramm: Diagramm
    /// Die Notiz, in die das Diagramm gehört.
    let notiz: UUID
    /// Der Anhang in der Notiz; nil beim Einfügen. Gefunden wird er beim Übernehmen an sich selbst, nicht an einer
    /// gemerkten Stelle, denn der Text kann sich inzwischen verschoben haben.
    let anhang: NSTextAttachment?
    /// Mit „Diagramm mit KI zeichnen…“ geöffnet: das Feld „Mit KI beschreiben“ hat gleich den Fokus.
    var mitKI = false
}

/// „Mit KI beschreiben“ im Diagramm-Blatt (S-027): die Person beschreibt, die KI zeichnet; was sie schreibt, wird
/// streng geprüft und sonst nicht übernommen. Die vorige Fassung bleibt einen Klick entfernt.
@Observable
final class DiagrammKIModell {
    var wunsch = ""
    private(set) var denkt = false
    private(set) var fehler: String?
    /// Die Fassung vor der letzten Änderung durch die KI.
    private(set) var vorher: Diagramm?
    /// Die Fassung, die das Blatt übernehmen soll; `fassung` zählt hoch, damit das Blatt jede bemerkt.
    private(set) var neueFassung: Diagramm?
    private(set) var fassung = 0
    @ObservationIgnored private var laufend: Task<Void, Never>?

    var kannZeichnen: Bool { !denkt && !wunsch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Schickt den Wunsch an die KI; ein gültiges Diagramm wird `neueFassung`, sonst steht der Grund in `fehler`.
    func zeichnen(bisher: Diagramm, ki: KIAnbieter) {
        guard kannZeichnen else { return }
        let anfrage = DiagrammKI.anfrage(wunsch: wunsch, bisher: bisher)
        denkt = true
        fehler = nil
        AccessibilityNotification.Announcement(String(localized: "KI denkt nach")).post()
        laufend = Task { [weak self] in
            let antwort: String?
            do { antwort = try await ki.diagrammZeichnen(anfrage) } catch { antwort = nil }
            guard let self, !Task.isCancelled else { return }
            denkt = false
            // Keine Antwort (nicht bereit, zu lang, abgelehnt) ist etwas anderes als eine unbrauchbare.
            guard let text = antwort else {
                fehler = DiagrammKI.keineAntwort
                AccessibilityNotification.Announcement(DiagrammKI.keineAntwort).post()
                return
            }
            do throws(MermaidFehler) {
                let neu = try Mermaid.pruefen(text)
                vorher = bisher
                wunsch = ""
                uebernehmen(neu)
                AccessibilityNotification.Announcement(String(localized: "Diagramm gezeichnet: \(neu.beschreibung)")).post()
            } catch {
                fehler = DiagrammKI.satz(error)
                AccessibilityNotification.Announcement(DiagrammKI.satz(error)).post()
            }
        }
    }

    private func uebernehmen(_ diagramm: Diagramm) {
        neueFassung = diagramm
        fassung += 1
    }

    /// „Vorige Fassung“: holt das Diagramm vor der letzten Änderung durch die KI zurück.
    func zurueck() {
        guard let vorher else { return }
        uebernehmen(vorher)
        self.vorher = nil
        fehler = nil
        AccessibilityNotification.Announcement(String(localized: "Vorige Fassung wiederhergestellt")).post()
    }

    func abbrechen() {
        laufend?.cancel()
        laufend = nil
        denkt = false
    }
}

/// Das Blatt „Diagramm“: Kästchen hinzufügen, benennen, verbinden, entfernen. Mothership ordnet von selbst an.
/// Alles geht auch per Tastatur: Kästchen in „Gewählt“ wählen, „Umbenennen…“, „Verbinden mit“, „Entfernen“.
struct DiagrammEditor: View {
    @State var bearbeitung: DiagrammBearbeitung
    /// „Mit KI beschreiben“; gehört zur Editor-Steuerung, damit Selbsttest und Bilder es erreichen.
    let kiModell: DiagrammKIModell
    let fertig: (DiagrammBearbeitung?) -> Void
    @State private var gewaehlt: String?
    @State private var umbenennen: String?
    @State private var neuerText = ""
    @State private var zug: Zug?
    @FocusState private var kiFokus: Bool
    @Environment(AppModel.self) private var model

    /// Ein Pfeil, der gerade gezogen wird.
    struct Zug {
        let von: String
        var bis: CGPoint
    }

    private var diagramm: Diagramm { bearbeitung.diagramm }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.sm) {
                Text("Diagramm").font(.headline).fixedSize().accessibilityAddTraits(.isHeader)
                Spacer()
                Picker("Gewählt", selection: $gewaehlt) {
                    ForEach(diagramm.kaesten) { kasten in Text(kasten.text).tag(kasten.id as String?) }
                }
                .fixedSize()
                .help("Das Kästchen, für das die Knöpfe daneben gelten")
                Button("Kästchen hinzufügen", systemImage: "plus.rectangle") { hinzufuegen() }
                    .labelStyle(.iconOnly)
                    .help("Kästchen hinzufügen: unter dem gewählten, mit Pfeil")
                Button("Umbenennen…", systemImage: "character.cursor.ibeam") { umbenennenBeginnen(gewaehlt) }
                    .labelStyle(.iconOnly)
                    .disabled(gewaehlt == nil)
                    .help("Umbenennen: den Text im gewählten Kästchen ändern (auch per Doppelklick)")
                Menu("Verbinden mit", systemImage: "arrow.down") {
                    ForEach(gewaehlt.map { diagramm.moeglicheZiele(von: $0) } ?? []) { kasten in
                        Button(kasten.text) { if let gewaehlt { bearbeitung.diagramm.verbinden(gewaehlt, kasten.id) } }
                    }
                }
                .fixedSize()
                .disabled(gewaehlt.map { diagramm.moeglicheZiele(von: $0).isEmpty } ?? true)
                .help("Einen Pfeil vom gewählten Kästchen zu einem anderen")
                Button("Entfernen", systemImage: "trash") { entfernen() }
                    .labelStyle(.iconOnly)
                    .disabled(gewaehlt == nil || diagramm.kaesten.count < 2)
                    .help("Entfernen: das gewählte Kästchen mit seinen Pfeilen")
            }
            // Während die KI zeichnet, ruht die Hand: was sie liefert, ersetzt sonst Änderungen von Hand.
            .disabled(kiModell.denkt)
            .padding(Space.lg)
            Divider()
            kiZeile
            Divider()
            ScrollView([.horizontal, .vertical]) {
                zeichenflaeche
                    .padding(Space.section)
            }
            .frame(minWidth: 640, minHeight: 320)
            .background(Color(nsColor: .textBackgroundColor))
            .overlay {
                // Die Fläche tritt zurück, damit die Denk-Anzeige frei steht.
                if kiModell.denkt {
                    ZStack {
                        Rectangle().fill(.background.opacity(0.9))
                        DenkAnzeige()
                            .background(.background, in: RoundedRectangle(cornerRadius: 12))
                            .frame(maxWidth: 360)
                            .padding(Space.lg)
                    }
                }
            }
            Divider()
            HStack {
                Text("Doppelklick benennt ein Kästchen, Ziehen von Kästchen zu Kästchen setzt einen Pfeil.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Abbrechen", role: .cancel) { fertig(nil) }
                    .keyboardShortcut(.cancelAction)
                Button("Fertig") { fertig(bearbeitung) }
                    // Im Feld „Mit KI beschreiben“ gehört Return dem Feld, nicht „Fertig“ (FIXLOG S-025).
                    .keyboardShortcut(kiFokus || kiModell.denkt ? nil : .defaultAction)
                    .buttonStyle(.borderedProminent)
            }
            .padding(Space.lg)
        }
        .noInitialFocus()
        .onAppear { gewaehlt = diagramm.kaesten.last?.id }
        // „Diagramm mit KI zeichnen…“: der Fokus ins Feld, sobald das Blatt steht (beim Erscheinen greift er noch nicht).
        .task {
            guard bearbeitung.mitKI else { return }
            try? await Task.sleep(for: .milliseconds(300))
            kiFokus = true
        }
        .onDisappear { kiModell.abbrechen() }
        .onChange(of: kiModell.fassung) {
            guard let neu = kiModell.neueFassung else { return }
            bearbeitung.diagramm = neu
            gewaehlt = neu.kaesten.last?.id
            // Gezeichnet: Return ist wieder „Fertig“.
            kiFokus = false
        }
        // Ging es nicht, zurück ins Feld, um es mit anderen Worten zu versuchen.
        .onChange(of: kiModell.fehler) { if kiModell.fehler != nil { kiFokus = true } }
        .popover(isPresented: Binding(get: { umbenennen != nil }, set: { if !$0 { umbenennenFertig() } })) {
            VStack(alignment: .leading, spacing: Space.sm) {
                Text("Text im Kästchen").font(.headline)
                TextField("Text", text: $neuerText)
                    .frame(width: 220)
                    .onSubmit(umbenennenFertig)
            }
            .padding(Space.lg)
        }
    }

    /// „Mit KI beschreiben“: ein Feld und „Zeichnen“ (neues Diagramm) oder „Ändern“; ohne KI ein Satz.
    private var kiZeile: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.sm) {
                Image(systemName: "sparkles").foregroundStyle(.tint).accessibilityHidden(true)
                    .gridProbe("diagramm-ki-zeichen", area: "diagramm-ki")
                if model.ki.zustand == .bereit { kiFeld } else {
                    Text("Mit KI beschreiben geht, sobald die KI bereit ist: \(KIPruefung.satz(model.ki.zustand)) Von Hand geht alles wie gewohnt.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
            }
            if let fehler = kiModell.fehler {
                Text(fehler).font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.sm)
        .gridArea("diagramm-ki", inset: Space.sm)
    }

    @ViewBuilder private var kiFeld: some View {
        @Bindable var kiModell = kiModell
        let neu = diagramm == .neu()
        TextField(neu ? "Mit KI beschreiben, z. B. „Anfrage, dann Angebot, dann Auftrag oder Absage“"
                      : "Mit KI ändern, z. B. „Nach dem Auftrag kommt die Rechnung“",
                  text: $kiModell.wunsch, axis: .vertical)
            .lineLimit(1...4)
            .textFieldStyle(.roundedBorder)
            .focused($kiFokus)
            .disabled(kiModell.denkt)
            .onSubmit(kiZeichnen)
            .accessibilityLabel(neu ? "Mit KI beschreiben" : "Mit KI ändern")
        if kiModell.denkt {
            Button("Stopp") { kiModell.abbrechen() }
                .help("Stopp: die KI hört auf, das Diagramm bleibt, wie es war")
        } else {
            Button(neu ? "Zeichnen" : "Ändern") { kiZeichnen() }
                .disabled(!kiModell.kannZeichnen)
                .help(neu ? "Die KI zeichnet das Diagramm aus deinen Worten (Return)" : "Die KI ändert das Diagramm nach deinen Worten (Return)")
        }
        if kiModell.vorher != nil {
            Button("Vorige Fassung", systemImage: "arrow.uturn.backward") { kiModell.zurueck() }
                .labelStyle(.iconOnly)
                .keyboardShortcut("z", modifiers: [.command, .option])
                .disabled(kiModell.denkt)
                .help("Vorige Fassung: das Diagramm vor der letzten Änderung durch die KI (⌥⌘Z)")
        }
    }

    private func kiZeichnen() {
        kiModell.zeichnen(bisher: diagramm, ki: model.chat.anbieter)
    }

    private var zeichenflaeche: some View {
        let lage = Diagrammlayout.anordnen(diagramm)
        return ZStack(alignment: .topLeading) {
            DiagrammBild(diagramm: diagramm, gewaehlt: gewaehlt, zieht: zug.map { ($0.von, $0.bis) })
            ForEach(diagramm.kaesten) { kasten in
                if let mitte = lage[kasten.id] {
                    Color.clear
                        .frame(width: Diagrammlayout.kasten.width, height: Diagrammlayout.kasten.height)
                        .contentShape(Rectangle())
                        .position(mitte) // grid: ok Lage aus Diagrammlayout
                        .onTapGesture(count: 2) { umbenennenBeginnen(kasten.id) }
                        .onTapGesture { gewaehlt = kasten.id }
                        .gesture(DragGesture(minimumDistance: 6, coordinateSpace: .named("flaeche"))
                            .onChanged { z in zug = Zug(von: kasten.id, bis: z.location) }
                            .onEnded { z in
                                zug = nil
                                if let ziel = Diagrammlayout.kasten(bei: z.location, in: lage), ziel != kasten.id {
                                    bearbeitung.diagramm.verbinden(kasten.id, ziel)
                                    gewaehlt = ziel
                                }
                            })
                        .accessibilityElement()
                        .accessibilityLabel(diagramm.beschreibung(von: kasten.id))
                        .accessibilityAddTraits(kasten.id == gewaehlt ? [.isButton, .isSelected] : .isButton)
                        .accessibilityAction { gewaehlt = kasten.id }
                }
            }
        }
        .coordinateSpace(name: "flaeche")
        .animation(.snappy, value: diagramm)
    }

    private func hinzufuegen() {
        gewaehlt = bearbeitung.diagramm.kastenHinzufuegen(unter: gewaehlt)
    }

    private func entfernen() {
        guard let id = gewaehlt else { return }
        bearbeitung.diagramm.entfernen(id)
        gewaehlt = diagramm.kaesten.last?.id
    }

    private func umbenennenBeginnen(_ id: String?) {
        guard let id, let kasten = diagramm.kaesten.first(where: { $0.id == id }) else { return }
        gewaehlt = id
        neuerText = kasten.text
        umbenennen = id
    }

    private func umbenennenFertig() {
        if let id = umbenennen { bearbeitung.diagramm.umbenennen(id, neuerText) }
        umbenennen = nil
    }
}
