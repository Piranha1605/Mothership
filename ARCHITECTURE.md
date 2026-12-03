# Tagwerk: Aufbau

## Module und Richtung

```text
Sources/Tagwerk (App, SwiftUI)  ──benutzt──▶  Sources/TagwerkKit (Regeln, kein SwiftUI)
        │                                            ▲
        └── EventKitSpeicher (Adapter) ──erfüllt──▶ KalenderSpeicher (Protokoll)
```

TagwerkKit kennt die App nicht und nutzt kein SwiftUI; für Text (RTFD, Schriften) nutzt es AppKit. Die App kennt EventKit nur in `EventKitSpeicher.swift`. Ins Internet geht nur `Internetpforte`; im Prüfmodus mit `TestTransport`. Die Seite Laden (KIFinderKit, `HTTPTransport`) geht über `PfortenTransport` durch dieselbe Pforte (Zweck „Modelle laden“, Weg nach `Pfortenweg`); im Prüfmodus steht dahinter `ScheinNetz`. E-Mail (IMAP, SMTP zum Prüfen) geht über `Internetpforte.verbindungBeginnen` nur an die Server der eingetragenen Postfächer; Bilder einer Mail nur nach „Bilder laden“ über `anfrage` (Zweck „E-Mail“, `mailBildZiele`), nie aus der Web-Ansicht selbst. Die einzige andere Verbindung ist `NetzLeitung` (S-028) zu einem KI-Programm auf diesem Mac: nur Adressen auf diesem Mac, keine Weiterleitung, kein Proxy; sie ist nicht das Internet und geht darum nicht durch die Pforte.

## TagwerkKit

- `Speicher.swift`: die Dinge (`Termin`, `Aufgabe`, `KalenderInfo`, `Dringlichkeit`, `Zugriff`), das Protokoll `KalenderSpeicher` und `TestSpeicher` für Prüfungen.
- `Monatsraster`, `Tagesraster`: welche Termine an welchem Tag, wo im Stundenraster.
- `Verschieben`, `NeuerTermin`, `Loeschen`: Regeln für Termine (Viertelstunde, Mitternacht, Sperrgrund, Rückgängig-Gegenstück).
- `Aufgabenliste`, `NeueAufgabe`: Gruppen der Aufgaben-Seite (`gruppe`, `vorher`) und neue Aufgaben.
- `Internetpforte` (`Zweck`, `Erlaubnis`, `Protokolleintrag`, `Transport`, `Pfortenweg`): die einzige Stelle, durch die Tagwerk ins Internet geht; Erlaubnis je Zweck, feste Ziele (für „Modelle laden“ auch die Dateiserver unter hf.co), Protokoll; `Pfortenweg`: Ollama auf diesem Mac ist kein Internet, sein Laden (`/api/pull`) schon (S-048).
- `Ausprobieren`: „Im Chat ausprobieren“: Adresse und Art von Ollama und LM Studio, ob schon verbunden, wie das Programm ein Modell nennt (S-050).
- `Wetter` (`Ort`, `Wetterlage`, `Wetterdienst`): Adressen, Antworten und Worte für Open-Meteo.
- `Suche` (`Suchtreffer`): Suche über Termine (ein Jahr zurück bis ein Jahr voraus), Aufgaben und Notizen (Titel und Text), Groß/klein und Umlaute egal; `stelle` zeigt die Fundstelle.
- `Notizablage` (`NotizInfo`): Notizen als RTFD-Dateien im eigenen Ordner, Verzeichnis `notizen.json` mit Titel, Daten und Text ohne Formatierung für die Suche (aus den Dateien wiederherstellbar), Papierkorb 30 Tage.
- `Textformat` (`Absatzstil`, `Listenart`, `Schriftmerkmal`): Stile, Listen, Häkchen, Tabellen, Fett/Kursiv auf `NSMutableAttributedString`.
- `Diagramm` (`Kasten`, `Pfeil`, `Mermaid`, `Diagrammlayout`): Diagramme als Mermaid (`flowchart TD`), Anordnung in Ebenen, Pfeilwege.
- `Notizexport`: eine Notiz als eine einzige HTML-Datei (Bilder und Diagramme eingebettet, Häkchen als ☐/☑).
- `Notizsicherung` (`Wiederherstellung`, `Dateiablage`): alle Notizen als Paket „.tagwerknotizen“ sichern und zurückholen (nur hinzufügen oder durch Neueres ersetzen); `Dateiablage.einsetzen` schreibt in der Sandbox nur die gewählte Datei.
- `KI` (`KIEinstellungen`, `KIZustand`, `KIPruefung`): Einstellungen der KI und ihr Zustand mit Grund und Satz.
- `Chat` (`Nachricht`, `KIAnbieter`, `KIFehler`, `Chatkontext`): der Rahmen für die KI (Termine der nächsten sieben Tage, offene Aufgaben) und die Schnittstelle der Anbieter.
- `Notizaufgaben`: aus einer Notiz werden Aufgaben (Text für die KI, gültige Vorschläge, ohne KI die nicht abgehakten Punkte und Listenpunkte).
- `Modelle` (`Modellverwaltung`, `Modelleintrag`, `Modellaufgabe`, `Programmadresse`, `Programmantwort`): welche Aufgabe welches Modell hat (höchstens eins), Speichergrenze, Adresse und Antworten eines KI-Programms auf diesem Mac.
- `Sprechen` (`Tonformat`, `Sprachstand`, `Sprechzustand`, `Sprechpruefung`): ob Tagwerk mitschreiben kann, mit Satz je Zustand; Gesprochenes anhängen.
- `Agenten` (`Agent`, `Agentenrecht`, `Agentenstart`, `Agentenliste`, `Agentenpruefung`, `Agentenkontext`): was ein Agent darf und sieht, wann er läuft.
- `Morgenueberblick`: der mitgelieferte Agent und die Zusammenfassung ohne KI (S-031).
- `Recherche` (`Quelle`, `Fundstelle`): Suche in der deutschen Wikipedia über die Internet-Pforte (Zweck „Recherche“), Rahmen für die KI, ohne KI die Anfänge der Artikel (S-034).
- `KIAnteil`: wie viel Arbeitsspeicher die KI braucht (Ollamas `/api/ps`, Apple-KI „vom System verwaltet“), als Zeile der Systemanzeige (S-035).
- `Dateiplan` (`Verschiebung`): was ein Dateien-Agent verschieben darf (nur in freigegebenen Ordnern), ohne KI nach Art der Datei (S-033).
- `DiagrammKI` (mit `Mermaid.pruefen`, `MermaidFehler`): ein Diagramm aus Worten; was die KI schreibt, wird streng gelesen und sonst nicht übernommen.
- `Satzerkennung` (`Erkennung`, `EintragVorschlag`, `Erkennungsrahmen` in `Chat`): aus dem, was die KI liest, ein gültiger Termin- oder Aufgaben-Vorschlag; die Worte der Karte; die Vorprüfung ohne KI.
- `Wiederkehr` (`Rhythmus`, `Terminart`, `Regelkopie`): Wiederholen, Geburtstag und Jubiläum, Regeln wie im Mac-Kalender, Vorkommen für den Test-Speicher (S-036).
- `Schnelleintrag` (`Eintragsart`, `Tastenkuerzel`): Sätze ohne KI lesen (Deutsch und Englisch) und das Kürzel prüfen (S-038).
- `Connector` (`HTTPAnfrage`, `ConnectorAntwort`, `ConnectorRechte`, `ConnectorQuelle`): MCP für Claude Code, nur mit Schlüssel, Werkzeuge nach Rechten (S-039).
- `Textsprache`: Sprache von Texten und Daten (Deutsch/Englisch), von der App beim Start gesetzt; Tests bleiben Deutsch (S-037).
- `Markdown` (`MarkdownBlock`, `Listenpunkt`, `Ausrichtung`): eine Wiki-Seite in Blöcke (Bausteine der Musterdatei von neXt), Formatierung im Satz mit Wikilinks als `wiki:`-Links (S-067). `Mermaid.lesen` nutzt dieselbe Zeilenregel wie `Mermaid.pruefen` (DiagrammKI), nur nachsichtig.
- `Syncthing` (in `Wikiliste.swift`): Konfliktfassungen erkennen; `Wiki.seiten` zählt sie nicht (S-070).
- `Wikipflege` (`Wikiplan`): Seiten umbenennen, verschieben, löschen als Plan (neue Texte, Umzüge, Löschungen), anwendbar und genau umkehrbar; Links ziehen an ihrer Stelle nach (S-073).
- `Wikineu`, `Inhaltsverzeichnis.entfernen` (in `Wikibearbeitung.swift`): eine neue Seite planen und das Anlegen zurücknehmen (S-071).
- `Wikibearbeitung`: Kopfzeile und Text trennen, sichern mit `updated` = heute (Zeilenenden der Datei bleiben), fremde Änderung erkennen, offener Link und Vorschläge nach `[[` (S-069). `Wiki.mitText` setzt einen gesicherten Text ohne neues Lesen.
- `Wikiliste` (`WikiEintrag`, `WikiGruppe`, `Wikiordner`): die Liste der Seite Wiki (Themen in ihrer Reihenfolge, Filter im Titel) und das Erkennen und Vorschlagen eines Wiki-Ordners, ohne Schreibtisch, Dokumente, Downloads (S-066). `WikiQuelle` (Einträge unter `sources:`), `Wikidatei.darfOeffnen` (nur Dokumente aus dem Wiki öffnen, nie Programme oder Skripte), `Wiki.backlinkVerzeichnis` (S-068).
- Wiki Schritt 2 (S-073 bis S-083): `Wikipflege` auch für Zusammenführen (S-080); `Schnelloeffnen` (S-074), `Gliederung` und `Textmenge` (S-075, in `Wikibearbeitung.swift`); `Wikitags` (S-076, in `Wikiliste.swift`); `Wikilesezeichen` (S-077); `Wikigraph` und `Kraftlayout` (S-078); `Wikiversionen` (`Wikiversion`, `Versionsablage`, `Zeilendiff`; Namen mit Millisekunden, streng steigend) (S-079); `Wikisuche` (`WikiSuchseite`, `WikiTreffer`, `lesbar` für Fundstellen) (S-081); `Dateisuche.swift` (`Dateisammler`, `Dateitext` für PDF und Word, `Dateiregeln.sicher` gegen Verknüpfungen und den privaten Ordner bei jedem Zugriff, `Indexabgleich`, `Suchindex` auf SQLite mit FTS5) (S-082); `Wikispotlight` (Einträge, Kennung Ordner|Pfad, Abgleich nur geänderter Seiten) (S-083).
- `Wiki` (`WikiThema`, `WikiArt`, `WikiKopf`, `Kopfzeile`, `Wikiname`, `Wikischutz`, `WikiLink`, `Verlinkung`, `Inhaltsverzeichnis`, `Wikiseite`, `Wiki`): die Regeln eines Wiki-Ordners nach der Wiki-Anweisung von neXt (S-065): Themen aus dem Block ```themen, Kopfzeile lesen und ein Feld setzen, Dateiname aus Titel, Wikilinks finden und auflösen (nächstgelegene Datei), Backlinks und tote Links, Zeile im Inhaltsverzeichnis, Text einer neuen Seite; nie schreiben unter `raw/` und `files/`, `log.md` nur anhängen. `Wiki.lesen` liest einen Ordner ohne versteckte Ordner, ohne `files/` und ohne Verknüpfungen.
- E-Mail (S-032, S-054 bis S-058): `Mail` (IMAP-Antworten, MIME, `Postfach` aus S-032, Mailaufgaben), `Mailkonto` (`Mailanbieter`, `Mailserver`, `Mailkonten`: Gmail/IONOS erkennen, Server und Ports, Umzug des alten Postfachs), `IMAPWert` (Werte einer Antwort, `Fetchdaten`, `MIMETeil` aus BODYSTRUCTURE, `Befehlsteil`), `Mailordner` (`Ordnerrolle` nur über SPECIAL-USE, `UTF7Mod`, `Ordnerliste` aus LIST/STATUS), `Mailliste` (`Mailkopf`, `Adresse`, `Mailzeile`, Unterhaltungen, Suche als SEARCH, Vorschau), `Mailanzeige` (`Mailteile`: welcher Teil angezeigt wird, was Anhang ist; sicheres HTML, gesperrte Fernadressen, RFC 2231, Dekodieren).
- E-Mail schreiben und ordnen (S-059 bis S-062): `Mailentwurf` (`Mailentwurf`, `Anhangdatei`, `Adressfeld`, `Antwortregeln`: Empfänger, „AW:“/„WG:“, Zitat, References; `Mailbau`: MIME mit quoted-printable, HTML-Fassung, base64, RFC 2047/2231, Bcc nur im Entwurf, und zurück; `SMTP`: Empfänger, Dot-Stuffing, AUTH PLAIN), `Ordnungsplan` (`Ordnen`: Plan je Server mit MOVE, UIDPLUS oder Gmail-Labels, ⌘Z-Plan, Entwurf entfernen; COPYUID, APPENDUID, UIDNEXT; `Eingangswache`).
- `Dringend`, `Widgetreihe` (`WidgetArt`, `Richtung`), `Systemwerte` (`Systemanzeige`, `Belegung`, `Ringwert`): Regeln der Startseite.

## App

- `App.swift`: Fenster „main“, Menüs, Einstellungen-Szene.
- Wiki Schritt 2 (S-073 bis S-083): `WikiModell+Pflege.swift`, `WikiSeitenaktionen.swift` (umbenennen, verschieben, Papierkorb), `WikiSchnellOeffnen.swift`, `WikiModell+Lesezeichen.swift`, `WikiModell+Graph.swift` und `WikiGraph.swift` (Graph im Hintergrund gerechnet), `WikiModell+Versionen.swift` und `WikiVersionen.swift`, `WikiModell+Zusammenfuehren.swift` und `WikiZusammenfuehren.swift`; Wiki-Treffer und Dateitreffer in `SuchAnsicht.swift`. `DateiIndex.swift`: `DateiIndexArbeiter` (Actor, liest und schreibt den Index außerhalb des Hauptthreads, Index in Motherships Datenordner, nie im Wiki) und `DateiSuche` (Stand, Einstellungen, Öffnen und Übersicht nur nach `Dateiregeln.sicher`). `WikiSpotlight.swift`: `WikiSpotlight` mit `MacSpotlight` (eigener Index „Mothership-Wiki“) oder `TestSpotlight` im Prüflauf; ein Treffer kommt über den AppDelegate und `AppModel.spotlightOeffnen`. Selbsttest dazu in `SelfTest+WikiPflege.swift`, `SelfTest+Dateisuche.swift`, `SelfTest+Spotlight.swift` (Architektur-Runde M10: `SelfTest+Wiki.swift` geteilt).
- `Models.swift`: `AppModel`, der geteilte Zustand (Kalender-Navigation, Termine, Entwürfe, Laden); die gespeicherten Werte für Termine und Aufgaben stehen hier, ihre Funktionen in `Models+Termine.swift` (S-064) und `Models+Aufgaben.swift`. Die geladenen Termine ändern nur `terminEinfuegen`, `terminEntfernen`, `terminErsetzen`, damit das Monatsraster mitzieht.
- `Schnellfenster.swift`: `SchnellModell`, das schwebende Fenster `SchnellPanel`, `GlobalesKuerzel` (Carbon-Hotkey) (S-038).
- `ClaudeConnector.swift`: `ConnectorModell`, `ConnectorServer` (Network, nur 127.0.0.1), `Schluesselbund`, Einstellungen > Claude Code (S-039).
- `Localization/Localizable.xcstrings`: alle Texte, Deutsch als Schlüssel, Englisch als Übersetzung; `tools/strings.sh` sammelt und prüft (S-037).
- `AppTypen.swift`: `MenuState` (Spiegel für Menüs), `Preferences`, `KalenderAnsicht`, `Hauptfenster` (Rückgängig des Hauptfensters), Texte zu Kit-Fehlern.
- `SidebarItem.swift`: die Seiten der Seitenleiste.
- `WikiModell.swift`: `WikiModell` mit allen gespeicherten Werten, Ordner, Liste, Lesen und Verlauf; die Funktionen je Aufgabe in `WikiModell+Bearbeiten.swift` (S-069), `WikiModell+NeueSeite.swift` (S-071), `WikiModell+Wache.swift` (S-070), wie bei `AppModel` (Architektur-Runde 2026-12-02). Davor: `WikiModell` (Wiki-Ordner, Zustand, Liste, Filter, gewählte Seite; liest im Hintergrund, nur das jüngste Lesen zählt), `WikiOrdnerBefehl` (Name und Kürzel für Menü und Knöpfe). `WikiModell+Pflege.swift`, `WikiSeitenaktionen.swift`: umbenennen, verschieben, löschen mit Zurückdrehen bei Fehlern und ⌘Z (S-073). `WikiNeueSeite.swift`: das Fenster „Neue Wiki-Seite“; Anlegen und ⌘Z in `WikiModell` (S-071). `WikiWache.swift`: Dateiereignisse von macOS für den Wiki-Ordner (FSEvents), Pfade ohne Plattenzugriff vereinheitlicht (`/private/tmp` = `/tmp`) (S-070). `WikiEditor.swift`: der Editor (NSTextView, eigenes Rückgängig, Vorschläge über die Wortergänzung des Mac, ⌘S, Escape); Bearbeiten in `WikiModell` ist an eine feste Datei gebunden, Rückfrage bei fremder Fassung oder gelöschter Datei, Rettungskopie beim Beenden (S-069). `WikiInfo.swift`: Info zur gewählten Wiki-Seite mit Quellen und Backlinks (S-068). `WikiLeser.swift`: die gewählte Seite gesetzt (Blöcke, Links lebendig oder tot, Titel statt Dateiname, Bilder, Diagramme), Leiste für tote Links (S-067); `WikiVerlaufBefehl` (Gehe zu > Zurück ⌃⌘Z, Vor ⌃⌘V). `WikiSeite.swift`: die Seite Wiki mit ihren leeren Zuständen, Liste und Mitte, Einstellungen > Wiki (S-066).
- `Internet.swift`: `InternetModell` (Frage um Erlaubnis), `NetzTransport` (URLSession, nur von der Pforte benutzt), Leuchte und Protokoll-Fenster.
- `WetterAnsicht.swift`: `WetterModell` (Ort, letztes Wetter, Holen über die Pforte), Widget und Einstellungen > Wetter.
- `SuchAnsicht.swift`: `SuchModell` (Suchfeld, Termine des Suchbereichs), Treffer im Arbeitsfenster.
- `NotizenModell.swift`: Liste, gewählte Notiz, Sichern eine Sekunde nach der letzten Änderung, Löschen mit Rückgängig.
- `NotizEditor.swift`: NSTextView (TextKit 1, wegen Tabellen) als SwiftUI-Ansicht; `EditorSteuerung` verbindet Format-Leiste und Menü Format mit dem Textfeld; eigener Rückgängig-Verlauf je Notiz.
- `DiagrammAnsicht.swift`: Diagramm als Anhang „Diagramm.mmd“ mit eigener Zelle (Bild, hell und dunkel), das Blatt „Diagramm“ mit `DiagrammKIModell` („Mit KI beschreiben“, S-027).
- `NotizExportieren.swift`: Ablage > Als PDF/HTML exportieren…: Sichern-Fenster, HTML über `Notizexport`, PDF über Apples Druck auf A4, erst daneben geschrieben, dann getauscht.
- `NotizenSichernAnsicht.swift`: Ablage > Notizen sichern…/wiederherstellen…, Sichern- und Öffnen-Fenster, Frage vor dem Wiederherstellen.
- `NotizenAnsicht.swift`: Seite Notizen mit Liste, Format-Leiste und Editor.
- `KIModell.swift`: `KIModell` (Einstellungen, Zustand der Apple-KI aus FoundationModels), Einstellungen > KI.
- `KIAnbieter.swift`: `AppleKI` (FoundationModels, eine Sitzung je Chat, geführte Erkennung), `TestKI` für Prüfungen.
- `Chat.swift`: `ChatModell`, die rechte Spalte mit Denk-Anzeige und Sprechblasen; Rahmen und Vorschläge anlegen über `terminEintragen` und `aufgabeEintragen` in `Models.swift`, dieselben Wege wie die Formulare.
- `ChatVorschlag.swift`: die Karte „Soll ich diesen Termin anlegen?“ (S-025).
- `ChatRecherche.swift`: Recherche im Chat, frische Anbieter je Aufgabe, `QuellenListe` (S-034).
- `NotizAufgaben.swift`: `NotizAufgabenModell` und das Blatt „Aufgaben aus …“ (S-026).
- `ProgrammKI.swift`: `ProgrammKI` (Anbieter über ein KI-Programm auf diesem Mac), `NetzLeitung` und `TestLeitung` (S-028).
- `ModelleAnsicht.swift`: Einstellungen > KI > Aufgaben, Modelle, eigenes KI-Programm; welcher Anbieter den Chat übernimmt.
- `SprechModell.swift`: `SprechModell`, `Mikrofonquelle` (Mikrofon und Apples Spracherkennung auf dem Mac), `TestSprechquelle`, `HoertZuAnzeige`, die Erklärung (S-029).
- `AgentenModell.swift`: `AgentenModell` (Liste, Uhr, Läufe, Pläne), `agentAusfuehren`, Morgenüberblick (S-030, S-031).
- `AgentenAnsicht.swift`: die Seite Agenten und die Kachel Morgenüberblick. Selbsttest in `SelfTest+Agenten.swift`.
- `Dateiagent.swift`: Ordner freigeben (Lesezeichen des Mac), Vorschlag, Verschieben mit Rückgängig (S-033). Selbsttest in `SelfTest+Dateien.swift`.
- `Systemanzeige.swift`: `SystemanzeigeModell` und `SystemMessung` (Mach-Statistik, Festplatte), das Widget mit den Ringen.
- `Startseite.swift`: `StartseitenModell` (Termine des laufenden Monats, Widget-Reihenfolge mit Rückgängig) und die Widgets.
- Seite Modelle aus KIFinder (S-044 bis S-047, ohne Laden): `ModellSammlung` (Suche, Seite, Auswahl, Papierkorb, Suchordner; `AppModel.modelle`, Seitenleiste über `Seitenwahl.modelle`), `GanzerMac` (`WholeMacRunner`), `ModelleSeite` (Tabelle, Leisten, Werkzeugleiste), `ModellInfo` (Info rechts), `ModelleEinstellungen` (Einstellungen > Modelle), `ModellTexte` (übersetzbare Sätze zu Kit-Werten), `ModelleTestModus` (Pfade aus APP_STORE nach den Regeln in `SearchHome`), `ModellFixture*` (Schein-Modelle). Regeln in `Sources/KIFinderKit` (`Mothership.swift`: Pfade und Übernahme der KIFinder-Suchordner). Prüfungen in `SelfTest+Modelle`, `ClickProbe+Modelle`, `Snapshot+Modelle`; `MenuBarProbe` liest Menüs so, wie das Öffnen sie auffrischt.
- Seite Laden aus KIFinder (S-048, S-049): `LadenModell` in `ModellLaden.swift` (Suche, Varianten, Ollama- und LM-Studio-Zustand, Laden, Menü-Spiegel; `AppModel.laden`), `Downloads` (`ModellDownloads.swift`), `LadenSeite` (Treffer, Leisten, `LadenInfo` für Info, `DownloadLeisten` über jeder Modelle-Seite), `LadenNetz.swift` (`PfortenTransport`, Worte fürs Protokoll), `ModellTexte+Laden` (übersetzbare Sätze zu Kit-Werten), `ScheinNetz` und `ScheinNetz+HuggingFace` (Schein-Netz der Prüfläufe), `Webseite` (Browser, im Prüflauf nur gemerkt). Prüfungen in `SelfTest+Laden` (`version6`), `ClickProbe+Laden`, `Snapshot+Laden`.
- Seite E-Mail (S-054 bis S-058): `MailVerbindung` (`MailFehler`, Leitung mit eingebetteten Daten, `MailModell.sitzung`: jede Aktion eine kurze Sitzung durch die Pforte mit Protokolleintrag, `smtpPruefen`), `MailAbruf` (`MailModell`: Postfächer, Passwörter im Schlüsselbund, „Verbindung prüfen“, der E-Mail-Agent über alle Eingänge), `MailEinstellungen` (Einstellungen > E-Mail, Blatt „Postfach hinzufügen“), `MailPost` (`PostModell` = `AppModel.post`, `MailOrt`, Ordner, Liste, Suche, Lesen mit \Seen, ⇧⌘U/⇧⌘L, „Bilder laden“ über die Pforte, Anhänge), `MailSeite` (Seite, `MailAufteilung` ohne Mindestbreite, Liste, Seitenleisten-Abschnitt, Info), `MailLesen` (Mail, `MailWebAnsicht`: WKWebView ohne JavaScript mit Sperrliste, Anhänge mit Quick Look). Auf der Seite E-Mail gehören ⇧⌘U und ⇧⌘L dem Menü E-Mail (`MenuState.aufMailseite`), sonst den Häkchen der Notizen. Prüfungen: `SelfTest+Mail` (S-032, `ScheinPost`), `SelfTest+Mailseite` (`version7`), `ClickProbe+Mail`, `Snapshot+Mail`; `tools/fake-imap.py` spielt zwei Postfächer (Gmail- und IONOS-artig, IMAP und SMTP) auf 127.0.0.1 für Selbsttest, Bilder und Klickprobe.
- E-Mail schreiben und ordnen (S-059 bis S-062): `MailSchreiben` (`SchreibModell` je Fenster, `SchreibFenster`: eigenes NSWindow mit SwiftUI-Inhalt, fragt beim Schließen „Als Entwurf sichern?“; Senden über `MailModell.smtpSenden`, Ablage per APPEND, Entwürfe), `MailOrdnen` (Archivieren, Löschen, Verschieben, Ziehen, ⌘Z mit `Ordnungseintrag`, `MehrfachAnsicht`), `MailWache` (alle fünf Minuten nachsehen, `Mitteilungsweg` mit `SystemMitteilungen` und `TestMitteilungen`, Dock-Zahl, `AppModel.aufgabeAusMail`). Schreiben auf dem Server geht je Postfach in einer Reihe (`PostModell.einreihen`). Prüfungen: `SelfTest+Mailschreiben` (`version7b`), Abschnitte in `ClickProbe+Mail` und `Snapshot+Mail`; der Schein-SMTP legt Gesendetes in `<Anschlussdatei>.smtp` ab und stellt an die Schein-Postfächer zu.
- `ImChatAusprobieren.swift` (S-050): `AppModel.imChatAusprobieren` verbindet Ollama oder LM Studio über Einstellungen > KI, stellt den Chat auf das Modell und zeigt ihn.
- Ansichten: `ContentView`, `ZugriffsTor`, `MonatsAnsicht`, `StundenAnsicht`, `TerminFormular`, `AufgabenFormular`, `Listen`, `SettingsView`, `UI/`.
- Prüfwerkzeuge im App-Ziel: `SelfTest`, `ClickProbe`, `Snapshot`, `TestDaten` (nur mit `APP_STORE` in /tmp).

## Seams

- TagwerkKit-Unit-Tests (Swift Testing): Regeln und Datumsrechnung, `TestSpeicher` statt EventKit.
- Selbsttest (`--selftest`): echte `AppModel`-Funktionen auf `TestSpeicher`, inklusive Rückgängig.
- Klickprobe, Bilder, Absturzwache, grid-lint: Oberfläche.

## Regeln

- Positionen nach Wanduhrzeit, Dauern nach verstrichener Zeit; kein `>=` und kein `max` auf `Date`.
- Sichtbare Texte: `String(localized:)` oder SwiftUI-Literale; nie einen Satz aus übersetzten Stücken bauen; Daten mit `Locale.tagwerk`.
- Neue Funktionen bekommen ihr eigenes Modell statt in `AppModel` zu wachsen (siehe docs/architecture-review-2026-11-27.md).
