import SwiftUI
import UniformTypeIdentifiers
import TagwerkKit

/// Die Suche über Termine, Aufgaben, Notizen und Wiki-Seiten (S-016, S-018, S-081): Suchfeld in der Werkzeugleiste,
/// Treffer im Arbeitsfenster.
@Observable
final class SuchModell {
    /// Was im Suchfeld steht. Nicht leer: das Arbeitsfenster zeigt die Treffer.
    var text = "" {
        didSet { if aktiv != !oldValue.trimmingCharacters(in: .whitespaces).isEmpty { veraltet() } }
    }
    /// Ob das Suchfeld den Fokus hat; ⌘F setzt es, das Feld meldet es zurück.
    var fokus = false
    /// Die Termine ein Jahr zurück bis ein Jahr voraus, einmal je Suche und nach jeder Änderung neu geholt.
    private(set) var termine: [Termin] = []
    /// Zählt, wie oft die Termine neu geholt werden müssen (Suche beginnt, Kalender geändert, Zugriff neu).
    private(set) var version = 0
    private(set) var bereich = Suche.zeitraum(jetzt: .now)

    var aktiv: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Nach einer Änderung im Kalender (`AppModel.laden`): beim nächsten Blick neu holen.
    func veraltet() { version += 1 }

    /// Holt die Termine des Suchbereichs; ohne Zugriff bleiben sie leer.
    func termineHolen(aus speicher: KalenderSpeicher, kalenderErlaubt: Bool) {
        guard aktiv else { return }
        bereich = Suche.zeitraum(jetzt: .now)
        termine = kalenderErlaubt ? ((try? speicher.termine(von: bereich.start, bis: bereich.end)) ?? []) : []
    }

    func treffer(aufgaben: [Aufgabe], notizen: [NotizInfo] = [], wiki: [WikiSuchseite] = []) -> Suchtreffer {
        Suche.treffer(text, termine: termine, aufgaben: aufgaben, notizen: notizen, wiki: wiki, bereich: bereich)
    }

    /// S-082: die in den Treffern gewählte Datei (Ablage > Übersicht) und die Datei, die die Übersicht gerade zeigt.
    var gewaehlteDatei: String? {
        didSet { MenuState.shared.dateiGewaehlt = gewaehlteDatei != nil }
    }
    var vorschau: URL?

    /// Nach dem Öffnen eines Treffers: Feld leer und ohne Fokus, die Seite des Treffers ist zu sehen.
    func beenden() {
        text = ""
        fokus = false
        gewaehlteDatei = nil
    }
}

/// Ein Treffer in der Liste; die Kennung trägt die Art, damit Termin und Aufgabe nie verwechselt werden.
enum Treffer: Hashable {
    case termin(String)
    case aufgabe(String)
    case notiz(UUID)
    /// S-081: eine Wiki-Seite (Pfad im Wiki-Ordner).
    case wiki(String)
    /// S-082: eine Datei im Wiki-Ordner außerhalb von `wiki/` (Pfad im Wiki-Ordner).
    case datei(String)
}

extension AppModel {
    /// Die Treffer für das, was im Suchfeld steht; Aufgaben nur mit Zugriff.
    var suchtreffer: Suchtreffer {
        suche.treffer(aufgaben: zugriff[.erinnerungen] == .erlaubt ? aufgaben : [], notizen: notizen.liste,
                      wiki: suche.aktiv ? wiki.suchseiten : [])
    }

    /// Öffnet einen Treffer (Termin im Kalender, Aufgabe in den Aufgaben, Notiz in den Notizen, Wiki-Seite im Wiki) und
    /// beendet die Suche.
    func oeffne(_ treffer: Treffer) {
        let gefunden = suchtreffer
        switch treffer {
        case .termin(let id):
            if let termin = gefunden.termine.first(where: { $0.id == id }) { oeffne(termin: termin) }
        case .aufgabe(let id):
            if let aufgabe = gefunden.aufgaben.first(where: { $0.id == id }) { oeffne(aufgabe: aufgabe) }
        case .notiz(let id):
            if let notiz = gefunden.notizen.first(where: { $0.id == id }) { oeffne(notiz: notiz) }
        case .wiki(let pfad):
            if let seite = gefunden.wiki.first(where: { $0.pfad == pfad }) { oeffne(wikiTreffer: seite, gesucht: suche.text) }
        case .datei(let pfad):
            // Eine Seite, die das Wiki zeigen kann (der Eingang unter `raw/`), im Wiki; sonst öffnet ein anderes Programm
            // die Datei und die Suche bleibt, um weitere zu öffnen.
            if wiki.wiki?.texte[pfad] != nil {
                sidebar = .wiki
                wiki.graph.schliessen()
                MenuState.shared.wikiGraphOffen = false
                wiki.gewaehlt = pfad
            } else {
                wiki.dateien.oeffnen(pfad)
                return
            }
        }
        suche.beenden()
    }

    /// Return im Suchfeld: der erste Treffer; eine Wiki-Seite, die genau so heißt, vor allem anderen.
    func erstenSuchtrefferOeffnen() {
        let gefunden = suchtreffer
        if let genau = gefunden.wiki.first(where: { $0.art == .titel && Suche.gleich($0.titel, suche.text) }) {
            oeffne(.wiki(genau.pfad))
        } else if let termin = gefunden.termine.first { oeffne(.termin(termin.id)) }
        else if let aufgabe = gefunden.aufgaben.first { oeffne(.aufgabe(aufgabe.id)) }
        else if let notiz = gefunden.notizen.first { oeffne(.notiz(notiz.id)) }
        else if let seite = gefunden.wiki.first { oeffne(.wiki(seite.pfad)) }
        else if let datei = dateiSuchtreffer.first { oeffne(.datei(datei.pfad)) }
    }

    /// S-082: die gefundenen Dateien, nur für genau den Text im Suchfeld (nie Treffer einer früheren Eingabe).
    var dateiSuchtreffer: [Dateitreffer] {
        suche.aktiv ? wiki.dateien.treffer(fuer: suche.text) : []
    }

    /// S-082: Ablage > Übersicht, Leertaste: die gewählte Datei in der Übersicht (Quick Look) zeigen oder sie wieder schließen.
    func dateiVorschauUmschalten() {
        guard suche.vorschau == nil else { return suche.vorschau = nil }
        guard let pfad = suche.gewaehlteDatei, let url = wiki.dateien.adresse(pfad) else { return }
        suche.vorschau = url
    }

    /// S-081: die Seite im Wiki zeigen und zur Fundstelle springen; beim Bearbeiten derselben Seite zur Zeile im Editor.
    func oeffne(wikiTreffer treffer: WikiTreffer, gesucht: String) {
        sidebar = .wiki
        wiki.graph.schliessen()
        MenuState.shared.wikiGraphOffen = false
        wiki.gewaehlt = treffer.pfad
        guard wiki.gewaehlt == treffer.pfad, treffer.art == .text else { return }
        if wiki.bearbeitet {
            // Der Entwurf kann sich gegenüber der Platte verschoben haben: die Zeile in ihm suchen.
            let einfach = Suche.einfach(gesucht)
            if let zeile = wiki.entwurf.components(separatedBy: "\n").firstIndex(where: { Suche.einfach($0).contains(einfach) }) {
                wiki.sprungZeile = zeile
            }
        } else if let zeile = treffer.zeile, let text = wiki.wiki?.texte[treffer.pfad],
                  let block = Wikisuche.block(zeile, in: text) {
            wiki.sprungBlock = block
        }
    }
}

/// Die Treffer an der Stelle der Seite.
struct SuchErgebnisse: View {
    /// Zwei Textzeilen; fest, damit die Liste Zeilen, die nachträglich kommen, nicht zu flach anlegt.
    static let zeile: CGFloat = 36
    @Environment(AppModel.self) private var model
    @State private var auswahl: Treffer?

    var body: some View {
        let suche = model.suche
        let gefunden = model.suchtreffer
        let dateien = model.wiki.dateien
        let dateiTreffer = model.dateiSuchtreffer
        Group {
            if gefunden.leer && dateiTreffer.isEmpty && !dateien.baut {
                VStack(spacing: Space.md) {
                    ContentUnavailableView.search(text: suche.text)
                    ForEach(hinweise, id: \.self) { Text($0).foregroundStyle(.secondary) }
                }
                .padding(.bottom, Space.section)
            } else {
                List(selection: $auswahl) {
                    if !gefunden.termine.isEmpty {
                        Section("Termine") {
                            ForEach(gefunden.termine) { termin in
                                TerminTreffer(termin: termin).tag(Treffer.termin(termin.id))
                            }
                        }
                    }
                    if !gefunden.aufgaben.isEmpty {
                        Section("Aufgaben") {
                            ForEach(gefunden.aufgaben) { aufgabe in
                                AufgabeTreffer(aufgabe: aufgabe).tag(Treffer.aufgabe(aufgabe.id))
                            }
                        }
                    }
                    if !gefunden.notizen.isEmpty {
                        Section("Notizen") {
                            ForEach(gefunden.notizen) { notiz in
                                NotizTreffer(notiz: notiz, stelle: Suche.stelle(suche.text, in: notiz))
                                    .tag(Treffer.notiz(notiz.id))
                            }
                        }
                    }
                    if !gefunden.wiki.isEmpty {
                        Section("Wiki") {
                            ForEach(gefunden.wiki) { seite in
                                WikiTrefferZeile(treffer: seite, gesucht: suche.text,
                                                 thema: WikiSchnellOeffnenBlatt.thema(seite.pfad, wiki: model.wiki))
                                    .tag(Treffer.wiki(seite.pfad))
                            }
                        }
                    }
                    // S-082: Dateien im Wiki-Ordner; während der Index gebaut wird, steht der Fortschritt oben.
                    if !dateiTreffer.isEmpty || dateien.baut {
                        Section("Dateien") {
                            if case .baut(let fertig, let gesamt) = dateien.stand {
                                DateiIndexFortschritt(fertig: fertig, gesamt: gesamt).selectionDisabled()
                            }
                            ForEach(dateiTreffer) { datei in
                                DateiTrefferZeile(treffer: datei, gesucht: suche.text).tag(Treffer.datei(datei.pfad))
                            }
                        }
                    }
                    ForEach(hinweise, id: \.self) { hinweis in
                        Text(hinweis).foregroundStyle(.secondary).selectionDisabled()
                    }
                }
                // Doppelklick oder Return öffnet den gewählten Treffer; eine Datei hat im Rechtsklick, was der Finder hat.
                .contextMenu(forSelectionType: Treffer.self) { treffer in
                    if case .datei(let pfad)? = treffer.first, treffer.count == 1 {
                        Button("Öffnen") { model.oeffne(.datei(pfad)) }
                        Button("Übersicht") {
                            suche.gewaehlteDatei = pfad
                            suche.vorschau = dateien.adresse(pfad)
                        }
                        Button("Im Finder zeigen") { dateien.imFinderZeigen(pfad) }
                    }
                } primaryAction: { treffer in
                    if let erster = treffer.first { model.oeffne(erster) }
                }
                // Leertaste: Übersicht der gewählten Datei, wie im Finder.
                .onKeyPress(.space) {
                    guard case .datei? = auswahl else { return .ignored }
                    model.dateiVorschauUmschalten()
                    return .handled
                }
            }
        }
        // Neu holen, wenn die Suche beginnt, der Kalender sich ändert oder Zugriff dazukommt.
        .task(id: [suche.aktiv ? 1 : 0, suche.version, model.zugriff[.kalender] == .erlaubt ? 1 : 0]) {
            suche.termineHolen(aus: model.speicher, kalenderErlaubt: model.zugriff[.kalender] == .erlaubt)
        }
        // S-082: die Dateien kurz nach dem Tippen (der Index liegt auf der Platte).
        .task(id: suche.text) {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            await dateien.suchen(suche.text)
        }
        .onChange(of: auswahl) { _, neu in
            if case .datei(let pfad)? = neu { suche.gewaehlteDatei = pfad } else { suche.gewaehlteDatei = nil }
        }
        .onDisappear {
            suche.gewaehlteDatei = nil
            suche.vorschau = nil
        }
        // Im Prüflauf nie ein echtes Fenster der Übersicht (es nähme der Person den Fokus).
        .quickLookPreview(Store.isOverridden ? .constant(nil) : Binding(get: { suche.vorschau }, set: { suche.vorschau = $0 }))
        .navigationTitle("Suchen")
    }

    /// Warum eine Gruppe fehlt.
    private var hinweise: [String] {
        var liste: [String] = []
        if model.zugriff[.kalender] != .erlaubt { liste.append(String(localized: "Termine sucht Mothership erst, wenn es deinen Kalender lesen darf.")) }
        if model.zugriff[.erinnerungen] != .erlaubt { liste.append(String(localized: "Aufgaben sucht Mothership erst, wenn es deine Erinnerungen lesen darf.")) }
        if model.wiki.zustand != .bereit { liste.append(String(localized: "Wiki-Seiten sucht Mothership, sobald ein Wiki-Ordner gewählt ist.")) }
        return liste
    }
}

private struct TerminTreffer: View {
    let termin: Termin

    private var wann: String {
        let tag = termin.beginn.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(.tagwerk))
        return termin.ganztaegig ? String(localized: "\(tag), ganztägig") : String(localized: "\(tag), \(termin.beginn.uhrzeit) Uhr")
    }

    var body: some View {
        HStack(spacing: Space.sm) {
            Circle().fill(termin.farbeSwiftUI).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 0) {
                Text(termin.titel).lineLimit(1)
                Text([wann, termin.ort].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(minHeight: SuchErgebnisse.zeile, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Termin \(termin.titel), \(wann)")
    }
}

private struct AufgabeTreffer: View {
    let aufgabe: Aufgabe

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: aufgabe.erledigt ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(aufgabe.erledigt ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(aufgabe.titel).lineLimit(1).strikethrough(aufgabe.erledigt)
                let datum = aufgabe.faellig.map { $0.formatted(.dateTime.day().month(.wide).year().locale(.tagwerk)) }
                Text([datum, aufgabe.liste].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(minHeight: SuchErgebnisse.zeile, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(aufgabe.erledigt ? String(localized: "Aufgabe \(aufgabe.titel), erledigt") : String(localized: "Aufgabe \(aufgabe.titel)"))
    }
}

private struct NotizTreffer: View {
    let notiz: NotizInfo
    /// Die Stelle mit dem Gesuchten, wenn es im Text steht.
    let stelle: String?

    private var datum: String { notiz.geaendert.formatted(.dateTime.day().month(.wide).year().locale(.tagwerk)) }
    private var datumKurz: String { notiz.geaendert.formatted(.dateTime.day().month(.wide).locale(.tagwerk)) }

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: "note.text").foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(notiz.titel).lineLimit(1)
                // Die Stelle mit dem Wort, sonst das Datum.
                Text(stelle ?? datum)
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(minHeight: SuchErgebnisse.zeile, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stelle.map { String(localized: "Notiz \(notiz.titel), geändert \(datumKurz), \($0)") }
                            ?? String(localized: "Notiz \(notiz.titel), geändert \(datumKurz)"))
    }
}

/// S-081: eine Wiki-Seite in den Treffern: Titel, darunter die Fundstelle (das Gesuchte fett) oder das Thema.
private struct WikiTrefferZeile: View {
    let treffer: WikiTreffer
    let gesucht: String
    let thema: String

    private var zweite: String {
        switch treffer.art {
        case .titel: thema.isEmpty ? String(localized: "Wiki") : thema
        case .tag: String(localized: "Tag: \(treffer.stelle ?? "")")
        case .text: treffer.stelle ?? (thema.isEmpty ? String(localized: "Wiki") : thema)
        }
    }

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: "books.vertical").foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(Self.markiert(treffer.titel, gesucht)).lineLimit(1)
                Text(Self.markiert(zweite, gesucht))
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(minHeight: SuchErgebnisse.zeile, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Wiki-Seite \(treffer.titel), \(zweite)"))
    }

    /// Das Gesuchte fett, wie die Suche vergleicht (Groß und klein, Akzente, Umschreibungen wie „oe“ für „ö“).
    static func markiert(_ text: String, _ gesucht: String) -> AttributedString {
        var ergebnis = AttributedString(text)
        guard let bereich = Wikisuche.fundstelle(gesucht, in: text),
              let von = AttributedString.Index(bereich.lowerBound, within: ergebnis),
              let bis = AttributedString.Index(bereich.upperBound, within: ergebnis) else { return ergebnis }
        ergebnis[von..<bis].inlinePresentationIntent = .stronglyEmphasized
        return ergebnis
    }
}

/// S-082: eine Datei in den Treffern: Name, darunter die Fundstelle (das Gesuchte fett) oder der Ordner.
private struct DateiTrefferZeile: View {
    let treffer: Dateitreffer
    let gesucht: String

    private var zweite: String { treffer.stelle ?? (treffer.ordner.isEmpty ? String(localized: "Wiki-Ordner") : treffer.ordner) }

    var body: some View {
        HStack(spacing: Space.sm) {
            // Das Symbol nach der Art der Datei (ohne die Datei zu lesen), so breit wie die Symbole der anderen Gruppen.
            Image(systemName: "books.vertical").hidden()
                .overlay {
                    Image(nsImage: NSWorkspace.shared.icon(for: UTType(filenameExtension: (treffer.pfad as NSString).pathExtension) ?? .data))
                        .resizable()
                        .frame(width: 16, height: 16)
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(WikiTrefferZeile.markiert(treffer.name, gesucht)).lineLimit(1)
                Text(Self.markiert(zweite, gesucht))
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(minHeight: SuchErgebnisse.zeile, alignment: .leading)
        .help(treffer.pfad)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Datei \(treffer.name), \(zweite)"))
    }

    /// Das Gesuchte fett; bei mehreren Wörtern das erste, das vorkommt.
    static func markiert(_ text: String, _ gesucht: String) -> AttributedString {
        let woerter = [gesucht] + gesucht.split(separator: " ").map(String.init)
        guard let wort = woerter.first(where: { Wikisuche.fundstelle($0, in: text) != nil }) else { return AttributedString(text) }
        return WikiTrefferZeile.markiert(text, wort)
    }
}

/// S-082: der Index wird gebaut: wie weit, ohne die Liste zu sperren.
private struct DateiIndexFortschritt: View {
    let fertig: Int
    let gesamt: Int

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: "books.vertical").hidden()
                .overlay { ProgressView().controlSize(.small) }
            Text(gesamt == 0 ? String(localized: "Mothership schaut, welche Dateien neu sind …")
                 : String(localized: "Dateien werden gelesen: \(fertig) von \(gesamt)"))
                .font(.callout).foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(minHeight: SuchErgebnisse.zeile, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
