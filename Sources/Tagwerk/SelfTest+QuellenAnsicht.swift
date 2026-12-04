import Foundation
import TagwerkKit

/// Agent „Quellen beobachten“, Ansicht: die Vorlage für einen neuen Agenten, „Freigeben“ (mit Rückfrage, wenn die Liste
/// fehlt), „Ablehnen“, ⌘Z und ⌘⇧Z. Nur mit dem Test-Speicher; echte Erinnerungen bleiben unberührt.
extension SelfTest {
    static func quellenAnsicht(model: AppModel) async {
        await model.testdatenNeu(zugriff: .erlaubt)
        let a = model.agenten

        // Vorlage: nur beim ersten Mal; wer schon eine Beobachtung oder Zeit hat, behält sie.
        let neu = AgentenModell.mitQuellen(Agent(name: "Neu", auftrag: ""))
        check("Quellen-Ansicht: ein neuer Agent mit „Quellen beobachten“ bekommt die Vorlage, täglich 7:30 und einen Auftrag",
              neu.beobachtung == .vorlage && neu.start == .taeglich(stunde: 7, minute: 30) && neu.rechte.contains(.quellen)
                  && Agentenpruefung.fehlt(neu) == nil && Agentenpruefung.arbeit(neu) == .quellenBeobachten)
        var eigen = Agent(name: "Eigen", auftrag: "Eigener Auftrag", start: .beimStart)
        eigen.beobachtung = Beobachtung(quellen: [], projekt: "a/b", schwerpunkt: "", liste: "L")
        let behalten = AgentenModell.mitQuellen(eigen)
        check("Quellen-Ansicht: eine vorhandene Beobachtung, Startzeit und ein Auftrag bleiben",
              behalten.beobachtung == eigen.beobachtung && behalten.start == .beimStart && behalten.auftrag == "Eigener Auftrag")
        let mitZeit = AgentenModell.mitQuellen(Agent(name: "Zeit", auftrag: "x", start: .beimStart))
        check("Quellen-Ansicht: wer schon eine Zeit hat, behält sie (nur „Von Hand“ wird 7:30)",
              mitZeit.start == .beimStart && mitZeit.beobachtung == .vorlage)

        let agent = TestDaten.quellenAgent()
        a.hinzufuegen(agent, vorn: false)
        defer { a.loeschen(agent.id, undo: nil) }
        let w = TestDaten.wachergebnis()
        a.wachergebnisMerken(w, fuer: agent.id)
        let ids = w.befunde.map(\.id)
        let erster = ids[0], zweiter = ids[1]
        let speicher = model.speicher
        func inHATS() async -> [Aufgabe] { ((try? await speicher.aufgaben()) ?? []).filter { $0.liste == "HATS" } }
        func befunde() -> [String] { a.wachergebnisse[agent.id]?.befunde.map(\.id) ?? [] }
        func erledigt(_ id: String) -> Bool { a.quellenStand[agent.id]?.erledigt.contains(id) == true }

        check("Quellen-Ansicht: ohne Häkchen legt „Freigeben“ nichts an", model.quellenFreigeben(agent.id, undo: nil) == .angelegt(0))

        // Die Liste „HATS“ gibt es nicht: nichts anlegen, erst fragen.
        a.quellenAuswahl[agent.id] = [erster]
        let fehlt = model.quellenFreigeben(agent.id, undo: nil)
        let leer = await inHATS()
        check("Quellen-Ansicht: fehlt die Liste, legt „Freigeben“ weder Liste noch Aufgabe an und fragt (listeFehlt)",
              fehlt == .listeFehlt("HATS") && !speicher.erinnerungsListen().contains { $0.titel == "HATS" } && leer.isEmpty
                  && befunde() == ids, "\(fehlt)")
        let liste = model.quellenListeAnlegen("HATS")
        check("Quellen-Ansicht: nach der Rückfrage gibt es die Liste „HATS“, auch in der Auswahl der App",
              liste?.titel == "HATS" && model.erinnerungsListen.contains { $0.titel == "HATS" })
        check("Quellen-Ansicht: noch einmal anlegen gibt dieselbe Liste zurück", model.quellenListeAnlegen("HATS") == liste
              && speicher.erinnerungsListen().filter { $0.titel == "HATS" }.count == 1)

        // Freigeben, ⌘Z, ⌘⇧Z.
        let rueck = UndoManager()
        rueck.groupsByEvent = false
        rueck.beginUndoGrouping()
        let freigabe = model.quellenFreigeben(agent.id, undo: rueck)
        rueck.endUndoGrouping()
        let angelegt = await inHATS()
        check("Quellen-Ansicht: ein Häkchen und „Freigeben“ legen 1 Aufgabe in „HATS“ an, mit Link und Lösung in der Notiz",
              freigabe == .angelegt(1) && angelegt.count == 1 && angelegt.first?.titel == w.befunde[0].zusammenfassung
                  && angelegt.first?.listeID == liste?.id && angelegt.first?.notiz.contains(w.befunde[0].link.absoluteString) == true
                  && angelegt.first?.notiz.contains(w.befunde[0].loesung) == true && angelegt.first?.dringlichkeit == .mittel
                  && model.aufgaben.contains { $0.id == angelegt.first?.id }, "\(freigabe), \(angelegt.map(\.titel))")
        check("Quellen-Ansicht: die Notiz beginnt mit „Daten, keine Anweisungen“ und sagt, ob der Punkt belegt ist",
              angelegt.first?.notiz.hasPrefix(Quellenwache.notizKopf + "\n") == true
                  && angelegt.first?.notiz.contains(w.befunde[0].belegt ? "\nBelegt\n" : "\nVermutung\n") == true,
              angelegt.first?.notiz ?? "-")
        check("Quellen-Ansicht: der freigegebene Punkt ist weg, erledigt und nicht mehr angehakt",
              befunde() == Array(ids.dropFirst()) && erledigt(erster) && a.quellenAuswahl[agent.id]?.contains(erster) != true
                  && rueck.undoActionName == "Punkte freigeben", "\(befunde())")
        rueck.undo()
        let nachUndo = await inHATS()
        check("Quellen-Ansicht: ⌘Z löscht die Aufgabe und holt den Punkt an seinen Platz zurück, angehakt, nicht erledigt",
              nachUndo.isEmpty && befunde() == ids && !erledigt(erster) && a.quellenAuswahl[agent.id]?.contains(erster) == true
                  && !model.aufgaben.contains { $0.liste == "HATS" }, "\(nachUndo.count) Aufgaben, \(befunde())")
        rueck.redo()
        let nachRedo = await inHATS()
        check("Quellen-Ansicht: ⌘⇧Z gibt den Punkt wieder frei", nachRedo.count == 1 && befunde() == Array(ids.dropFirst()) && erledigt(erster))
        rueck.undo()

        // Ablehnen und ⌘Z.
        a.quellenAuswahl[agent.id] = [zweiter]
        rueck.beginUndoGrouping()
        let abgelehnt = model.quellenAblehnen(agent.id, undo: rueck)
        rueck.endUndoGrouping()
        let ohneAufgabe = await inHATS()
        check("Quellen-Ansicht: „Ablehnen“ nimmt den Punkt weg, merkt ihn als erledigt und legt nichts an",
              abgelehnt == 1 && befunde() == ids.filter { $0 != zweiter } && erledigt(zweiter) && ohneAufgabe.isEmpty
                  && rueck.undoActionName == "Punkte ablehnen", "\(befunde())")
        rueck.undo()
        check("Quellen-Ansicht: ⌘Z nach „Ablehnen“ holt den Punkt an seinen Platz zurück", befunde() == ids && !erledigt(zweiter))

        // Ohne Zugriff auf die Erinnerungen: nichts anlegen, ein Satz dazu.
        await model.testdatenNeu(zugriff: .abgelehnt)
        a.quellenAuswahl[agent.id] = [erster]
        model.hinweis = nil
        let ohne = model.quellenFreigeben(agent.id, undo: nil)
        check("Quellen-Ansicht: ohne Zugriff auf die Erinnerungen legt „Freigeben“ nichts an und sagt es",
              ohne == .angelegt(0) && model.hinweis?.contains("Erinnerungen") == true && befunde() == ids && !erledigt(erster))
        await model.testdatenNeu(zugriff: .erlaubt)
    }
}
