import SwiftUI
import TagwerkKit

extension AppModel {
    /// Die Recherche im Chat (S-034): über die Internet-Pforte (Zweck „Recherche“), mit dem Modell für „Recherche“.
    func recherchieren(_ text: String? = nil) {
        chat.recherchieren(text, suchen: { [weak self] begriffe in
            guard let self else { return [] }
            return try await wikipedia(begriffe)
        }, anbieter: neuerAnbieter(fuer: .recherche), imModusBleiben: ki.zustand != .bereit)
    }

    /// Fragt die Wikipedia; ohne Erlaubnis geht nichts raus (die Pforte fragt beim ersten Mal). `fuer` steht im Protokoll.
    func wikipedia(_ begriffe: String, fuer wer: String? = nil) async throws -> [Fundstelle] {
        guard let url = Recherche.adresse(begriffe) else { return [] }
        let daten = try await internet.pforte.anfrage(url, zweck: .recherche,
                                                      was: wer.map { String(localized: "\($0): Suchwörter „\(begriffe)“") }
                                                          ?? String(localized: "Suchwörter „\(begriffe)“"))
        return try Recherche.fundstellen(aus: daten)
    }

    /// Ein frischer Anbieter für eine Aufgabe (eigene Sitzung); nil ohne Modell oder ohne bereite KI.
    func neuerAnbieter(fuer aufgabe: Modellaufgabe) -> KIAnbieter? {
        let v = ki.verwaltung
        guard ki.einstellungen.an, let m = v.modell(fuer: aufgabe) else { return nil }
        // S-087: Claude auch im Prüflauf echt (mit dem Schein-Claude), damit der Weg durch die Pforte geprüft ist.
        if let claude = claudeAnbieter(fuer: aufgabe) { return claude }
        if Store.isOverridden { return agentenTestKI }
        if m.herkunft == .programm {
            // Eine ungültige Adresse heißt: kein Anbieter (nicht still die Apple-KI).
            guard let adresse = Programmadresse.pruefen(v.adresse) else { return nil }
            return ProgrammKI(adresse: adresse, modell: m.name, art: v.programmArt, leitung: ki.leitung)
        }
        return ki.appleStand == .verfuegbar ? AppleKI() : nil
    }

    /// Darstellung > „Im Internet recherchieren“ (⇧⌘R): an oder aus; an sucht die nächste Frage in der Wikipedia.
    func rechercheBeginnen() {
        if chat.rechercheModus, ki.zustand == .bereit {
            chat.rechercheModus = false
            return
        }
        chat.rechercheModus = true
        kiFragen()
    }
}

/// Die Quellen unter einer Antwort: Links zur Wikipedia, für VoiceOver mit Worten statt „[1]“.
struct QuellenListe: View {
    let quellen: [Quelle]

    var body: some View {
        if !quellen.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Quellen").font(.caption).foregroundStyle(.secondary)
                ForEach(Array(quellen.enumerated()), id: \.element.id) { i, q in
                    Link("[\(i + 1)] \(q.titel) (Wikipedia)", destination: q.adresse)
                        .font(.callout)
                        .foregroundStyle(.tint)
                        .help(q.adresse.absoluteString)
                        .accessibilityLabel("Quelle \(i + 1): \(q.titel), Wikipedia")
                }
            }
            .padding(.top, Space.xs)
        }
    }
}
