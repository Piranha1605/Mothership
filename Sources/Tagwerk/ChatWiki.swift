import SwiftUI
import TagwerkKit

/// S-092: was „Wiki fragen“ für eine Frage mitschickt: die Anweisungen (Inhaltsverzeichnis und passende Seiten), die
/// passenden Seiten (Pfade), was die Sperrliste für Claude prüft, und alle Dateien des Wikis (für die Belege).
struct WikiFrageKontext {
    var anweisungen: String
    var treffer: [String]
    var quellen: [(pfad: String, text: String)]
    var dateien: [String]

    /// Ohne KI: die passenden Seiten stehen unter der Antwort.
    var ohneKI: String {
        treffer.isEmpty ? String(localized: "Im Wiki steht dazu nichts.") : String(localized: "Passende Seiten im Wiki:")
    }
}

extension WikiModell {
    /// Die passenden Seiten zu einer Frage (über die Suche aus S-081) und die Anweisungen an die KI.
    func frageKontext(_ frage: String) -> WikiFrageKontext? {
        guard zustand == .bereit, let wiki else { return nil }
        let passend = Wikifrage.seiten(fuer: frage, seiten: suchseiten)
        let seiten = passend.map { (pfad: $0.pfad, text: $0.text) }
        let index = wiki.texte["index.md"] ?? ""
        return WikiFrageKontext(anweisungen: Wikifrage.anweisungen(index: index, seiten: seiten), treffer: passend.map(\.pfad),
                                quellen: [(pfad: "index.md", text: index)] + seiten, dateien: wiki.dateien)
    }
}

extension AppModel {
    /// Schickt die Eingabe dorthin, wo der Chat gerade fragt: ans Wiki, an die Wikipedia oder an die KI.
    func chatSenden(_ text: String? = nil) {
        if chat.wikiModus { wikiFragen(text) } else if chat.rechercheModus { recherchieren(text) }
        else if let dateien = dateienFuerFrage { zuDateienFragen(text, urls: dateien.urls, automatisch: dateien.automatisch) }
        else { chat.senden(text, rahmen: chatRahmen) }
    }

    /// S-092: eine Frage ans Wiki, mit dem Modell der Aufgabe „Wiki“ (ohne KI: die passenden Seiten).
    func wikiFragen(_ text: String? = nil) {
        let anbieter = ki.zustand == .bereit ? neuerAnbieter(fuer: .wiki) : nil
        chat.wikiFragen(text, kontext: { [weak self] in self?.wiki.frageKontext($0) }, anbieter: anbieter,
                        claude: anbieter is ClaudeKI)
    }

    /// Darstellung > Wiki fragen: an oder aus; an fragt die nächste Frage im Wiki.
    func wikiFragenBeginnen() {
        if chat.wikiModus {
            chat.wikiModus = false
            // Ohne KI bleibt die Recherche, sonst wäre der Chat leer.
            if ki.zustand != .bereit { chat.rechercheModus = true }
            return
        }
        guard wiki.zustand == .bereit else {
            hinweis = String(localized: "Wähle zuerst den Wiki-Ordner auf der Seite Wiki.")
            return
        }
        chat.wikiModus = true
        kiFragen()
    }

    /// Ein Link in einer Antwort aus dem Wiki: die Seite auf der Seite Wiki zeigen.
    func wikiSeiteZeigen(_ link: String) {
        sidebar = .wiki
        if wiki.nebenansicht != nil { wiki.nebenansicht = nil }
        wiki.linkOeffnen(link)
    }

    /// „Als Seite sichern“: aus Frage und Antwort ein Vorschlag (Art Analyse, Log `query`); danach zeigt Mothership ihn.
    func wikiAntwortSichern(_ nachricht: Nachricht, thema: String) {
        guard let frage = nachricht.wikiFrage, let ordner = wiki.ordner else { return }
        Task {
            let lage = await Task.detached(priority: .userInitiated) { WikiModell.lage(ordner: ordner) }.value
            guard let lage, wiki.ordner == ordner,
                  let vorschlag = Wikifrage.vorschlag(frage: frage, antwort: nachricht.text, thema: thema, lage: lage, heute: WikiModell.heute),
                  wiki.vorschlagAblegen(vorschlag) else {
                hinweis = String(localized: "Die Antwort ließ sich nicht als Seite sichern.")
                return
            }
            sidebar = .wiki
            wiki.vorschlagZeigen(vorschlag.id)
        }
    }

    /// Das Thema, in das „Als Seite sichern“ ohne Wahl geht: das der ersten belegten Seite, sonst das erste.
    func wikiThemaFuer(_ nachricht: Nachricht) -> WikiThema? {
        let themen = wiki.wiki?.themen ?? []
        if let beleg = nachricht.belege.first, let t = themen.first(where: { beleg.hasPrefix("wiki/\($0.ordner)/") }) { return t }
        return themen.first
    }
}

/// S-092: der Umschalter „Wiki fragen“ unten im Chat.
struct WikiFragenKnopf: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let an = model.chat.wikiModus
        Button(an ? "Nicht mehr im Wiki fragen" : "Wiki fragen", systemImage: "books.vertical") { model.wikiFragenBeginnen() }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .font(.title2)
            .foregroundStyle(an ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .symbolVariant(an ? .fill : .none)
            .help(an ? "Die nächste Frage geht ans Wiki; noch einmal klicken: normal fragen (⌃⌘W)"
                     : "Wiki fragen: die nächste Frage nur aus deinem Wiki beantworten, mit den Seiten als Belege (⌃⌘W)")
            .accessibilityAddTraits(an ? .isSelected : [])
            .disabled(model.wiki.zustand != .bereit && !an)
    }
}

/// S-092: eine Antwort aus dem Wiki; [[Links]] auf Seiten, die es gibt, sind klickbar und öffnen die Seite.
struct WikiAntwortText: View {
    @Environment(AppModel.self) private var model
    let text: String

    var body: some View {
        let md = Wikifrage.markdown(text, dateien: model.wiki.wiki?.dateien ?? [], titel: model.wiki.alleEintraege.mapValues(\.titel))
        let inhalt = (try? AttributedString(markdown: md, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
        Text(inhalt)
            .environment(\.openURL, OpenURLAction { url in
                guard let name = Wikifrage.name(aus: url) else { return .systemAction }
                model.wikiSeiteZeigen(name)
                return .handled
            })
    }
}

/// S-092: unter einer Antwort aus dem Wiki die benutzten Seiten (ein Klick öffnet sie) und „Als Seite sichern“.
struct WikiBelegListe: View {
    @Environment(AppModel.self) private var model
    let nachricht: Nachricht

    var body: some View {
        if !nachricht.belege.isEmpty || nachricht.wikiFrage != nil {
            VStack(alignment: .leading, spacing: Space.xs) {
                if !nachricht.belege.isEmpty {
                    // Ohne KI sagt der Text schon „Passende Seiten im Wiki“.
                    if nachricht.wikiFrage != nil { Text("Aus dem Wiki").font(.caption).foregroundStyle(.secondary) }
                    ForEach(nachricht.belege, id: \.self) { pfad in
                        let titel = model.wiki.alleEintraege[pfad]?.titel ?? Wikieingang.titel(pfad: pfad, text: model.wiki.wiki?.texte[pfad])
                        Button { model.wikiSeiteZeigen(pfad) } label: {
                            Text(titel).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                        }
                            .buttonStyle(.link)
                            .foregroundStyle(.tint)
                            .font(.callout)
                            .help(pfad)
                    }
                }
                if nachricht.wikiFrage != nil, let thema = model.wikiThemaFuer(nachricht) {
                    Menu {
                        ForEach(model.wiki.wiki?.themen ?? [], id: \.ordner) { t in
                            Button(t.titel) { model.wikiAntwortSichern(nachricht, thema: t.ordner) }
                        }
                    } label: {
                        Label("Als Seite sichern", systemImage: "square.and.arrow.down")
                    } primaryAction: {
                        model.wikiAntwortSichern(nachricht, thema: thema.ordner)
                    }
                    .menuStyle(.button)
                    .controlSize(.small)
                    .fixedSize()
                    .padding(.top, Space.xs)
                    .help(String(localized: "Als Seite im Thema „\(thema.titel)“ sichern (erst als Vorschlag); der Pfeil wählt ein anderes Thema"))
                }
            }
            .padding(.top, Space.xs)
        }
    }
}
