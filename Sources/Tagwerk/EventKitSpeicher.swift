import AppKit
import EventKit
import Foundation
import TagwerkKit

/// Der echte Speicher-Adapter: Termine im Mac-Kalender, Aufgaben in Apples Erinnerungen.
/// Nur die App benutzt ihn; Tests, Selbsttest und Bilder nehmen `TestSpeicher`.
final class EventKitSpeicher: KalenderSpeicher {
    private let store = EKEventStore()

    func zugriff(auf quelle: Datenquelle) -> Zugriff {
        switch EKEventStore.authorizationStatus(for: quelle.ekTyp) {
        case .notDetermined: .nieGefragt
        case .fullAccess: .erlaubt
        case .denied: .abgelehnt
        case .writeOnly: .nurSchreiben
        case .restricted: .eingeschraenkt
        @unknown default: .abgelehnt
        }
    }

    func zugriffErbitten(auf quelle: Datenquelle) async -> Zugriff {
        switch quelle {
        case .kalender: _ = try? await store.requestFullAccessToEvents()
        case .erinnerungen: _ = try? await store.requestFullAccessToReminders()
        }
        return zugriff(auf: quelle)
    }

    private func pruefe(_ quelle: Datenquelle) throws {
        guard zugriff(auf: quelle) == .erlaubt else { throw SpeicherFehler.keinZugriff(quelle) }
    }

    func termine(von: Date, bis: Date) throws -> [Termin] {
        try pruefe(.kalender)
        let suche = store.predicateForEvents(withStart: von, end: bis, calendars: nil)
        return store.events(matching: suche)
            .sorted { $0.startDate < $1.startDate }
            .map(Self.termin)
    }

    @discardableResult
    func sichern(_ termin: Termin, wiederholung: Wiederholung, bisherBeginn: Date?) throws -> Termin {
        try pruefe(.kalender)
        // Kennungen aus dem Mac-Kalender enthalten „|“; fehlt so ein Termin, wird er nicht neu angelegt.
        let ausDemKalender = termin.id.contains("|")
        guard let event = vorkommen(termin.id, bisherBeginn: bisherBeginn)
                ?? (ausDemKalender ? nil : EKEvent(eventStore: store)) else {
            throw SpeicherFehler.nichtGefunden
        }
        guard termin.aenderbar else { throw SpeicherFehler.nichtAenderbar }
        if event.calendar == nil {
            event.calendar = termin.kalenderID.isEmpty ? store.defaultCalendarForNewEvents
                : store.calendar(withIdentifier: termin.kalenderID) ?? store.defaultCalendarForNewEvents
        }
        // Vor dem Überschreiben merken, wie die Serie bisher war (S-036).
        let warSerie = event.hasRecurrenceRules
        let bisherRhythmus = Self.rhythmus(event)
        let bisherArt = Self.art(event)
        let tagVerschoben = event.startDate.map { !Calendar.current.isDate($0, inSameDayAs: termin.beginn) } ?? true
        event.title = termin.titel
        event.startDate = termin.beginn
        event.endDate = termin.ende
        event.isAllDay = termin.ganztaegig
        event.location = termin.ort.isEmpty ? nil : termin.ort
        event.notes = termin.notiz.isEmpty ? nil : termin.notiz
        if !termin.kalenderID.isEmpty, !warSerie, event.calendar?.calendarIdentifier != termin.kalenderID,
           let anderer = store.calendar(withIdentifier: termin.kalenderID), anderer.allowsContentModifications {
            event.calendar = anderer
        }
        // S-036: Die Art steht als Merkzeichen im Feld „URL“; eine eigene Adresse der Person bleibt unangetastet.
        if event.url == nil || event.url?.scheme == Terminart.schema { event.url = termin.art.merkzeichen }
        // Wiederholung und Art gehören der ganzen Serie: ändern sie sich, gilt das ab hier für alle folgenden.
        var reichweite = wiederholung
        if let regeln = neueRegeln(termin, event: event, bisher: bisherRhythmus, tagVerschoben: tagVerschoben,
                                   wiederholung: wiederholung) {
            event.recurrenceRules = regeln
            if warSerie { reichweite = .alleFolgenden }
        }
        if warSerie, termin.art != bisherArt { reichweite = .alleFolgenden }
        try store.save(event, span: reichweite == .alleFolgenden ? .futureEvents : .thisEvent, commit: true)
        // „Alle folgenden“ teilt die Serie; der Kalender führt den Termin danach unter einer neuen Kennung.
        return Self.termin(event)
    }

    func erledigt(_ aufgabe: Aufgabe, _ wert: Bool) throws {
        try pruefe(.erinnerungen)
        guard let reminder = store.calendarItem(withIdentifier: aufgabe.id) as? EKReminder else {
            throw SpeicherFehler.nichtGefunden
        }
        reminder.isCompleted = wert
        try store.save(reminder, commit: true)
    }

    func erinnerungsListen() -> [KalenderInfo] {
        guard zugriff(auf: .erinnerungen) == .erlaubt else { return [] }
        let standard = store.defaultCalendarForNewReminders()?.calendarIdentifier
        return store.calendars(for: .reminder)
            .filter(\.allowsContentModifications)
            .sorted { ($0.calendarIdentifier == standard ? 0 : 1) < ($1.calendarIdentifier == standard ? 0 : 1) }
            .map { KalenderInfo(id: $0.calendarIdentifier, titel: $0.title, farbe: Self.farbe($0.color)) }
    }

    /// Neue Liste in derselben Quelle (iCloud oder „Auf meinem Mac“) wie die Standardliste der Erinnerungen.
    func listeAnlegen(_ name: String) throws -> KalenderInfo {
        try pruefe(.erinnerungen)
        if let da = erinnerungsListen().first(where: { $0.titel == name }) { return da }
        guard let quelle = store.defaultCalendarForNewReminders()?.source else { throw SpeicherFehler.nichtAenderbar }
        let liste = EKCalendar(for: .reminder, eventStore: store)
        liste.title = name
        liste.source = quelle
        try store.saveCalendar(liste, commit: true)
        return KalenderInfo(id: liste.calendarIdentifier, titel: liste.title, farbe: Self.farbe(liste.color))
    }

    func loeschen(_ aufgabe: Aufgabe) throws {
        try pruefe(.erinnerungen)
        guard let reminder = store.calendarItem(withIdentifier: aufgabe.id) as? EKReminder else {
            throw SpeicherFehler.nichtGefunden
        }
        try store.remove(reminder, commit: true)
    }

    func kalenderListe() -> [KalenderInfo] {
        guard zugriff(auf: .kalender) == .erlaubt else { return [] }
        // Der Standardkalender des Mac zuerst: den nimmt ein neuer Termin, wenn die Person nichts wählt.
        let standard = store.defaultCalendarForNewEvents?.calendarIdentifier
        return store.calendars(for: .event)
            .filter(\.allowsContentModifications)
            .sorted { ($0.calendarIdentifier == standard ? 0 : 1) < ($1.calendarIdentifier == standard ? 0 : 1) }
            .map { KalenderInfo(id: $0.calendarIdentifier, titel: $0.title, farbe: Self.farbe($0.color)) }
    }

    func loeschen(_ termin: Termin, wiederholung: Wiederholung) throws {
        try pruefe(.kalender)
        guard termin.aenderbar else { throw SpeicherFehler.nichtAenderbar }
        guard let event = vorkommen(termin.id, bisherBeginn: termin.beginn) else { throw SpeicherFehler.nichtGefunden }
        try store.remove(event, span: wiederholung == .alleFolgenden ? .futureEvents : .thisEvent, commit: true)
    }

    func aufgaben() async throws -> [Aufgabe] {
        try pruefe(.erinnerungen)
        let suche = store.predicateForReminders(in: nil)
        // EventKit ruft den Block auf einem Hintergrund-Thread auf: darum @Sendable, und übersetzt wird
        // gleich dort in `Aufgabe` (Sendable), damit keine EKReminder den Thread wechseln.
        return await withCheckedContinuation { fertig in
            store.fetchReminders(matching: suche) { @Sendable reminders in
                fertig.resume(returning: (reminders ?? []).map(Self.aufgabe))
            }
        }
    }

    @discardableResult
    func sichern(_ aufgabe: Aufgabe, neu: Bool) throws -> Aufgabe {
        try pruefe(.erinnerungen)
        guard let reminder = store.calendarItem(withIdentifier: aufgabe.id) as? EKReminder
                ?? (neu ? EKReminder(eventStore: store) : nil) else { throw SpeicherFehler.nichtGefunden }
        if !aufgabe.listeID.isEmpty, reminder.calendar?.calendarIdentifier != aufgabe.listeID,
           let liste = store.calendar(withIdentifier: aufgabe.listeID), liste.allowsContentModifications {
            reminder.calendar = liste
        }
        if reminder.calendar == nil { reminder.calendar = store.defaultCalendarForNewReminders() }
        reminder.title = aufgabe.titel
        // Die Notiz zeigt Mothership nicht; nur eine neue Erinnerung (auch eine zurückgeholte) bekommt sie.
        if neu, !aufgabe.notiz.isEmpty { reminder.notes = aufgabe.notiz }
        reminder.isCompleted = aufgabe.erledigt
        reminder.priority = aufgabe.dringlichkeit.prioritaet(vorher: reminder.priority)
        // Nur bei geändertem Datum neu setzen: so bleibt eine Erinnerung ohne Uhrzeit ohne Uhrzeit.
        let vorher = reminder.dueDateComponents.flatMap { Calendar.current.date(from: $0) }
        if vorher != aufgabe.faellig {
            // 0:00 heißt „nur ein Tag, ohne Uhrzeit“, so wie Apples Erinnerungen es speichern.
            reminder.dueDateComponents = aufgabe.faellig.map { datum in
                let teile = Calendar.current.dateComponents([.hour, .minute], from: datum)
                let ohneUhrzeit = (teile.hour ?? 0) == 0 && (teile.minute ?? 0) == 0
                return Calendar.current.dateComponents(ohneUhrzeit ? [.year, .month, .day] : [.year, .month, .day, .hour, .minute],
                                                       from: datum)
            }
        }
        try store.save(reminder, commit: true)
        return Self.aufgabe(reminder)
    }

    // MARK: Übersetzen

    /// Wiederkehrende Termine teilen sich eine Kennung; das Datum des Vorkommens macht sie eindeutig.
    nonisolated private static func termin(_ e: EKEvent) -> Termin {
        let eingeladen = !(e.organizer.map(\.isCurrentUser) ?? true)
        return Termin(id: "\(e.eventIdentifier ?? "")|\(e.occurrenceDate?.timeIntervalSince1970 ?? 0)",
                      titel: e.title ?? "",
                      beginn: e.startDate, ende: e.endDate, ganztaegig: e.isAllDay,
                      ort: e.location ?? "", kalender: e.calendar?.title ?? "",
                      kalenderID: e.calendar?.calendarIdentifier ?? "",
                      notiz: e.notes ?? "",
                      aenderbar: (e.calendar?.allowsContentModifications ?? false) && !eingeladen,
                      eingeladen: eingeladen,
                      wiederkehrend: e.hasRecurrenceRules,
                      farbe: e.calendar.flatMap { farbe($0.color) },
                      rhythmus: rhythmus(e),
                      art: art(e),
                      regel: e.recurrenceRules?.first.map(kopie),
                      eigeneAdresse: e.url != nil && e.url?.scheme != Terminart.schema)
    }

    nonisolated private static func art(_ e: EKEvent) -> Terminart {
        e.calendar?.type == .birthday ? .geburtstag : Terminart(merkzeichen: e.url)
    }

    /// Die neuen Regeln, oder nil, wenn die Regel bleibt, wie sie ist.
    /// Geschrieben wird, wenn sich der Rhythmus ändert, wenn eine Serie (alle folgenden) auf einen anderen Tag
    /// rückt (dann passt „letzter Tag im Februar“ nicht mehr), oder wenn Rückgängig eine eigene Regel zurückholt.
    /// Beim Bearbeiten eines späteren Vorkommens am selben Tag bleibt die Regel der Serie unberührt.
    private func neueRegeln(_ termin: Termin, event: EKEvent, bisher: Rhythmus, tagVerschoben: Bool,
                            wiederholung: Wiederholung) -> [EKRecurrenceRule]?? {
        if termin.rhythmus == .eigener {
            guard let kopie = termin.regel, event.recurrenceRules?.first.map(Self.kopie) != kopie else { return nil }
            return .some([Self.ekRegel(kopie)])
        }
        let serieRueckt = termin.rhythmus.wiederholtSich && tagVerschoben
            && (!event.hasRecurrenceRules || wiederholung == .alleFolgenden)
        guard termin.rhythmus != bisher || serieRueckt else { return nil }
        let gewuenscht = Wiederkehr.regel(termin.rhythmus, beginn: termin.beginn, kalender: .current)
        if termin.rhythmus == bisher, Self.regel(event) == gewuenscht { return nil }
        return .some(gewuenscht.map { [Self.ekRegel($0)] })
    }

    /// Der Rhythmus einer Regel im Mac-Kalender; alles, was Mothership nicht genau so anbietet, heißt „eigener“
    /// (alle zwei Wochen, mit Ende, jeden zweiten Dienstag, mehrere Tage …), damit Mothership es nie umschreibt.
    nonisolated private static func rhythmus(_ e: EKEvent) -> Rhythmus {
        guard let regeln = e.recurrenceRules, !regeln.isEmpty else { return .nie }
        guard regeln.count == 1, let r = regeln.first, r.interval == 1, r.recurrenceEnd == nil,
              r.weeksOfTheYear == nil, r.daysOfTheYear == nil, r.setPositions == nil else { return .eigener }
        let kal = Calendar.current
        let start = e.startDate ?? .now
        let tag = kal.component(.day, from: start), monat = kal.component(.month, from: start)
        let tage = r.daysOfTheMonth?.map(\.intValue), monate = r.monthsOfTheYear?.map(\.intValue)
        let wochentage = r.daysOfTheWeek
        func tagPasst() -> Bool { tage == nil || tage == [-1] || tage == [tag] }
        switch r.frequency {
        case .daily where wochentage == nil && tage == nil && monate == nil:
            return .taeglich
        case .weekly where tage == nil && monate == nil:
            guard let wochentage else { return .woechentlich }
            return wochentage.count == 1 && wochentage[0].weekNumber == 0
                && wochentage[0].dayOfTheWeek.rawValue == kal.component(.weekday, from: start) ? .woechentlich : .eigener
        case .monthly where wochentage == nil && monate == nil && tagPasst():
            return .monatlich
        case .yearly where wochentage == nil && (monate == nil || monate == [monat]) && tagPasst():
            return .jaehrlich
        default:
            return .eigener
        }
    }

    nonisolated private static func kopie(_ r: EKRecurrenceRule) -> Regelkopie {
        Regelkopie(frequenz: r.frequency.rawValue, intervall: r.interval,
                   wochentage: r.daysOfTheWeek?.map(\.dayOfTheWeek.rawValue) ?? [],
                   wochenNummern: r.daysOfTheWeek?.map(\.weekNumber) ?? [],
                   monatsTage: r.daysOfTheMonth?.map(\.intValue), monate: r.monthsOfTheYear?.map(\.intValue),
                   jahresWochen: r.weeksOfTheYear?.map(\.intValue), jahresTage: r.daysOfTheYear?.map(\.intValue),
                   positionen: r.setPositions?.map(\.intValue), endeDatum: r.recurrenceEnd?.endDate,
                   endeAnzahl: r.recurrenceEnd.flatMap { $0.endDate == nil ? $0.occurrenceCount : nil })
    }

    nonisolated private static func ekRegel(_ k: Regelkopie) -> EKRecurrenceRule {
        let tage = zip(k.wochentage, k.wochenNummern).compactMap { tag, nummer in
            EKWeekday(rawValue: tag).map { EKRecurrenceDayOfWeek($0, weekNumber: nummer) }
        }
        let ende: EKRecurrenceEnd? = k.endeDatum.map { EKRecurrenceEnd(end: $0) }
            ?? k.endeAnzahl.map { EKRecurrenceEnd(occurrenceCount: $0) }
        func zahlen(_ z: [Int]?) -> [NSNumber]? { z.map { $0.map { NSNumber(value: $0) } } }
        return EKRecurrenceRule(recurrenceWith: EKRecurrenceFrequency(rawValue: k.frequenz) ?? .daily,
                                interval: k.intervall, daysOfTheWeek: tage.isEmpty ? nil : tage,
                                daysOfTheMonth: zahlen(k.monatsTage), monthsOfTheYear: zahlen(k.monate),
                                weeksOfTheYear: zahlen(k.jahresWochen), daysOfTheYear: zahlen(k.jahresTage),
                                setPositions: zahlen(k.positionen), end: ende)
    }

    /// Die Regel eines Termins so, wie Mothership sie schreiben würde; nil ohne Wiederholung.
    nonisolated private static func regel(_ e: EKEvent) -> Wiederkehr.Regel? {
        let rhythmus = rhythmus(e)
        guard rhythmus.wiederholtSich, let r = e.recurrenceRules?.first else { return nil }
        return Wiederkehr.Regel(rhythmus: rhythmus, monat: r.monthsOfTheYear?.first?.intValue,
                                tagImMonat: r.daysOfTheMonth?.first?.intValue)
    }

    nonisolated private static func ekRegel(_ regel: Wiederkehr.Regel) -> EKRecurrenceRule {
        let frequenz: EKRecurrenceFrequency = switch regel.rhythmus {
        case .taeglich: .daily
        case .woechentlich: .weekly
        case .monatlich: .monthly
        default: .yearly
        }
        return EKRecurrenceRule(recurrenceWith: frequenz, interval: 1, daysOfTheWeek: nil,
                                daysOfTheMonth: regel.tagImMonat.map { [NSNumber(value: $0)] },
                                monthsOfTheYear: regel.monat.map { [NSNumber(value: $0)] },
                                weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: nil)
    }

    /// Findet genau das Vorkommen eines Termins; bei wiederkehrenden nicht nur das erste.
    /// Gesucht wird um das ursprüngliche Datum des Vorkommens und um den Tag, auf dem es jetzt steht.
    private func vorkommen(_ id: String, bisherBeginn: Date?) -> EKEvent? {
        let teile = id.split(separator: "|").map(String.init)
        guard let kennung = teile.first else { return nil }
        guard teile.count == 2, let sekunden = Double(teile[1]), sekunden != 0 else {
            return store.event(withIdentifier: kennung)
        }
        let datum = Date(timeIntervalSince1970: sekunden)
        for mitte in [datum, bisherBeginn].compactMap({ $0 }) {
            let suche = store.predicateForEvents(withStart: mitte.addingTimeInterval(-86_400),
                                                 end: mitte.addingTimeInterval(86_400), calendars: nil)
            if let gefunden = store.events(matching: suche).first(where: {
                $0.eventIdentifier == kennung && $0.occurrenceDate == datum
            }) { return gefunden }
        }
        // Ein einzelner Termin hat genau ein Vorkommen; nach dem Verschieben stimmt das alte Datum nicht mehr.
        // Bei Serien nie auf das erste Vorkommen ausweichen (FIXLOG): lieber „nicht gefunden“.
        if let einzeln = store.event(withIdentifier: kennung), !einzeln.hasRecurrenceRules { return einzeln }
        return nil
    }

    nonisolated private static func farbe(_ farbe: NSColor?) -> Farbe? {
        guard let rgb = farbe?.usingColorSpace(.sRGB) else { return nil }
        return Farbe(rot: rgb.redComponent, gruen: rgb.greenComponent, blau: rgb.blueComponent)
    }

    nonisolated private static func aufgabe(_ r: EKReminder) -> Aufgabe {
        Aufgabe(id: r.calendarItemIdentifier, titel: r.title ?? "",
                faellig: r.dueDateComponents.flatMap { Calendar.current.date(from: $0) },
                dringlichkeit: Dringlichkeit(prioritaet: r.priority), erledigt: r.isCompleted,
                liste: r.calendar?.title ?? "", listeID: r.calendar?.calendarIdentifier ?? "", notiz: r.notes ?? "")
    }
}

private extension Datenquelle {
    var ekTyp: EKEntityType { self == .kalender ? .event : .reminder }
}
