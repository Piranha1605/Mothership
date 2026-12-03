import Foundation

/// Feintuning 14: die Systemleiste unten im Hauptfenster. Die Zähler des Netzwerks und was die Leiste daraus schreibt.
public struct Netzzaehler: Sendable, Equatable {
    /// Empfangene und gesendete Bytes seit dem Start, summiert über alle Netzwerke außer der Schleife (lo0).
    public var empfangen: UInt64
    public var gesendet: UInt64

    public init(empfangen: UInt64, gesendet: UInt64) {
        self.empfangen = empfangen
        self.gesendet = gesendet
    }
}

/// Bytes je Sekunde nach unten und oben.
public struct Netzrate: Sendable, Equatable {
    public var runter: Double
    public var hoch: Double

    public init(runter: Double, hoch: Double) {
        self.runter = runter
        self.hoch = hoch
    }
}

/// Was die Leiste zeigt: kurze Werte für die Leiste, ausführliche für den Tooltip und VoiceOver.
public struct Leistenwert: Sendable, Equatable, Identifiable {
    public enum Art: String, Sendable, CaseIterable { case prozessor, speicher, platte, netz, ki }
    public var art: Art
    /// „12 %“, „9,8 / 16,0 GB“, „361,4 GB frei“, „↓ 1,2 MB/s ↑ 40 KB/s“
    public var wert: String
    /// 0 bis 1 für den kleinen Balken; nil ohne Balken.
    public var anteil: Double?
    /// Tooltip und VoiceOver, ein ganzer Satz.
    public var erklaerung: String
    public var id: Art { art }
}

public enum Systemleiste {
    /// Rate zwischen zwei Messungen. Die Zähler eines Netzwerks laufen bei 4 GB über; ein Sprung nach unten (neues
    /// Netzwerk, Überlauf) gibt für diese Messung 0 statt einer Riesenzahl.
    public static func rate(vorher: Netzzaehler, nachher: Netzzaehler, sekunden: Double) -> Netzrate {
        guard sekunden > 0 else { return Netzrate(runter: 0, hoch: 0) }
        func diff(_ a: UInt64, _ b: UInt64) -> Double { b >= a ? Double(b - a) / sekunden : 0 }
        return Netzrate(runter: diff(vorher.empfangen, nachher.empfangen), hoch: diff(vorher.gesendet, nachher.gesendet))
    }

    /// „0 KB/s“, „40 KB/s“, „1,2 MB/s“, „12 MB/s“ (dezimal, wie der Finder und die Aktivitätsanzeige).
    public static func rate(_ bytesProSekunde: Double) -> String {
        let komma = Textsprache.locale.decimalSeparator ?? ","
        let kb = bytesProSekunde / 1000
        if kb < 1000 { return "\(Int(kb.rounded())) KB/s" }
        let mb = kb / 1000
        if mb < 10 {
            let zehntel = Int((mb * 10).rounded())
            return "\(zehntel / 10)\(komma)\(zehntel % 10) MB/s"
        }
        return "\(Int(mb.rounded())) MB/s"
    }

    /// Die vier Werte des Systems, in fester Reihenfolge. Ohne Messung „–“.
    public static func werte(_ werte: Systemwerte?, netz: Netzrate?) -> [Leistenwert] {
        let ringe = Dictionary(uniqueKeysWithValues: Systemanzeige.ringe(werte).map { ($0.art, $0) })
        var liste: [Leistenwert] = []
        if let p = ringe[.prozessor] {
            liste.append(Leistenwert(art: .prozessor, wert: p.wert, anteil: p.anteil, erklaerung: p.vorlesen))
        }
        if let s = werte?.speicher {
            let a = Systemanzeige.anteil(s)
            liste.append(Leistenwert(art: .speicher, wert: kurzBelegt(s), anteil: a,
                                     erklaerung: String(localized: "Arbeitsspeicher: \(Systemanzeige.belegt(s, .binaer)) belegt (\(Systemanzeige.prozent(a)))")))
        } else if let r = ringe[.speicher] {
            liste.append(Leistenwert(art: .speicher, wert: r.wert, anteil: nil, erklaerung: r.vorlesen))
        }
        if let d = werte?.platte {
            let a = Systemanzeige.anteil(d)
            let frei = Systemanzeige.groesse(Swift.max(d.gesamt - d.belegt, 0), .dezimal)
            liste.append(Leistenwert(art: .platte, wert: String(localized: "\(frei) frei"), anteil: a,
                                     erklaerung: String(localized: "Festplatte: \(frei) frei, \(Systemanzeige.belegt(d, .dezimal)) belegt (\(Systemanzeige.prozent(a)))")))
        } else if let r = ringe[.platte] {
            liste.append(Leistenwert(art: .platte, wert: r.wert, anteil: nil, erklaerung: r.vorlesen))
        }
        if let netz {
            let runter = rate(netz.runter), hoch = rate(netz.hoch)
            liste.append(Leistenwert(art: .netz, wert: "↓ \(runter)  ↑ \(hoch)", anteil: nil,
                                     erklaerung: String(localized: "Netzwerk: \(runter) empfangen, \(hoch) gesendet")))
        } else {
            liste.append(Leistenwert(art: .netz, wert: "–", anteil: nil, erklaerung: String(localized: "Netzwerk, noch kein Wert")))
        }
        return liste
    }

    /// „9,8 / 16,0 GB“: belegt und gesamt, kurz für die Leiste.
    static func kurzBelegt(_ b: Belegung) -> String {
        let (z, ez) = Systemanzeige.zahlUndEinheit(b.belegt, .binaer)
        let (g, eg) = Systemanzeige.zahlUndEinheit(b.gesamt, .binaer)
        return ez == eg ? "\(z) / \(g) \(eg)" : "\(z) \(ez) / \(g) \(eg)"
    }

    /// Was die KI gerade tut, als kurzer Text: „Chat antwortet“, „2 Agenten laufen“ oder „ruhig“.
    public static func kiTaetigkeit(chatDenkt: Bool, agenten: Int, artikel: Bool) -> String {
        var teile: [String] = []
        if chatDenkt { teile.append(String(localized: "Chat antwortet")) }
        if agenten == 1 { teile.append(String(localized: "1 Agent läuft")) }
        if agenten > 1 { teile.append(String(localized: "\(agenten) Agenten laufen")) }
        if artikel { teile.append(String(localized: "liest einen Artikel")) }
        return teile.isEmpty ? String(localized: "ruhig") : teile.joined(separator: ", ")
    }
}
