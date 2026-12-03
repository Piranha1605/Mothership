import Foundation

/// Wie viel von etwas belegt ist, in Bytes.
public struct Belegung: Sendable, Equatable {
    public var belegt: Int64
    public var gesamt: Int64

    public init(belegt: Int64, gesamt: Int64) {
        self.belegt = belegt
        self.gesamt = gesamt
    }
}

/// Was die Systemanzeige zeigt. Nil heißt: ließ sich nicht lesen.
public struct Systemwerte: Sendable, Equatable {
    public var platte: Belegung?
    public var speicher: Belegung?
    public var prozessor: Prozessorwert

    public init(platte: Belegung?, speicher: Belegung?, prozessor: Prozessorwert) {
        self.platte = platte
        self.speicher = speicher
        self.prozessor = prozessor
    }
}

/// Der Prozessor braucht zwei Messungen, bevor er einen Wert hat.
public enum Prozessorwert: Sendable, Equatable {
    case nochKeiner
    case anteil(Double)
    case nichtLesbar
}

/// Die Zähler des Prozessors seit dem Start des Mac, summiert über alle Kerne. Sie laufen nach
/// 2³² Takten (etwa 50 Tagen) über und beginnen wieder bei 0.
public struct ProzessorTakte: Sendable, Equatable {
    public var benutzer: UInt32
    public var system: UInt32
    public var leerlauf: UInt32
    public var nett: UInt32

    public init(benutzer: UInt32, system: UInt32, leerlauf: UInt32, nett: UInt32) {
        self.benutzer = benutzer
        self.system = system
        self.leerlauf = leerlauf
        self.nett = nett
    }
}

/// Die drei Ringe, von außen nach innen.
public enum RingArt: String, Sendable, CaseIterable, Identifiable {
    case platte, speicher, prozessor

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .platte: String(localized: "Festplatte")
        case .speicher: String(localized: "Arbeitsspeicher")
        case .prozessor: String(localized: "Prozessor")
        }
    }
}

/// Ein Ring, so wie die Person ihn liest.
public struct Ringwert: Sendable, Equatable, Identifiable {
    public var art: RingArt
    /// 0 bis 1; nil, solange es keinen Wert gibt.
    public var anteil: Double?
    /// „46 %“, „–“ oder „nicht verfügbar“
    public var wert: String
    /// „234,5 von 512,1 GB“; beim Prozessor nil.
    public var detail: String?
    /// Was VoiceOver liest.
    public var vorlesen: String
    public var id: RingArt { art }
}

/// Rechnet Rohwerte des Systems in das um, was die Person liest.
public enum Systemanzeige {
    /// Wie Größen gezählt werden: Festplatten wie im Finder (1000), Arbeitsspeicher wie in der Aktivitätsanzeige (1024).
    public enum Basis: Sendable { case dezimal, binaer }

    public static var nichtVerfuegbar: String { String(localized: "nicht verfügbar") }

    /// Anteil von 0 bis 1; ohne Gesamtgröße 0.
    public static func anteil(_ belegung: Belegung) -> Double {
        guard belegung.gesamt > 0 else { return 0 }
        return Swift.min(Swift.max(Double(belegung.belegt) / Double(belegung.gesamt), 0), 1)
    }

    /// „46 %“
    public static func prozent(_ anteil: Double) -> String { String(localized: "\(Int((anteil * 100).rounded())) %") }

    /// „512,1 GB“ oder ab 1000 GB „2,0 TB“, immer mit einer Nachkommastelle und dem Komma der Sprache („512.1 GB“ auf Englisch).
    public static func groesse(_ bytes: Int64, _ basis: Basis) -> String {
        let (zahl, einheit) = zahlUndEinheit(bytes, basis)
        return "\(zahl) \(einheit)"
    }

    /// „234,5 von 512,1 GB“; wechselt die Einheit, steht sie an beiden Zahlen.
    public static func belegt(_ belegung: Belegung, _ basis: Basis) -> String {
        let (b, eb) = zahlUndEinheit(belegung.belegt, basis)
        let (g, eg) = zahlUndEinheit(belegung.gesamt, basis)
        return eb == eg ? String(localized: "\(b) von \(g) \(eg)") : String(localized: "\(b) \(eb) von \(g) \(eg)")
    }

    private static func zahlUndEinheit(_ bytes: Int64, _ basis: Basis) -> (String, String) {
        let schritt: Double = basis == .dezimal ? 1000 : 1024
        var zahl = Double(bytes) / (schritt * schritt * schritt)
        var einheit = "GB"
        if !(zahl < 1000) {
            zahl /= schritt
            einheit = "TB"
        }
        let zehntel = Int64((zahl * 10).rounded())
        let komma = Textsprache.locale.decimalSeparator ?? ","
        return ("\(zehntel / 10)\(komma)\(zehntel % 10)", einheit)
    }

    /// Auslastung zwischen zwei Messungen: der Anteil der Takte, die nicht Leerlauf waren.
    /// Läuft ein Zähler über, rechnet die Differenz über die Grenze weiter.
    public static func last(vorher: ProzessorTakte, nachher: ProzessorTakte) -> Double? {
        let arbeit = UInt64(nachher.benutzer &- vorher.benutzer) + UInt64(nachher.system &- vorher.system)
            + UInt64(nachher.nett &- vorher.nett)
        let gesamt = arbeit + UInt64(nachher.leerlauf &- vorher.leerlauf)
        guard gesamt > 0 else { return nil }
        return Double(arbeit) / Double(gesamt)
    }

    /// Belegter Arbeitsspeicher wie „Benutzter Speicher“ in der Aktivitätsanzeige:
    /// Speicher der Apps (ohne Freigebbares), fest belegter und komprimierter Speicher.
    public static func speicherBelegt(intern: UInt64, freigebbar: UInt64, fest: UInt64, komprimiert: UInt64,
                                      seite: UInt64) -> Int64 {
        let apps = intern < freigebbar ? 0 : intern - freigebbar
        return Int64((apps + fest + komprimiert) * seite)
    }

    /// Die drei Ringe für das Widget; ohne Messung leer mit „–“.
    public static func ringe(_ werte: Systemwerte?) -> [Ringwert] {
        RingArt.allCases.map { art in
            func belegungsring(_ belegung: Belegung??, _ basis: Basis) -> Ringwert {
                switch belegung {
                case .none:
                    return Ringwert(art: art, anteil: nil, wert: "–", detail: nil, vorlesen: String(localized: "\(art.name), noch kein Wert"))
                case .some(.none):
                    return Ringwert(art: art, anteil: nil, wert: nichtVerfuegbar, detail: nil,
                                    vorlesen: String(localized: "\(art.name) nicht verfügbar"))
                case .some(.some(let b)):
                    let a = anteil(b)
                    let detail = belegt(b, basis)
                    return Ringwert(art: art, anteil: a, wert: prozent(a), detail: detail,
                                    vorlesen: String(localized: "\(art.name) \(Int((a * 100).rounded())) Prozent belegt, \(detail)"))
                }
            }
            switch art {
            case .platte: return belegungsring(werte.map(\.platte), .dezimal)
            case .speicher: return belegungsring(werte.map(\.speicher), .binaer)
            case .prozessor:
                switch werte?.prozessor ?? .nochKeiner {
                case .nochKeiner:
                    return Ringwert(art: art, anteil: nil, wert: "–", detail: nil, vorlesen: String(localized: "Prozessor, noch kein Wert"))
                case .nichtLesbar:
                    return Ringwert(art: art, anteil: nil, wert: nichtVerfuegbar, detail: nil,
                                    vorlesen: String(localized: "Prozessor nicht verfügbar"))
                case .anteil(let a):
                    return Ringwert(art: art, anteil: a, wert: prozent(a), detail: nil,
                                    vorlesen: String(localized: "Prozessor \(Int((a * 100).rounded())) Prozent ausgelastet"))
                }
            }
        }
    }
}
