import AppKit
import FoundationModels
import TagwerkKit

/// Selbsttest für Version 3: KI (S-023 bis S-035). Im Prüfmodus antwortet eine Test-KI mit festen Antworten.
extension SelfTest {
    static func version3(model: AppModel) async {
        // S-023: KI-Einstellungen und Zustand.
        let ki = model.ki
        check("S-023 im Prüfmodus ist die KI bereit", ki.zustand == .bereit)
        ki.einstellungen.an = false
        check("S-023 ausgeschaltet meldet die KI „ausgeschaltet“ mit Satz",
              ki.zustand == .nichtVerfuegbar(.ausgeschaltet) && KIPruefung.satz(ki.zustand).contains("ausgeschaltet"))
        ki.einstellungen.an = true
        ki.standVorgeben(.modellNichtBereit)
        check("S-023 wird die Apple-KI vorbereitet, sagt Mothership das", ki.zustand == .nichtVerfuegbar(.modellLaedt))
        ki.standLesen()
        check("S-023 neu gelesen ist sie wieder bereit", ki.zustand == .bereit)

        // S-024: KI-Chat mit Test-KI.
        let chat = model.chat
        guard let test = chat.anbieter as? TestKI else { return check("S-024 im Prüfmodus antwortet die Test-KI", false) }
        chat.neuerChat()
        chat.senden("Was steht heute an?", rahmen: model.chatRahmen)
        check("S-024 nach dem Abschicken denkt die KI nach", chat.denkt && chat.nachrichten.count == 1)
        await warten(bis: { !chat.beschaeftigt })
        check("S-024 die Antwort erscheint im Chat", chat.nachrichten.map(\.rolle) == [.person, .ki]
              && chat.nachrichten.last?.text == test.antwort && !chat.denkt)
        check("S-024 die KI kennt Termine und Aufgaben", test.rahmen.contains("Teamrunde")
              && test.rahmen.contains("Angebot an Kunde Meier schicken"))
        let chatsVorher = test.neueChats
        test.dauer = .milliseconds(200)
        chat.senden("Und morgen?", rahmen: model.chatRahmen)
        await warten(bis: { chat.schreibt })
        try? await Task.sleep(for: .milliseconds(450))
        chat.stoppen()
        let teil = chat.nachrichten.last?.text ?? ""
        check("S-024 „Stopp“ bricht ab, das Geschriebene bleibt", !chat.beschaeftigt && !teil.isEmpty && teil != test.antwort, teil)
        check("S-024 eine Folgefrage bleibt im selben Chat (die KI erinnert sich)", test.neueChats == chatsVorher)
        // Nach „Stopp“ sofort neu fragen: der abgebrochene Lauf stört den neuen nicht.
        chat.senden("Noch einmal bitte", rahmen: model.chatRahmen)
        try? await Task.sleep(for: .milliseconds(300))
        check("S-024 nach „Stopp“ läuft die nächste Antwort ungestört", chat.beschaeftigt)
        await warten(bis: { !chat.beschaeftigt })
        test.dauer = .milliseconds(30)
        chat.neuerChat()
        check("S-024 „Neuer Chat“ leert den Verlauf", chat.nachrichten.isEmpty)
        // Die echte Apple-KI einmal in der Sandbox: antwortet sie überhaupt? (Kein Internet, keine Daten der Person.)
        if case .available = SystemLanguageModel.default.availability {
            var echt = ""
            let apple = AppleKI()
            do {
                for try await text in apple.antworten(frage: "Antworte nur mit dem Wort: Hallo",
                                                      anweisungen: "Du antwortest knapp auf Deutsch.", neuerChat: true) { echt = text }
            } catch {
                echt = "Fehler: \(error)"
            }
            check("S-024 die echte Apple-KI antwortet in der Sandbox", !echt.isEmpty && !echt.hasPrefix("Fehler"), echt)
        }

        // S-025: aus einem Satz wird ein Termin oder eine Aufgabe, erst nach „Anlegen“.
        chat.neuerChat()
        let morgen = model.kalender.date(byAdding: .day, value: 1, to: model.kalender.startOfDay(for: .now))!
        let iso = TestDaten.isoTag(model.kalender)
        test.erkennung = Erkennung(art: "termin", titel: "Zahnarzt Kontrolle", datum: iso.string(from: morgen), uhrzeit: "10:00")
        chat.senden("Morgen 10 Uhr Zahnarzt Kontrolle", rahmen: model.chatRahmen)
        await warten(bis: { !chat.beschaeftigt })
        guard let karte = chat.offenerVorschlag else {
            return check("S-025 ein Satz mit Termin zeigt eine Karte zum Bestätigen", false)
        }
        check("S-025 ein Satz mit Termin zeigt eine Karte, noch nichts angelegt",
              karte.text == "Soll ich diesen Termin anlegen?" && !model.termine.contains { $0.titel == "Zahnarzt Kontrolle" })
        // Ein offenes „Neuer Termin“ der Person bleibt, wie es ist.
        model.neuerTermin()
        model.entwurf?.titel = "Mein Entwurf"
        let rueck25 = UndoManager()
        rueck25.groupsByEvent = false
        rueck25.beginUndoGrouping(); model.vorschlagBestaetigen(undo: rueck25); rueck25.endUndoGrouping()
        let angelegt = model.termine.first { $0.titel == "Zahnarzt Kontrolle" }
        check("S-025 „Anlegen“ legt den Termin morgen 10 bis 11 Uhr an",
              angelegt.map { model.kalender.isDate($0.beginn, inSameDayAs: morgen)
                             && model.kalender.component(.hour, from: $0.beginn) == 10
                             && model.kalender.component(.hour, from: $0.ende) == 11 } == true
              && chat.nachrichten.last?.stand == .angelegt(angelegt?.id ?? "-"))
        check("S-025 das offene Formular der Person bleibt unberührt", model.entwurf?.titel == "Mein Entwurf")
        model.bearbeitungVerwerfen()
        rueck25.undo()
        check("S-025 ⌘Z nimmt das Anlegen zurück, die Karte wird wieder offen",
              !model.termine.contains { $0.titel == "Zahnarzt Kontrolle" } && chat.offenerVorschlag?.id == karte.id)
        test.erkennung = Erkennung(art: "aufgabe", titel: "Angebot Müller", datum: iso.string(from: morgen), dringlichkeit: "hoch")
        chat.senden("Angebot Müller bis morgen, dringend", rahmen: model.chatRahmen)
        await warten(bis: { !chat.beschaeftigt })
        check("S-025 eine Aufgabe zeigt „Soll ich diese Aufgabe anlegen?“", chat.offenerVorschlag?.text == "Soll ich diese Aufgabe anlegen?")
        rueck25.beginUndoGrouping(); model.vorschlagBestaetigen(undo: rueck25); rueck25.endUndoGrouping()
        let aufgabe25 = model.aufgaben.first { $0.titel == "Angebot Müller" }
        check("S-025 aus „bis morgen, dringend“ wird eine hoch dringliche Aufgabe", aufgabe25?.dringlichkeit == .hoch)
        if case .angelegt(let id)? = chat.nachrichten.last?.stand, let vorschlag = chat.nachrichten.last?.vorschlag {
            model.vorschlagZeigen(vorschlag, id: id)
        }
        check("S-025 „In den Aufgaben zeigen“ wählt genau diese Aufgabe",
              model.sidebar == .aufgaben && model.ausgewaehlteAufgabe == aufgabe25?.id)
        rueck25.undo()
        // „Verwerfen“ legt nichts an; ⌘Z holt die Karte zurück.
        test.erkennung = Erkennung(art: "termin", titel: "Friseur", datum: iso.string(from: morgen), uhrzeit: "16:00")
        chat.senden("Morgen 16 Uhr Friseur", rahmen: model.chatRahmen)
        await warten(bis: { !chat.beschaeftigt })
        rueck25.beginUndoGrouping(); model.vorschlagVerwerfen(undo: rueck25); rueck25.endUndoGrouping()
        check("S-025 „Verwerfen“ legt nichts an und zeigt „Nicht angelegt“",
              chat.nachrichten.last?.stand == .verworfen && !model.termine.contains { $0.titel == "Friseur" })
        rueck25.undo()
        check("S-025 ⌘Z nach „Verwerfen“ holt die Karte zurück", chat.offenerVorschlag != nil)
        chat.stand(.verworfen, fuer: chat.nachrichten.last!.id)
        // Ohne Zugriff auf den Kalender sagt die Karte, warum es nicht geht.
        await model.testdatenNeu(zugriff: .abgelehnt)
        test.erkennung = Erkennung(art: "termin", titel: "Physio", datum: iso.string(from: morgen), uhrzeit: "9:00")
        chat.senden("Morgen 9 Uhr Physio", rahmen: model.chatRahmen)
        await warten(bis: { !chat.beschaeftigt })
        model.vorschlagBestaetigen(undo: nil)
        if case .fehlgeschlagen(let satz)? = chat.nachrichten.last?.stand {
            check("S-025 ohne Zugriff steht der Grund unter der Karte", satz.contains("Kalender"), satz)
        } else {
            check("S-025 ohne Zugriff steht der Grund unter der Karte", false, "\(String(describing: chat.nachrichten.last?.stand))")
        }
        await model.testdatenNeu(zugriff: .erlaubt)
        // Fragen gehen ohne Erkennung gleich an die KI.
        test.erkennung = Erkennung(art: "termin", titel: "Falsch", datum: iso.string(from: morgen), uhrzeit: "10:00")
        chat.senden("Wann habe ich morgen Zeit?", rahmen: model.chatRahmen)
        await warten(bis: { !chat.beschaeftigt })
        check("S-025 ohne Bitte zum Anlegen antwortet die KI wie sonst", chat.nachrichten.last?.vorschlag == nil
              && chat.nachrichten.last?.rolle == .ki)
        test.erkennung = nil
        chat.neuerChat()
        // Die echte Apple-KI liest einen Satz (in der Sandbox, ohne Internet).
        if case .available = SystemLanguageModel.default.availability {
            let gelesen = try? await AppleKI().erkennen("Morgen 10 Uhr Zahnarzt", jetzt: .now)
            check("S-025 die echte Apple-KI erkennt „Morgen 10 Uhr Zahnarzt“ als Termin morgen um 10",
                  gelesen?.art == "termin" && gelesen?.datum == iso.string(from: morgen) && gelesen?.uhrzeit.hasPrefix("10") == true,
                  "\(gelesen.map { "\($0.art) \($0.titel) \($0.datum) \($0.uhrzeit)" } ?? "nichts")")
        }
        await notizaufgaben(model: model, test: test)
        await diagrammAusWorten(model: model, test: test)
        await modelle(model: model)
        await sprechen(model: model)
        await agenten(model: model)
        await recherche(model: model)
        await kiInSystemanzeige(model: model)
        await systemleiste(model: model)
        await dateienAgent(model: model)
    }

    /// S-028: Modelle, Aufgaben, eigenes KI-Programm (im Prüfmodus eine Attrappe ohne Netz), Speichergrenze.
    static func modelle(model: AppModel) async {
        let ki = model.ki
        guard let leitung = ki.leitung as? TestLeitung else { return check("S-028 im Prüfmodus spricht Mothership mit einer Attrappe", false) }
        check("S-028 von Anfang an: Chat bei der Apple-KI, Sprache bei Apples Spracherkennung",
              ki.verwaltung.modell(fuer: .chat)?.id == Modelleintrag.appleKI.id
              && ki.verwaltung.modell(fuer: .sprache)?.id == Modelleintrag.appleSprache.id)
        await ki.verbindungPruefen("https://api.example.com")
        if case .fehler(let satz) = ki.programmStand { check("S-028 eine Adresse außerhalb dieses Mac wird abgelehnt", satz.contains("diesem Mac"), satz) }
        else { check("S-028 eine Adresse außerhalb dieses Mac wird abgelehnt", false) }
        leitung.laeuft = false
        await ki.verbindungPruefen("localhost:11434")
        if case .fehler(let satz) = ki.programmStand { check("S-028 läuft das Programm nicht, sagt Mothership das", satz.contains("antwortet kein"), satz) }
        else { check("S-028 läuft das Programm nicht, sagt Mothership das", false) }
        leitung.laeuft = true
        await ki.verbindungPruefen("localhost:11434")
        check("S-028 „Verbindung prüfen“ findet die Modelle des Programms mit Größe",
              ki.programmStand == .verbunden(anzahl: 2) && ki.verwaltung.adresse == "http://localhost:11434"
              && ki.verwaltung.modelle.first { $0.name == "llama3.2:latest" }?.speicherGB == 3)
        ki.zuordnen(.chat, "programm:qwen2.5:32b")
        check("S-028 ein Modell über der Speichergrenze bekommt keine Aufgabe, mit Grund",
              ki.verwaltung.modell(fuer: .chat)?.id == Modelleintrag.appleKI.id && ki.modellHinweis?.contains("mehr als die Grenze") == true)
        ki.zuordnen(.chat, "programm:llama3.2:latest")
        check("S-028 mit einem Modell aus dem Programm antwortet der Chat über das Programm",
              model.chat.anbieter is ProgrammKI && ki.zustand == .bereit)
        model.chat.senden("Hallo", rahmen: model.chatRahmen)
        await warten(bis: { !model.chat.beschaeftigt })
        check("S-028 die Antwort des Programms erscheint im Chat", model.chat.nachrichten.last?.text == leitung.antwort,
              model.chat.nachrichten.last?.text ?? "-")
        leitung.laeuft = false
        model.chat.senden("Noch was", rahmen: model.chatRahmen)
        await warten(bis: { !model.chat.beschaeftigt })
        check("S-028 läuft das Programm nicht mehr, sagt der Chat das", model.chat.fehler == KIFehler.programmAntwortetNicht.satz)
        leitung.laeuft = true
        leitung.ohneModell = true
        model.chat.senden("Und jetzt?", rahmen: model.chatRahmen)
        await warten(bis: { !model.chat.beschaeftigt })
        check("S-028 kennt das Programm das Modell nicht mehr, sagt der Chat genau das", model.chat.fehler == KIFehler.modellFehlt.satz)
        leitung.ohneModell = false
        model.chat.eingabe = "Halb getippt"
        ki.zuordnen(.chat, Modelleintrag.appleKI.id)
        check("S-028 ein anderes Modell beginnt einen neuen Chat, der angefangene Text bleibt",
              model.chat.nachrichten.isEmpty && model.chat.eingabe == "Halb getippt" && model.chat.anbieter is TestKI)
        model.chat.eingabe = ""
        ki.zuordnen(.chat, "programm:llama3.2:latest")
        ki.einstellungen.speichergrenzeGB = 32
        ki.zuordnen(.recherche, "programm:qwen2.5:32b")
        ki.einstellungen.speichergrenzeGB = 8
        check("S-028 eine kleinere Speichergrenze nimmt dem zu großen Modell seine Aufgabe, mit Satz",
              ki.verwaltung.modell(fuer: .recherche) == nil && ki.modellHinweis?.contains("Recherche") == true)
        ki.modellEntfernen("programm:llama3.2:latest")
        check("S-028 ein entferntes Modell lässt seine Aufgabe ohne Modell; Einstellungen und Chat sagen es",
              ki.verwaltung.modell(fuer: .chat) == nil && ki.zustand == .nichtVerfuegbar(.keinModell) && model.chat.anbieter is TestKI
              && ki.modellHinweis?.contains("Der Chat hat jetzt kein Modell") == true)
        ki.programmTrennen()
        check("S-028 „Trennen“ nimmt das Programm und seine Modelle aus Mothership",
              ki.verwaltung.modelle.allSatisfy { $0.herkunft == .apple } && ki.verwaltung.adresse.isEmpty)
        ki.zuordnen(.chat, Modelleintrag.appleKI.id)
        ki.zuordnen(.recherche, Modelleintrag.appleKI.id)
        ki.modellHinweis = nil
        model.chat.neuerChat()
        // Der echte Weg übers Netz zu einem Programm auf diesem Mac, aus der Sandbox (Schein-Programm von selftest.sh).
        if let probe = ProcessInfo.processInfo.environment["APP_PROGRAMM_PROBE"], let url = Programmadresse.pruefen(probe) {
            let netz = NetzLeitung()
            let liste = try? await netz.holen(url.appending(path: "api/tags"))
            let modelle = liste.flatMap { try? Programmantwort.modelle(aus: $0) }
            check("S-028 über das Netz liest Mothership die Modelle eines Programms auf diesem Mac", modelle?.1.first?.name == "probe:1b")
            let echt = ProgrammKI(adresse: url, modell: "probe:1b", art: .ollama, leitung: netz)
            var text = ""
            do { for try await t in echt.antworten(frage: "Hallo", anweisungen: "Test", neuerChat: true) { text = t } } catch { text = "Fehler \(error)" }
            check("S-028 über das Netz kommt die Antwort Stück für Stück", text == "Hallo vom Programm.", text)
            let diagramm = try? await echt.diagrammZeichnen("Eins, dann Zwei")
            check("S-028 über das Netz zeichnet das Programm ein Diagramm", (try? Mermaid.pruefen(diagramm ?? ""))?.kaesten.count == 2)
        }
    }

    /// S-027: die KI zeichnet ein Diagramm aus Worten; was sie schreibt, wird geprüft.
    static func diagrammAusWorten(model: AppModel, test: TestKI) async {
        let ki = DiagrammKIModell()
        test.diagrammAntwort = "```mermaid\nflowchart TD\n  A[Anfrage] --> B[Angebot]\n  B --> C[Auftrag]\n  B --> D[Absage]\n```"
        ki.wunsch = "Anfrage, dann Angebot, dann Auftrag oder Absage"
        ki.zeichnen(bisher: .neu(), ki: test)
        check("S-027 während die KI zeichnet, denkt sie sichtbar nach", ki.denkt)
        await warten(bis: { !ki.denkt })
        check("S-027 aus Worten wird ein Diagramm mit vier Kästchen und drei Pfeilen",
              ki.neueFassung?.kaesten.map(\.text) == ["Anfrage", "Angebot", "Auftrag", "Absage"] && ki.neueFassung?.pfeile.count == 3
              && test.diagrammAnfrage == "Beschreibung: Anfrage, dann Angebot, dann Auftrag oder Absage" && ki.wunsch.isEmpty)
        guard let erstes = ki.neueFassung else { return }
        // Ändern in Worten: die KI bekommt das bisherige Diagramm.
        test.diagrammAntwort = Mermaid.text(erstes) + "\n    k5[\"Rechnung\"]\n    k3 --> k5"
        ki.wunsch = "Nach dem Auftrag kommt die Rechnung"
        ki.zeichnen(bisher: erstes, ki: test)
        await warten(bis: { !ki.denkt })
        check("S-027 eine Änderung in Worten bekommt das bisherige Diagramm und fügt hinzu",
              test.diagrammAnfrage.contains("k1[\"Anfrage\"]") && ki.neueFassung?.kaesten.last?.text == "Rechnung")
        guard let zweites = ki.neueFassung else { return }
        // Unbrauchbares wird nicht übernommen.
        let nummer = ki.fassung
        test.diagrammAntwort = "Gern! Hier ist dein Ablauf: Anfrage, Angebot, Auftrag."
        ki.wunsch = "Mach es schöner"
        ki.zeichnen(bisher: zweites, ki: test)
        await warten(bis: { !ki.denkt })
        check("S-027 ungültiger Text der KI wird nicht übernommen, der Grund steht da",
              ki.fassung == nummer && ki.neueFassung == zweites && ki.fehler?.contains("bleibt, wie es war") == true)
        ki.zurueck()
        check("S-027 „Vorige Fassung“ holt das Diagramm vor der letzten Änderung zurück", ki.neueFassung == erstes && ki.vorher == nil)
        // Antwortet die KI gar nicht, sagt Mothership das (nicht „andere Worte“).
        test.lesenScheitert = true
        ki.wunsch = "Füge Rechnung hinzu"
        ki.zeichnen(bisher: erstes, ki: test)
        await warten(bis: { !ki.denkt })
        check("S-027 ohne Antwort der KI steht ein eigener Satz da, das Diagramm bleibt",
              ki.fehler == DiagrammKI.keineAntwort && ki.neueFassung == erstes)
        // „Stopp“ während die KI zeichnet: es kommt nichts mehr nach.
        let vorStopp = ki.fassung
        test.diagrammAntwort = Mermaid.text(zweites)
        test.lesenDauer = .milliseconds(300)
        ki.zeichnen(bisher: erstes, ki: test)
        ki.abbrechen()
        try? await Task.sleep(for: .milliseconds(500))
        check("S-027 nach „Stopp“ ändert die KI das Diagramm nicht mehr", ki.fassung == vorStopp && !ki.denkt)
        test.lesenDauer = .milliseconds(50)
        // Die echte Apple-KI zeichnet in der Sandbox ein Diagramm, das Mothership lesen kann.
        if case .available = SystemLanguageModel.default.availability {
            let text = (try? await AppleKI().diagrammZeichnen(DiagrammKI.anfrage(wunsch: "Anfrage, dann Angebot, dann Auftrag oder Absage",
                                                                                 bisher: .neu()))) ?? ""
            let gelesen = try? Mermaid.pruefen(text)
            check("S-027 die echte Apple-KI zeichnet ein Diagramm, das Mothership lesen kann",
                  (gelesen?.kaesten.count ?? 0) >= 3, text.replacingOccurrences(of: "\n", with: " ⏎ "))
        }
    }

    /// S-026: aus einer Notiz werden Aufgaben, die Person wählt aus.
    static func notizaufgaben(model: AppModel, test: TestKI) async {
        let blatt = model.notizaufgaben
        guard let besprechung = model.notizen.liste.first(where: { $0.titel == "Besprechung Kunde Meier" }) else {
            return check("S-026 die Beispielnotiz ist da", false)
        }
        let morgen = model.kalender.date(byAdding: .day, value: 1, to: model.kalender.startOfDay(for: .now))!
        let iso = TestDaten.isoTag(model.kalender)
        test.notizAufgaben = [Erkennung(art: "aufgabe", titel: "Preise klären", datum: iso.string(from: morgen), dringlichkeit: "hoch"),
                              Erkennung(art: "aufgabe", titel: "Angebot schicken"),
                              Erkennung(art: "aufgabe", titel: "Preise klären")]
        test.lesenDauer = .milliseconds(300)
        model.aufgabenAusNotiz(besprechung.id)
        check("S-026 das Blatt öffnet und die KI liest (Denk-Anzeige)", blatt.offen && blatt.zustand == .liest)
        await warten(bis: { blatt.zustand == .fertig })
        check("S-026 die KI bekommt die Notiz mit ihren Häkchen", test.gelesen.contains("[ ] Preisliste"), test.gelesen)
        check("S-026 die Vorschläge stehen zum Abhaken da, ohne Doppelte, alle gewählt",
              blatt.zeilen.map(\.aufgabe.titel) == ["Preise klären", "Angebot schicken"] && blatt.anzahlGewaehlt == 2 && blatt.mitKI)
        blatt.zeilen[1].gewaehlt = false
        let rueck = UndoManager()
        rueck.groupsByEvent = false
        rueck.beginUndoGrouping(); model.notizAufgabenAnlegen(undo: rueck); rueck.endUndoGrouping()
        let neu = model.aufgaben.first { $0.titel == "Preise klären" }
        check("S-026 nur die gewählten werden angelegt, mit Datum, Dringlichkeit und Herkunft",
              !blatt.offen && neu?.dringlichkeit == .hoch && neu?.faellig.map { model.kalender.isDate($0, inSameDayAs: morgen) } == true
              && neu?.notiz == "Aus der Notiz „Besprechung Kunde Meier“" && !model.aufgaben.contains { $0.titel == "Angebot schicken" }
              && model.hinweis == "1 Aufgabe angelegt.")
        rueck.undo()
        check("S-026 ⌘Z nimmt die angelegten Aufgaben zurück", !model.aufgaben.contains { $0.titel == "Preise klären" })
        // Ohne KI: die offenen Häkchen der Notiz.
        model.ki.einstellungen.an = false
        model.aufgabenAusNotiz(besprechung.id)
        check("S-026 ohne KI werden die offenen Häkchen vorgeschlagen",
              blatt.zustand == .fertig && !blatt.mitKI && blatt.zeilen.map(\.aufgabe.titel) == ["Preisliste", "Muster", "Vertrag"])
        blatt.schliessen()
        model.ki.einstellungen.an = true
        // Ohne KI: eine schon offene Aufgabe kommt nicht noch einmal.
        model.ki.einstellungen.an = false
        if let alt = try? model.aufgabeEintragen(Aufgabe(titel: "Muster"), undo: nil) {
            model.aufgabenAusNotiz(besprechung.id)
            check("S-026 ohne KI kommen schon offene Aufgaben nicht noch einmal", blatt.zeilen.map(\.aufgabe.titel) == ["Preisliste", "Vertrag"])
            blatt.schliessen()
            model.aufgabeLoeschen(alt.id, undo: nil)
        }
        model.ki.einstellungen.an = true
        // Scheitert die KI, kommen die Punkte der Notiz, mit Satz.
        test.lesenScheitert = true
        model.aufgabenAusNotiz(besprechung.id)
        await warten(bis: { blatt.zustand == .fertig })
        check("S-026 scheitert die KI, schlägt Mothership die Punkte der Notiz vor und sagt es",
              !blatt.mitKI && blatt.ohneKIGrund?.contains("nicht lesen") == true && blatt.zeilen.count == 3)
        blatt.schliessen()
        // Schließt die Person das Blatt, während die KI liest, kommt nichts mehr nach.
        model.aufgabenAusNotiz(besprechung.id)
        blatt.schliessen()
        try? await Task.sleep(for: .milliseconds(500))
        check("S-026 geschlossen während des Lesens bleibt das Blatt zu", !blatt.offen && blatt.zustand == .liest)
        // Eine leere Notiz geht nicht an die KI.
        if let leer = model.notizen.neu() {
            let vorher = test.gelesen
            model.aufgabenAusNotiz(leer)
            check("S-026 eine leere Notiz geht nicht an die KI und sagt es",
                  blatt.leer && blatt.zeilen.isEmpty && blatt.zustand == .fertig && test.gelesen == vorher)
            blatt.schliessen()
            model.notizen.loeschen(leer, undo: nil)
        }
        // Ohne Zugriff auf die Erinnerungen bleibt das Blatt offen und sagt, warum.
        await model.testdatenNeu(zugriff: .abgelehnt)
        test.notizAufgaben = [Erkennung(art: "aufgabe", titel: "Preise klären")]
        model.aufgabenAusNotiz(besprechung.id)
        await warten(bis: { blatt.zustand == .fertig })
        model.notizAufgabenAnlegen(undo: nil)
        check("S-026 ohne Zugriff steht der Grund im Blatt", blatt.offen && blatt.anlegenFehler?.contains("Erinnerungen") == true)
        blatt.schliessen()
        await model.testdatenNeu(zugriff: .erlaubt)
        test.notizAufgaben = []
        test.lesenDauer = .milliseconds(50)
        // Die echte Apple-KI liest eine kurze Notiz.
        if case .available = SystemLanguageModel.default.availability {
            let gelesen = try? await AppleKI().aufgabenLesen("Projekt Meier\n[ ] Angebot schicken\n[x] Termin vereinbaren\nRechnung bis Freitag prüfen",
                                                              jetzt: .now)
            let titel = gelesen?.map(\.titel) ?? []
            check("S-026 die echte Apple-KI findet die offenen Aufgaben einer Notiz",
                  titel.contains { $0.localizedCaseInsensitiveContains("Angebot") }, titel.joined(separator: " | "))
        }
    }
}
