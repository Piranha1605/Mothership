import Foundation
import KIFinderKit
import TagwerkKit

/// S-050: „Im Chat ausprobieren“ in Info eines Modells von Ollama oder LM Studio (auch Ablage > Im Chat ausprobieren, ⌃⌥⌘K).
/// Verbindet Mothership mit dem Programm, wenn nötig (wie Einstellungen > KI > Eigenes KI-Programm, Adresse 127.0.0.1 mit dem
/// Anschluss des Programms), gibt der Aufgabe „Chat“ dieses Modell, beginnt einen neuen Chat und zeigt ihn rechts. Geht etwas
/// nicht, sagt Mothership in einem Satz, was zu tun ist. Mothership startet nie Ollama oder LM Studio selbst.
extension AppModel {
    /// Kann das Modell im Chat ausprobiert werden? Nur Text-Modelle aus Ollama oder LM Studio.
    static func ausprobierbar(_ modell: Model) -> Bool {
        Ausprobieren.Programm(seitenID: modell.program.id) != nil && modell.kind == .text
    }

    /// Wo das Programm antwortet: 127.0.0.1 mit seinem Anschluss. Im Prüflauf nie das Ollama oder LM Studio der Person:
    /// das Schein-KI-Programm des Selbsttests (APP_PROGRAMM_PROBE), sonst ein Anschluss, an dem niemand antwortet.
    static func programmAdresse(_ programm: Ausprobieren.Programm) -> String {
        guard Store.isOverridden else { return programm.adresse }
        return ProcessInfo.processInfo.environment["APP_PROGRAMM_PROBE"].flatMap { Programmadresse.pruefen($0)?.absoluteString }
            ?? "http://127.0.0.1:9"
    }

    /// Die Namen, unter denen das Programm das Modell kennen kann, der beste zuerst.
    static func namenImProgramm(_ modell: Model) -> [String] {
        guard modell.program == .lmStudio else { return [modell.name] }
        // LM Studio legt Modelle als <org>/<repo>/<datei> ab und nennt sie nach Repo oder Datei.
        let ordner = modell.location.deletingLastPathComponent().pathComponents.suffix(2)
        return [modell.name, ordner.joined(separator: "/"), ordner.last ?? "", modell.location.deletingPathExtension().lastPathComponent]
    }

    func imChatAusprobieren(_ id: Model.ID? = nil) {
        guard !probiertAus else { return }
        let modelle = self.modelle
        guard modelle.seite != nil, let modell = (id ?? modelle.selection).flatMap({ id in modelle.result.models.first { $0.id == id } }) else {
            hinweis = String(localized: "Wähle zuerst ein Modell von Ollama oder LM Studio.")
            return
        }
        guard Self.ausprobierbar(modell), let programm = Ausprobieren.Programm(seitenID: modell.program.id) else {
            hinweis = String(localized: "Im Chat ausprobieren geht mit Text-Modellen von Ollama und LM Studio.")
            return
        }
        guard ki.einstellungen.an else {
            hinweis = String(localized: "Die KI ist ausgeschaltet. Schalte sie unter Einstellungen > KI ein und versuche es noch einmal.")
            return
        }
        probiertAus = true
        Task {
            defer { probiertAus = false }
            let satz = await ausprobieren(modell, programm: programm)
            hinweis = satz
        }
    }

    /// Der Satz, den Mothership danach sagt.
    private func ausprobieren(_ modell: Model, programm: Ausprobieren.Programm) async -> String {
        let name = ModellTexte.programm(modell.program)
        // Nie ungefragt auf ein anderes Programm umstellen: das nähme den Aufgaben ihre Modelle (aus der Prüfung).
        let v = ki.verwaltung
        let inAufgaben = Modellaufgabe.allCases.contains { v.modell(fuer: $0)?.herkunft == .programm }
        let adresse: String
        switch Ausprobieren.ziel(eingetragen: v.adresse, art: v.programmArt, programmInAufgaben: inAufgaben, fuer: programm) {
        case .anderesProgramm:
            return String(localized: "Mothership ist gerade mit einem anderen KI-Programm verbunden. Wechsle unter Einstellungen > KI zu \(name), um dieses Modell auszuprobieren.")
        case .vorhanden(let eingetragen): adresse = Store.isOverridden ? Self.programmAdresse(programm) : eingetragen
        case .verbinden(let standard): adresse = Store.isOverridden ? Self.programmAdresse(programm) : standard
        }
        // Immer frisch fragen: das Modell kann gerade erst geladen worden sein.
        await ki.verbindungPruefen(adresse)
        if case .fehler = ki.programmStand {
            return programm == .ollama
                ? String(localized: "Ollama antwortet nicht. Öffne Ollama und versuche es noch einmal.")
                : String(localized: "LM Studio antwortet nicht. Öffne LM Studio, starte dort den lokalen Server und versuche es noch einmal.")
        }
        let liste = ki.verwaltung.modelle.filter { $0.herkunft == .programm }
        guard let treffer = Ausprobieren.modellImProgramm(Self.namenImProgramm(modell), liste: liste.map(\.name)),
              let eintrag = liste.first(where: { $0.name == treffer }) else {
            return String(localized: "\(name) kennt „\(modell.name)“ nicht. Lade es in \(name) neu oder wähle ein anderes Modell.")
        }
        ki.zuordnen(.chat, eintrag.id)
        guard ki.verwaltung.modell(fuer: .chat)?.id == eintrag.id else {
            return ki.modellHinweis ?? String(localized: "Der Chat kann „\(eintrag.name)“ nicht übernehmen.")
        }
        chat.neuerChat()
        kiFragen()
        return String(localized: "Der Chat nutzt jetzt „\(eintrag.name)“ aus \(name).")
    }

    /// S-048: die Seite Laden weiß, ob sie zu sehen ist (das Menü wirkt nur dann auf ihre Auswahl).
    func modelleSeiteGewechselt(_ seite: ModellSeite?) {
        laden.offen = seite == .laden
    }
}
