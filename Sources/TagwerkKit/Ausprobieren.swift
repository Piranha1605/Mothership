import Foundation

/// S-050: „Im Chat ausprobieren“: welches KI-Programm auf diesem Mac unter welcher Adresse antwortet und wie es das
/// Modell nennt, das die Seite Modelle zeigt. Ohne Netz, geprüft in Tests.
public enum Ausprobieren {
    /// Die Programme, die Mothership im Chat ausprobieren kann, mit ihrer Adresse auf diesem Mac und ihrer Sprache.
    public enum Programm: String, CaseIterable, Sendable {
        case ollama
        case lmStudio

        /// Die Kennung des Programms auf der Seite Modelle (`Program.id` in KIFinderKit).
        public init?(seitenID: String) {
            switch seitenID {
            case "ollama": self = .ollama
            case "lmstudio": self = .lmStudio
            default: return nil
            }
        }

        /// Wo das Programm auf diesem Mac antwortet, wenn niemand etwas anderes eingestellt hat.
        public var adresse: String { self == .ollama ? "http://127.0.0.1:11434" : "http://127.0.0.1:1234" }
        public var art: Programmart { self == .ollama ? .ollama : .openAI }
    }

    /// Was „Im Chat ausprobieren“ mit der Verbindung tun darf (aus der Prüfung: nie ungefragt umstellen).
    public enum Ziel: Equatable, Sendable {
        /// Noch kein Programm verbunden (oder eines ohne Aufgaben): mit diesem verbinden.
        case verbinden(String)
        /// Dasselbe Programm ist schon verbunden: unter seiner Adresse bleiben (auch einem eigenen Anschluss).
        case vorhanden(String)
        /// Ein anderes Programm ist verbunden und hat Aufgaben: nicht umstellen, die Person entscheidet in den Einstellungen.
        case anderesProgramm
    }

    /// `eingetragen`, `art`: das Programm in Einstellungen > KI. `programmInAufgaben`: eine Aufgabe (Chat, Sprache,
    /// Recherche) nutzt ein Modell dieses Programms.
    public static func ziel(eingetragen: String, art: Programmart, programmInAufgaben: Bool, fuer programm: Programm) -> Ziel {
        guard let da = Programmadresse.pruefen(eingetragen) else { return .verbinden(programm.adresse) }
        let standard = Programmadresse.pruefen(programm.adresse)
        // Ollama erkennt Mothership an seiner Sprache; LM Studio spricht wie andere Programme (Jan …), darum zählt sein Anschluss.
        let dasselbe = art == programm.art && (programm == .ollama || da.port == standard?.port)
        if dasselbe { return .vorhanden(eingetragen) }
        return programmInAufgaben ? .anderesProgramm : .verbinden(programm.adresse)
    }

    /// Welcher Name aus der Liste des Programms (`/api/tags`, `/v1/models`) zu dem Modell gehört, das die Seite Modelle
    /// gefunden hat. `namen` sind die Namen, unter denen Mothership das Modell kennt, der beste zuerst („qwen3:0.6b“;
    /// für LM Studio „org/repo“, „repo“, der Dateiname). Groß/klein egal; „.gguf“ zählt nicht; ein Ollama-Name ohne
    /// Variante ist „:latest“. Nil, wenn das Programm das Modell nicht kennt.
    public static func modellImProgramm(_ namen: [String], liste: [String]) -> String? {
        func rein(_ text: String) -> String {
            var t = text.lowercased().trimmingCharacters(in: .whitespaces)
            if t.hasSuffix(".gguf") { t.removeLast(5) }
            return t
        }
        let gesucht = namen.map(rein).filter { !$0.isEmpty }
        let programm = liste.map { ($0, rein($0)) }
        // Erst genau, dann mit „:latest“, dann als letzter Teil eines Pfads („org/repo“ gegen „repo“).
        for name in gesucht {
            if let treffer = programm.first(where: { $0.1 == name }) { return treffer.0 }
        }
        for name in gesucht where !name.contains(":") {
            if let treffer = programm.first(where: { $0.1 == name + ":latest" }) { return treffer.0 }
        }
        for name in gesucht {
            let letzter = name.split(separator: "/").last.map(String.init) ?? name
            if let treffer = programm.first(where: { eintrag in
                let ende = eintrag.1.split(separator: "/").last.map(String.init) ?? eintrag.1
                return ende == letzter || eintrag.1.hasSuffix("/" + name) || name.hasSuffix("/" + eintrag.1)
            }) { return treffer.0 }
        }
        return nil
    }
}
