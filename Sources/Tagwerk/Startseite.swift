import SwiftUI
import TagwerkKit
import UniformTypeIdentifiers

/// Die Daten der Startseite: die Termine des laufenden Monats, unabhängig davon, welchen Monat der Kalender zeigt.
@Observable
final class StartseitenModell {
    let kalender = Monatsraster.kalender()
    /// Ort und Wetter (S-015).
    let wetter: WetterModell
    /// Festplatte, Arbeitsspeicher, Prozessor (S-013).
    let system = SystemanzeigeModell()
    init(pforte: Internetpforte) {
        wetter = WetterModell(pforte: pforte)
    }

    /// Vom `AppModel` beim Laden gesetzt.
    var termine: [Termin] = []

    /// Die Termine des laufenden Monats: schon geladen, wenn der Kalender ihn zeigt, sonst eigens geholt.
    func monatsTermine(aus quelle: KalenderSpeicher, geladen: [Termin], bereich: DateInterval) -> [Termin] {
        let jetzt = Monatsraster.zeitraum(monat: .now, kalender: kalender)
        return jetzt == bereich ? geladen : ((try? quelle.termine(von: jetzt.start, bis: jetzt.end)) ?? [])
    }

    /// Für das Widget „Heute“.
    var heute: [Termin] { Monatsraster.termineAm(Monatsraster.tag(.now, kalender: kalender), aus: termine) }

    /// Für das Widget „Monatsübersicht“.
    var monat: [RasterTag] { Monatsraster.tage(monat: .now, termine: termine, kalender: kalender) }

    // MARK: Reihenfolge (S-012)

    /// Die Widgets in der Reihenfolge der Person; bleibt nach einem Neustart erhalten.
    private(set) var reihenfolge: [WidgetArt] = Widgetreihe.laden(Preferences.string(.widgets))
    /// Das Widget, über dem gerade ein anderes gezogen wird.
    var ziel: WidgetArt?

    /// Setzt ein Widget an die Stelle `index`; Rückgängig stellt die alte Reihenfolge her.
    func verschieben(_ art: WidgetArt, an index: Int, undo: UndoManager?) {
        let neu = Widgetreihe.verschieben(reihenfolge, art, an: index)
        guard neu != reihenfolge else { return }
        setzen(neu, undo: undo)
    }

    /// Ein Platz nach vorne oder hinten; am Rand passiert nichts.
    func verschieben(_ art: WidgetArt, _ richtung: Richtung, undo: UndoManager?) {
        guard kann(art, richtung), let i = reihenfolge.firstIndex(of: art) else { return }
        verschieben(art, an: i + richtung.rawValue, undo: undo)
    }

    func kann(_ art: WidgetArt, _ richtung: Richtung) -> Bool { Widgetreihe.kann(reihenfolge, art, richtung) }

    private func setzen(_ neu: [WidgetArt], undo: UndoManager?) {
        let vorher = reihenfolge
        reihenfolge = neu
        Preferences.save(Widgetreihe.text(neu), for: .widgets)
        undo?.registerUndo(withTarget: self) { [weak undo] modell in modell.setzen(vorher, undo: undo) }
        undo?.setActionName(String(localized: "Widget verschieben"))
    }
}

extension AppModel {
    /// Öffnet einen Termin der Startseite im Kalender an seinem Tag und wählt ihn.
    func oeffne(termin: Termin) {
        zeige(termin.beginn)
        ausgewaehlterTermin = termin.id
    }

    /// Öffnet eine Aufgabe der Startseite auf der Seite Aufgaben und wählt sie.
    func oeffne(aufgabe: Aufgabe) {
        sidebar = .aufgaben
        ausgewaehlteAufgabe = aufgabe.id
    }

    /// Öffnet einen Tag der Monatsübersicht in der Ansicht Tag, damit seine Termine gleich zu sehen sind.
    func oeffne(tag: Date) {
        zeigeAnsicht(.heute)
        zeige(tag)
    }

    /// Für das Widget „Dringend“.
    var dringendeAufgaben: [Aufgabe] { Dringend.aufgaben(aufgaben, jetzt: .now, kalender: kalender) }
}

extension WidgetArt {
    var titel: String {
        switch self {
        case .heute: String(localized: "Heute")
        case .dringend: String(localized: "Dringend")
        case .wetter: String(localized: "Wetter")
        case .monat: String(localized: "Monatsübersicht")
        case .system: String(localized: "Systemanzeige")
        case .notizen: String(localized: "Letzte Notizen")
        case .morgen: String(localized: "Morgenüberblick")
        }
    }

    var symbol: String {
        switch self {
        case .heute: "calendar.day.timeline.left"
        case .dringend: "exclamationmark.circle"
        case .wetter: "cloud.sun"
        case .monat: "calendar"
        case .system: "gauge.with.dots.needle.33percent"
        case .notizen: "note.text"
        case .morgen: "sun.horizon"
        }
    }
}

/// Die Startseite: gleich große Widgets in einem Raster, das mit der Fensterbreite umbricht.
struct StartseiteView: View {
    @Environment(AppModel.self) private var model

    /// Alle Widgets sind gleich groß, mit fester Breite auf dem 4-Punkt-Raster.
    static let hoehe: CGFloat = 248
    static let breite: CGFloat = 300

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.breite, maximum: Self.breite), spacing: Space.lg, alignment: .top)],
                      alignment: .leading, spacing: Space.lg) {
                ForEach(model.startseite.reihenfolge) { art in
                    WidgetKarte(art: art, hervorgehoben: model.startseite.ziel == art) { inhalt(art) }
                        .gridProbe("widget-\(art.rawValue)", area: "startseite", edge: nil)
                        .modifier(WidgetVerschieben(art: art))
                }
            }
            .padding(Space.margin)
            .gridArea("startseite")
        }
        .contextMenu { NeuBefehle() }
    }

    @ViewBuilder
    private func inhalt(_ art: WidgetArt) -> some View {
        switch art {
        case .heute: HeuteWidget()
        case .dringend: DringendWidget()
        case .wetter: WetterWidget(wetterModell: model.startseite.wetter)
        case .monat: MonatsWidget()
        case .system: SystemWidget(modell: model.startseite.system)
        case .notizen: LetzteNotizenWidget()
        case .morgen: MorgenWidget()
        }
    }
}

/// Der Rahmen eines Widgets: Titel mit Symbol, darunter der Inhalt; alle gleich groß.
struct WidgetKarte<Inhalt: View>: View {
    let art: WidgetArt
    /// Ein anderes Widget wird gerade über dieses gezogen.
    var hervorgehoben = false
    @ViewBuilder var inhalt: () -> Inhalt

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Label(art.titel, systemImage: art.symbol)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            inhalt()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(Space.lg)
        .frame(maxWidth: .infinity, minHeight: StartseiteView.hoehe, maxHeight: StartseiteView.hoehe, alignment: .topLeading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(hervorgehoben ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: hervorgehoben ? 3 : 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(art.titel)
    }
}

/// Was beim Ziehen eines Widgets mitwandert. Eigene Art, damit andere Programme es nicht annehmen
/// und Mothership keinen fremden Text als Widget nimmt.
struct WidgetZug: Codable, Transferable {
    let art: WidgetArt

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .tagwerkWidget)
    }
}

extension WidgetArt: Codable {}

extension UTType {
    /// In Info.plist unter UTExportedTypeDeclarations angemeldet.
    nonisolated static let tagwerkWidget = UTType(exportedAs: "com.tagwerk.mac.widget")
}

/// Rechtsklick im Arbeitsfenster (Brief): Neuer Termin, Neue Aufgabe, Neue Notiz, überall gleich. `tag` und
/// `minuten` kommen von der Stelle, an der geklickt wurde (Tag im Monat, Uhrzeit in Woche und Tag).
struct NeuBefehle: View {
    @Environment(AppModel.self) private var model
    var tag: Date?
    var minuten: Double?

    var body: some View {
        Button("Neuer Termin") { model.neuerTermin(tag: tag ?? .now, minuten: minuten) }
        Button("Neue Aufgabe") { model.neueAufgabe(tag: tag) }
        Button("Neue Notiz") { model.neueNotiz() }
    }
}

/// Ein Widget verschieben: ziehen, Rechtsklick oder VoiceOver-Aktion (S-012).
private struct WidgetVerschieben: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var wenigBewegung
    let art: WidgetArt

    /// Jede Art zu verschieben bewegt gleich; ohne Bewegung, wenn „Bewegung reduzieren“ an ist.
    private func bewegen(_ aenderung: () -> Void) {
        withAnimation(wenigBewegung ? nil : .snappy, aenderung)
    }

    func body(content: Content) -> some View {
        let startseite = model.startseite
        content
            .draggable(WidgetZug(art: art))
            .dropDestination(for: WidgetZug.self) { zuege, _ in
                guard let zug = zuege.first, let ziel = startseite.reihenfolge.firstIndex(of: art) else { return false }
                bewegen { startseite.verschieben(zug.art, an: ziel, undo: Hauptfenster.undo) }
                return true
            } isTargeted: { drueber in
                if drueber { startseite.ziel = art } else if startseite.ziel == art { startseite.ziel = nil }
            }
            .contextMenu {
                ForEach([Richtung.nachVorne, .nachHinten], id: \.self) { richtung in
                    Button(richtung.titel) { bewegen { startseite.verschieben(art, richtung, undo: Hauptfenster.undo) } }
                        .disabled(!startseite.kann(art, richtung))
                }
                Divider()
                NeuBefehle()
            }
            .accessibilityActions {
                ForEach([Richtung.nachVorne, .nachHinten], id: \.self) { richtung in
                    if startseite.kann(art, richtung) {
                        Button(richtung.titel) { bewegen { startseite.verschieben(art, richtung, undo: Hauptfenster.undo) } }
                    }
                }
            }
    }
}

extension Richtung {
    var titel: String { self == .nachVorne ? String(localized: "Nach vorne") : String(localized: "Nach hinten") }
}

/// Wie viele Einträge ein Widget zeigt; der Rest steht hinter „und n weitere“.
private let widgetZeilen = 5

/// Ein leeres Widget: Apples Darstellung für leere Bereiche, in klein.
private struct WidgetLeer: View {
    let text: String
    let symbol: String

    var body: some View {
        ContentUnavailableView(text, systemImage: symbol)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Ohne Zugriff: ein Satz und der Weg zur Seite mit der Frage.
private struct OhneZugriff: View {
    @Environment(AppModel.self) private var model
    let quelle: Datenquelle

    var body: some View {
        let seite: SidebarItem = quelle == .kalender ? .kalender : .aufgaben
        ContentUnavailableView {
            Label(quelle.fehltTitel, systemImage: "lock")
        } actions: {
            Button("Zugriff erlauben…") { model.sidebar = seite }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// „und 3 weitere“ unter einem Widget, öffnet die ganze Seite.
private struct Weitere: View {
    let anzahl: Int
    let oeffnen: () -> Void

    var body: some View {
        if anzahl > 0 {
            Button("und \(anzahl) weitere", action: oeffnen)
                .buttonStyle(.link)
                .font(.callout)
        }
    }
}

struct HeuteWidget: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let termine = model.startseite.heute
        if model.zugriff[.kalender] != .erlaubt {
            OhneZugriff(quelle: .kalender)
        } else if termine.isEmpty {
            WidgetLeer(text: String(localized: "Heute keine Termine"), symbol: "calendar")
        } else {
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(termine.prefix(widgetZeilen)) { termin in
                    let zeit = termin.ganztaegig ? String(localized: "ganztägig") : termin.beginn.uhrzeit
                    Button { model.oeffne(termin: termin) } label: {
                        HStack(spacing: Space.sm) {
                            TerminPunkt(termin: termin)
                            Text(zeit).monospacedDigit().foregroundStyle(.secondary)
                            Text(termin.titel).lineLimit(1).help(termin.titel)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Self.vorlesen(termin, zeit: zeit))
                }
                Weitere(anzahl: termine.count - widgetZeilen) {
                    model.zeigeAnsicht(.heute)
                    model.zuHeute()
                }
            }
        }
    }

    /// „Termin Zahnarzt, 9:00 Uhr“; andere Arten nennen sich selbst („Geburtstag: Anna, ganztägig“).
    static func vorlesen(_ termin: Termin, zeit: String) -> String {
        let wann = termin.ganztaegig ? zeit : String(localized: "\(zeit) Uhr")
        return termin.art == .termin ? String(localized: "Termin \(termin.titel), \(wann)")
                                     : String(localized: "\(termin.artVorlesen)\(termin.titel), \(wann)")
    }
}

struct DringendWidget: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let aufgaben = model.dringendeAufgaben
        if model.zugriff[.erinnerungen] != .erlaubt {
            OhneZugriff(quelle: .erinnerungen)
        } else if aufgaben.isEmpty {
            WidgetLeer(text: String(localized: "Nichts Dringendes"), symbol: "checkmark.circle")
        } else {
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(aufgaben.prefix(widgetZeilen)) { aufgabe in
                    let gruppe = Aufgabenliste.gruppe(aufgabe, jetzt: .now, kalender: model.kalender)
                    Button { model.oeffne(aufgabe: aufgabe) } label: {
                        HStack(spacing: Space.sm) {
                            if aufgabe.dringlichkeit != .keine {
                                Text(aufgabe.dringlichkeit.zeichen).fontWeight(.semibold).foregroundStyle(.orange)
                            }
                            Text(aufgabe.titel).lineLimit(1).help(aufgabe.titel)
                            Spacer(minLength: Space.xs)
                            switch gruppe {
                            case .ueberfaellig:
                                Text("Überfällig").font(.callout).fontWeight(.medium).foregroundStyle(.red)
                            case .heute:
                                Text("Heute").font(.callout).foregroundStyle(.secondary)
                            default:
                                if let faellig = aufgabe.faellig {
                                    Text(faellig.formatted(.dateTime.day().month(.abbreviated).locale(.tagwerk)))
                                        .font(.callout).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel([String(localized: "Aufgabe \(aufgabe.titel)"), gruppe == .ueberfaellig ? String(localized: "überfällig") : nil,
                                         aufgabe.dringlichkeit == .keine ? nil : aufgabe.dringlichkeit.wort]
                        .compactMap { $0 }.joined(separator: ", "))
                }
                Weitere(anzahl: aufgaben.count - widgetZeilen) { model.sidebar = .aufgaben }
            }
        }
    }
}

struct MonatsWidget: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.zugriff[.kalender] != .erlaubt {
            OhneZugriff(quelle: .kalender)
        } else {
            let tage = model.startseite.monat
            let heute = model.kalender.startOfDay(for: .now)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(Date.now.formatted(.dateTime.month(.wide).year().locale(.tagwerk)))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        ForEach(Monatsraster.wochentage(model.kalender), id: \.self) { name in
                            Text(name.prefix(2)).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                        }
                    }
                    ForEach(0..<(tage.count / 7), id: \.self) { woche in
                        GridRow {
                            ForEach(tage[(woche * 7)..<(woche * 7 + 7)]) { tag in
                                MiniTag(tag: tag, istHeute: tag.datum == heute) { model.oeffne(tag: tag.datum) }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Ein Tag der Monatsübersicht: Zahl, darunter ein Punkt, wenn Termine sind.
private struct MiniTag: View {
    let tag: RasterTag
    let istHeute: Bool
    let oeffnen: () -> Void

    var body: some View {
        Button(action: oeffnen) {
            VStack(spacing: 0) {
                TagesZahl(tag: tag.datum, istHeute: istHeute, imMonat: tag.imMonat, groesse: 20, schrift: .caption)
                Circle()
                    .fill(tag.termine.isEmpty ? Color.clear : Color.secondary)
                    .frame(width: 4, height: 4)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tag.termine.isEmpty ? tag.datum.tagMitWochentag
                                                : String(localized: "\(tag.datum.tagMitWochentag), mit Terminen"))
    }
}

extension Date {
    /// „9:00“, immer deutsch.
    var uhrzeit: String { formatted(.dateTime.hour().minute().locale(.tagwerk)) }
}

/// Das Widget „Letzte Notizen“ (S-022): die fünf zuletzt benutzten Notizen, ein Klick öffnet sie.
struct LetzteNotizenWidget: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let notizen = Notizablage.zuletztGeoeffnet(model.notizen.liste, anzahl: 5)
        if notizen.isEmpty {
            ContentUnavailableView {
                Label("Noch keine Notizen", systemImage: "note.text")
            } actions: {
                Button("Neue Notiz") { model.neueNotiz() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(notizen) { notiz in
                    Button { model.oeffne(notiz: notiz) } label: {
                        HStack(spacing: Space.sm) {
                            Image(systemName: "note.text").foregroundStyle(.secondary)
                            Text(notiz.titel).lineLimit(1).help(notiz.titel)
                            Spacer(minLength: Space.xs)
                            // Das Datum, nach dem die Liste sortiert ist.
                            Text(Notizablage.tagWort(Notizablage.benutzt(notiz), jetzt: .now, kalender: model.kalender))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Notiz \(notiz.titel), zuletzt geöffnet \(Notizablage.tagWort(Notizablage.benutzt(notiz), jetzt: .now, kalender: model.kalender))")
                }
            }
        }
    }
}
