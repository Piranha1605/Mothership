import QuickLook
import SwiftUI
import TagwerkKit

/// S-056: die Seite E-Mail im Arbeitsfenster: links (oder im schmalen Fenster oben) die Liste, daneben (darunter) die Mail.
struct MailSeite: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let post = model.post
        Group {
            if model.mail.konten.isEmpty {
                ContentUnavailableView {
                    Label("Richte ein Postfach ein", systemImage: "envelope")
                } description: {
                    Text("Mothership zeigt deine Mails von Gmail, IONOS und anderen Anbietern. Füge dein erstes Postfach in den Einstellungen hinzu; das Passwort liegt im Schlüsselbund.")
                } actions: {
                    Button("Postfach hinzufügen…") {
                        model.settingsTab = .mail
                        openSettings()
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                MailAufteilung {
                    MailListe()
                    Rectangle().fill(Color(nsColor: .separatorColor))
                    MailLeser()
                }
            }
        }
        // Nie mehr Breite verlangen, als zwischen Seitenleiste und rechter Spalte da ist (FIXLOG 2026-12-01).
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .clipped()
        .hinweisUnten()
        .navigationTitle(post.titel)
        .navigationSubtitle(post.untertitel)
        .toolbar {
            // S-059, S-061, S-062: dieselben Befehle stehen im Menü E-Mail (mit Kürzeln) und im Rechtsklick der Liste.
            ToolbarItem {
                Button("Neue E-Mail", systemImage: "square.and.pencil") { post.neueMail() }
                    .disabled(model.mail.konten.isEmpty)
                    .help("Neue E-Mail (⌥⇧⌘N)")
            }
            ToolbarItem {
                Button("Antworten", systemImage: "arrowshape.turn.up.left") { Task { await post.antworten(alle: false) } }
                    .disabled(post.gewaehlterKopf == nil)
                    .help("Antworten (⌥⌘A)")
            }
            ToolbarItem {
                Button("Allen antworten", systemImage: "arrowshape.turn.up.left.2") { Task { await post.antworten(alle: true) } }
                    .disabled(post.gewaehlterKopf == nil)
                    .help("Allen antworten (⌃⌥⌘A)")
            }
            ToolbarItem {
                Button("Weiterleiten", systemImage: "arrowshape.turn.up.right") { Task { await post.weiterleiten() } }
                    .disabled(post.gewaehlterKopf == nil)
                    .help("Weiterleiten (⌃⌥⌘F)")
            }
            ToolbarItem {
                Button("Archivieren", systemImage: "archivebox") { post.ordnen(.archivieren) }
                    .disabled(post.gewaehlteKoepfe.isEmpty)
                    .help("Archivieren (⌃⌘A); ⌘Z nimmt es zurück")
            }
            ToolbarItem {
                Button("Löschen", systemImage: "trash") { post.ordnen(.loeschen) }
                    .disabled(post.gewaehlteKoepfe.isEmpty)
                    .help("In den Papierkorb des Postfachs (⌫); ⌘Z nimmt es zurück")
            }
            ToolbarItem { VerschiebenMenue() }
            ToolbarItem {
                Button("Aufgabe daraus machen", systemImage: "checklist") { Task { await model.aufgabeAusMail() } }
                    .disabled(post.gewaehlterKopf == nil)
                    .help("Aufgabe daraus machen (⌃⌘T); ⌘Z nimmt sie zurück")
            }
            ToolbarItem {
                Button("Neue E-Mails abrufen", systemImage: "arrow.clockwise") { Task { await post.abrufen() } }
                    .disabled(model.mail.konten.isEmpty || post.laedt)
                    .help("Ordner und Liste neu abrufen (⌃⇧⌘N)")
            }
            ToolbarItem {
                let gelesen = post.gewaehlterKopf?.gelesen ?? true
                Button(gelesen ? String(localized: "Als ungelesen markieren") : String(localized: "Als gelesen markieren"),
                       systemImage: gelesen ? "envelope.badge" : "envelope.open") { post.gelesenUmschalten() }
                    .disabled(post.gewaehlterKopf == nil)
                    .help(gelesen ? String(localized: "Als ungelesen markieren (⇧⌘U)") : String(localized: "Als gelesen markieren (⇧⌘U)"))
            }
            ToolbarItem {
                let markiert = post.gewaehlterKopf?.markiert ?? false
                Button(markiert ? String(localized: "Markierung entfernen") : String(localized: "Markieren"),
                       systemImage: markiert ? "flag.slash" : "flag") { post.markierenUmschalten() }
                    .disabled(post.gewaehlterKopf == nil)
                    .help(markiert ? String(localized: "Markierung entfernen (⇧⌘L)") : String(localized: "Markieren (⇧⌘L)"))
            }
        }
        .quickLookPreview(Binding(get: { post.quickLook }, set: { post.quickLook = $0 }))
    }
}

/// Liste und Mail: nebeneinander, solange das Arbeitsfenster breit genug ist (Liste höchstens 340 Punkt, sonst 40 Prozent),
/// im schmalen Fenster untereinander (Liste oben, 40 Prozent der Höhe). Verlangt nie eine Mindestbreite: sonst pendelt das
/// Fenster beim Ausmessen und die App stürzt ab (FIXLOG 2026-12-01). Drei Ansichten: Liste, Linie, Mail.
struct MailAufteilung: Layout {
    nonisolated static let schmal: CGFloat = 560
    nonisolated static let listeHoechstens: CGFloat = 340

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 800, height: 600))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let linie: CGFloat = 1
        if bounds.width >= Self.schmal {
            let liste = min(Self.listeHoechstens, (bounds.width * 0.4).rounded())
            let rest = max(0, bounds.width - liste - linie)
            subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: liste, height: bounds.height))
            subviews[1].place(at: CGPoint(x: bounds.minX + liste, y: bounds.minY), proposal: ProposedViewSize(width: linie, height: bounds.height))
            subviews[2].place(at: CGPoint(x: bounds.minX + liste + linie, y: bounds.minY), proposal: ProposedViewSize(width: rest, height: bounds.height))
        } else {
            let liste = (bounds.height * 0.4).rounded()
            let rest = max(0, bounds.height - liste - linie)
            subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: liste))
            subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.minY + liste), proposal: ProposedViewSize(width: bounds.width, height: linie))
            subviews[2].place(at: CGPoint(x: bounds.minX, y: bounds.minY + liste + linie), proposal: ProposedViewSize(width: bounds.width, height: rest))
        }
    }
}

/// Die Mails eines Ordners oder aller Eingänge, Unterhaltungen zusammen, neueste oben; beim Rollen ans Ende kommen mehr.
struct MailListe: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var post = model.post
        VStack(spacing: 0) {
            HStack(spacing: Space.sm) {
                Group {
                    if let suche = post.suche {
                        Text("Suche: „\(suche)“")
                    } else if post.zeilen.count == 1 {
                        Text("1 E-Mail")
                    } else {
                        Text("\(post.zeilen.count) E-Mails")
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                Spacer(minLength: 0)
                if post.laedt { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.sm)
            if !post.fehler.isEmpty {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Label(post.fehler.joined(separator: "\n"), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Erneut versuchen") { post.neuLadenStarten() }
                }
                .font(.callout)
                .padding(.horizontal, Space.lg)
                .padding(.bottom, Space.sm)
            }
            if post.zeilen.isEmpty {
                Group {
                    if post.laedt {
                        ProgressView()
                    } else if let suche = post.suche {
                        ContentUnavailableView.search(text: suche)
                    } else if post.fehler.isEmpty {
                        ContentUnavailableView("Keine E-Mails", systemImage: "tray", description: Text("In diesem Ordner liegt nichts."))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: $post.gewaehlt) {
                    OutlineGroup(post.zeilen, children: \.weitere) { zeile in
                        MailZeileAnsicht(zeile: zeile, mitPostfach: post.ort == .alleEingaenge && model.mail.konten.count > 1)
                            .tag(zeile.id)
                            // S-061: auf einen Ordner der Seitenleiste ziehen verschiebt (mit allen gewählten).
                            .draggable(zeile.id)
                    }
                    if post.mehrDa {
                        // Am Ende der Liste: lädt von selbst, sobald die Zeile zu sehen ist und gerade nichts lädt
                        // (auch nach einem Laden, das noch lief); nach einem Fehler nur auf Klick.
                        VStack(spacing: Space.xs) {
                            if post.laedtMehr {
                                ProgressView().controlSize(.small)
                            } else {
                                if let f = post.nachladeFehler {
                                    Text(f).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                                }
                                Button("Weitere E-Mails laden") { Task { await post.mehrLaden() } }
                                    .controlSize(.small)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .selectionDisabled()
                        .task(id: post.nachladeAnlass) {
                            // Eigene Aufgabe: die Zeile darf das Laden nicht abbrechen, wenn sie sich neu zeichnet.
                            if post.nachladeFehler == nil, !post.laedt, !post.laedtMehr { Task { await post.mehrLaden() } }
                        }
                    }
                }
                .contextMenu(forSelectionType: String.self) { ids in
                    if ids.count == 1, let id = ids.first, let kopf = post.koepfe.first(where: { $0.id == id }) {
                        Button("Antworten") { post.auswahl = id; Task { await post.antworten(alle: false) } }
                        Button("Allen antworten") { post.auswahl = id; Task { await post.antworten(alle: true) } }
                        Button("Weiterleiten") { post.auswahl = id; Task { await post.weiterleiten() } }
                        if post.istEntwurf(kopf) { Button("Entwurf öffnen") { Task { await post.entwurfOeffnen(kopf) } } }
                        Divider()
                        Button(kopf.gelesen ? String(localized: "Als ungelesen markieren") : String(localized: "Als gelesen markieren")) {
                            post.setzenEinreihen(kopf, gelesen: !kopf.gelesen)
                        }
                        Button(kopf.markiert ? String(localized: "Markierung entfernen") : String(localized: "Markieren")) {
                            post.setzenEinreihen(kopf, markiert: !kopf.markiert)
                        }
                        Button("Aufgabe daraus machen") { post.auswahl = id; Task { await model.aufgabeAusMail() } }
                        Divider()
                    }
                    if !ids.isEmpty {
                        Button("Archivieren") { post.ordnen(.archivieren, ids: ids) }
                        Button("Löschen") { post.ordnen(.loeschen, ids: ids) }
                        // Wie in der Menüleiste: nur gemeinsame Ziele (Mails aus zwei Postfächern oder Ordnern: keines).
                        let ziele = post.verschiebeZiele(fuer: post.koepfe.filter { ids.contains($0.id) })
                        Menu("In Ordner verschieben") {
                            ForEach(ziele) { o in
                                Button(o.name) { post.ordnen(.verschieben(ziel: o.pfad), ids: ids) }
                            }
                        }
                        .disabled(ziele.isEmpty)
                    }
                } primaryAction: { ids in
                    // S-060: Doppelklick auf einen Entwurf öffnet ihn zum Weiterschreiben.
                    if ids.count == 1, let kopf = post.koepfe.first(where: { $0.id == ids.first }), post.istEntwurf(kopf) {
                        Task { await post.entwurfOeffnen(kopf) }
                    }
                }
                .onDeleteCommand { post.ordnen(.loeschen) }
            }
        }
    }
}

/// Eine Zeile: Punkt für ungelesen, Absender, Datum, Betreff mit Büroklammer und Fähnchen, der Anfang des Texts.
struct MailZeileAnsicht: View {
    @Environment(AppModel.self) private var model
    let zeile: Mailzeile
    let mitPostfach: Bool

    var body: some View {
        let k = zeile.kopf
        HStack(alignment: .top, spacing: Space.sm) {
            Circle()
                .fill(.tint)
                .frame(width: 8, height: 8)
                .opacity(zeile.ungelesen ? 1 : 0)
                .padding(.top, Space.xs)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.xs) {
                    Text(k.von.anzeige.isEmpty ? String(localized: "(ohne Absender)") : k.von.anzeige)
                        .fontWeight(zeile.ungelesen ? .semibold : .regular)
                        .lineLimit(1)
                    Spacer(minLength: Space.xs)
                    if zeile.anzahl > 1 {
                        Text(zeile.anzahl, format: .number)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .help("Mails in dieser Unterhaltung")
                    }
                    if let d = k.datum {
                        Text(Maildatum.kurz(d))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                }
                HStack(spacing: Space.xs) {
                    Text(k.betreff.isEmpty ? String(localized: "(ohne Betreff)") : k.betreff)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if zeile.hatAnhang {
                        Image(systemName: "paperclip")
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Mit Anhang")
                    }
                    if zeile.markiert {
                        Image(systemName: "flag.fill")
                            .foregroundStyle(.orange)
                            .accessibilityLabel("Markiert")
                    }
                }
                .font(.callout)
                if mitPostfach, let konto = model.mail.konten.first(where: { $0.id == k.konto }) {
                    Text(konto.bezeichnung)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                if !k.vorschau.isEmpty {
                    Text(k.vorschau)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .combine)
        .accessibilityValue(zeile.ungelesen ? Text("Ungelesen") : Text(""))
    }
}

/// Daten in der Liste wie in Apple Mail: heute die Uhrzeit, gestern „Gestern“, in dieser Woche der Wochentag, sonst das Datum.
enum Maildatum {
    static func kurz(_ d: Date, jetzt: Date = .now, kalender: Calendar = .current) -> String {
        if kalender.isDate(d, inSameDayAs: jetzt) {
            return d.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: .tagwerk))
        }
        if let gestern = kalender.date(byAdding: .day, value: -1, to: jetzt), kalender.isDate(d, inSameDayAs: gestern) {
            return String(localized: "Gestern")
        }
        if let woche = kalender.date(byAdding: .day, value: -6, to: kalender.startOfDay(for: jetzt)), woche < d {
            return d.formatted(Date.FormatStyle(locale: .tagwerk).weekday(.wide))
        }
        return d.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: .tagwerk))
    }
}

/// S-055: der Abschnitt „E-Mail“ in der Seitenleiste: „Alle Eingänge“, dann je Postfach seine Ordner, zuklappbar.
struct MailSeitenleiste: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let post = model.post
        Section("E-Mail") {
            Label("Alle Eingänge", systemImage: "tray.2")
                .badge(post.eingaengeUngelesen)
                .help("Die Eingänge aller Postfächer zusammen (⌥⌘8)")
                .tag(Seitenwahl.mail(.alleEingaenge))
            ForEach(model.mail.konten) { konto in
                DisclosureGroup(isExpanded: Binding(get: { !post.zugeklappt.contains(konto.id) }, set: { offen in
                    if offen { post.zugeklappt.remove(konto.id) } else { post.zugeklappt.insert(konto.id) }
                })) {
                    ForEach(post.ordner[konto.id] ?? []) { o in
                        Label(o.name, systemImage: o.symbol)
                            .badge((o.rolle?.zeigtUngelesene ?? true) ? (o.ungelesen ?? 0) : 0)
                            .padding(.leading, CGFloat(o.ebene) * Space.md)
                            .lineLimit(1)
                            .help(o.lesbarerPfad)
                            .tag(Seitenwahl.mail(.ordner(konto: konto.id, pfad: o.pfad)))
                            .dropDestination(for: String.self) { ids, _ in return post.ziehen(ids, nach: konto.id, pfad: o.pfad) }
                    }
                    if let fehler = post.ordnerFehler[konto.id], post.ordner[konto.id] == nil {
                        Label("Ordner nicht geladen", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.secondary)
                            .help(fehler)
                            .selectionDisabled()
                    }
                } label: {
                    Label(konto.bezeichnung, systemImage: "envelope")
                        .help(konto.adresse)
                        .selectionDisabled()
                }
            }
        }
    }
}

/// S-057: Info zur gewählten Mail: Absender, Empfänger, Datum, Postfach, Größe.
struct MailInfoAnsicht: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let post = model.post
        if let k = post.gewaehlterKopf {
            let konto = model.mail.konten.first { $0.id == k.konto }
            Form {
                Section {
                    LabeledContent("Absender") { AdressenText(adressen: [k.von]) }
                    LabeledContent("Empfänger") { AdressenText(adressen: k.an) }
                    if !k.kopie.isEmpty { LabeledContent("Kopie") { AdressenText(adressen: k.kopie) } }
                    if let d = k.datum {
                        LabeledContent("Datum", value: d.formatted(Date.FormatStyle(date: .long, time: .shortened, locale: .tagwerk)))
                    }
                    LabeledContent("Postfach") {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(konto?.bezeichnung ?? "")
                            Text(post.ordnerName(k.konto, k.ordner)).foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent("Größe", value: k.groesse.formatted(.byteCount(style: .file)))
                    let anhaenge = k.aufbau.map { Mailanzeige.teile($0).anhaenge.count } ?? 0
                    if anhaenge > 0 { LabeledContent("Anhänge", value: anhaenge.formatted()) }
                } header: {
                    Text(k.betreff.isEmpty ? String(localized: "(ohne Betreff)") : k.betreff)
                        .lineLimit(2)
                }
            }
            .formStyle(.grouped)
        } else {
            ContentUnavailableView {
                Label("Keine E-Mail gewählt", systemImage: "envelope")
            } description: {
                Text("Hier stehen Absender, Empfänger, Datum, Postfach und Größe der gewählten Mail.")
            }
            .frame(maxHeight: .infinity)
        }
    }
}

/// Adressen untereinander: Name, darunter die Adresse; zum Kopieren auswählbar.
struct AdressenText: View {
    let adressen: [Adresse]

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            ForEach(Array(adressen.enumerated()), id: \.offset) { _, a in
                if !a.name.isEmpty { Text(a.name) }
                Text(a.adresse).foregroundStyle(.secondary)
            }
        }
        .textSelection(.enabled)
        .multilineTextAlignment(.trailing)
    }
}
