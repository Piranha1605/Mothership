<div align="center">

<img src="docs/bilder/icon.png" width="128" height="128" alt="Symbol von Mothership">

# Mothership

**Dein Arbeitstag in einem Fenster: Kalender, Aufgaben, Notizen, E-Mail, Wiki, Dateien und KI.<br>Nativ für den Mac, ohne Cloud.**

[![macOS 26](https://img.shields.io/badge/macOS-26%20Tahoe-000000?logo=apple&logoColor=white)](#voraussetzungen)
[![Swift 6.2](https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white)](https://www.swift.org)
[![SwiftUI](https://img.shields.io/badge/SwiftUI-nativ-0A84FF)](#aufbau)
[![Version](https://img.shields.io/github/v/release/Piranha1605/Mothership?label=Version&color=34C759)](https://github.com/Piranha1605/Mothership/releases/latest)
[![Lizenz](https://img.shields.io/github/license/Piranha1605/Mothership?label=Lizenz)](LICENSE)
[![Ohne Cloud](https://img.shields.io/badge/Cloud-keine-8E8E93)](#datenschutz)

[**Herunterladen**](https://github.com/Piranha1605/Mothership/releases/latest) ·
[**Anleitungen im Wiki**](https://github.com/Piranha1605/Mothership/wiki) ·
[**Was ist neu**](docs/CHANGELOG.md)

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/bilder/startseite-dunkel.png">
  <img src="docs/bilder/startseite-hell.png" alt="Mothership mit Startseite, Seitenleiste und KI-Chat" width="100%">
</picture>

</div>

## Warum Mothership

Ein Arbeitstag am Mac verteilt sich auf ein Dutzend Programme. Mothership holt das Wichtigste in ein Fenster und bleibt dabei ganz Mac: Apples Bedienelemente, Apples Kalender und Erinnerungen, Apples KI auf dem Gerät.

- **Alles an einem Ort.** Startseite, Kalender, Aufgaben, Notizen, E-Mail, Wiki, Dateien, Agenten, KI-Übersicht, Testcenter und KI-Modelle, links in der Seitenleiste.
- **Deine Daten bleiben bei dir.** Kein Konto, keine Cloud, keine Werbung, keine Messung. Was ins Internet geht, zeigt eine Leuchte, Stück für Stück protokolliert.
- **KI, die fragt statt macht.** Die KI läuft auf deinem Mac. Was sie ändern will, kommt als Vorschlag, und ⌘Z nimmt alles zurück.
- **Alles geht auch ohne KI.** Jede Funktion hat einen Weg ohne Modell.
- **Wie ein Programm von Apple.** Menüs, Tastenkürzel, Hell und Dunkel, VoiceOver, Deutsch und Englisch. Dazu die Farben „Clear“ mit Glas und Lichtverlauf und unten eine Systemleiste mit Prozessor, Speicher, Netzwerk und KI.

## Funktionen

<table>
<tr>
<td width="50%" valign="top">

### 🗓 Kalender und Aufgaben
Monat, Woche und Tag aus Apples Kalender, Aufgaben aus den Erinnerungen. Termine ziehen, wiederholen, Geburtstage. Alles erscheint auch auf dem iPhone.

</td>
<td width="50%"><img src="docs/bilder/kalender.png" alt="Kalender in der Wochenansicht"></td>
</tr>
<tr>
<td width="50%"><img src="docs/bilder/notizen.png" alt="Notiz mit Formatierung"></td>
<td width="50%" valign="top">

### 📝 Notizen und Diagramme
Schreiben wie in Pages, mit Listen, Häkchen, Tabellen und Bildern. Diagramme zeichnest du von Hand oder beschreibst sie der KI in Worten. Export als PDF und HTML.

</td>
</tr>
<tr>
<td width="50%" valign="top">

### ✉️ E-Mail
Ein ganzes Mail-Programm für Gmail, IONOS und eigene Server: Unterhaltungen, Entwürfe, Ordner, Anhänge. Bilder aus dem Internet erst auf Klick.

</td>
<td width="50%"><img src="docs/bilder/mail.png" alt="E-Mail lesen"></td>
</tr>
<tr>
<td width="50%"><img src="docs/bilder/wiki.png" alt="Wiki-Seite mit Info-Spalte"></td>
<td width="50%" valign="top">

### 📚 Wiki
Dein Markdown-Wiki direkt aus dem Ordner, ohne Kopie: lesen, bearbeiten, verlinken, Versionen, Tags, Graph. Neues aus dem Eingang arbeitet die KI als Vorschlag ein.

</td>
</tr>
<tr>
<td width="50%" valign="top">

### 🕸 Graph
Alle Seiten als Punkte, Links als Linien, Farben nach Bereich. Inseln finden und ans Wiki anbinden, Brücken über Pfade in Backticks.

</td>
<td width="50%"><img src="docs/bilder/graph.png" alt="Graph des Wikis mit rechter Spalte"></td>
</tr>
<tr>
<td width="50%"><img src="docs/bilder/dateien.png" alt="Dateien in der Spaltenansicht"></td>
<td width="50%" valign="top">

### 🗂 Dateien
Der Finder in Mothership: Liste, Symbole, Spalten, Galerie, Tags, Quick Look, Suche über Spotlight. CSV-Dateien öffnen als Tabelle, Text und Markdown im Editor. Gelöscht wird nur in den Papierkorb.

</td>
</tr>
<tr>
<td width="50%" valign="top">

### 💬 KI-Chat und Agenten
Frag nach Terminen, Aufgaben, Dateien oder deinem Wiki. Agenten erledigen Aufträge in Worten, täglich oder beim Start, und sehen nur, was du freigibst.

</td>
<td width="50%"><img src="docs/bilder/chat.png" alt="KI-Chat mit Vorschlag"></td>
</tr>
<tr>
<td width="50%"><img src="docs/bilder/modelle.png" alt="Alle KI-Modelle auf dem Mac"></td>
<td width="50%" valign="top">

### 🧠 KI-Modelle
Alle Modelle auf deinem Mac auf einen Blick: Ollama, LM Studio, Hugging Face und 15 weitere Programme. Neue Modelle laden, aufräumen, im Chat ausprobieren.

</td>
</tr>
<tr>
<td width="50%" valign="top">

### 📄 Dokumente und PDF
Text und Markdown bearbeiten, mit Vorschau. Als PDF oder HTML exportieren. PDFs markieren, kommentieren, Formulare ausfüllen und unterschreiben. Gescannte Seiten macht die Texterkennung durchsuchbar, auf dem Mac.

</td>
<td width="50%"><img src="docs/bilder/dokumente.png" alt="PDF mit Markierung und Unterschrift"></td>
</tr>
<tr>
<td width="50%"><img src="docs/bilder/testcenter.png" alt="Testcenter mit Ergebnis je Fähigkeit"></td>
<td width="50%" valign="top">

### 🧪 KI-Übersicht und Testcenter
Die ganze KI an einer Stelle: welches Modell was übernimmt, was angebunden ist, Agenten und Modelle. Das Testcenter stellt deinen Modellen acht Aufgaben, vom Rechnen bis zu einer eigenen Webseite und einem Labyrinth-Spiel, und zeigt, welches wofür gut ist. Bewertet wird ohne KI, Webseite und Spiel probierst du gleich in einer Vorschau aus.

</td>
</tr>
</table>

## Datenschutz

Mothership ist für eine Person auf ihrem eigenen Mac gebaut.

| Grundsatz | So hält Mothership ihn ein |
| --- | --- |
| Keine Cloud | Notizen, Einstellungen und Verlauf liegen nur auf dem Mac. Kalender und Aufgaben liegen in Apples eigenen Apps. |
| Ein einziger Weg ins Internet | Jeder Abruf geht durch eine Stelle im Code. Sie fragt je Zweck um Erlaubnis und schreibt ein Protokoll, sichtbar über die Internet-Leuchte. |
| KI auf dem Gerät | Apples KI oder ein KI-Programm auf deinem Mac, etwa Ollama oder LM Studio. Claude nur, wenn du es selbst einschaltest. |
| Private Ordner bleiben privat | Kein Modell liest private Ordner, Schlüssel oder Passwörter. Passwörter liegen im Schlüsselbund. |
| Nichts geht verloren | Gelöscht wird in den Papierkorb, ⌘Z nimmt jede Änderung zurück, Versionen halten 30 Tage. |

## Installieren

### Voraussetzungen

- macOS 26 (Tahoe) oder neuer
- Für die KI: ein Mac mit Apple Intelligence oder ein KI-Programm wie [Ollama](https://ollama.com) oder [LM Studio](https://lmstudio.ai). Ohne KI geht trotzdem alles.

### Fertige App

1. Lade `Mothership.zip` unter [Releases](https://github.com/Piranha1605/Mothership/releases/latest) herunter.
2. Entpacke es und ziehe **Mothership** in deinen Ordner **Programme**.
3. Die App ist nicht von Apple beglaubigt. Beim ersten Start öffnest du sie darum mit **Rechtsklick > Öffnen** und bestätigst einmal.

Mehr dazu im Wiki unter [Installation](https://github.com/Piranha1605/Mothership/wiki/Installation).

### Selbst bauen

Du brauchst Xcode 26 oder die Command Line Tools mit Swift 6.2. Ein Xcode-Projekt gibt es nicht, alles ist ein Swift-Paket.

```bash
git clone https://github.com/Piranha1605/Mothership.git
cd Mothership
./build.sh
open ~/Library/Developer/Tagwerk/app/Mothership.app
```

`build.sh` signiert mit einer eigenen Signatur, wenn es eine gibt, sonst ad hoc. Einzelheiten im Wiki unter [Selbst bauen](https://github.com/Piranha1605/Mothership/wiki/Selbst-bauen).

## Tastenkürzel

| Kürzel | Wirkung | Kürzel | Wirkung |
| --- | --- | --- | --- |
| ⌘F | Suchen | ⌃⌥⌘N | Schnell anlegen, von überall |
| ⌘N | Neu (Termin, Notiz, Seite) | ⌥⌘I | Rechte Spalte ein und aus |
| ⌘Z / ⇧⌘Z | Widerrufen / Wiederholen | ⌃⌘I / ⌃⌘K | Info / Chat |
| ⌥⌘4 | Notizen | ⌥⌘9 | Wiki |
| ⌥⌘0 | Dateien | ⌥⌘G | Graph des Wikis |
| ⇧⌘O | Wiki-Seite schnell öffnen | ⌘, | Einstellungen |
| ⌃⌘8 | KI-Übersicht | ⌃⌘9 | Testcenter |
| ⌃⌘L | Testlauf starten | ⌥⇧⌘E | Als PDF exportieren |

Alle Kürzel stehen im Wiki unter [Tastenkürzel](https://github.com/Piranha1605/Mothership/wiki/Tastenkürzel).

## Aufbau

```text
Sources/Tagwerk       die App (SwiftUI, AppKit wo nötig)
Sources/TagwerkKit    Regeln und Daten, ohne SwiftUI, eigene Tests
Sources/KIFinderKit   KI-Modelle finden, lesen, laden, aufräumen
Tests/                Swift Testing für beide Bibliotheken
tools/                Prüfungen: Selbsttest, Bildschirmfotos, Klickprobe, Raster
Localization/         Texte auf Deutsch und Englisch
```

Bis Version 1.5 hieß die App Tagwerk, daher die Namen im Paket. Die Richtung der Module und die Regeln zum Internet stehen in [ARCHITECTURE.md](ARCHITECTURE.md).

### Prüfen

| Prüfung | Befehl | Was sie zeigt |
| --- | --- | --- |
| Unit-Tests | `swift test` | Regeln und Daten |
| Selbsttest | `tools/selftest.sh` | Die echten Funktionen der App gegen Testdaten, über 1000 Prüfungen |
| Bildschirmfotos | `tools/snap.sh` | Jede Seite hell und dunkel |
| Klickprobe | `tools/clickprobe.sh` | Jede Zeile und jeder Knopf reagiert |
| Raster | `tools/grid-lint.sh` | Abstände auf dem 4-Punkt-Raster |

Alle Prüfungen laufen mit Testdaten in `/tmp` und fassen echte Daten nie an.

## Mitmachen

Fehler und Wünsche gern als [Issue](https://github.com/Piranha1605/Mothership/issues). Mothership ist ein persönliches Programm. Was nur für Teams, Konten oder Clouds gebraucht wird, kommt bewusst nicht hinein.

## Lizenz

[MIT](LICENSE). Nutzen, ändern und weitergeben erlaubt, solange der Lizenzhinweis drinbleibt.
