import Foundation

/// Ein Ort für das Wetter, von der Person per Namen gewählt.
public struct Ort: Codable, Sendable, Equatable, Identifiable {
    public var name: String
    public var region: String?
    public var land: String?
    public var breite: Double
    public var laenge: Double
    public var id: String { "\(name)|\(breite)|\(laenge)" }

    /// „Hamburg, Deutschland“ oder „Hamburg, New York, Vereinigte Staaten“; ein Bundesland gleich dem Namen fällt weg.
    public var beschreibung: String {
        ([name] + [region, land].compactMap { $0 }.filter { $0 != name }).joined(separator: ", ")
    }

    /// Die Lage, wie sie gesendet wird: auf zwei Stellen gerundet (etwa ein Kilometer).
    public var gerundet: (breite: String, laenge: String) {
        (String(format: "%.2f", breite), String(format: "%.2f", laenge))
    }

    /// Was ins Internet-Protokoll kommt: der Name und genau die Lage, die gesendet wird.
    public var gesendet: String { String(localized: "Ort \(name) (Lage \(gerundet.breite), \(gerundet.laenge))") }

    public init(name: String, region: String? = nil, land: String? = nil, breite: Double, laenge: Double) {
        self.name = name
        self.region = region
        self.land = land
        self.breite = breite
        self.laenge = laenge
    }
}

/// Die Wetterlage, aus dem WMO-Code von Open-Meteo.
public enum Wetterlage: String, Codable, Sendable, CaseIterable {
    case klar, heiter, bewoelkt, nebel, niesel, regen, schauer, schnee, gewitter, unbekannt

    /// Das Wort neben dem Symbol.
    public var wort: String {
        switch self {
        case .klar: String(localized: "Klar")
        case .heiter: String(localized: "Heiter")
        case .bewoelkt: String(localized: "Bedeckt")
        case .nebel: String(localized: "Nebel")
        case .niesel: String(localized: "Nieselregen")
        case .regen: String(localized: "Regen")
        case .schauer: String(localized: "Schauer")
        case .schnee: String(localized: "Schnee")
        case .gewitter: String(localized: "Gewitter")
        case .unbekannt: String(localized: "Wetter unbekannt")
        }
    }

    /// Das SF Symbol dazu.
    public var symbol: String {
        switch self {
        case .klar: "sun.max.fill"
        case .heiter: "cloud.sun.fill"
        case .bewoelkt: "cloud.fill"
        case .nebel: "cloud.fog.fill"
        case .niesel: "cloud.drizzle.fill"
        case .regen: "cloud.rain.fill"
        case .schauer: "cloud.heavyrain.fill"
        case .schnee: "cloud.snow.fill"
        case .gewitter: "cloud.bolt.rain.fill"
        case .unbekannt: "thermometer.medium"
        }
    }
}

/// Das Wetter für heute an einem Ort.
public struct Wetter: Codable, Sendable, Equatable {
    public var temperatur: Double
    public var hoechst: Double
    public var tiefst: Double
    public var lage: Wetterlage
    /// Wann Mothership es geholt hat.
    public var abgerufen: Date

    public init(temperatur: Double, hoechst: Double, tiefst: Double, lage: Wetterlage, abgerufen: Date) {
        self.temperatur = temperatur
        self.hoechst = hoechst
        self.tiefst = tiefst
        self.lage = lage
        self.abgerufen = abgerufen
    }
}

public enum WetterFehler: Error, Equatable {
    case unlesbar
}

/// Der Wetterdienst Open-Meteo: ohne Konto, ohne Schlüssel. Gesendet wird nur der Ort.
public enum Wetterdienst {
    /// Die Vorhersage für heute an `ort`; Lage auf zwei Stellen gerundet (etwa ein Kilometer), mehr braucht das Wetter nicht.
    public static func vorhersage(_ ort: Ort) -> URL {
        var teile = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        teile.queryItems = [
            URLQueryItem(name: "latitude", value: ort.gerundet.breite),
            URLQueryItem(name: "longitude", value: ort.gerundet.laenge),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "1"),
        ]
        return teile.url!
    }

    /// Die Suche nach einem Ort per Namen, Antworten in der Sprache von Mothership; nil ohne Namen.
    public static func suche(_ name: String) -> URL? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        var teile = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        teile.queryItems = [URLQueryItem(name: "name", value: name), URLQueryItem(name: "count", value: "8"),
                            URLQueryItem(name: "language", value: Textsprache.englisch ? "en" : "de"), URLQueryItem(name: "format", value: "json")]
        return teile.url
    }

    private struct Vorhersage: Decodable {
        struct Jetzt: Decodable {
            let temperatur: Double
            let code: Int
            enum CodingKeys: String, CodingKey { case temperatur = "temperature_2m", code = "weather_code" }
        }
        struct Tag: Decodable {
            let hoechst: [Double?]
            let tiefst: [Double?]
            enum CodingKeys: String, CodingKey { case hoechst = "temperature_2m_max", tiefst = "temperature_2m_min" }
        }
        let current: Jetzt
        let daily: Tag
    }

    /// Liest die Antwort der Vorhersage.
    public static func wetter(aus daten: Data, abgerufen: Date) throws -> Wetter {
        guard let v = try? JSONDecoder().decode(Vorhersage.self, from: daten) else { throw WetterFehler.unlesbar }
        // Fehlt Höchst oder Tiefst (null), steht die Temperatur von jetzt dafür.
        let jetzt = v.current.temperatur
        return Wetter(temperatur: jetzt, hoechst: (v.daily.hoechst.first ?? nil) ?? jetzt,
                      tiefst: (v.daily.tiefst.first ?? nil) ?? jetzt, lage: lage(v.current.code), abgerufen: abgerufen)
    }

    private struct Suche: Decodable {
        struct Treffer: Decodable {
            let name: String
            let latitude: Double
            let longitude: Double
            let country: String?
            let admin1: String?
        }
        let results: [Treffer]?
    }

    /// Liest die Antwort der Ortssuche; ohne Treffer leer.
    public static func orte(aus daten: Data) throws -> [Ort] {
        guard let s = try? JSONDecoder().decode(Suche.self, from: daten) else { throw WetterFehler.unlesbar }
        return (s.results ?? []).map {
            Ort(name: $0.name, region: $0.admin1, land: $0.country, breite: $0.latitude, laenge: $0.longitude)
        }
    }

    /// WMO-Code in Wetterlage (Liste der Codes bei Open-Meteo).
    public static func lage(_ code: Int) -> Wetterlage {
        switch code {
        case 0: .klar
        case 1, 2: .heiter
        case 3: .bewoelkt
        case 45, 48: .nebel
        case 51...57: .niesel
        case 61...67: .regen
        case 71...77, 85, 86: .schnee
        case 80...82: .schauer
        case 95...99: .gewitter
        default: .unbekannt
        }
    }

    /// Ob das Wetter älter ist als `sekunden` (verstrichene Zeit, keine Uhrzeit).
    public static func veraltet(_ wetter: Wetter?, jetzt: Date, nach sekunden: TimeInterval) -> Bool {
        guard let wetter else { return true }
        return jetzt.timeIntervalSince(wetter.abgerufen) > sekunden
    }

    /// Was VoiceOver liest: „Wetter in Hamburg: 4 Grad, bedeckt, höchstens 6, mindestens minus 1 Grad“.
    public static func vorlesen(_ wetter: Wetter, in ort: Ort) -> String {
        func zahl(_ wert: Double) -> String {
            let ganz = Int(wert.rounded())
            return ganz < 0 ? String(localized: "minus \(-ganz)") : "\(ganz)"
        }
        let jetzt = zahl(wetter.temperatur), lage = wetter.lage.wort.lowercased(with: Textsprache.locale)
        let hoechst = zahl(wetter.hoechst), tiefst = zahl(wetter.tiefst)
        return String(localized: "Wetter in \(ort.name): \(jetzt) Grad, \(lage), höchstens \(hoechst), mindestens \(tiefst) Grad")
    }

    /// „4°“, gerundet, mit typografischem Minus; −0 wird 0.
    public static func grad(_ wert: Double) -> String {
        let ganz = Int(wert.rounded())
        return ganz < 0 ? "−\(-ganz)°" : "\(ganz)°"
    }
}
