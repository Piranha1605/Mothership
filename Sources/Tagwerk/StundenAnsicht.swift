import SwiftUI
import TagwerkKit

/// Woche und Heute: Tage nebeneinander mit Stundenraster, ganztägige Termine oben.
struct StundenAnsicht: View {
    @Environment(AppModel.self) private var model
    let tage: [Date]
    let leerText: String

    static let stunde: CGFloat = 48
    private static let skalaBreite: CGFloat = 60
    /// Breite einer Tagesspalte, für das Ziehen auf einen anderen Tag.
    @State private var spaltenBreite: CGFloat = 100

    var body: some View {
        let raster = tage.map { (tag: $0, inhalt: model.stundenRaster($0)) }
        let leer = raster.allSatisfy { $0.inhalt.ganztaegig.isEmpty && $0.inhalt.platziert.isEmpty }
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 0) {
                Text("Ganztägig")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(width: Self.skalaBreite - Space.xs, alignment: .trailing)
                    .padding(.trailing, Space.xs)
                    .padding(.bottom, Space.xs)
                ForEach(raster, id: \.tag) { eintrag in
                    VStack(alignment: .leading, spacing: 2) {
                        TagesKopf(tag: eintrag.tag, istHeute: model.kalender.isDateInToday(eintrag.tag))
                        ForEach(eintrag.inhalt.ganztaegig) { TerminZeile(termin: $0) }
                    }
                    .padding(.horizontal, Space.xs)
                    .padding(.bottom, Space.xs)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                }
            }
            Rectangle().fill(.separator).frame(height: 1)
            ScrollViewReader { leser in
                ScrollView {
                    HStack(alignment: .top, spacing: 0) {
                        StundenSkala(breite: Self.skalaBreite)
                        ForEach(Array(raster.enumerated()), id: \.element.tag) { index, eintrag in
                            TagesSpalte(tag: eintrag.tag, platziert: eintrag.inhalt.platziert,
                                        istHeute: model.kalender.isDateInToday(eintrag.tag),
                                        lage: SpaltenLage(index: index, anzahl: raster.count, breite: spaltenBreite))
                                // Die Spalte mit dem gezogenen Termin liegt oben, damit er über die Nachbartage gleitet.
                                .zIndex(eintrag.inhalt.platziert.contains { $0.id == model.ziehenderTermin } ? 1 : 0)
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { breite in
                        spaltenBreite = max((breite - Self.skalaBreite) / CGFloat(max(tage.count, 1)), 1)
                    }
                }
                .onAppear { leser.scrollTo(startStunde(raster.map(\.inhalt.platziert)), anchor: .top) }
                .onChange(of: tage) { leser.scrollTo(startStunde(raster.map(\.inhalt.platziert)), anchor: .top) }
            }
        }
        .overlay(alignment: .center) {
            if leer {
                Text(leerText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Space.md)
                    .padding(.vertical, Space.xs)
                    .background(.regularMaterial, in: Capsule())
            }
        }
        .gridArea("stunden", inset: 0)
        .terminTasten()
        .onKeyPress(.return) {
            guard let id = model.ausgewaehlterTermin, model.termine.contains(where: { $0.id == id }) else { return .ignored }
            model.bearbeiten(id)
            return .handled
        }
    }

    /// Mit heute: eine Stunde vor jetzt. Sonst der erste Termin, spätestens 8 Uhr.
    private func startStunde(_ platziert: [[Platzierung]]) -> Int {
        if tage.contains(where: model.kalender.isDateInToday) {
            return min(max(model.kalender.component(.hour, from: .now) - 1, 0), 16)
        }
        let erster = platziert.flatMap { $0 }.map { Int($0.oben / 60) }.min() ?? 8
        return min(erster, 8)
    }
}

/// „Do 26“, heute mit gefülltem Kreis.
private struct TagesKopf: View {
    let tag: Date
    let istHeute: Bool

    var body: some View {
        HStack(spacing: Space.xs) {
            Text(tag.formatted(.dateTime.weekday(.abbreviated).locale(.tagwerk)))
                .foregroundStyle(.secondary)
            TagesZahl(tag: tag, istHeute: istHeute, imMonat: true)
        }
        .font(.callout)
        .lineLimit(1)
        .padding(.vertical, Space.xs)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(istHeute ? String(localized: "\(tag.tagMitWochentag), heute") : tag.tagMitWochentag)
    }
}

/// Die Uhrzeiten links: 0:00 bis 23:00, eine Zeile je Stunde.
private struct StundenSkala: View {
    let breite: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { stunde in
                Text(stunde == 0 ? "" : "\(stunde):00")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .frame(width: breite - Space.xs, height: StundenAnsicht.stunde, alignment: .topTrailing)
                    .padding(.trailing, Space.xs)
                    .id(stunde)
            }
        }
    }
}

/// Ein Tag im Stundenraster: Linien je Stunde, Termine an ihrer Zeit, heute die Linie der Uhrzeit.
private struct TagesSpalte: View {
    @Environment(AppModel.self) private var model
    let tag: Date
    let platziert: [Platzierung]
    let istHeute: Bool
    let lage: SpaltenLage
    /// Wo der Zeiger zuletzt war, damit „Neuer Termin“ im Kontextmenü die Uhrzeit kennt.
    @State private var zeigerMinuten: Double = 9 * 60

    /// Wo das Fenster „Neuer Termin“ an der Spalte hängt: bei der Uhrzeit des Entwurfs.
    private var entwurfLage: CGFloat {
        guard let entwurf = model.entwurf else { return 0.375 }
        return CGFloat(Tagesraster.minuten(entwurf.beginn, model.kalender) / (24 * 60))
    }

    var body: some View {
        GeometryReader { platz in
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    ForEach(0..<24, id: \.self) { _ in
                        Rectangle().fill(.separator).frame(height: 1)
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                }
                ForEach(platziert) { p in
                    TerminBlock(platzierung: p, lage: lage)
                        .frame(width: max(platz.size.width / CGFloat(p.spalten) - 2, 0),
                               height: CGFloat(max(p.dauer, Tagesraster.mindestDauer)) / 60 * StundenAnsicht.stunde - 2)
                        .padding(.leading, platz.size.width * CGFloat(p.spalte) / CGFloat(p.spalten))
                        .padding(.top, CGFloat(p.oben) / 60 * StundenAnsicht.stunde)
                }
                if istHeute {
                    // Jede Minute neu, solange die Ansicht zu sehen ist.
                    TimelineView(.everyMinute) { zeit in
                        Rectangle().fill(Color.red).frame(height: 2)
                            .padding(.top, CGFloat(Tagesraster.minuten(zeit.date, model.kalender)) / 60 * StundenAnsicht.stunde)
                    }
                    .accessibilityHidden(true)
                }
            }
        }
        .frame(height: StundenAnsicht.stunde * 24)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .leading) { Rectangle().fill(.separator).frame(width: 1) }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            // Nur bei einer neuen Viertelstunde merken, nicht bei jeder Bewegung neu zeichnen.
            if case .active(let punkt) = phase {
                let viertel = (Double(punkt.y / StundenAnsicht.stunde * 60) / 15).rounded(.down) * 15
                if viertel != zeigerMinuten { zeigerMinuten = viertel }
            }
        }
        .contextMenu {
            NeuBefehle(tag: tag, minuten: zeigerMinuten)
        }
        .popover(isPresented: Binding(
            get: { model.ansicht != .monat && model.entwurfAm(tag) },
            set: { if !$0 { model.entwurf = nil } }),
                 attachmentAnchor: .point(UnitPoint(x: 0.5, y: entwurfLage)), arrowEdge: .trailing) {
            TerminFormular()
        }
    }
}

/// Wo eine Tagesspalte steht: ihre Nummer, wie viele Tage zu sehen sind, wie breit eine Spalte ist.
struct SpaltenLage {
    let index: Int
    let anzahl: Int
    let breite: CGFloat
}

/// Ein Termin im Stundenraster: farbige Fläche mit Titel und Uhrzeit. Ziehen ändert Tag und Uhrzeit;
/// Escape bricht ab, außerhalb der sichtbaren Tage springt er zurück.
private struct TerminBlock: View {
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    let platzierung: Platzierung
    let lage: SpaltenLage
    @GestureState private var zug: CGSize = .zero
    @State private var abgebrochen = false
    @State private var escapeWache: Any?
    private var termin: Termin { platzierung.termin }

    /// Der Weg, um den der Termin gerade verschoben gezeigt wird (beim Ziehen, oder für ein Bild).
    private var weg: CGSize {
        if let vorschau = model.ziehVorschau, vorschau.id == termin.id { return vorschau.weg }
        return abgebrochen ? .zero : zug
    }
    private var zieht: Bool { weg != .zero }

    /// Neuer Beginn nach dem Weg; nil außerhalb der sichtbaren Tage oder des Tages (zurückspringen).
    private func neuerBeginn(_ weg: CGSize) -> Date? {
        let tage = lage.anzahl > 1 ? Int((weg.width / lage.breite).rounded()) : 0
        guard (0..<lage.anzahl).contains(lage.index + tage) else { return nil }
        return Verschieben.zielBeginn(termin, tage: tage, minuten: Double(weg.height / StundenAnsicht.stunde * 60),
                                      kalender: model.kalender)
    }

    /// „10:15 – 11:15“ während des Ziehens, oder warum es so nicht geht.
    private var zielText: String {
        guard let beginn = neuerBeginn(weg) else { return String(localized: "zurück") }
        guard let ziel = Verschieben.aufZeit(termin, beginn, kalender: model.kalender) else { return String(localized: "über Mitternacht") }
        return ziel.zeitspanne
    }

    /// Ab dieser Dauer (Minuten) passt die Uhrzeit unter den Titel.
    private static let mitUhrzeitAb: Double = 45

    private var zeit: String { termin.zeitspanne }

    /// Beim ersten Zug: Escape beobachten, solange gezogen wird.
    private func beginneZiehen() {
        guard model.ziehenderTermin != termin.id else { return }
        model.ziehenderTermin = termin.id
        abgebrochen = false
        escapeWache = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { ereignis in
            guard ereignis.keyCode == 53 else { return ereignis } // Escape
            abgebrochen = true
            return nil
        }
    }

    private func beendeZiehen() {
        if let wache = escapeWache { NSEvent.removeMonitor(wache) }
        escapeWache = nil
        abgebrochen = false
        if model.ziehenderTermin == termin.id { model.ziehenderTermin = nil }
    }

    /// „Teamrunde, 9:00 bis 10:00 Uhr“
    private var vorlesen: String {
        let von = termin.beginn.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: .tagwerk))
        let bis = termin.ende.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: .tagwerk))
        return String(localized: "\(termin.artVorlesen)\(termin.titel), \(von) bis \(bis) Uhr")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                if let symbol = termin.art.symbol { Image(systemName: symbol).accessibilityHidden(true) }
                Text(termin.titel).fontWeight(.medium).lineLimit(platzierung.dauer < Self.mitUhrzeitAb ? 1 : 2)
            }
            if !(platzierung.dauer < Self.mitUhrzeitAb) {
                Text(zeit).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
        }
        .font(.caption)
        .padding(.horizontal, Space.xs)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(termin.farbeSwiftUI.opacity(0.2), in: RoundedRectangle(cornerRadius: 4))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2).fill(termin.farbeSwiftUI).frame(width: 4)
        }
        .overlay {
            if model.ausgewaehlterTermin == termin.id {
                RoundedRectangle(cornerRadius: 4).strokeBorder(.tint, lineWidth: 2)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if zieht {
                Text(zielText)
                    .font(.caption2.monospacedDigit())
                    .padding(.horizontal, Space.xs)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 4))
            }
        }
        .opacity(zieht ? 0.85 : 1)
        .offset(weg) // grid: ok folgt der Maus beim Ziehen
        .zIndex(zieht ? 1 : 0)
        .onTapGesture(count: 2) { model.bearbeiten(termin.id) }
        .onTapGesture { model.ausgewaehlterTermin = termin.id }
        .terminBearbeitung(termin)
        .gesture(
            DragGesture(minimumDistance: 4)
                .updating($zug) { wert, zustand, _ in zustand = wert.translation }
                .onChanged { _ in beginneZiehen() }
                .onEnded { wert in
                    let warAbgebrochen = abgebrochen
                    beendeZiehen()
                    guard !warAbgebrochen else { return }
                    model.ausgewaehlterTermin = termin.id
                    guard let beginn = neuerBeginn(wert.translation) else { return }
                    model.verschieben(termin.id, neuerBeginn: beginn, undo: undoManager)
                }
        )
        .onDisappear { beendeZiehen() }
        .help("\(termin.titel), \(zeit)")
        .focusable()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(vorlesen)
    }
}

extension Termin {
    /// „9:00 – 10:00“
    var zeitspanne: String {
        "\(beginn.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: .tagwerk))) – \(ende.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: .tagwerk)))"
    }
}
