import Foundation

/// Der Morgenüberblick (S-031): ein mitgelieferter Agent; ohne KI fasst Mothership den Tag selbst zusammen.
public enum Morgenueberblick {
    /// Feste Kennung, damit Mothership ihn wiedererkennt (auch umbenannt).
    public static let kennung = UUID(uuidString: "6A0E3C1F-4B7D-4E2A-9C5D-0F1E2D3C4B5A")!

    /// Name und Auftrag in der Sprache von Mothership; die Person kann beides ändern.
    public static var agent: Agent {
        Agent(id: kennung, name: String(localized: "Morgenüberblick"),
              auftrag: String(localized: "Fasse meinen Tag in wenigen Sätzen zusammen: die Termine von heute, die dringenden Aufgaben und was ich zuerst tun sollte."),
              start: .taeglich(stunde: 7, minute: 0), rechte: [.termine, .aufgaben], mitgeliefert: true)
    }

    public static func istMorgenueberblick(_ agent: Agent) -> Bool { agent.id == kennung }

    /// Der Überblick ohne KI, in einfachen Sätzen.
    /// `ohneZugriff`: was der Mac Mothership gerade nicht lesen lässt; dann steht das da statt „keine“.
    public static func ohneKI(termine: [Termin], aufgaben: [Aufgabe], ohneZugriff: Set<Agentenrecht> = [], jetzt: Date,
                              kalender: Calendar = Monatsraster.kalender()) -> String {
        let tag = Textsprache.format("EEEEdMMMM", kalender: kalender), zeit = Textsprache.format("jmm", kalender: kalender)
        var zeilen = [String(localized: "Guten Morgen! Heute ist \(tag.string(from: jetzt)).")]
        let heute = Monatsraster.termineAm(Monatsraster.tag(kalender.startOfDay(for: jetzt), kalender: kalender), aus: termine)
        if ohneZugriff.contains(.termine) {
            zeilen.append(String(localized: "Die Termine kann ich nicht sehen: Mothership darf den Kalender gerade nicht lesen."))
        } else if heute.isEmpty {
            zeilen.append(String(localized: "Heute stehen keine Termine an."))
        } else {
            let sortiert = heute.filter(\.ganztaegig) + heute.filter { !$0.ganztaegig }.sorted { $0.beginn < $1.beginn }
            let liste = sortiert.map { t in
                t.ganztaegig ? String(localized: "ganztägig \(t.titel)") : "\(zeit.string(from: t.beginn)) \(t.titel)"
            }.joined(separator: "; ")
            zeilen.append(String(localized: "Termine heute: \(liste)."))
        }
        let dringend = Dringend.aufgaben(aufgaben, jetzt: jetzt, kalender: kalender)
        if ohneZugriff.contains(.aufgaben) {
            zeilen.append(String(localized: "Die Aufgaben kann ich nicht sehen: Mothership darf die Erinnerungen gerade nicht lesen."))
        } else if dringend.isEmpty {
            zeilen.append(String(localized: "Nichts ist dringend."))
        } else {
            let liste = dringend.map { a in
                switch Aufgabenliste.gruppe(a, jetzt: jetzt, kalender: kalender) {
                case .ueberfaellig: String(localized: "\(a.titel) (überfällig)")
                case .heute: String(localized: "\(a.titel) (heute fällig)")
                default: String(localized: "\(a.titel) (Dringlichkeit \(a.dringlichkeit.wort))")
                }
            }.joined(separator: "; ")
            zeilen.append(String(localized: "Dringend: \(liste)."))
        }
        return zeilen.joined(separator: "\n")
    }
}
