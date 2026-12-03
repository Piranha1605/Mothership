import Foundation

/// Die Gruppen der Aufgaben-Seite, in dieser Reihenfolge.
public enum AufgabenGruppe: String, Sendable, CaseIterable {
    case ueberfaellig, heute, demnaechst, ohneDatum, erledigt
}

/// Die Regel der Aufgaben-Seite: welche Aufgabe in welche Gruppe gehört und in welcher Reihenfolge.
public enum Aufgabenliste {
    /// In welche Gruppe eine Aufgabe gehört. Überfällig heißt: Datum vor heute (nicht nur vor jetzt) und nicht erledigt.
    public static func gruppe(_ a: Aufgabe, jetzt: Date, kalender: Calendar = Monatsraster.kalender()) -> AufgabenGruppe {
        if a.erledigt { return .erledigt }
        guard let faellig = a.faellig else { return .ohneDatum }
        let heute = Monatsraster.tag(jetzt, kalender: kalender)
        if faellig < heute.start { return .ueberfaellig }
        return faellig < heute.end ? .heute : .demnaechst
    }

    /// Die Reihenfolge innerhalb einer Gruppe: früher zuerst, ohne Datum zuletzt; bei gleichem Zeitpunkt die dringlichere; dann nach Titel.
    public static func vorher(_ a: Aufgabe, _ b: Aufgabe) -> Bool {
        let x = a.faellig ?? .distantFuture, y = b.faellig ?? .distantFuture
        if x != y { return x < y }
        if a.dringlichkeit != b.dringlichkeit { return b.dringlichkeit < a.dringlichkeit }
        return a.titel < b.titel
    }

    public static func gruppen(_ aufgaben: [Aufgabe], jetzt: Date, mitErledigten: Bool = false,
                               kalender: Calendar = Monatsraster.kalender()) -> [(AufgabenGruppe, [Aufgabe])] {
        let einsortiert = Dictionary(grouping: aufgaben) { gruppe($0, jetzt: jetzt, kalender: kalender) }
        return AufgabenGruppe.allCases.compactMap { art in
            guard art != .erledigt || mitErledigten, let liste = einsortiert[art], !liste.isEmpty else { return nil }
            return (art, liste.sorted(by: vorher))
        }
    }
}
