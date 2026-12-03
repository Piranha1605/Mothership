import Foundation

/// Die Regel des Widgets „Dringend“ auf der Startseite.
public enum Dringend {
    /// Offene Aufgaben, die überfällig sind, heute fällig sind oder hoch dringlich; die überfälligen zuerst.
    public static func aufgaben(_ aufgaben: [Aufgabe], jetzt: Date,
                                kalender: Calendar = Monatsraster.kalender()) -> [Aufgabe] {
        func dringend(_ a: Aufgabe) -> Bool {
            switch Aufgabenliste.gruppe(a, jetzt: jetzt, kalender: kalender) {
            case .ueberfaellig, .heute: true
            case .demnaechst, .ohneDatum: a.dringlichkeit == .hoch
            case .erledigt: false
            }
        }
        // Nach Datum: so stehen die überfälligen vorn, dann die von heute, dann die hoch dringlichen; ohne Datum zuletzt.
        return aufgaben.filter(dringend).sorted(by: Aufgabenliste.vorher)
    }
}
