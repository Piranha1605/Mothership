import SwiftUI
import TagwerkKit

/// Die Kalender-Seite: Werkzeugleiste zum Blättern, darunter die Ansicht.
struct KalenderSeite: View {
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        @Bindable var model = model
        Group {
            switch model.ansicht {
            case .monat: MonatsAnsicht()
            case .woche: StundenAnsicht(tage: model.wochenTage, leerText: String(localized: "Keine Termine in dieser Woche"))
            case .heute: StundenAnsicht(tage: [model.ausgewaehlterTag], leerText: String(localized: "Keine Termine an diesem Tag"))
            }
        }
        .confirmationDialog("Nur diesen Termin oder alle folgenden?",
                            isPresented: Binding(get: { model.offeneVerschiebung != nil },
                                                 set: { if !$0, model.offeneVerschiebung != nil { model.frageAbbrechen() } }),
                            presenting: model.offeneVerschiebung) { offen in
            Button("Nur diesen Termin") {
                model.ausfuehren(offen.termin, nach: offen.ziel, wiederholung: .nurDieser, undo: undoManager,
                                 aktion: offen.aktion)
            }
            .keyboardShortcut(.defaultAction)
            Button("Alle folgenden") {
                model.ausfuehren(offen.termin, nach: offen.ziel, wiederholung: .alleFolgenden, undo: undoManager,
                                 aktion: offen.aktion)
            }
            Button("Abbrechen", role: .cancel) { model.frageAbbrechen() }
        } message: { offen in
            Text("„\(offen.termin.titel)“ wiederholt sich.")
        }
        .confirmationDialog("Nur diesen Termin oder alle folgenden löschen?",
                            isPresented: Binding(get: { model.offeneLoeschung != nil },
                                                 set: { if !$0 { model.offeneLoeschung = nil } }),
                            presenting: model.offeneLoeschung) { termin in
            Button("Nur diesen Termin") { model.loeschenAusfuehren(termin, wiederholung: .nurDieser, undo: undoManager) }
                .keyboardShortcut(.defaultAction)
            Button("Alle folgenden", role: .destructive) {
                model.loeschenAusfuehren(termin, wiederholung: .alleFolgenden, undo: undoManager)
            }
            Button("Abbrechen", role: .cancel) { model.offeneLoeschung = nil }
        } message: { termin in
            Text("„\(termin.titel)“ wiederholt sich. „Alle folgenden“ lässt sich nicht rückgängig machen.")
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button(model.ansicht.zurueckTitel, systemImage: "chevron.left") { model.blaettern(-1) }
                    .help("\(model.ansicht.zurueckTitel) (⌘⇞)")
                Button("Heute") { model.zuHeute() }
                    .help("Zum heutigen Tag (⌘T)")
                Button(model.ansicht.vorTitel, systemImage: "chevron.right") { model.blaettern(1) }
                    .help("\(model.ansicht.vorTitel) (⌘⇟)")
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Neuer Termin", systemImage: "plus") { model.neuerTermin() }
                    .help("Neuer Termin (⌘N)")
            }
            ToolbarItem(placement: .principal) {
                Picker("Ansicht", selection: $model.ansicht) {
                    ForEach(KalenderAnsicht.allCases) { Text($0.titel).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("Tag (⌘1), Woche (⌘2) oder Monat (⌘3)")
            }
        }
    }
}

/// Der Monat als Raster mit Wochentagen; jeder Tag zeigt seine Termine.
struct MonatsAnsicht: View {
    @Environment(AppModel.self) private var model
    @FocusState private var fokus: Bool

    private let spalten = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        @Bindable var model = model
        let tage = model.monatsTage
        let monatLeer = !tage.contains { $0.imMonat && !$0.termine.isEmpty }
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Monatsraster.wochentage(model.kalender), id: \.self) { tag in
                    Text(tag)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.horizontal, Space.sm)
                        .padding(.vertical, Space.xs)
                }
            }
            Divider()
            GeometryReader { platz in
                let zeilen = max(tage.count / 7, 1)
                let hoehe = platz.size.height / CGFloat(zeilen)
                LazyVGrid(columns: spalten, spacing: 0) {
                    ForEach(tage) { tag in
                        TagesZelle(tag: tag, hoehe: hoehe,
                                   istHeute: model.kalender.isDateInToday(tag.datum),
                                   ausgewaehlt: tag.datum == model.ausgewaehlterTag,
                                   tagMitListe: $model.tagMitListe)
                            .onTapGesture {
                                model.zeige(tag.datum)
                                fokus = true
                            }
                    }
                }
            }
        }
        .overlay(alignment: .center) {
            if monatLeer {
                Text("Keine Termine in diesem Monat")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Space.md)
                    .padding(.vertical, Space.xs)
                    .background(.regularMaterial, in: Capsule())
            }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($fokus)
        .onKeyPress(.leftArrow) { model.auswahlVerschieben(umTage: -1); return .handled }
        .onKeyPress(.rightArrow) { model.auswahlVerschieben(umTage: 1); return .handled }
        .onKeyPress(.upArrow) { model.auswahlVerschieben(umTage: -7); return .handled }
        .onKeyPress(.downArrow) { model.auswahlVerschieben(umTage: 7); return .handled }
        .onKeyPress(.return) {
            // Ein gewählter Termin öffnet sich zum Bearbeiten, sonst alle Termine des Tages.
            if let id = model.ausgewaehlterTermin, model.termine.contains(where: { $0.id == id }) {
                model.bearbeiten(id)
            } else {
                model.tagMitListe = model.ausgewaehlterTag
            }
            return .handled
        }
        .terminTasten()
        .gridArea("monat", inset: 0)
    }
}

/// Ein Tag im Monatsraster: Datum, so viele Termine wie passen, dann „+n weitere“.
struct TagesZelle: View {
    let tag: RasterTag
    let hoehe: CGFloat
    let istHeute: Bool
    let ausgewaehlt: Bool
    @Binding var tagMitListe: Date?
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @State private var ziel = false

    private static let zeilenHoehe: CGFloat = 16
    private static let kopfHoehe: CGFloat = 28

    /// Wie viele Termine Platz haben; bleibt einer übrig, nimmt „+n weitere“ dessen Zeile.
    private var sichtbar: Int {
        let platz = max(Int((hoehe - Self.kopfHoehe) / Self.zeilenHoehe), 0)
        return tag.termine.count > platz ? max(platz - 1, 0) : tag.termine.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Spacer()
                TagesZahl(tag: tag.datum, istHeute: istHeute, imMonat: tag.imMonat)
            }
            ForEach(tag.termine.prefix(sichtbar)) { termin in
                TerminZeile(termin: termin, ausgewaehlt: model.ausgewaehlterTermin == termin.id)
                    .onTapGesture(count: 2) { model.bearbeiten(termin.id) }
                    .onTapGesture {
                        model.zeige(tag.datum)
                        model.ausgewaehlterTermin = termin.id
                    }
                    .terminBearbeitung(termin)
                    .draggable(TerminZug(id: termin.id, tag: tag.datum).text) {
                        TerminZeile(termin: termin).padding(Space.xs).frame(width: 160)
                    }
            }
            let rest = tag.termine.count - sichtbar
            if rest > 0 {
                Button("+\(rest) weitere") { tagMitListe = tag.datum }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("Alle Termine an diesem Tag zeigen")
            }
            Spacer(minLength: 0)
        }
        .padding(Space.xs)
        .frame(maxWidth: .infinity, minHeight: hoehe, maxHeight: hoehe, alignment: .top)
        // Gewählt: ein Rahmen in der Akzentfarbe; heute: der gefüllte Kreis. So bleiben beide unterscheidbar.
        .overlay { if ausgewaehlt { Rectangle().strokeBorder(Color.accentColor, lineWidth: 2) } }
        // Ziel beim Ziehen: der Tag hebt sich hervor.
        .background(ziel ? Color.accentColor.opacity(0.15) : Color.clear)
        .dropDestination(for: String.self) { inhalte, _ in
            // Nur eigene Termine: „Kennung⏎angefasster Tag“; Text aus anderen Programmen wird abgelehnt.
            guard let zug = inhalte.first.flatMap(TerminZug.init) else { return false }
            return model.verschieben(zug.id, vonTag: zug.tag, aufTag: tag.datum, undo: undoManager)
        } isTargeted: { ziel = $0 }
        .overlay(alignment: .trailing) { Rectangle().fill(.separator).frame(width: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(.separator).frame(height: 1) }
        .contentShape(Rectangle())
        .popover(isPresented: Binding(get: { tagMitListe == tag.datum }, set: { if !$0 { tagMitListe = nil } })) {
            TagesListe(tag: tag)
        }
        .background {
            // Das Fenster „Neuer Termin“ hängt am Tag des Entwurfs.
            Color.clear.popover(isPresented: Binding(
                get: { model.ansicht == .monat && model.entwurfAm(tag.datum) },
                set: { if !$0 { model.entwurf = nil } })) {
                TerminFormular()
            }
        }
        .contextMenu {
            NeuBefehle(tag: tag.datum)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(vorlesen)
        .accessibilityAddTraits(ausgewaehlt ? .isSelected : [])
        .accessibilityAction(named: "Alle Termine zeigen") { tagMitListe = tag.datum }
    }

    /// „Mittwoch, 26. November, 3 Termine“
    private var vorlesen: String {
        let datum = tag.datum.tagMitWochentag
        let anzahl = tag.termine.count
        let kopf = switch (anzahl == 1, istHeute) {
        case (true, false): String(localized: "\(datum), 1 Termin")
        case (true, true): String(localized: "\(datum), 1 Termin, heute")
        case (false, false): String(localized: "\(datum), \(anzahl) Termine")
        case (false, true): String(localized: "\(datum), \(anzahl) Termine, heute")
        }
        // Geburtstage und Jubiläen beim Namen, weil ihr Icon sonst nur zu sehen wäre (S-036).
        let besondere = tag.termine.filter { $0.art != .termin }.map { "\($0.art.name): \($0.titel)" }
        return ([kopf] + besondere).joined(separator: ", ")
    }
}

/// Ein Termin in einer Tageszelle: ganztägige als farbiges Band, andere mit Punkt und Uhrzeit.
struct TerminZeile: View {
    let termin: Termin
    var ausgewaehlt = false

    var body: some View {
        Group {
            if termin.ganztaegig {
                HStack(spacing: Space.xs) {
                    if let symbol = termin.art.symbol { Image(systemName: symbol).accessibilityHidden(true) }
                    Text(termin.titel)
                }
                    .padding(.horizontal, Space.xs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(termin.farbeSwiftUI.opacity(0.25), in: RoundedRectangle(cornerRadius: 4))
            } else {
                // Die Uhrzeit bleibt, der Titel kürzt sich; erst in sehr schmalen Zellen fällt die Uhrzeit weg.
                ViewThatFits(in: .horizontal) {
                    zeile(mitUhrzeit: true)
                    zeile(mitUhrzeit: false)
                }
            }
        }
        .font(.caption)
        .lineLimit(1)
        .background(ausgewaehlt ? Color.accentColor.opacity(0.2) : Color.clear, in: RoundedRectangle(cornerRadius: 4))
        .help(termin.titel)
    }

    private func zeile(mitUhrzeit: Bool) -> some View {
        HStack(spacing: Space.xs) {
            TerminPunkt(termin: termin)
            Text(termin.titel)
                .frame(minWidth: mitUhrzeit ? 32 : 0, alignment: .leading)
            if mitUhrzeit {
                Spacer(minLength: 0)
                Text(termin.beginn.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: .tagwerk)))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .fixedSize()
                    .layoutPriority(1)
            }
        }
    }
}

/// Alle Termine eines Tages, für „+n weitere“ und Return.
struct TagesListe: View {
    let tag: RasterTag

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text(tag.datum.tagMitWochentag)
                .font(.headline)
            if tag.termine.isEmpty {
                Text("Keine Termine an diesem Tag").foregroundStyle(.secondary)
            }
            ForEach(tag.termine) { termin in
                TerminZeile(termin: termin)
            }
        }
        .padding(Space.lg)
        .frame(minWidth: 240, alignment: .leading)
    }
}

extension Termin {
    /// Die Farbe des Kalenders, sonst die Akzentfarbe.
    var farbeSwiftUI: Color {
        farbe.map { Color(red: $0.rot, green: $0.gruen, blue: $0.blau) } ?? .accentColor
    }
}

extension Date {
    /// „Mittwoch, 26. November“
    var tagMitWochentag: String { formatted(.dateTime.weekday(.wide).day().month(.wide).locale(.tagwerk)) }
}

/// Die Zahl eines Tages; heute in einem gefüllten Kreis. Feste Größe, siehe FIXLOG (Layout-Schleife).
struct TagesZahl: View {
    let tag: Date
    let istHeute: Bool
    let imMonat: Bool
    var groesse: CGFloat = 24
    var schrift: Font = .callout

    var body: some View {
        Text(tag.formatted(.dateTime.day()))
            .font(schrift.weight(istHeute ? .semibold : .regular))
            .monospacedDigit()
            .foregroundStyle(istHeute ? Color(nsColor: .alternateSelectedControlTextColor)
                             : (imMonat ? Color.primary : Color.secondary))
            .frame(width: groesse, height: groesse)
            .background { if istHeute { Circle().fill(Color.accentColor) } }
    }
}

/// Was beim Ziehen eines Termins mitreist: seine Kennung und der Tag, an dem er angefasst wurde.
struct TerminZug {
    let id: String
    let tag: Date

    init(id: String, tag: Date) { self.id = id; self.tag = tag }

    init?(_ text: String) {
        let teile = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard teile.count == 3, teile[0] == "tagwerk-termin", let sekunden = Double(teile[2]) else { return nil }
        id = String(teile[1])
        tag = Date(timeIntervalSince1970: sekunden)
    }

    var text: String { "tagwerk-termin\n\(id)\n\(tag.timeIntervalSince1970)" }
}

extension View {
    /// Bearbeiten-Fenster am Termin und sein Kontextmenü (Monat, Woche, Tag).
    func terminBearbeitung(_ termin: Termin) -> some View {
        modifier(TerminBearbeitung(termin: termin))
    }
}

extension View {
    /// Löschtaste löscht, Return öffnet den gewählten Termin (Monat, Woche, Tag).
    func terminTasten() -> some View {
        modifier(TerminTasten())
    }
}

private struct TerminTasten: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .onDeleteCommand { if let id = model.ausgewaehlterTermin { model.loeschen(id, undo: Hauptfenster.undo) } }
    }
}

private struct TerminBearbeitung: ViewModifier {
    @Environment(AppModel.self) private var model
    let termin: Termin

    func body(content: Content) -> some View {
        content
            .popover(isPresented: Binding(get: { model.bearbeitet == termin.id },
                                          set: { if !$0 { model.bearbeitungBeenden(undo: Hauptfenster.undo) } }),
                     arrowEdge: .trailing) {
                TerminFormular()
            }
            .contextMenu {
                Button("Termin bearbeiten …") { model.bearbeiten(termin.id) }
                Button("Termin löschen", role: .destructive) { model.loeschen(termin.id, undo: Hauptfenster.undo) }
                Divider()
                NeuBefehle(tag: termin.beginn)
            }
    }
}
