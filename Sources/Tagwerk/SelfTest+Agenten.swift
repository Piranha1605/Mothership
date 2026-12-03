import Foundation
import TagwerkKit

/// Selbsttest für S-030: Agenten anlegen, ändern, laufen lassen, löschen; sie sehen nur, was sie dürfen.
extension SelfTest {
    static func agenten(model: AppModel) async {
        let a = model.agenten
        let ki = model.agentenTestKI
        a.liste = Agentenliste()
        check("S-030 ohne Agenten zeigt die Seite einen leeren Zustand", a.agenten.isEmpty)
        model.neuerAgent()
        guard let id = a.gewaehlt, var agent = a.agent(id) else { return check("S-030 „Neuer Agent“ legt einen an und wählt ihn", false) }
        check("S-030 „Neuer Agent“ legt einen an, zeigt die Seite Agenten und wählt ihn", model.sidebar == .agenten && agent.name == "Neuer Agent")
        // Ohne Auftrag läuft er nicht, mit Satz.
        await a.laufen(id)
        check("S-030 ohne Auftrag läuft der Agent nicht und sagt, was fehlt",
              a.fehler[id] == "Sag dem Agenten in Worten, was er tun soll." && a.ergebnisse[id] == nil)
        agent.name = "Tagesplaner"
        agent.auftrag = "Sag mir, was heute wichtig ist."
        agent.rechte = [.termine]
        a.aendern(agent)
        ki.antwort = "Heute ist Teamrunde um 9 Uhr wichtig."
        await a.laufen(id)
        check("S-030 der Agent läuft und seine Antwort steht beim Agenten", a.ergebnisse[id]?.text == ki.antwort && a.fehler[id] == nil)
        check("S-030 mit „Termine lesen“ sieht er Termine, aber keine Aufgaben und Notizen",
              ki.rahmen.contains("Teamrunde") && !ki.rahmen.contains("Rechnung prüfen") && !ki.rahmen.contains("Besprechung Kunde Meier"),
              String(ki.rahmen.prefix(200)))
        check("S-030 der Chat bleibt, wie er war (eigene Sitzung für den Agenten)", model.chat.anbieter !== ki)
        agent.rechte = [.aufgaben, .notizen]
        a.aendern(agent)
        await a.laufen(id)
        check("S-030 mit „Aufgaben“ und „Notizen“ sieht er diese, aber keine Termine",
              !ki.rahmen.contains("Teamrunde") && ki.rahmen.contains("Rechnung prüfen") && ki.rahmen.contains("Besprechung Kunde Meier"))
        // KI aus: der Agent sagt es, die letzte gute Antwort bleibt, und „täglich“ zählt den Fehlschlag nicht als Lauf.
        let gut = a.ergebnisse[id]
        model.ki.einstellungen.an = false
        await a.laufen(id)
        check("S-030 ist die KI aus, sagt der Agent das; die letzte Antwort bleibt", a.fehler[id] == AgentenFehler.kiAus.satz && a.ergebnisse[id] == gut)
        model.ki.einstellungen.an = true
        // Erlaubt, aber kein Zugriff auf den Kalender: die KI erfährt es.
        agent.rechte = [.termine]
        a.aendern(agent)
        await model.testdatenNeu(zugriff: .abgelehnt)
        await a.laufen(id)
        check("S-030 ohne Zugriff auf den Kalender erfährt der Agent das (statt „keine Termine“)",
              ki.rahmen.contains("darf Mothership den Kalender gerade nicht lesen") && model.agentenZugriffssatz(.termine) != nil)
        await model.testdatenNeu(zugriff: .erlaubt)
        // Ein gewähltes Modell, das es nicht mehr gibt: der Agent nimmt das des Chats.
        agent.modell = "programm:weg"
        a.aendern(agent)
        await a.laufen(id)
        check("S-030 gibt es sein Modell nicht mehr, läuft der Agent mit dem Modell des Chats", a.fehler[id] == nil)
        agent.modell = nil
        a.aendern(agent)
        // Stoppen und Löschen während des Laufs.
        ki.dauer = .milliseconds(200)
        let lauf = Task { await a.laufen(id) }
        try? await Task.sleep(for: .milliseconds(150))
        a.stoppen(id)
        await lauf.value
        check("S-030 „Stoppen“ hält den Agenten an, mit Satz", a.fehler[id] == "Gestoppt." && !a.laeuft.contains(id))
        // Die Uhr: täglich, nach der Uhrzeit fällig; gerade erst eingestellt nicht; nach einem Fehler erst zehn Minuten später.
        agent.start = .taeglich(stunde: 0, minute: 1)
        agent.an = true
        a.aendern(agent)
        check("S-030 gerade auf „täglich“ gestellt, läuft er heute nicht mehr von selbst", !a.faellige(jetzt: .now, kalender: model.kalender).contains { $0.id == id })
        let morgen = model.kalender.date(byAdding: .day, value: 1, to: .now)!
        check("S-030 am nächsten Tag nach der Uhrzeit ist er fällig", a.faellige(jetzt: morgen, kalender: model.kalender).contains { $0.id == id })
        ki.dauer = .milliseconds(30)
        // Täglich um 7:30 und ausschalten.
        agent.start = .taeglich(stunde: 7, minute: 30)
        agent.an = false
        a.aendern(agent)
        check("S-030 „Wann“ und „Von selbst laufen“ werden gespeichert", a.agent(id)?.start == .taeglich(stunde: 7, minute: 30) && a.agent(id)?.an == false)
        // Gelöscht, während er läuft: es wird nichts mehr geschrieben.
        let zweiter = a.neu()
        if var z = a.agent(zweiter) { z.auftrag = "Hallo"; a.aendern(z) }
        ki.dauer = .milliseconds(200)
        let lauf2 = Task { await a.laufen(zweiter) }
        try? await Task.sleep(for: .milliseconds(100))
        a.loeschen(zweiter, undo: nil)
        await lauf2.value
        check("S-030 ein gelöschter Agent schreibt nach dem Lauf nichts mehr", a.ergebnisse[zweiter] == nil && a.fehler[zweiter] == nil)
        ki.dauer = .milliseconds(30)
        a.gewaehlt = id
        // Löschen und zurückholen.
        let rueck = UndoManager()
        rueck.groupsByEvent = false
        rueck.beginUndoGrouping(); a.loeschen(id, undo: rueck); rueck.endUndoGrouping()
        check("S-030 „Agent löschen“ nimmt ihn aus der Liste", a.agent(id) == nil && a.ergebnisse[id] == nil)
        rueck.undo()
        check("S-030 ⌘Z holt den Agenten mit seiner letzten Antwort zurück", a.agent(id)?.name == "Tagesplaner" && a.ergebnisse[id] != nil)
        await morgenueberblick(model: model)
    }

    /// S-031: der mitgelieferte Morgenüberblick, im Chat und auf der Startseite; ohne KI fasst Mothership selbst zusammen.
    static func morgenueberblick(model: AppModel) async {
        let a = model.agenten
        let ki = model.agentenTestKI
        model.morgenueberblickAnlegen()
        check("S-031 der Morgenüberblick ist als Agent da: täglich um 7, Termine und Aufgaben",
              a.agent(Morgenueberblick.kennung).map { $0.start == .taeglich(stunde: 7, minute: 0) && $0.rechte == [.termine, .aufgaben] } == true)
        // Frisch angelegt läuft er nicht sofort von selbst (auch nicht nach 7 Uhr): erst zur nächsten Uhrzeit.
        // Eine Minute nach dem Anlegen (egal, wie spät es ist): noch nicht.
        let gleichDanach = Date.now.addingTimeInterval(60)
        check("S-031 frisch angelegt läuft er nicht gleich von selbst", !a.faellige(jetzt: gleichDanach, kalender: model.kalender).contains { $0.id == Morgenueberblick.kennung })
        model.chat.neuerChat()
        ki.antwort = "Heute: Teamrunde um 9 Uhr. Zuerst das Angebot an Kunde Meier."
        model.morgenueberblickJetzt()
        await warten(bis: { a.ergebnisse[Morgenueberblick.kennung] != nil && !a.laeuft.contains(Morgenueberblick.kennung) })
        check("S-031 der Überblick erscheint im Chat mit Überschrift",
              model.chat.nachrichten.last?.ueberschrift == "Morgenüberblick" && model.chat.nachrichten.last?.text == ki.antwort)
        check("S-031 die Kachel auf der Startseite zeigt den Überblick von heute",
              model.startseite.reihenfolge.contains(.morgen)
              && a.ergebnisse[Morgenueberblick.kennung].map { model.kalender.isDateInToday($0.zeit) } == true)
        // Ohne KI: Mothership fasst selbst zusammen.
        model.ki.einstellungen.an = false
        model.morgenueberblickJetzt()
        await warten(bis: { a.ergebnisse[Morgenueberblick.kennung]?.text.hasPrefix("Guten Morgen!") == true })
        check("S-031 ohne KI fasst Mothership den Tag selbst zusammen", a.ergebnisse[Morgenueberblick.kennung]?.text.contains("Teamrunde") == true
              && model.chat.nachrichten.last?.text.hasPrefix("Guten Morgen!") == true)
        model.ki.einstellungen.an = true
        check("S-031 noch einmal erstellt: nur ein Morgenüberblick im Chat", model.chat.nachrichten.filter { $0.ueberschrift == "Morgenüberblick" }.count == 1)
        // Nach dem Überblick ist die erste eigene Frage der Anfang des Chats: die KI bekommt den Rahmen.
        if let test = model.chat.anbieter as? TestKI {
            let vorher = test.neueChats
            model.chat.senden("Was steht heute an?", rahmen: model.chatRahmen)
            await warten(bis: { !model.chat.beschaeftigt })
            check("S-031 nach dem Überblick bekommt die erste Frage den Rahmen mit Terminen", test.neueChats == vorher + 1 && test.rahmen.contains("Teamrunde"))
            // Wartet ein Vorschlag, kommt der Überblick davor: der Vorschlag bleibt unten und mit Return erreichbar.
            test.erkennung = Erkennung(art: "termin", titel: "Probe", datum: TestDaten.isoTag(model.kalender).string(from: model.kalender.date(byAdding: .day, value: 1, to: .now)!), uhrzeit: "10:00")
            model.chat.senden("Morgen 10 Uhr Probe", rahmen: model.chatRahmen)
            await warten(bis: { !model.chat.beschaeftigt })
            model.morgenueberblickJetzt()
            await warten(bis: { !a.laeuft.contains(Morgenueberblick.kennung) })
            try? await Task.sleep(for: .milliseconds(200))
            check("S-031 wartet ein Vorschlag, kommt der Überblick davor", model.chat.offenerVorschlag != nil)
        }
        // Gelöscht: „Jetzt erstellen“ legt ihn wieder an.
        a.loeschen(Morgenueberblick.kennung, undo: nil)
        model.morgenueberblickJetzt()
        await warten(bis: { a.ergebnisse[Morgenueberblick.kennung] != nil })
        check("S-031 gelöscht, holt „Jetzt erstellen“ den Morgenüberblick zurück", a.agent(Morgenueberblick.kennung) != nil)
        model.chat.neuerChat()
    }
}

/// Selbsttest für S-034: Recherche im Chat und für Agenten, nur mit Erlaubnis.
extension SelfTest {
    static func recherche(model: AppModel) async {
        let chat = model.chat
        let pforte = model.internet.pforte
        let vorher = TestDaten.transport.anfragen
        chat.neuerChat()
        // Verboten: nichts geht raus, der Chat sagt warum.
        pforte.setzen(.recherche, .verboten)
        model.recherchieren("Wann wurde der Kölner Dom gebaut?")
        await warten(bis: { !chat.beschaeftigt })
        check("S-034 ohne Erlaubnis „Recherche“ geht keine Anfrage raus, der Chat sagt warum",
              TestDaten.transport.anfragen == vorher && chat.fehler?.contains("nicht erlaubt") == true)
        // Erlaubt: die Wikipedia wird gefragt, die KI antwortet daraus, die Quellen stehen darunter.
        pforte.setzen(.recherche, .erlaubt)
        model.agentenTestKI.antwort = "Mit dem Bau wurde 1248 begonnen, fertig war er 1880 [1]."
        model.recherchieren("Wann wurde der Kölner Dom gebaut?")
        await warten(bis: { !chat.beschaeftigt })
        let antwort = chat.nachrichten.last
        check("S-034 die Recherche fragt die Wikipedia, antwortet daraus und nennt Quellen",
              TestDaten.transport.anfragen == vorher + 1 && antwort?.text == model.agentenTestKI.antwort
              && antwort?.quellen.map(\.titel) == ["Kölner Dom", "Gotik"] && pforte.protokoll.first?.zweck == .recherche,
              antwort?.text ?? "-")
        check("S-034 ins Internet gehen nur die Suchwörter", pforte.protokoll.first?.was == "Suchwörter „Kölner Dom gebaut“"
              && !(pforte.protokoll.first?.adresse.contains("Wann") ?? true))
        // Ohne KI: die Anfänge der Artikel.
        model.ki.einstellungen.an = false
        model.recherchieren("Kölner Dom")
        await warten(bis: { !chat.beschaeftigt })
        check("S-034 ohne KI stehen die Anfänge der Artikel da, mit Quellen",
              chat.nachrichten.last?.text.hasPrefix("Kölner Dom: Der Kölner Dom") == true && chat.nachrichten.last?.quellen.count == 2)
        check("S-034 ohne KI bleibt der Chat für die Recherche offen", chat.rechercheModus)
        model.ki.einstellungen.an = true
        chat.rechercheModus = false
        // Zwei Fragen um Erlaubnis zugleich: die zweite wartet, die erste wird nicht still verboten.
        pforte.setzen(.recherche, .nieGefragt)
        let wetterVorher = pforte.erlaubnis(.wetter)
        pforte.setzen(.wetter, .nieGefragt)
        let erste = Task { try? await pforte.anfrage(TestDaten.wetterURL, zweck: .wetter, was: "Test") }
        try? await Task.sleep(for: .milliseconds(100))
        let zweite = Task { try? await model.wikipedia("Dom") }
        try? await Task.sleep(for: .milliseconds(100))
        let ersteFrage = model.internet.frage
        model.internet.beantworten(true)
        // Die zweite Frage kommt, sobald das erste Hinweisfenster zu ist.
        await warten(bis: { model.internet.frage == .recherche })
        let zweiteFrage = model.internet.frage
        model.internet.beantworten(false)
        _ = await erste.value
        _ = await zweite.value
        check("S-034 zwei Fragen um Erlaubnis: die zweite wartet, jede gilt für sich",
              ersteFrage == .wetter && zweiteFrage == .recherche && pforte.erlaubnis(.wetter) == .erlaubt && pforte.erlaubnis(.recherche) == .verboten)
        pforte.setzen(.wetter, wetterVorher)
        pforte.setzen(.recherche, .erlaubt)
        // Ein Agent mit „Im Internet suchen“: mit Erlaubnis bekommt er die Fundstellen, die Quellen stehen unter der Antwort.
        let a = model.agenten
        let id = a.neu()
        if var agent = a.agent(id) {
            agent.auftrag = "Was ist der Kölner Dom?"
            agent.rechte = [.internet]
            a.aendern(agent)
            await a.laufen(id)
            check("S-034 ein Agent mit „Im Internet suchen“ bekommt die Wikipedia und nennt Quellen",
                  model.agentenTestKI.rahmen.contains("Kathedrale") && a.ergebnisse[id]?.quellen.first?.titel == "Kölner Dom"
                  && model.internet.pforte.protokoll.first?.was.hasPrefix("Agent „") == true)
            pforte.setzen(.recherche, .verboten)
            let anzahl = TestDaten.transport.anfragen
            await a.laufen(id)
            check("S-034 ohne Erlaubnis sucht der Agent nicht und sagt es", TestDaten.transport.anfragen == anzahl
                  && model.agentenTestKI.rahmen.contains("nicht erlaubt") && model.agentenZugriffssatz(.internet) != nil)
            a.loeschen(id, undo: nil)
        }
        pforte.setzen(.recherche, .nieGefragt)
        chat.neuerChat()
    }
}
