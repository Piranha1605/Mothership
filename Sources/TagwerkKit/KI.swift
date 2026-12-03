import Foundation

/// Warum die KI gerade nicht antworten kann.
public enum KIGrund: String, Sendable, Equatable {
    case ausgeschaltet, macUngeeignet, appleIntelligenceAus, modellLaedt, unbekannt
    /// Für den Chat ist kein Modell gewählt (S-028).
    case keinModell
}

/// Ob die KI antworten kann.
public enum KIZustand: Sendable, Equatable {
    case bereit
    case nichtVerfuegbar(KIGrund)
}

/// Was Apples KI über sich selbst meldet (übersetzt aus `SystemLanguageModel.availability`).
public enum AppleKIStand: Sendable, Equatable {
    case verfuegbar
    case geraetUngeeignet
    case appleIntelligenceAus
    case modellNichtBereit
    case anderer
}

/// Woher die Antworten kommen.
public enum KIQuelle: String, Codable, Sendable, CaseIterable {
    case apple
}

public enum Antwortsprache: String, Codable, Sendable, CaseIterable {
    /// S-037: wie der Mac (Deutsch oder Englisch, je nachdem, in welcher Sprache Mothership läuft).
    case automatisch, deutsch, englisch

    /// Die Sprache, in der die KI wirklich antwortet.
    public var wirksam: Antwortsprache {
        self == .automatisch ? (Textsprache.englisch ? .englisch : .deutsch) : self
    }
}

/// Die Einstellungen der KI; neue Felder bekommen Vorgaben, damit Gespeichertes weiter lädt.
public struct KIEinstellungen: Codable, Sendable, Equatable {
    public var an: Bool = true
    public var quelle: KIQuelle = .apple
    /// Höchstens so viel Arbeitsspeicher darf ein KI-Programm auf diesem Mac belegen.
    public var speichergrenzeGB: Int = 8
    /// S-037: ohne Wahl wie der Mac. Gespeichert unter einem neuen Namen: was vor 1.4 unter „sprache“ stand, war nie
    /// eine Wahl (es gab nur Deutsch als Vorgabe) und darf ein englisches Mothership nicht auf Deutsch festhalten.
    public var sprache: Antwortsprache = .automatisch
    /// S-107: wann die KI gewählte Dateien liest.
    public var dateienZeigen: DateienZeigen = .nurGefragt
    /// S-107: Ordner, die keine KI liest (dazu immer der private Ordner des Wikis).
    public var privateOrdner: [String] = []

    public init() {}

    public static let speichergrenzen = [4, 8, 16, 32]

    private enum CodingKeys: String, CodingKey { case an, quelle, speichergrenzeGB, sprache = "antwortsprache", dateienZeigen, privateOrdner }

    /// Fehlende oder unlesbare Felder bekommen ihre Vorgabe (Swift tut das beim Laden nicht von selbst); eine
    /// Speichergrenze außerhalb der Auswahl wird zur nächsten passenden.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let vorgabe = KIEinstellungen()
        an = (try? c.decodeIfPresent(Bool.self, forKey: .an)) ?? vorgabe.an
        quelle = (try? c.decodeIfPresent(KIQuelle.self, forKey: .quelle)) ?? vorgabe.quelle
        let grenze = (try? c.decodeIfPresent(Int.self, forKey: .speichergrenzeGB)) ?? vorgabe.speichergrenzeGB
        speichergrenzeGB = Self.speichergrenzen.min { abs($0 - grenze) < abs($1 - grenze) } ?? vorgabe.speichergrenzeGB
        sprache = (try? c.decodeIfPresent(Antwortsprache.self, forKey: .sprache)) ?? vorgabe.sprache
        dateienZeigen = (try? c.decodeIfPresent(DateienZeigen.self, forKey: .dateienZeigen)) ?? vorgabe.dateienZeigen
        privateOrdner = (try? c.decodeIfPresent([String].self, forKey: .privateOrdner)) ?? vorgabe.privateOrdner
    }
}

public enum KIPruefung {
    /// Der Zustand aus den Einstellungen und dem, was Apples KI meldet.
    /// `chat`: das Modell, das den Chat übernimmt (S-028); eins aus dem eigenen KI-Programm braucht die Apple-KI nicht.
    public static func zustand(_ einstellungen: KIEinstellungen, apple: AppleKIStand,
                               chat: Modelleintrag? = .appleKI) -> KIZustand {
        guard einstellungen.an else { return .nichtVerfuegbar(.ausgeschaltet) }
        guard let chat else { return .nichtVerfuegbar(.keinModell) }
        if chat.herkunft != .apple { return .bereit }
        switch apple {
        case .verfuegbar: return .bereit
        case .geraetUngeeignet: return .nichtVerfuegbar(.macUngeeignet)
        case .appleIntelligenceAus: return .nichtVerfuegbar(.appleIntelligenceAus)
        case .modellNichtBereit: return .nichtVerfuegbar(.modellLaedt)
        case .anderer: return .nichtVerfuegbar(.unbekannt)
        }
    }

    /// Der Satz für die Einstellungen und den Chat.
    public static func satz(_ zustand: KIZustand) -> String {
        switch zustand {
        case .bereit: String(localized: "Die Apple-KI ist bereit. Sie läuft auf diesem Mac, nichts geht ins Internet.")
        case .nichtVerfuegbar(.ausgeschaltet): String(localized: "Die KI ist ausgeschaltet. Alles andere in Mothership geht wie immer.")
        case .nichtVerfuegbar(.macUngeeignet): String(localized: "Dieser Mac kann die Apple-KI nicht ausführen. Alles andere in Mothership geht wie immer.")
        case .nichtVerfuegbar(.appleIntelligenceAus):
            String(localized: "Apple Intelligence ist auf diesem Mac ausgeschaltet. Du kannst sie in den Systemeinstellungen einschalten.")
        case .nichtVerfuegbar(.modellLaedt): String(localized: "Die Apple-KI wird gerade vorbereitet. Das dauert beim ersten Mal ein paar Minuten.")
        case .nichtVerfuegbar(.keinModell): String(localized: "Für den Chat ist kein Modell gewählt. Wähle eins in den Einstellungen unter KI.")
        case .nichtVerfuegbar(.unbekannt): String(localized: "Die Apple-KI ist auf diesem Mac gerade nicht verfügbar. Alles andere in Mothership geht wie immer.")
        }
    }
}
