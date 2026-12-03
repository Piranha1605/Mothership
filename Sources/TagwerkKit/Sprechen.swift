import Foundation

/// Das Format, das das Mikrofon liefert.
public struct Tonformat: Equatable, Sendable {
    public var abtastrate: Double
    public var kanaele: Int
    public init(abtastrate: Double, kanaele: Int) { self.abtastrate = abtastrate; self.kanaele = kanaele }
    public var gueltig: Bool { abtastrate > 0 && kanaele > 0 }
}

/// Ob die Spracherkennung die Sprache kann.
public enum Sprachstand: Sendable, Equatable {
    case bereit
    /// Das Sprachpaket für Deutsch muss erst auf den Mac (von Apple, einmal).
    case mussGeladenWerden
    /// Das Sprachpaket wird gerade geladen.
    case wirdGeladen
    case nichtMoeglich
}

/// Ob Mothership mitschreiben kann, was die Person sagt (S-029).
public enum Sprechzustand: String, Sendable, Equatable, CaseIterable, Identifiable {
    public var id: String { rawValue }
    case bereit
    case keinMikrofon
    case ungueltigesFormat
    case keinZugriff
    case sprachpaketFehlt
    case sprachpaketLaedt
    /// Das Mikrofon lässt sich gerade nicht öffnen (ein anderes Programm, kurz weg).
    case mikrofonBesetzt
    case spracheNichtMoeglich
    /// Die Aufgabe „Sprache“ hat in den Einstellungen kein Modell.
    case keinModell
}

public enum Sprechpruefung {
    /// `zugriff`: `.nieGefragt` zählt als bereit, der Mac fragt beim ersten Sprechen.
    public static func zustand(mikrofon: Bool, zugriff: Zugriff, format: Tonformat?, sprache: Sprachstand, modell: Bool) -> Sprechzustand {
        guard modell else { return .keinModell }
        guard mikrofon else { return .keinMikrofon }
        if zugriff == .abgelehnt || zugriff == .eingeschraenkt { return .keinZugriff }
        guard let format, format.gueltig else { return .ungueltigesFormat }
        switch sprache {
        case .bereit: return .bereit
        case .mussGeladenWerden: return .sprachpaketFehlt
        case .wirdGeladen: return .sprachpaketLaedt
        case .nichtMoeglich: return .spracheNichtMoeglich
        }
    }

    public static func satz(_ z: Sprechzustand) -> String {
        switch z {
        case .bereit: String(localized: "Sprich, Mothership schreibt mit. Alles bleibt auf diesem Mac.")
        case .keinMikrofon: String(localized: "An diesem Mac ist kein Mikrofon. Schließ eins an oder nimm ein Headset, dann geht Sprechen.")
        case .ungueltigesFormat: String(localized: "Das Mikrofon liefert keinen Ton, den Mothership lesen kann. Wähle in den Systemeinstellungen unter Ton ein anderes Mikrofon.")
        case .keinZugriff: String(localized: "Mothership darf das Mikrofon nicht benutzen. Erlauben kannst du es in den Systemeinstellungen unter „Datenschutz & Sicherheit“ > Mikrofon.")
        case .sprachpaketFehlt: String(localized: "Für Deutsch fehlt noch das Sprachpaket von Apple. Lade es einmal (dafür braucht es kurz Internet), danach geht Sprechen ohne Internet.")
        case .sprachpaketLaedt: String(localized: "Das Sprachpaket für Deutsch wird gerade geladen. Danach geht Sprechen.")
        case .mikrofonBesetzt: String(localized: "Das Mikrofon ließ sich nicht öffnen oder ist weg. Vielleicht benutzt es gerade ein anderes Programm, oder es wurde abgezogen. Versuch es gleich noch einmal.")
        case .spracheNichtMoeglich: String(localized: "Dieser Mac kann Deutsch nicht mitschreiben. Tippen geht wie immer.")
        case .keinModell: String(localized: "Für „Sprache“ ist kein Modell gewählt. Wähle eins in den Einstellungen unter KI.")
        }
    }

    /// Hängt Gesprochenes an vorhandenen Text an, mit genau einem Leerzeichen dazwischen.
    public static func anhaengen(_ gesprochen: String, an text: String) -> String {
        let neu = gesprochen.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !neu.isEmpty else { return text }
        guard !text.isEmpty else { return neu }
        return text.last?.isWhitespace == true ? text + neu : text + " " + neu
    }
}
