import Foundation

/// Wie weit eine Änderung an einem wiederkehrenden Termin reicht.
public enum Wiederholung: Sendable, Equatable {
    case nurDieser, alleFolgenden
}

/// Warum sich ein Termin nicht ändern lässt.
public enum Sperrgrund: Sendable, Equatable {
    case eingeladen, kalenderGesperrt
}

/// Was eine Änderung umfasst und Rückgängig daher zurückschreibt.
public enum AenderungsArt: Sendable, Equatable {
    /// Verschieben: nur Beginn, Ende, ganztägig. Was jemand anderswo am Titel geändert hat, bleibt.
    case zeiten
    /// Bearbeiten: alle Angaben, die Mothership ändern kann.
    case alles
}

/// Eine gespeicherte Änderung an einem Termin, mit allem, was Rückgängig braucht.
public struct Aenderung: Sendable, Equatable {
    public var vorher: Termin
    public var nachher: Termin
    public var wiederholung: Wiederholung
    public var art: AenderungsArt = .zeiten
}

/// Die Regeln für das Verschieben von Terminen.
public enum Verschieben {
    /// Der Termin an einem anderen Tag: gleiche Uhrzeit, gleiche Dauer; mehrtägige als Ganzes.
    public static func aufTag(_ termin: Termin, _ neuerTag: Date, kalender: Calendar = Monatsraster.kalender()) -> Termin {
        let tage = kalender.dateComponents([.day], from: kalender.startOfDay(for: termin.beginn),
                                           to: kalender.startOfDay(for: neuerTag)).day ?? 0
        var neu = termin
        // Tage addieren statt Sekunden: so bleibt die Uhrzeit auch über eine Zeitumstellung gleich.
        neu.beginn = kalender.date(byAdding: .day, value: tage, to: termin.beginn) ?? termin.beginn
        neu.ende = kalender.date(byAdding: .day, value: tage, to: termin.ende) ?? termin.ende
        return neu
    }

    /// Der Termin mit neuem Beginn, nach der Uhr auf die Viertelstunde gerundet, Dauer gleich.
    /// Nil für ganztägige, und wenn ein Termin, der bisher in einen Tag passte, über Mitternacht reichen würde.
    public static func aufZeit(_ termin: Termin, _ neuerBeginn: Date,
                               kalender: Calendar = Monatsraster.kalender()) -> Termin? {
        guard !termin.ganztaegig else { return nil }
        let tag = kalender.startOfDay(for: neuerBeginn)
        let minuten = Int((Tagesraster.minuten(neuerBeginn, kalender) / 15).rounded() * 15)
        guard minuten < 24 * 60, let beginn = uhrzeit(minuten, am: tag, kalender) else { return nil }
        let ende = beginn.addingTimeInterval(termin.ende.timeIntervalSince(termin.beginn))
        // Die Grenze Mitternacht gilt nur für Termine, die bisher in einen Tag passten.
        let bisherEinTag = kalender.isDate(termin.beginn, inSameDayAs: termin.ende.addingTimeInterval(-1))
        if bisherEinTag, let mitternacht = kalender.date(byAdding: .day, value: 1, to: tag), mitternacht < ende {
            return nil
        }
        var neu = termin
        neu.beginn = beginn
        neu.ende = ende
        return neu
    }

    /// Neuer Beginn nach einem Zug um ganze Tage und Minuten, gerechnet nach der Uhr (Zeitumstellung!).
    /// Nil, wenn der Beginn dabei vor 0:00 oder nach 24:00 des Zieltags fiele: dann springt der Termin zurück.
    public static func zielBeginn(_ termin: Termin, tage: Int, minuten: Double,
                                  kalender: Calendar = Monatsraster.kalender()) -> Date? {
        let minutenAmTag = Tagesraster.minuten(termin.beginn, kalender) + minuten
        guard !(minutenAmTag < 0), minutenAmTag < 24 * 60,
              let tag = kalender.date(byAdding: .day, value: tage, to: kalender.startOfDay(for: termin.beginn))
        else { return nil }
        return uhrzeit(Int(minutenAmTag.rounded(.down)), am: tag, kalender)
    }

    /// Ein Zeitpunkt nach der Uhr: „Minuten ab 0:00“ an einem Tag, nicht verstrichene Zeit.
    static func uhrzeit(_ minuten: Int, am tag: Date, _ kalender: Calendar) -> Date? {
        kalender.date(bySettingHour: minuten / 60, minute: minuten % 60, second: 0, of: tag)
    }

    /// Prüft, ob der Termin geändert werden darf; sonst der Grund.
    public static func sperrgrund(_ termin: Termin) -> Sperrgrund? {
        if termin.aenderbar { return nil }
        return termin.eingeladen ? .eingeladen : .kalenderGesperrt
    }

    /// Verschiebt auf einen Tag und speichert; die Rückgabe macht Rückgängig möglich.
    @MainActor
    public static func ausfuehren(_ termin: Termin, aufTag tag: Date, wiederholung: Wiederholung,
                                  in speicher: KalenderSpeicher,
                                  kalender: Calendar = Monatsraster.kalender()) throws -> Aenderung {
        try ausfuehren(termin, nach: aufTag(termin, tag, kalender: kalender), wiederholung: wiederholung, in: speicher)
    }

    /// Speichert den Termin mit seinen neuen Zeiten; die Rückgabe macht Rückgängig möglich.
    @MainActor
    public static func ausfuehren(_ termin: Termin, nach ziel: Termin, wiederholung: Wiederholung,
                                  in speicher: KalenderSpeicher, art: AenderungsArt = .zeiten) throws -> Aenderung {
        guard sperrgrund(termin) == nil else { throw SpeicherFehler.nichtAenderbar }
        let gespeichert = try speicher.sichern(ziel, wiederholung: wiederholung, bisherBeginn: termin.beginn)
        return Aenderung(vorher: termin, nachher: gespeichert, wiederholung: wiederholung, art: art)
    }

    /// Macht eine Änderung rückgängig und liefert die Gegenänderung (für Wiederherstellen).
    @MainActor
    public static func rueckgaengig(_ aenderung: Aenderung, in speicher: KalenderSpeicher) throws -> Aenderung {
        // Unter der Kennung, die der Kalender jetzt führt: beim Verschieben nur die Zeiten zurück,
        // beim Bearbeiten alle Angaben, die Mothership ändern kann.
        var zurueck: Termin
        switch aenderung.art {
        case .zeiten:
            zurueck = aenderung.nachher
            zurueck.beginn = aenderung.vorher.beginn
            zurueck.ende = aenderung.vorher.ende
            zurueck.ganztaegig = aenderung.vorher.ganztaegig
        case .alles:
            zurueck = aenderung.vorher
            zurueck.id = aenderung.nachher.id
        }
        let gespeichert = try speicher.sichern(zurueck, wiederholung: aenderung.wiederholung,
                                               bisherBeginn: aenderung.nachher.beginn)
        return Aenderung(vorher: aenderung.nachher, nachher: gespeichert, wiederholung: aenderung.wiederholung,
                         art: aenderung.art)
    }
}
