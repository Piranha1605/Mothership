import Foundation

/// Woher Mothership Daten holt: Termine aus dem Mac-Kalender, Aufgaben aus Apples Erinnerungen.
public enum Datenquelle: String, Sendable, CaseIterable {
    case kalender, erinnerungen
}

/// Ob Mothership an eine **Datenquelle** darf.
/// `nurSchreiben`: die Person hat nur das Hinzufügen erlaubt. `eingeschraenkt`: eine Verwaltung des Mac sperrt den Zugriff.
public enum Zugriff: Sendable, Equatable {
    case nieGefragt, erlaubt, abgelehnt, nurSchreiben, eingeschraenkt
}

public enum SpeicherFehler: Error, Equatable {
    case keinZugriff(Datenquelle)
    case nichtGefunden
    /// Eingeladen oder in einem Kalender, der sich nicht ändern lässt.
    case nichtAenderbar
}

/// Die Farbe eines Kalenders, Anteile von 0 bis 1.
public struct Farbe: Sendable, Equatable {
    public var rot: Double, gruen: Double, blau: Double
    public init(rot: Double, gruen: Double, blau: Double) { self.rot = rot; self.gruen = gruen; self.blau = blau }
}

/// Ein Kalender, in den Mothership Termine eintragen darf.
public struct KalenderInfo: Sendable, Equatable, Identifiable {
    public var id: String
    public var titel: String
    public var farbe: Farbe?
    public init(id: String, titel: String, farbe: Farbe? = nil) { self.id = id; self.titel = titel; self.farbe = farbe }
}

/// Ein Eintrag im Kalender, derselbe wie im Mac-Kalender.
public struct Termin: Sendable, Equatable, Identifiable {
    public var id: String
    public var titel: String
    public var beginn: Date
    public var ende: Date
    public var ganztaegig: Bool
    public var ort: String
    /// Die Notiz am Termin (im Mac-Kalender „Notizen“).
    public var notiz: String = ""
    public var kalender: String
    /// Kennung des Kalenders im Mac-Kalender; leer heißt: der Standardkalender.
    public var kalenderID: String = ""
    /// Falsch für Termine, zu denen man eingeladen ist, oder in Kalendern, die sich nicht ändern lassen.
    public var aenderbar: Bool
    public var wiederkehrend: Bool
    /// Wahr, wenn jemand anderes eingeladen hat; dann darf nur die einladende Person verschieben.
    public var eingeladen: Bool
    /// Farbe des Kalenders, wie im Mac-Kalender; nil nimmt die Akzentfarbe.
    public var farbe: Farbe?
    /// Wie oft der Termin wiederkommt (S-036).
    public var rhythmus: Rhythmus = .nie
    /// Termin, Geburtstag oder Betriebsjubiläum (S-036).
    public var art: Terminart = .termin
    /// Die Regel, wie der Mac-Kalender sie führt; nil ohne Wiederholung oder bei neuen Terminen.
    public var regel: Regelkopie?
    /// Wahr, wenn am Termin schon eine Internetadresse der Person steht: dann kann Mothership die Art dort nicht merken.
    public var eigeneAdresse = false

    public init(id: String = UUID().uuidString, titel: String, beginn: Date, ende: Date, ganztaegig: Bool = false,
                ort: String = "", kalender: String = "Privat", kalenderID: String = "", notiz: String = "",
                aenderbar: Bool = true, eingeladen: Bool = false,
                wiederkehrend: Bool = false, farbe: Farbe? = nil, rhythmus: Rhythmus = .nie, art: Terminart = .termin,
                regel: Regelkopie? = nil, eigeneAdresse: Bool = false) {
        self.id = id; self.titel = titel; self.beginn = beginn; self.ende = ende; self.ganztaegig = ganztaegig
        self.ort = ort; self.kalender = kalender; self.aenderbar = aenderbar; self.wiederkehrend = wiederkehrend
        self.farbe = farbe
        self.eingeladen = eingeladen
        self.kalenderID = kalenderID
        self.notiz = notiz
        self.rhythmus = rhythmus
        self.art = art
        self.regel = regel
        self.eigeneAdresse = eigeneAdresse
    }
}

/// Wie wichtig eine Aufgabe ist; entspricht der Priorität in Apples Erinnerungen.
public enum Dringlichkeit: Int, Sendable, CaseIterable, Comparable {
    case keine = 0, niedrig, mittel, hoch
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    /// Apples Priorität: 0 keine, 1–4 hoch, 5 mittel, 6–9 niedrig.
    public init(prioritaet: Int) {
        switch prioritaet {
        case 1...4: self = .hoch
        case 5: self = .mittel
        case 6...9: self = .niedrig
        default: self = .keine
        }
    }

    /// Die Priorität zum Speichern. Ist die Dringlichkeit gleich geblieben, bleibt Apples genauer Wert.
    public func prioritaet(vorher: Int) -> Int {
        if Dringlichkeit(prioritaet: vorher) == self { return vorher }
        switch self {
        case .keine: return 0
        case .niedrig: return 9
        case .mittel: return 5
        case .hoch: return 1
        }
    }
}

extension Dringlichkeit {
    /// Für Anweisungen an die KI: immer deutsch, wie das Format, das Mothership zurückliest.
    public var kiWort: String { ["keine", "niedrig", "mittel", "hoch"][rawValue] }

    /// „keine“, „niedrig“, „mittel“, „hoch“ (für Vorlesen und die KI).
    public var wort: String {
        switch self {
        case .keine: String(localized: "keine")
        case .niedrig: String(localized: "niedrig")
        case .mittel: String(localized: "mittel")
        case .hoch: String(localized: "hoch")
        }
    }
}

/// Etwas, das die Person erledigen will; dieselbe Erinnerung wie in Apples Erinnerungen.
public struct Aufgabe: Sendable, Equatable, Identifiable {
    public var id: String
    public var titel: String
    public var faellig: Date?
    public var dringlichkeit: Dringlichkeit
    public var erledigt: Bool
    public var liste: String
    /// Kennung der Liste in Apples Erinnerungen; leer heißt: die Standardliste.
    public var listeID: String = ""
    /// Die Notiz der Erinnerung; Mothership zeigt sie nicht, findet sie aber in der Suche (S-016).
    public var notiz: String = ""

    public init(id: String = UUID().uuidString, titel: String, faellig: Date? = nil,
                dringlichkeit: Dringlichkeit = .keine, erledigt: Bool = false, liste: String = "Erinnerungen",
                listeID: String = "", notiz: String = "") {
        self.id = id; self.titel = titel; self.faellig = faellig; self.dringlichkeit = dringlichkeit
        self.erledigt = erledigt; self.liste = liste; self.listeID = listeID; self.notiz = notiz
    }
}

/// Der Speicher-Adapter: alles Lesen und Schreiben von Terminen und Aufgaben geht hier durch.
/// Echt: EventKit (in der App). Test: `TestSpeicher`, nur im Arbeitsspeicher.
@MainActor
public protocol KalenderSpeicher: AnyObject {
    func zugriff(auf quelle: Datenquelle) -> Zugriff
    func zugriffErbitten(auf quelle: Datenquelle) async -> Zugriff
    func termine(von: Date, bis: Date) throws -> [Termin]
    /// Speichert einen Termin; bei wiederkehrenden reicht die Änderung so weit wie angegeben.
    /// `bisherBeginn`: wo der Termin im Kalender gerade steht (zum Finden eines verschobenen Vorkommens).
    /// Die Rückgabe trägt die Kennung, unter der der Kalender den Termin jetzt führt.
    @discardableResult
    func sichern(_ termin: Termin, wiederholung: Wiederholung, bisherBeginn: Date?) throws -> Termin
    func aufgaben() async throws -> [Aufgabe]
    /// Setzt nur „erledigt“ einer Aufgabe, sonst nichts (Änderungen in Apples Erinnerungen bleiben).
    func erledigt(_ aufgabe: Aufgabe, _ wert: Bool) throws
    /// Die Listen in Apples Erinnerungen, in die Mothership Aufgaben eintragen darf; die Standardliste zuerst.
    func erinnerungsListen() -> [KalenderInfo]
    /// Löscht eine Aufgabe.
    func loeschen(_ aufgabe: Aufgabe) throws
    /// Die Kalender, in die Mothership Termine eintragen darf.
    func kalenderListe() -> [KalenderInfo]
    /// Löscht einen Termin; bei wiederkehrenden so weit wie angegeben.
    func loeschen(_ termin: Termin, wiederholung: Wiederholung) throws
    /// Speichert eine Aufgabe; die Rückgabe trägt die Kennung der Erinnerung.
    /// `neu`: anlegen. Sonst muss es sie geben, sonst `nichtGefunden` (nie heimlich eine zweite anlegen).
    @discardableResult
    func sichern(_ aufgabe: Aufgabe, neu: Bool) throws -> Aufgabe
    /// Legt eine Liste in Apples Erinnerungen an. Gibt es schon eine mit genau diesem Namen, kommt diese zurück
    /// (nie eine zweite). Nur nach Rückfrage bei der Person aufrufen.
    func listeAnlegen(_ name: String) throws -> KalenderInfo
}

/// Speicher nur im Arbeitsspeicher, für Tests, Selbsttest und Bilder. Berührt nie echte Kalender.
@MainActor
public final class TestSpeicher: KalenderSpeicher {
    private var gespeicherteTermine: [Termin]
    private var gespeicherteAufgaben: [Aufgabe]
    private var zustand: [Datenquelle: Zugriff]
    /// Was „die Person“ antwortet, wenn Mothership fragt.
    public var antwortAufFrage: Zugriff

    public init(termine: [Termin] = [], aufgaben: [Aufgabe] = [],
                zugriff: Zugriff = .erlaubt, antwortAufFrage: Zugriff = .erlaubt) {
        gespeicherteTermine = termine
        gespeicherteAufgaben = aufgaben
        zustand = Dictionary(uniqueKeysWithValues: Datenquelle.allCases.map { ($0, zugriff) })
        self.antwortAufFrage = antwortAufFrage
    }

    public func zugriff(auf quelle: Datenquelle) -> Zugriff { zustand[quelle] ?? .nieGefragt }

    /// Wie macOS: gefragt wird nur einmal; danach bleibt die Antwort.
    public func zugriffErbitten(auf quelle: Datenquelle) async -> Zugriff {
        if zugriff(auf: quelle) == .nieGefragt { zustand[quelle] = antwortAufFrage }
        return zugriff(auf: quelle)
    }

    private func pruefe(_ quelle: Datenquelle) throws {
        guard zugriff(auf: quelle) == .erlaubt else { throw SpeicherFehler.keinZugriff(quelle) }
    }

    public func termine(von: Date, bis: Date) throws -> [Termin] {
        try pruefe(.kalender)
        return gespeicherteTermine
            .flatMap { vorkommen($0, von: von, bis: bis) }
            .filter { $0.beginn < bis && $0.ende > von }
            .sorted { $0.beginn < $1.beginn }
    }

    // Serien wie im Mac-Kalender (S-036): ausgelassene Vorkommen, das Ende einer geteilten Serie
    // und Vorkommen, die „nur diesen Termin“ geändert wurden und seither für sich stehen.
    private var ausgelassen: [String: Set<Date>] = [:]
    private var serienEnde: [String: Date] = [:]
    private var abgeloest: Set<String> = []

    /// Eine Serie mit Rhythmus zeigt jedes Vorkommen, wie der Mac-Kalender. Das erste trägt die Kennung
    /// der Serie, die weiteren „Kennung~Sekunden“ (S-036).
    private func vorkommen(_ termin: Termin, von: Date, bis: Date) -> [Termin] {
        guard istSerie(termin) else { return [termin] }
        let dauer = termin.ende.timeIntervalSince(termin.beginn)
        let kalender = Monatsraster.kalender()
        let ganzeTage = Int((dauer / 86_400).rounded())
        return Wiederkehr.vorkommen(termin.rhythmus, beginn: termin.beginn, von: von, bis: bis, dauer: dauer, kalender: kalender)
            .filter { !(ausgelassen[termin.id]?.contains($0) ?? false) }
            .filter { b in serienEnde[termin.id].map { b < $0 } ?? true }
            .map { beginn in
                var t = termin
                t.wiederkehrend = true
                if beginn != termin.beginn { t.id = "\(termin.id)~\(beginn.timeIntervalSince1970)" }
                t.beginn = beginn
                // Ganztägige enden um Mitternacht, auch an Tagen mit Zeitumstellung.
                t.ende = termin.ganztaegig ? (kalender.date(byAdding: .day, value: ganzeTage, to: beginn) ?? beginn)
                    : beginn.addingTimeInterval(dauer)
                return t
            }
    }

    private func istSerie(_ t: Termin) -> Bool { t.rhythmus.wiederholtSich && t.rhythmus != .eigener }

    /// Kennung der Serie und, bei einem späteren Vorkommen, sein Beginn.
    private func serie(_ id: String) -> (id: String, vorkommen: Date?) {
        let teile = id.split(separator: "~", maxSplits: 1).map(String.init)
        guard teile.count == 2, let sekunden = Double(teile[1]) else { return (id, nil) }
        return (teile[0], Date(timeIntervalSince1970: sekunden))
    }

    /// Die Reichweite der letzten Änderung, damit Tests sie prüfen können.
    public private(set) var letzteWiederholung: Wiederholung?

    @discardableResult
    public func sichern(_ termin: Termin, wiederholung: Wiederholung = .nurDieser, bisherBeginn: Date? = nil) throws -> Termin {
        try pruefe(.kalender)
        letzteWiederholung = wiederholung
        let (serienID, vorkommen) = serie(termin.id)
        guard let i = gespeicherteTermine.firstIndex(where: { $0.id == serienID }) else {
            gespeicherteTermine.append(termin)
            return termin
        }
        let alt = gespeicherteTermine[i]
        if abgeloest.contains(serienID) {
            // Ein abgelöstes Vorkommen bleibt ein einzelner Termin, auch wenn Rückgängig den alten Rhythmus mitgibt.
            var t = termin
            t.rhythmus = .nie
            t.wiederkehrend = true
            gespeicherteTermine[i] = t
            return t
        }
        guard istSerie(alt) else {
            var t = termin
            t.wiederkehrend = termin.wiederkehrend || istSerie(termin)
            gespeicherteTermine[i] = t
            return t
        }
        // Wiederholung und Art gelten der ganzen Serie, ab diesem Vorkommen (wie im Mac-Kalender).
        let reichweite: Wiederholung = termin.rhythmus != alt.rhythmus || termin.art != alt.art ? .alleFolgenden : wiederholung
        let beginnDesVorkommens = vorkommen ?? alt.beginn
        switch reichweite {
        case .nurDieser:
            // „Nur diesen Termin“: das Vorkommen löst sich aus der Serie und steht für sich.
            ausgelassen[serienID, default: []].insert(beginnDesVorkommens)
            var einzeln = termin
            einzeln.id = UUID().uuidString
            einzeln.rhythmus = .nie
            einzeln.wiederkehrend = true
            abgeloest.insert(einzeln.id)
            gespeicherteTermine.append(einzeln)
            return einzeln
        case .alleFolgenden:
            var neu = termin
            neu.wiederkehrend = istSerie(termin)
            if vorkommen == nil {
                neu.id = serienID
                gespeicherteTermine[i] = neu
            } else {
                // Ab einem späteren Vorkommen teilt sich die Serie: die alte endet davor, eine neue beginnt.
                serienEnde[serienID] = beginnDesVorkommens
                neu.id = UUID().uuidString
                gespeicherteTermine.append(neu)
            }
            return neu
        }
    }

    public func erledigt(_ aufgabe: Aufgabe, _ wert: Bool) throws {
        try pruefe(.erinnerungen)
        guard let i = gespeicherteAufgaben.firstIndex(where: { $0.id == aufgabe.id }) else { throw SpeicherFehler.nichtGefunden }
        gespeicherteAufgaben[i].erledigt = wert
    }

    public func erinnerungsListen() -> [KalenderInfo] {
        var gesehen = Set<String>()
        let ausAufgaben = gespeicherteAufgaben.compactMap { a in
            let id = a.listeID.isEmpty ? a.liste : a.listeID
            return gesehen.insert(id).inserted ? KalenderInfo(id: id, titel: a.liste) : nil
        }
        return ausAufgaben + angelegteListen.filter { gesehen.insert($0.id).inserted }
    }

    /// Listen, die `listeAnlegen` angelegt hat (auch ohne Aufgabe darin).
    private var angelegteListen: [KalenderInfo] = []

    public func listeAnlegen(_ name: String) throws -> KalenderInfo {
        try pruefe(.erinnerungen)
        if let da = erinnerungsListen().first(where: { $0.titel == name }) { return da }
        let neu = KalenderInfo(id: UUID().uuidString, titel: name)
        angelegteListen.append(neu)
        return neu
    }

    public func loeschen(_ aufgabe: Aufgabe) throws {
        try pruefe(.erinnerungen)
        guard let i = gespeicherteAufgaben.firstIndex(where: { $0.id == aufgabe.id }) else { throw SpeicherFehler.nichtGefunden }
        gespeicherteAufgaben.remove(at: i)
    }

    public func kalenderListe() -> [KalenderInfo] {
        var gesehen = Set<String>()
        return gespeicherteTermine.compactMap { t in
            let id = t.kalenderID.isEmpty ? t.kalender : t.kalenderID
            return gesehen.insert(id).inserted ? KalenderInfo(id: id, titel: t.kalender, farbe: t.farbe) : nil
        }
    }

    public func loeschen(_ termin: Termin, wiederholung: Wiederholung = .nurDieser) throws {
        try pruefe(.kalender)
        letzteWiederholung = wiederholung
        let (serienID, vorkommen) = serie(termin.id)
        guard let i = gespeicherteTermine.firstIndex(where: { $0.id == serienID }) else { throw SpeicherFehler.nichtGefunden }
        let alt = gespeicherteTermine[i]
        if istSerie(alt), !abgeloest.contains(serienID) {
            let beginnDesVorkommens = vorkommen ?? alt.beginn
            if wiederholung == .nurDieser {
                ausgelassen[serienID, default: []].insert(beginnDesVorkommens)
                return
            }
            if vorkommen != nil {
                serienEnde[serienID] = beginnDesVorkommens
                return
            }
        }
        gespeicherteTermine.remove(at: i)
    }

    public func aufgaben() async throws -> [Aufgabe] {
        try pruefe(.erinnerungen)
        return gespeicherteAufgaben
    }

    @discardableResult
    public func sichern(_ aufgabe: Aufgabe, neu: Bool = false) throws -> Aufgabe {
        try pruefe(.erinnerungen)
        if let i = gespeicherteAufgaben.firstIndex(where: { $0.id == aufgabe.id }) {
            // Wie EventKit: die Notiz einer vorhandenen Erinnerung schreibt Mothership nicht.
            var neuStand = aufgabe
            neuStand.notiz = gespeicherteAufgaben[i].notiz
            gespeicherteAufgaben[i] = neuStand
            return neuStand
        } else if neu {
            gespeicherteAufgaben.append(aufgabe)
        } else {
            throw SpeicherFehler.nichtGefunden
        }
        return aufgabe
    }
}
