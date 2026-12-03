import SwiftUI
import TagwerkKit

/// S-089: „Wiki prüfen“ rechts statt einer Seite: die Funde nach Art, ein Klick öffnet die Datei, „Beheben“ bei allem,
/// was sicher geht; sonst steht da, was zu tun ist. Ohne Funde: „Keine Funde“.
struct WikiPruefAnsicht: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let wiki = model.wiki
        if let ergebnis = wiki.pruefung {
            if ergebnis.funde.isEmpty {
                ContentUnavailableView {
                    Label("Keine Funde", systemImage: "checkmark.seal")
                } description: {
                    Text(Self.geprueftSatz(ergebnis))
                } actions: {
                    VStack(spacing: Space.md) {
                        HStack(spacing: Space.md) {
                            Button("Erneut prüfen") { Task { await wiki.pruefen() } }
                                .disabled(wiki.pruefungLaeuft)
                            WikiKIPruefKnopf()
                        }
                        WikiKIPruefStatus()
                    }
                }
            } else {
                VStack(spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Space.lg) {
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text("Wiki prüfen").font(.title2.bold())
                                Text(Self.geprueftSatz(ergebnis))
                                    .foregroundStyle(.secondary)
                            }
                            ForEach(Self.gruppen(ergebnis.funde), id: \.art) { gruppe in
                                WikiFundGruppe(art: gruppe.art, funde: gruppe.funde)
                            }
                        }
                        .padding(Space.xl)
                        .frame(maxWidth: 760, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Divider()
                    HStack(spacing: Space.md) {
                        if wiki.kiPruefungZeigen {
                            WikiKIPruefStatus()
                        } else {
                            Text(Self.fundSatz(ergebnis.funde))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            if wiki.pruefungLaeuft { ProgressView().controlSize(.small) }
                        }
                        Spacer()
                        Button("Erneut prüfen") { Task { await wiki.pruefen() } }
                            .disabled(wiki.pruefungLaeuft)
                            .help("Das Wiki noch einmal von der Platte lesen und prüfen")
                        WikiKIPruefKnopf()
                        Button(wiki.behebbareFunde > 0 ? String(localized: "Alles beheben (\(wiki.behebbareFunde))") : String(localized: "Alles beheben")) {
                            wiki.allesBeheben(undo: Hauptfenster.undo)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(wiki.behebbareFunde == 0 || wiki.bearbeitet)
                        .help("Alles beheben, was sicher geht (Inhaltsverzeichnis, Tags, Kopfzeile); ⌘Z nimmt es zurück")
                    }
                    .padding(Space.lg)
                }
            }
        } else if wiki.pruefungFehlgeschlagen {
            ContentUnavailableView {
                Label("Das Wiki ließ sich nicht prüfen", systemImage: "exclamationmark.triangle")
            } description: {
                Text("Mothership konnte den Wiki-Ordner nicht lesen.")
            } actions: {
                Button("Erneut prüfen") { Task { await wiki.pruefen() } }
            }
        } else {
            ProgressView("Das Wiki wird geprüft …")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .task { if !wiki.pruefungLaeuft { await wiki.pruefen() } }
        }
    }

    struct Gruppe { let art: Wikifund.Art; let funde: [Wikifund] }

    /// Die Funde nach Art, in der Reihenfolge des Prüfskripts.
    static func gruppen(_ funde: [Wikifund]) -> [Gruppe] {
        Wikifund.Art.allCases.compactMap { art in
            let passend = funde.filter { $0.art == art }
            return passend.isEmpty ? nil : Gruppe(art: art, funde: passend)
        }
    }

    static func geprueftSatz(_ ergebnis: Wikipruefung.Ergebnis) -> String {
        String(localized: "\(ergebnis.seiten) Seiten in \(ergebnis.dateien) Dateien mit \(ergebnis.links) Links geprüft, ohne KI.")
    }

    static func fundSatz(_ funde: [Wikifund]) -> String {
        let behebbar = funde.filter(\.behebbar).count
        if funde.count == 1 { return behebbar == 1 ? String(localized: "1 Fund, lässt sich beheben") : String(localized: "1 Fund") }
        return behebbar > 0 ? String(localized: "\(funde.count) Funde, \(behebbar) lassen sich beheben") : String(localized: "\(funde.count) Funde")
    }

    static func titel(_ art: Wikifund.Art) -> String {
        switch art {
        case .toterLink: String(localized: "Toter Link")
        case .indexNenntFehlende: String(localized: "Inhaltsverzeichnis nennt eine fehlende Seite")
        case .nameDoppelt: String(localized: "Name doppelt")
        case .ausserhalbThemen: String(localized: "Außerhalb der Themenordner")
        case .keinKebab: String(localized: "Dateiname nicht klein mit Bindestrichen")
        case .kopfzeileFehlt: String(localized: "Kopfzeile fehlt")
        case .feldFehlt: String(localized: "Feld fehlt in der Kopfzeile")
        case .typFalsch: String(localized: "Seitenart passt nicht")
        case .tagsFalsch: String(localized: "Tags passen nicht zum Ordner")
        case .nichtImIndex: String(localized: "Fehlt im Inhaltsverzeichnis")
        case .keinAusgehenderLink: String(localized: "Kein Link zu einer anderen Seite")
        case .keinEingehenderLink: String(localized: "Keine andere Seite verlinkt hierher")
        case .rohOhneQuelle: String(localized: "Quelle noch nicht eingearbeitet")
        case .leer: String(localized: "Leere Datei")
        case .fremdImStamm: String(localized: "Unerwartet im Wiki-Ordner")
        }
    }

    /// Was zu tun ist (bei allem, was sich nicht von selbst beheben lässt).
    static func tun(_ art: Wikifund.Art) -> String {
        switch art {
        case .toterLink: String(localized: "Der Link zeigt auf eine Seite, die es nicht gibt: die Seite anlegen oder den Link ändern.")
        case .indexNenntFehlende: String(localized: "Die Zeile im Inhaltsverzeichnis entfernen oder die Seite anlegen.")
        case .nameDoppelt: String(localized: "Zwei Dateien heißen gleich, Links sind dann nicht eindeutig: eine umbenennen.")
        case .ausserhalbThemen: String(localized: "Die Seite in einen Themenordner verschieben.")
        case .keinKebab: String(localized: "Die Seite umbenennen: Kleinbuchstaben, Wörter mit Bindestrich.")
        case .kopfzeileFehlt: String(localized: "Beheben ergänzt die Kopfzeile; die Seitenart trägst du danach selbst ein.")
        case .feldFehlt: String(localized: "Beheben ergänzt das Feld; die Seitenart (type) trägst du selbst ein.")
        case .typFalsch: String(localized: "Die Seitenart in der Kopfzeile (type) richten.")
        case .tagsFalsch: String(localized: "Beheben stellt die Ordner vorn in die Tags; eigene Tags bleiben dahinter.")
        case .nichtImIndex: String(localized: "Beheben trägt die Seite im Abschnitt ihres Themas ein.")
        case .keinAusgehenderLink: String(localized: "Einen Link auf eine passende Seite setzen.")
        case .keinEingehenderLink: String(localized: "Von einer passenden Seite aus hierher verlinken.")
        case .rohOhneQuelle: String(localized: "Im Eingang eine Quellseite dazu anlegen.")
        case .leer: String(localized: "Die Datei füllen oder in den Papierkorb legen.")
        case .fremdImStamm: String(localized: "In einen passenden Ordner verschieben oder entfernen.")
        }
    }

    /// Was genau (unter dem Pfad).
    static func detail(_ fund: Wikifund) -> String? {
        guard !fund.detail.isEmpty else { return nil }
        switch fund.art {
        case .toterLink, .indexNenntFehlende: return "[[\(fund.detail)]]"
        case .nameDoppelt: return String(localized: "auch \(fund.detail)")
        case .feldFehlt: return String(localized: "Feld „\(fund.detail)“")
        case .tagsFalsch: return String(localized: "soll mit [\(fund.detail)] beginnen")
        case .typFalsch:
            if let at = fund.detail.lastIndex(of: "@") {
                return String(localized: "„\(String(fund.detail[..<at]))“ im Ordner \(String(fund.detail[fund.detail.index(after: at)...]))/")
            }
            return "„\(fund.detail)“"
        default: return nil
        }
    }
}

/// Eine Art von Funden: Titel mit Zahl, was zu tun ist, je Fund eine Zeile.
struct WikiFundGruppe: View {
    @Environment(AppModel.self) private var model
    let art: Wikifund.Art
    let funde: [Wikifund]

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: Space.sm) {
                Text(WikiPruefAnsicht.tun(art))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                // Derselbe tote Link zweimal auf einer Seite sind zwei Funde mit gleichem Inhalt: nach Stelle zählen.
                ForEach(Array(funde.enumerated()), id: \.offset) { _, fund in
                    Divider()
                    HStack(alignment: .firstTextBaseline, spacing: Space.md) {
                        VStack(alignment: .leading, spacing: 0) {
                            Button(fund.pfad) { model.wiki.fundOeffnen(fund) }
                                .buttonStyle(.link)
                                .help(model.wiki.wiki?.texte[fund.pfad] != nil
                                      ? String(localized: "Die Seite zeigen") : String(localized: "Im Finder zeigen"))
                            if let detail = WikiPruefAnsicht.detail(fund) {
                                Text(detail)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                        Spacer()
                        if fund.behebbar {
                            Button("Beheben") { model.wiki.beheben(fund, undo: Hauptfenster.undo) }
                                .controlSize(.small)
                                .disabled(model.wiki.bearbeitet)
                                .help("Nur das ändern; vorher hebt Mothership eine Version auf, ⌘Z nimmt es zurück")
                        }
                    }
                }
            }
            .padding(Space.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text("\(WikiPruefAnsicht.titel(art)) (\(funde.count))").font(.headline)
        }
    }
}

/// S-091: „Mit KI prüfen“ (unten in der Prüfung und bei „Keine Funde“).
struct WikiKIPruefKnopf: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.wiki.mitKIPruefen() } label: {
            Label("Mit KI prüfen", systemImage: "sparkles")
        }
        .disabled(!model.wiki.darfMitKIPruefen)
        .help("Die KI sucht Widersprüche, fehlende Querverweise und Lücken; was sie findet, kommt als Vorschlag")
    }
}

/// S-091: was die Prüfung mit KI gerade tut, was schiefging oder dass sie nichts fand.
struct WikiKIPruefStatus: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let wiki = model.wiki
        Group {
            if wiki.kiPruefungLaeuft {
                HStack(spacing: Space.sm) {
                    ProgressView().controlSize(.small)
                    Text(wiki.kiPruefungTeil.map { String(localized: "Die KI prüft das Wiki (Teil \($0.0) von \($0.1)) …") }
                         ?? String(localized: "Die KI prüft das Wiki …"))
                    Button("Abbrechen") { wiki.kiPruefenAbbrechen() }
                        .controlSize(.small)
                        .help("Die Prüfung mit KI abbrechen; nichts wird abgelegt")
                }
            } else if let fehler = wiki.kiPruefungFehler {
                Label(fehler, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            } else if wiki.kiPruefungNichts {
                Label("Die KI fand nichts zu verbessern.", systemImage: "checkmark.circle")
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }
}
