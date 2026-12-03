import Foundation

/// Wo ein Termin im Stundenraster steht: Minuten ab Tagesbeginn, Dauer, und welche Spalte er sich
/// mit überschneidenden Terminen teilt.
public struct Platzierung: Sendable, Equatable, Identifiable {
    public var termin: Termin
    /// Minuten ab 00:00 des Tages.
    public var oben: Double
    /// Dauer in Minuten, innerhalb des Tages.
    public var dauer: Double
    /// Spalte innerhalb der Gruppe überschneidender Termine, ab 0.
    public var spalte: Int
    /// Wie viele Spalten sich die Gruppe teilt.
    public var spalten: Int
    public var id: String { termin.id }
}

/// Die Regel für Woche und Heute: Termine mit Uhrzeit ins Stundenraster eines Tages setzen.
public enum Tagesraster {
    /// So hoch wird ein Termin mindestens gezeichnet, in Minuten.
    public static let mindestDauer: Double = 20

    /// Minuten ab 00:00 nach der Uhr, nicht nach verstrichener Zeit.
    public static func minuten(_ datum: Date, _ kalender: Calendar) -> Double {
        let teile = kalender.dateComponents([.hour, .minute, .second], from: datum)
        return Double((teile.hour ?? 0) * 60 + (teile.minute ?? 0)) + Double(teile.second ?? 0) / 60
    }

    public static func platzieren(_ termine: [Termin], tag: DateInterval,
                                  kalender: Calendar = Monatsraster.kalender()) -> [Platzierung] {
        let liste = termine
            .filter { !$0.ganztaegig && $0.beginn < tag.end && $0.ende > tag.start }
            .sorted { $0.beginn != $1.beginn ? $0.beginn < $1.beginn : $0.titel < $1.titel }
            .map { termin in
                // Uhrzeit statt verstrichener Zeit: an Tagen mit 23 oder 25 Stunden steht 10:00 trotzdem bei 10:00.
                // Kein `max` auf Date: es benutzt `>=` (FIXLOG 2026-11-26).
                let oben = termin.beginn < tag.start ? 0 : minuten(termin.beginn, kalender)
                let unten = termin.ende < tag.end ? minuten(termin.ende, kalender) : 24 * 60
                return Platzierung(termin: termin, oben: oben, dauer: unten < oben ? 0 : unten - oben,
                                   spalte: 0, spalten: 1)
            }
        // Gruppen aus Terminen, die sich (auch über Dritte) überschneiden; in jeder Gruppe nimmt
        // ein Termin die erste Spalte, deren letzter Termin schon vorbei ist.
        var ergebnis: [Platzierung] = []
        var gruppe: [Platzierung] = []
        var gruppenEnde = -Double.infinity
        var spaltenEnde: [Double] = []
        func gruppeAbschliessen() {
            ergebnis += gruppe.map { var p = $0; p.spalten = spaltenEnde.count; return p }
            gruppe = []; spaltenEnde = []
        }
        for var p in liste {
            // Kurze Termine werden mindestens 20 Minuten hoch gezeichnet; so viel Platz belegen sie auch hier,
            // damit der nächste Termin in derselben Spalte sie nicht überdeckt.
            let ende = p.oben + max(p.dauer, mindestDauer)
            if !(p.oben < gruppenEnde) { gruppeAbschliessen() }
            if let frei = spaltenEnde.firstIndex(where: { !(p.oben < $0) }) {
                p.spalte = frei
                spaltenEnde[frei] = ende
            } else {
                p.spalte = spaltenEnde.count
                spaltenEnde.append(ende)
            }
            gruppe.append(p)
            gruppenEnde = gruppe.count == 1 ? ende : max(gruppenEnde, ende)
        }
        gruppeAbschliessen()
        return ergebnis
    }
}
