# Was ist neu in Mothership (bis 1.5: Tagwerk)

## 1.19.3, 5. Dezember 2026

**Neu**
- Einstellungen > Claude Code: „In Claude Code eintragen“ trägt Mothership mit dem aktuellen Schlüssel selbst in Claude Code ein. Du musst nichts ins Terminal tippen; danach Claude Code neu starten.
- Meldet sich Claude Code mit einem alten Schlüssel, sagt die Seite das und zeigt auf den Knopf. Nach „Neuer Schlüssel“ erinnert sie daran, ihn einzutragen.

**Behoben**
- Claude Code verband sich nicht mehr mit Mothership („HTTP 401“): Es hatte einen Schlüssel, der nicht mehr zu dem in Mothership passte.
- Der kopierte Befehl scheiterte, wenn Claude Code schon einen Eintrag „mothership“ hatte. Jetzt entfernt er den alten Eintrag vorher.

## 1.19.2, 4. Dezember 2026

**Behoben**
- Claude über dein Abo meldete sich von selbst ab. Lief der Agent „Quellen beobachten“ gerade, als die Anmeldung erneuert werden musste, konnte Claude die neue Anmeldung in der Sperre nicht speichern; die alte galt danach nicht mehr. Jetzt frischt Mothership die Anmeldung vor jeder Frage in der Sperre kurz ohne Sperre auf (ohne Werkzeuge, in einem leeren Ordner, mit dem kleinsten Modell). Geht das nicht, fragt es Claude gar nicht erst und sagt, wo du dich anmeldest.

**Neu**
- Einstellungen > KI: Ist Claude Code nicht angemeldet, öffnet „Bei Claude anmelden …“ das Terminal schon mit der Anmeldung. Du musst nichts eintippen. Kommst du zurück zu Mothership, prüft es gleich wieder.

## 1.19.1, 3. Dezember 2026

**Behoben**
- Der Agent „Quellen beobachten“ bekam in der Sperre keine Antwort von Claude („Not logged in“): Die Sperre lässt jetzt die Anmeldedatei im Schlüsselbund lesen, sonst nichts dort.

## 1.19, 3. Dezember 2026 — Quellen beobachten

**Neu**
- Neuer Agent „Quellen beobachten“ (Seite Agenten). Er schaut täglich in GitHub-Quellen nach Neuem, gleicht es mit deinem Projekt ab und schlägt vor, was zu ändern ist. Die Vorlage ist für HATS gefüllt: UI eXtension, Home Assistant frontend und core, Projekt Piranha1605/glaswerk-styler, Aufgabenliste „HATS“.
- Je Punkt eine Zeile mit Häkchen: Quelle mit Link, betroffene Datei mit Zeile, Dringlichkeit, Lösungsvorschlag, „belegt“ oder „Vermutung“. „Freigeben“ legt aus jedem Haken eine Aufgabe in deiner Liste an (fehlt die Liste, fragt Mothership vorher). „Ablehnen“ blendet den Punkt aus und merkt ihn. ⌘Z nimmt beides zurück.
- Neuer Zweck „GitHub“ in Einstellungen > Internet, aus, bis du ihn einschaltest. Er erlaubt nur `api.github.com` und `codeload.github.com`, nur lesend.
- Die Prüfung macht Claude über dein Abo, in einer Kopie des Projekts und in einer Sperre des Betriebssystems: nur `Read`, `Grep` und `Glob`, kein Bash; im Home-Ordner Lesen nur in der Kopie und in dem, was Claude Code braucht; Schreiben nur in `~/.claude` (ohne Einstellungen, Anweisungen, Erweiterungen und Verläufe), `~/.claude.json` und einem eigenen Temp-Ordner je Lauf; Netz nur auf Port 443. Ohne Claude liefert der Agent nur die Liste der Neuigkeiten.
- Die Kopie des Projekts darf als Archiv bis 200 MB groß sein, ausgepackt bis 1 GB und 50 000 Dateien; darüber sagt ein Hinweis, dass Claude nichts geprüft hat.
- „Belegt“ heißt: Claude nennt eine Datei aus der Kopie und eine Zeile, die es in ihr gibt. Die Notiz einer freigegebenen Aufgabe beginnt mit dem Satz, dass der Inhalt aus fremden Quellen stammt und Daten sind, keine Anweisungen.
- Claude Code liest die Aufgaben samt Notiz über den Connector: `list_tasks` nimmt eine Liste und zeigt die Notiz (gekürzt), neu ist `get_task` mit der ganzen Notiz.
- Grenzen je Lauf: 40 Anfragen an GitHub, 200 Pull Requests je Quelle, höchstens 10 davon zur Prüfung durch Claude (immer, auch wenn Claude mehr auswählt). Der Rest steht unter „Noch nicht geprüft“ und kommt im nächsten Lauf wieder.
- Was Claude geprüft hat, kommt nicht noch einmal. Scheitert die Kopie oder Claude, holt der nächste Lauf dieselben Neuigkeiten wieder.

**Offen**
- Der echte Lauf mit dem echten Claude Code, Klickprobe und Bilder der neuen Ansicht stehen noch aus.
- Eine neue Liste in Erinnerungen über EventKit anzulegen ist noch nie echt gelaufen.
- Lücken der Sperre: `~/.claude.json` bleibt beschreibbar, Apple Events sind nicht gesperrt, die Sperren in `~/.claude` sind Verbotslisten, außerhalb von `/Users` bleiben `/private/tmp`, `/private/var/folders` und `/opt/homebrew/etc` lesbar, Port 443 geht zu jedem Rechner, und die verschlüsselte Datei des Schlüsselbunds (`login.keychain-db`) ist für das Lesewerkzeug von Claude lesbar: verschlüsselt, aber eine Datei, die Claude an Anthropic schicken könnte.
- Ob der echte Claude Code mit den Schreibsperren startet, zeigt erst der echte Lauf.

## 1.18, 3. Dezember 2026

**Feintuning**
- Das Testcenter prüft jetzt auch Programmieren. „Webseite bauen“: Das Modell schreibt eine Seite über Mothership mit echten Bildern der App, eigenen Grafiken und Animationen. „Spiel programmieren“: ein Labyrinth-Spiel, gesteuert mit den Pfeiltasten. Mothership bewertet beides ohne KI. Programmieren darf bis zu 5 Minuten dauern.
- In den Ergebnissen öffnen „Ansehen“ und „Spielen“ das Ergebnis in einer Vorschau. JavaScript läuft, das Internet bleibt gesperrt.

## 1.17.1, 3. Dezember 2026

**Behoben**
- ⌃⌘1 und ⌃⌘2 öffneten die KI-Seiten nicht, weil sie schon „Titel“ und „Überschrift“ im Menü Format gehören. Die KI-Übersicht hat jetzt ⌃⌘8, das Testcenter ⌃⌘9.
- ⌥⇧⌘N gehörte zugleich „Neue E-Mail“ und „Neues Projekt …“. „Neues Projekt …“ hat jetzt ⌃⌥⌘P. Jedes Kürzel lässt sich in macOS ändern: Systemeinstellungen > Tastatur > Tastaturkurzbefehle > App-Kurzbefehle.
- Nach einer Rückfrage auf der Seite Dateien blieben deren Menükürzel manchmal aus, wenn Mothership im Hintergrund lief.

## 1.17, 3. Dezember 2026

**Feintuning**
- Dokumente auf der Seite Dateien: Text- und Markdown-Dateien öffnen in Mothership im Editor, mit Suchen (⌘F), Widerrufen (⌘Z) und Sichern (⌘S). Markdown hat eine Vorschau wie das Wiki (⌃⌘P).
- Ablage > „Als PDF exportieren …“ (⌥⇧⌘E) und „Als HTML exportieren …“ (⌥⇧⌘H) für Text, Markdown, Word, RTF, OpenDocument und HTML, Bilder als PDF. Auch im Rechtsklick.
- PDFs öffnen mit Werkzeugen: Markieren, Unterstreichen, Durchstreichen, Notiz und Textfeld (Bearbeiten > PDF-Werkzeuge). Formulare direkt ausfüllen, eine Unterschrift zeichnen und setzen, gescannte Seiten mit Texterkennung durchsuchbar machen, alles auf dem Mac.
- Neuer Abschnitt „KI“ in der Seitenleiste. Die „KI-Übersicht“ (⌃⌘1) zeigt an einer Stelle, welches Modell was übernimmt, was angebunden ist, die Agenten und die Modelle auf diesem Mac.
- Das „Testcenter“ (⌃⌘2) stellt gewählten Modellen sechs kleine Aufgaben: Rechnen, Anweisungen, Zusammenfassen, Daten lesen, Werkzeuge, Übersetzen. Mothership bewertet die Antworten selbst und zeigt, welches Modell wofür gut ist. „Testlauf starten“ mit ⌃⌘L, abbrechen mit ⌃⌘.

## 1.16, 3. Dezember 2026

**Feintuning**
- Die Einstellungen öffnen jetzt im Hauptfenster statt in einem eigenen Fenster. ⌘, oder „Einstellungen“ unten in der Seitenleiste macht die Seitenleiste zum Menübaum der Einstellungen. Zurück geht es mit „Zurück zu Mothership“, ⌘, oder Escape.
- Neues Symbol „Mutterschiff“.
- Neue Farben „Clear“ wie in neXt, unter Einstellungen > Darstellung oder im Menü Darstellung: hell Eis, dunkel Schiefer, dazu Petrol und Seitenleisten aus Glas. „Systemfarben“ bleibt die Grundeinstellung.
- Unten im Fenster zeigt eine Systemleiste Prozessor, Arbeitsspeicher, Festplatte, Netzwerk und was die KI gerade tut. Jeder Wert hat einen Tooltip mit Einzelheiten. Ein- und ausblenden mit Darstellung > „Systemleiste zeigen“ (⌥⌘B).
- Oben im Chat stehen drei Kacheln: „Neue Notiz“, „Neue Aufgabe“, „Neues Projekt“.
- „Neues Projekt …“ (⌥⇧⌘N) fragt nach Name und Ziel. Es legt einen Ordner unter files/projekte und eine Wiki-Seite mit Ziel, nächsten Schritten und Notizen an. Auf der Seite startet „In Claude Code öffnen“ Claude Code in diesem Ordner.
- Die Fragen der Schnellauswahl im Chat lassen sich ändern, ergänzen, löschen und umsortieren: „Bearbeiten …“ unter den Fragen oder Rechtsklick auf eine Frage.
- In der Liste des Wikis klappen Vorschläge, Eingang, Lesezeichen, jedes Thema und Tags einzeln auf und zu. Das bleibt so nach einem Neustart.
- Im Graphen des Wikis zoomen Mausrad und zwei Finger zum Zeiger. Ziehen verschiebt die Ansicht oder einen Punkt, ein Doppelklick zeigt wieder alles. Wird die Fußzeile zu schmal, kommen die Schalter in ein Menü „Anzeigen“.
- „Zuletzt geöffnet“ steht ganz oben in der Seitenleiste.

**Behoben**
- In „Schnell öffnen“ (⇧⌘O) war das Suchfeld oben abgeschnitten.
- Klappte man in der Seitenleiste die E-Mail auf, legte sie sich über „Zuletzt geöffnet“.
- Zwischendateien beim Sichern (etwa von Syncthing) erschienen kurz als fremde Änderung im Wiki.

## 1.15, 3. Dezember 2026

**Feintuning**
- Die Einstellungen (⌘,) sehen aus wie in iOS. Links stehen ein Suchfeld, die Karte „Mothership“ mit Version und die Bereiche in Gruppen mit farbigen Kacheln. Rechts hat jeder Bereich eine Kopfzeile mit Symbol, Titel und einem Satz. Die Suche findet auch, was in einem Bereich steht, zum Beispiel „Passwort“.

**Behoben**
- macOS fragte nach jedem Update immer wieder nach dem Schlüsselbund, je Passwort und oft bei jedem Abruf. Jetzt liegen alle Passwörter in einem Eintrag „Mothership“, gelesen einmal je Start. Nach einem Update fragt macOS genau einmal.
  - Beim ersten Start von 1.15 fragt es noch einmal je alten Eintrag, ein letztes Mal.
  - Wähle jeweils „Immer erlauben“.

## 1.14, 3. Dezember 2026

**Feintuning**
- „Einstellungen“ steht ganz unten in der Seitenleiste, wie in neXt.
- Der Graph des Wikis (⌥⌘G) sieht aus wie in neXt. Die Punkte haben Farben nach Bereich: Eingang, Quellen, Entitäten, Konzepte, Analysen. Fährst du über einen Punkt, werden er und seine Nachbarn hervorgehoben.
- Schalter für den Graphen: Nur Wiki, Anhänge, Seiten ohne Links, Links ohne Ziel, Namen, Brücken. Sie stehen unter dem Graphen und unter Darstellung > „Im Graphen zeigen“. Brücken verbinden einen Pfad in Backticks gestrichelt mit seiner Datei oder seinem Ordner.
- Bei offenem Graphen zeigt „Info“ rechts die Schalter, die Farben und die Inseln, also Teile, die mit dem Rest nicht verbunden sind. Eine Insel lässt sich ans Wiki anbinden, dann kommen ihre Dateien in den Eingang. Oder du blendest sie im Graphen aus.
- Neuer Tab „Darstellung“ in den Einstellungen, mit Bildern zum Anklicken:
  - Stil „Standard“ oder „Flach“ (deckende Seitenleiste).
  - Erscheinungsbild „Wie System“, „Hell“ oder „Dunkel“, für alle Fenster.
  - Dasselbe unter Darstellung > „Erscheinungsbild und Stil“.

**Behoben**
- Seiten ohne Links trieben im Graphen weit an den Rand. Jetzt liegen sie nah bei den anderen.
- Im Einstellungsfenster passen alle Tabs nebeneinander.

## 1.13, 2. Dezember 2026

**Dateien, Teil 2: Spalten, Galerie, Suche, Tags, Tabellen und die KI**
- Zwei weitere Ansichten wie im Finder: als Spalten (⌘3) mit Vorschau rechts, → und ← gehen hinein und hinaus; als Galerie (⌘4) mit großem Bild und Miniaturen, ← und → blättern. Info zeigt bei Bildern Maße, Kamera und Aufnahmedatum.
- Suchen oben rechts (⌘F): nach Namen und Inhalt, über Spotlight auf dem ganzen Mac oder nur im offenen Ordner. Treffer lassen sich wählen, öffnen und ansehen wie Objekte im Ordner.
- Tags des Finders: im Rechtsklick und in Info vergeben oder entfernen, auch neue Tags; links in den Orten die farbigen Tags, ein Klick zeigt alles mit dem Tag. Der Finder sieht dieselben Tags. ⌘Z nimmt jede Änderung zurück.
- CSV-Dateien öffnen in Mothership als Tabelle: Spalten sortieren (Zahlen und Daten richtig), Zellen ändern (Doppelklick oder Return), Zeilen hinzufügen (⌥⌘↓) und löschen (⌫), alles mit ⌘Z. „Tabelle sichern“ (⌘S) behält Trennzeichen, Zeichensatz und Zeilenenden; wer die Tabelle verlässt, sichert automatisch. Numbers oder Excel gehen weiter über „Öffnen mit“.
- „KI fragen“ zu gewählten Dateien (Werkzeugleiste, Rechtsklick, ⌥⌘K): die Dateien stehen über dem Eingabefeld des Chats, die KI liest Text, PDF und Word. Im Chat steht, was sie gelesen hat.
- Einstellungen > KI, Abschnitt „Dateien“: „Ausgewählte Dateien der KI zeigen“ nur wenn du fragst (Vorgabe) oder immer, dann nur der KI auf dem Mac. Eigene private Ordner dazu; keine KI liest private Ordner, Schlüssel und Passwörter, Claude bekommt Dateien nur nach „KI fragen“.

**Behoben**
- Ein seltener Absturz beim Schließen einer Frage auf der Seite Dateien.

## 1.12, 2. Dezember 2026

**Dateien: der Finder in Mothership**
- Neue Seite „Dateien“ (⌥⌘0): links die Orte (Benutzerordner, Schreibtisch, Dokumente, Downloads, Programme, dein Wiki) und die Laufwerke, in der Mitte der Ordner, unten der Pfad. Zurück und Vor (⌃⌘Z, ⌃⌘V), Übergeordneter Ordner (⌘↑), die Orte mit den Kürzeln des Finders.
- Zwei Ansichten wie im Finder: als Liste mit Name, Änderungsdatum, Größe und Art (Klick auf eine Spalte sortiert, Zahlen als Zahlen) und als Symbole mit Vorschaubildern (⌘1, ⌘2), die Größe stellst du unten rechts ein.
- Leertaste zeigt die Übersicht (Quick Look); Doppelklick öffnet Ordner in Mothership und Dateien mit ihrem Programm; „Öffnen mit“ und „Im Finder zeigen“ im Rechtsklick und im Menü Ablage.
- Info rechts zeigt Vorschau, Art, Größe (bei Ordnern im Hintergrund gerechnet), Daten, Ort, Tags und das Programm zum Öffnen; bei mehreren Objekten die Gesamtgröße.
- Neuer Ordner (⇧⌘N), Umbenennen (Return), Duplizieren (⌘D) und In den Papierkorb legen (⌘⌫); ein belegter Name wird nie überschrieben, eine neue Endung fragt vorher.
- Kopieren und Bewegen: Ziehen (gleiches Laufwerk bewegt, anderes kopiert, mit ⌥ immer kopieren), ⌘C und ⌘V, „Objekte hierher bewegen“ (⌥⌘V), auch von und zum Finder. Gibt es den Namen schon, fragt Mothership: Ersetzen, Beide behalten oder Stoppen. Große Mengen zeigen eine Leiste mit Abbrechen (⌥⌘.).
- Alles lässt sich mit ⌘Z zurücknehmen; was weg soll, geht in den Papierkorb, nie endgültig.
- Fehlt der Zugriff (macOS fragt für Schreibtisch, Dokumente und Downloads einzeln), sagt die Seite warum und öffnet die passende Stelle in den Systemeinstellungen.

## 1.11, 2. Dezember 2026

**Wissen sammeln: vom Eingang ins Wiki**
- Oben in der Wiki-Liste der „Eingang“: neue Rohdateien, zu denen es noch keine Quellseite gibt. Eine wählen zeigt sie zum Lesen; „Quellseite anlegen …“ macht von Hand eine Seite daraus, ganz ohne KI.
- Artikel aus dem Browser in den Eingang: über den Knopf „In Mothership“ in der Lesezeichenleiste (Einstellungen > Wiki), über Dienste > „An Mothership-Eingang senden“ oder Ablage > „Artikel in den Eingang …“ (⌃⌘E). Mothership holt nur den Haupttext und legt ihn als Markdown unter „raw“ ab.
- Die KI arbeitet Neues aus dem Eingang von selbst ein, eins nach dem anderen, solange Mothership offen ist; „Jetzt verarbeiten“ (⌥⌘U) geht auch von Hand, „Nicht verarbeiten“ lässt eine Quelle liegen. Die KI für das Wiki wählst du in Einstellungen > KI (Aufgabe „Wiki“).
- Was die KI ändern möchte, kommt immer erst als Vorschlag: jede Änderung mit markierten Unterschieden, einzelne abwählen, „Alles übernehmen“ oder „Verwerfen“. ⌘Z nimmt das Übernehmen zurück.
- „Wiki prüfen“ (⇧⌘K) findet ohne KI, was das Prüfskript deines Wikis findet: tote Links, fehlende Einträge im Inhaltsverzeichnis, falsche Tags und mehr. „Beheben“ bei allem, was sicher geht.
- „Mit KI prüfen“ (⌃⇧⌘K) sucht dazu Widersprüche zwischen Seiten, fehlende Querverweise und Lücken; was die KI findet, kommt als Vorschlag. Nur auf Klick.
- „Wiki fragen“ im Chat (⌃⌘W): die KI antwortet nur aus deinem Wiki, die Links in der Antwort öffnen die Seiten, darunter stehen die benutzten Seiten. „Als Seite sichern“ macht aus einer guten Antwort eine Seite (erst als Vorschlag). Ohne KI zeigt es die passenden Seiten.
- In Info „Ähnliche Seiten“: bis zu fünf Seiten, die zur gewählten passen und noch nicht verlinkt sind, mit „Verlinken“. Gerechnet auf dem Mac, ohne KI-Modell.

**Claude über dein Abo**
- Einstellungen > KI > „Claude über dein Abo“: aus, bis du es einschaltest. Danach lässt sich Claude je Aufgabe wählen. Jede Anfrage steht im Internet-Protokoll. Der private Ordner, Schlüssel und Seiten mit „cloud: false“ gehen nie zu Claude, auch nicht beim Wiki fragen.

## 1.10, 2. Dezember 2026

**Wiki: pflegen, finden, zurückholen**
- Seiten umbenennen, in ein anderes Thema verschieben oder in den Papierkorb legen (Rechtsklick, Bearbeiten-Menü). Links auf die Seite und das Inhaltsverzeichnis zieht Mothership mit; ⌘Z nimmt alles zurück.
- Schnell öffnen (⇧⌘O): ein paar Buchstaben tippen, Return, die Seite ist da.
- In Info die Gliederung der Seite, ein Klick springt zur Überschrift; unten Wörter und Zeichen.
- Tags aus deinen Seiten stehen unter den Themen; ein Klick zeigt nur die Seiten mit diesem Tag.
- Lieblingsseiten als Lesezeichen oben anheften (⇧⌘D), Reihenfolge per Ziehen.
- Graph des Wikis (⌥⌘G): alle Seiten als Punkte, Links als Linien, Farbe je Thema; auch nur die Umgebung der Seite (⇧⌥⌘G). Ein Klick öffnet die Seite.
- Versionen (⌥⌘V): Mothership hebt 30 Tage lang frühere Fassungen jeder Seite auf, auch wenn Claude Code oder Syncthing sie ändern. Vergleichen und wiederherstellen; ⌘Z nimmt es zurück.
- Zwei Seiten zusammenführen: die eine kommt ans Ende der anderen, Links zeigen danach auf die bleibende Seite.

**Suche**
- Die Suche oben rechts (⌘F) findet auch Wiki-Seiten, nach Titel, Tag und Text, und springt zur Stelle.
- Sie findet auch Dateien im Wiki-Ordner, mit dem Text aus PDF- und Word-Dokumenten. Doppelklick öffnet die Datei, die Leertaste oder ⌘Y zeigt sie in der Übersicht. Der Ordner „files/privat“ bleibt immer draußen. Welche Dateien, wie groß und welche Ordner nicht: Einstellungen > Wiki.
- Wiki-Seiten stehen auch in der Suche des Mac (Spotlight); ein Treffer dort öffnet die Seite in Mothership. Abschaltbar in Einstellungen > Wiki.

**Behoben**
- Eigene Änderungen am Wiki galten manchmal als Änderung von außen und hinterließen eine Version zu viel.

## 1.9, 2. Dezember 2026

**Seite Wiki: dein Wiki aus neXt in Mothership**
- Neue Seite „Wiki“ unter Notizen (⌥⌘9). Mothership schlägt dein neXt vor, wenn es direkt in deinem Benutzerordner liegt; sonst „Wiki-Ordner wählen …“ (⌥⇧⌘W). Mothership arbeitet direkt mit den Dateien dort, ohne Kopie, und hält die Regeln deines Wikis ein; unter „raw“ und „files“ ändert es nie etwas.
- Links die Themen in der Reihenfolge deines Inhaltsverzeichnisses mit ihren Seiten; ein Feld filtert nach Titel.
- Lesen: Seiten schön gesetzt mit Überschriften, Listen, Aufgaben, Tabellen, Code, Bildern und Diagrammen. Links zeigen den Seitentitel und öffnen die Seite; tote Links sind rot. Zurück und Vor (⌃⌘Z, ⌃⌘V) wie im Finder.
- Info rechts: Thema, Art, Daten, Tags, Quellen und Backlinks, alles klickbar.
- Bearbeiten (⇧⌘E): sichert nach einer Sekunde von selbst und mit ⌘S, setzt „updated“ auf heute, schlägt nach [[ Seiten vor. Ändert jemand anderes die Seite, während du schreibst, fragt Mothership statt zu überschreiben; nichts geht verloren.
- Neue Wiki-Seite (⌘N auf der Seite Wiki, oder an einem toten Link) mit Eintrag im Inhaltsverzeichnis; ⌘Z nimmt es zurück, solange die Seite unverändert ist.
- Was Claude Code, Syncthing oder neXt im Wiki ändern, steht nach höchstens zwei Sekunden in Mothership. Konfliktfassungen von Syncthing werden an der Seite genannt.

**Sicherheit**
- Ein Klick auf eine Datei im Wiki öffnet nur Dokumente (Bilder, PDF, Text, Office), nie Programme oder Skripte.

## 1.8, 1. Dezember 2026

**Seite E-Mail: ein ganzes Mail-Programm**
- In der Seitenleiste unter „E-Mail“: alle Eingänge und je Postfach seine Ordner mit der Zahl der ungelesenen. Gmail und IONOS richtest du unter Einstellungen > E-Mail ein, andere Anbieter mit eigenen Servern.
- Die Liste fasst Unterhaltungen zusammen, lädt beim Rollen nach und lässt sich durchsuchen. Lesen geht wie im iPhone: Öffnen setzt „gelesen“, ⇧⌘U macht wieder ungelesen. Bilder aus dem Internet bleiben aus, bis du „Bilder laden“ drückst. Anhänge siehst du mit Quick Look an oder sicherst sie.
- Schreiben in einem eigenen Fenster: neue E-Mail (⌥⇧⌘N), antworten (⌥⌘A), allen antworten (⌃⌥⌘A), weiterleiten (⌃⌥⌘F). Deine Signatur steht schon drin, Anhänge per Knopf oder Ziehen. Gesendet wird nur mit „Senden“ (⌘↩) im Fenster, das vorne ist.
- Entwürfe: Schließt du ungesendet oder beendest du Mothership, fragt es „Als Entwurf sichern?“. Mit „Weiterschreiben“ geht es später weiter.
- Ordnen: archivieren (⌃⌘A), löschen (⌫) und in einen Ordner verschieben, auch per Ziehen und für mehrere Mails auf einmal. ⌘Z nimmt es zurück.
- Neue Mails: Mothership schaut alle 5 Minuten nach; die Zahl steht in der Seitenleiste und am Dock-Symbol. Mitteilungen schaltest du je Postfach ein. „Aufgabe daraus machen“ (⌃⌘T).

**Behoben**
- Vier Fehlermeldungen im Chat blieben auf Englisch deutsch.

## 1.7, 1. Dezember 2026

**Neue Modelle laden**
- Unter „Modelle“ > „Laden“ (⌥⌘7): in der Ollama-Bibliothek suchen und über Ollama laden, oder mit „Laden für: LM Studio“ GGUF- und MLX-Modelle von Hugging Face in den Ordner von LM Studio laden; mit Fortschritt, Abbrechen und Fortsetzen und einem Hinweis, ob das Modell in den Arbeitsspeicher passt.
- Ins Internet geht das nur mit deiner Erlaubnis „Modelle laden“; jeder Abruf steht im Protokoll an der Internet-Leuchte. Verbietest du es, hören laufende Downloads auf.

**Im Chat ausprobieren**
- Bei einem Text-Modell von Ollama oder LM Studio stellt „Im Chat ausprobieren“ (⌃⌥⌘K) den Chat auf dieses Modell. Ist ein anderes KI-Programm mit Aufgaben verbunden, stellt Mothership nicht um und sagt, wo du wechselst.

## 1.6, 1. Dezember 2026

**Tagwerk heißt jetzt Mothership**
- Neuer Name, gleiche App. Beim ersten Start ziehen Notizen, Agenten und Einstellungen aus Tagwerk mit um. Das E-Mail-App-Passwort gibst du einmal neu ein; für Claude Code kopierst du den Befehl unter Einstellungen > Claude Code neu. Kalender und Erinnerungen fragt der Mac einmal neu.
- Mothership ist nicht mehr abgeschottet, damit es die KI-Modelle anderer Programme sehen kann. Agenten sehen weiterhin nur die Ordner, die du ihnen freigibst.

**KI-Modelle (aus KIFinder)**
- In der Seitenleiste unter „Modelle“: alle KI-Modelle auf deinem Mac, nach Programm, mit Anzahl und belegtem Platz; suchen und sortieren.
- Info rechts zeigt die Details; „Im Finder zeigen“ (⌥⌘F) und „In den Papierkorb legen…“ (⌥⌘P) mit Rückfrage. Dateien, die ein anderes Modell braucht, bleiben liegen.
- „Ganzen Mac durchsuchen“ (⇧⌘F), auch externe Festplatten. Fehlt der Festplattenvollzugriff, sagt ein Hinweis, wie du ihn erlaubst.
- Einstellungen > Modelle: die Suchordner. Deine Ordner aus KIFinder übernimmt Mothership.

**Rechte Spalte: Info oder Chat**
- Oben in der rechten Spalte schaltest du zwischen Info und Chat um (⌃⌘I, ⌃⌘K). Info zeigt die Angaben zur gewählten Notiz oder zum gewählten Modell.

**Notizen**
- Notizen umbenennen: Doppelklick, ⌥⌘R oder der Knopf „…“ oben. Auch eine Notiz nur mit Diagramm bekommt so einen Namen. Löschen über den Papierkorb-Knopf; ⌘Z nimmt beides zurück.
- Die Notizliste wird im schmalen Fenster schmaler, damit der Text Platz hat.

## 1.5.2, 1. Dezember 2026

**Behoben**
- Die alten Erlaubnisse „Dateien“ und „E-Mails“ des Morgenüberblicks werden jetzt auch aus der gespeicherten Liste entfernt, nicht nur übergangen.

## 1.5.1, 1. Dezember 2026

**Behoben**
- Der Morgenüberblick fasst immer deinen Tag zusammen. Hatte er die Erlaubnis für Dateien, schlug er stattdessen vor, Dateien zu verschieben; diese Erlaubnis und sein falscher Vorschlag sind weg. Die Erlaubnis heißt jetzt „Dateien ordnen“.
- In Projekt- und Wiki-Ordnern (etwa mit CLAUDE.md, AGENTS.md oder einem Obsidian-Tresor) verschiebt kein Agent etwas; Tagwerk gibt sie gar nicht erst frei.
- Tagwerk stürzt in einem schmalen Fenster nicht mehr ab (beim Start, auf Notizen und Agenten, mit breiter Seitenleiste). Das Fenster ist dafür jetzt mindestens 940 Punkt breit, die Seitenleiste und der Chat lassen sich etwas weniger breit ziehen.

## 1.5, 28. November 2026

**E-Mails**
- Unter Einstellungen > E-Mail trägst du dein Postfach ein (bei Gmail mit einem App-Passwort, das im Schlüsselbund liegt). „Sichern und prüfen“ sagt, ob es klappt.
- Ein Agent mit der Erlaubnis „E-Mails lesen“ liest deine neuen Mails und schlägt vor, was zu tun ist; angelegt wird erst, wenn du die Aufgaben abhakst und „Aufgaben anlegen“ klickst. Ohne KI zählt er die neuen Mails mit Absender und Betreff auf. „Agenten für E-Mails anlegen“ richtet einen ein, der jeden Morgen um 8 Uhr liest.
- Tagwerk liest nur: Es markiert keine Mail als gelesen und verschiebt, löscht oder schickt nichts. Den Text liest nur die KI auf diesem Mac; jeder Abruf steht im Internet-Protokoll.

## 1.4 (Version 4), 28. November 2026

**Termine wiederholen, Geburtstage**
- Im Termin-Fenster gibt es „Wiederholen“ (täglich, wöchentlich, monatlich, jährlich) und „Art“: Termin, Geburtstag oder Betriebsjubiläum. Geburtstage und Jubiläen kommen jedes Jahr, ganztägig, und tragen im Kalender und auf der Startseite ein eigenes Icon (Torte, Rosette).
- Ein Geburtstag am 29. Februar steht in Jahren ohne Schalttag am 28. Februar. Regeln aus dem Mac-Kalender, die Tagwerk nicht anbietet (etwa „alle zwei Wochen“), bleiben unverändert.

**Schnell anlegen, von überall**
- ⌃⌥⌘N öffnet ein kleines Fenster, auch wenn ein anderes Programm vorne ist. „Morgen 10 Uhr Zahnarzt“ wird ein Termin, „Freitag Bericht abgeben“ eine Aufgabe, auch ohne KI. Return legt an, Escape schließt, ⌘Z im Hauptfenster nimmt es zurück.
- Das Kürzel lässt sich unter Einstellungen > Allgemein ändern; dort auch „Beim Anmelden öffnen“. Im Hauptfenster: Ablage > Schnell anlegen….

**Claude Code**
- Wer Claude Code benutzt, kann es unter Einstellungen > Claude Code mit Tagwerk arbeiten lassen: Termine, Aufgaben und Notizen lesen und anlegen, nur was du erlaubst. Der Anschluss ist nur auf diesem Mac erreichbar, braucht einen geheimen Schlüssel und ist aus, bis du ihn einschaltest. Jede Anfrage steht im Internet-Protokoll.

**Englisch**
- Tagwerk spricht Englisch, wenn dein Mac (oder Tagwerk allein) auf Englisch steht: alle Fenster, Menüs, Hinweise und VoiceOver. Datum und Uhrzeit in der Schreibweise des Mac. Die KI antwortet in der Sprache von Tagwerk; Recherche fragt dann die englische Wikipedia.

**Behoben**
- Rückgängig bei Serien im Kalender: ⌘Z nach dem Löschen eines Geburtstags legt keine zweite Serie mehr an.

## 1.3 (Version 3), 27. November 2026

**KI-Chat (rechte Spalte)**
- Frag die KI nach deinen Terminen und Aufgaben. Sie läuft auf diesem Mac (Apples KI), nichts geht in eine Cloud. Solange sie arbeitet, zeigt eine große Animation „Denkt nach“; „Stopp“ (⌘. oder Escape) bricht ab.
- „Morgen 10 Uhr Zahnarzt“ oder „Angebot bis Freitag, dringend“: die KI schlägt einen Termin oder eine Aufgabe vor; angelegt wird erst mit „Anlegen“ (oder Return im leeren Feld), ⌘Z nimmt es zurück.
- Die Weltkugel (oder ⇧⌘R) schlägt die nächste Frage in der Wikipedia nach und nennt die Quellen als Links. Beim ersten Mal fragt Tagwerk um Erlaubnis; ins Internet gehen nur die Suchwörter.
- Das Mikrofon (oder ⌃⌥⌘S) schreibt mit, was du sagst, im Chat und in Notizen, mit Apples Spracherkennung auf dem Mac.

**Notizen**
- Rechtsklick auf eine Notiz > „Aufgaben daraus machen…“: die KI schlägt Aufgaben vor, du hakst ab, was angelegt werden soll. Ohne KI nimmt Tagwerk die nicht abgehakten Punkte und Listenpunkte.
- Im Diagramm „Mit KI beschreiben“: du schreibst den Ablauf in Worten, die KI zeichnet ihn; ändern geht genauso. „Vorige Fassung“ holt das vorige Diagramm zurück.

**Agenten (neue Seite, ⌥⌘5)**
- Ein Agent erledigt einen Auftrag in Worten mit der KI, von Hand, täglich zu einer Uhrzeit oder beim Start von Tagwerk. Er sieht nur, was du ihm erlaubst: Termine, Aufgaben, Notizen, eine Suche in der Wikipedia oder Dateien in Ordnern, die du ihm freigibst.
- Ein Dateien-Agent schlägt vor, welche Dateien in welchen Ordner gehören; verschoben wird erst nach deinem Klick, ⌘Z legt alles zurück.
- Der Morgenüberblick ist schon da: jeden Morgen um 7 Uhr deine Termine und das Dringende, im Chat und als Kachel auf der Startseite. Ohne KI schreibt Tagwerk ihn selbst.

**Einstellungen > KI**
- KI ein- und ausschalten; für Chat, Sprache und Recherche je ein Modell wählen.
- Ein eigenes KI-Programm auf diesem Mac anbinden (zum Beispiel Ollama oder LM Studio): Knopf drücken, „Verbindung prüfen“. Tagwerk spricht nur mit Programmen auf diesem Mac.
- Eine Speichergrenze schützt vor Modellen, die zu viel Arbeitsspeicher brauchen.
- Die Systemanzeige zeigt, wie viel Arbeitsspeicher die KI gerade braucht.

**Ohne KI**
- Alles andere in Tagwerk geht wie immer, wenn die KI aus ist oder dein Mac sie nicht kann.

## 1.2 (Version 2), 27. November 2026

**Notizen**
- Neue Seite „Notizen“ (⌥⌘4): links die Liste, rechts die Notiz. Ablage > Neue Notiz (⌥⌘N) oder Rechtsklick im Arbeitsfenster.
- Schreiben wie in Pages: Titel, Überschrift, Unterüberschrift, Fett, Kursiv, Unterstrichen, Listen, nummerierte Listen, Häkchen-Listen, Tabellen und Bilder, über die Format-Leiste oder das Menü Format. Kein Code, keine Sonderzeichen.
- Gesichert wird von selbst, eine Sekunde nach dem Tippen. Die Notizen liegen nur auf diesem Mac, in keiner Cloud.
- Diagramme von Hand zeichnen: Kästchen hinzufügen, benennen, per Ziehen mit Pfeilen verbinden; Tagwerk ordnet sie von selbst an.
- Eine Notiz als PDF oder HTML exportieren; Diagramme erscheinen als Bild.
- Ablage > Notizen sichern…: alle Notizen in eine Datei, die du auf einen anderen Mac mitnehmen kannst; Notizen wiederherstellen… holt sie zurück, ohne Vorhandenes zu löschen.
- Gelöschte Notizen kommen mit ⌘Z zurück und bleiben 30 Tage in Tagwerks Papierkorb.

**Startseite und Suche**
- Neues Widget „Letzte Notizen“; die zuletzt geöffneten Notizen stehen auch in der Seitenleiste.
- Die Suche (⌘F) findet jetzt auch Wörter in Notizen und zeigt die Fundstelle.

## 1.1 (Version 1b), 27. November 2026

**Startseite**
- Tagwerk öffnet mit einer Startseite aus gleich großen Widgets: Heute, Dringend, Wetter, Monatsübersicht und Systemanzeige.
- Ein Klick auf einen Termin, eine Aufgabe oder einen Tag öffnet ihn im Kalender oder in den Aufgaben.
- Widgets lassen sich mit der Maus an einen anderen Platz ziehen oder per Rechtsklick nach vorne und hinten schieben; ⌘Z macht es rückgängig, die Reihenfolge bleibt nach einem Neustart.
- Die Systemanzeige zeigt Festplatte, Arbeitsspeicher und Prozessor als drei Ringe; sie misst nur, solange du sie siehst.
- Das Wetter für deinen Ort: in Einstellungen > Wetter per Namen wählen. Ohne Internet bleibt das letzte Wetter mit Uhrzeit stehen.

**Internet**
- Die Internet-Leuchte oben im Fenster wird orange, sobald Tagwerk etwas ins Internet schickt. Ein Klick zeigt, was wohin ging und wann.
- Beim ersten Mal fragt Tagwerk um Erlaubnis; die Schalter stehen im Protokoll und in Einstellungen > Internet.
- Bisher geht nur das Wetter ins Internet, und dabei nur dein Ort.

**Suchen**
- ⌘F sucht in Terminen (ein Jahr zurück bis ein Jahr voraus) und Aufgaben, nach Titel, Ort und Notiz; Groß- und Kleinschreibung und Umlaute sind egal. Return öffnet den ersten Treffer.

## 1.0 (Version 1a), 27. November 2026

Die erste Version: Kalender und Aufgaben in einem Fenster, verbunden mit Apples Kalender und Erinnerungen.

**Kalender**
- Deine Termine aus Apples Kalender als Monat, Woche oder Tag ansehen und blättern; „Heute“ springt zurück.
- Termine mit der Maus auf einen anderen Tag ziehen (Monat) oder auf eine andere Uhrzeit (Woche und Tag). Bei wiederkehrenden Terminen fragt Tagwerk: nur diesen oder alle folgenden.
- Neue Termine per Rechtsklick auf einen Tag oder eine Uhrzeit, mit ⌘N oder dem Plus-Knopf.
- Termine doppelt anklicken, um Titel, Zeit, Ort, Kalender und Notiz zu ändern, oder sie zu löschen.
- Termine, zu denen du eingeladen bist, und gesperrte Kalender bleiben unangetastet; Tagwerk sagt, warum.

**Aufgaben**
- Deine Erinnerungen in Überfällig, Heute, Demnächst und Ohne Datum; erledigte auf Wunsch unten.
- Abhaken mit einem Klick auf den Kreis oder der Leertaste.
- Aufgaben mit Datum, Dringlichkeit und Liste anlegen, bearbeiten und löschen.

**Überall**
- Jede Änderung lässt sich mit ⌘Z rückgängig machen und mit ⇧⌘Z wiederholen.
- Alles, was du in Tagwerk änderst, steht genauso in Apples Apps und auf deinem iPhone.
- Drei Spalten: Menü links, Arbeitsbereich in der Mitte, rechts Platz für den KI-Chat (kommt später), mit ⌥⌘I ein- und ausblendbar.
- Hell und dunkel, wie dein Mac eingestellt ist.
