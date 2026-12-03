import AppKit
import SwiftUI
import TagwerkKit

/// S-097: Übersicht (Quick Look) mit der Leertaste, Öffnen mit dem Standardprogramm, Öffnen mit einem anderen Programm,
/// Im Finder zeigen. Prüfläufe öffnen nichts: sie merken sich den Aufruf.
extension DateienModell {
    /// Ein Programm, das eine Datei öffnen kann (für „Öffnen mit“).
    struct Programm: Identifiable, Hashable {
        var id: URL { url }
        let url: URL
        let name: String
        let standard: Bool
    }

    /// Was gewählt ist, in der Reihenfolge der Liste.
    var gewaehlteEintraege: [Dateimanager.Eintrag] {
        eintraege.filter { auswahl.contains($0.url) }
    }

    /// Leertaste, ⌘Y: die Übersicht für das gewählte Objekt öffnen oder wieder schließen.
    func uebersichtUmschalten() {
        if quickLook != nil { return quickLook = nil }
        quickLook = gewaehlteEintraege.first?.url
    }

    /// Doppelklick, ⌘O, ⌘↓: Ordner öffnen sich in Mothership, Dateien und Apps mit ihrem Standardprogramm; CSV, Text,
    /// Markdown und PDF in Mothership (S-106, Feintuning 13).
    /// Word und Excel bearbeitet Mothership nicht: sie gehen an Pages, Numbers oder Office.
    func oeffnenGewaehlte() async {
        let liste = gewaehlteEintraege
        if liste.count == 1, let eintrag = liste.first, eintrag.istOrdner {
            return await oeffnen(eintrag.url.resolvingSymlinksInPath())
        }
        // S-106: eine CSV-Datei öffnet als Tabelle in Mothership („Öffnen mit“ bietet weiter Numbers und Co.).
        if liste.count == 1, let eintrag = liste.first, Self.istTabelle(eintrag.url) {
            return await tabelleOeffnen(eintrag.url)
        }
        // Feintuning 13: Text und Markdown im Editor, PDF mit den PDF-Werkzeugen.
        if liste.count == 1, let eintrag = liste.first, Self.istText(eintrag.url) {
            return await textOeffnen(eintrag.url)
        }
        if liste.count == 1, let eintrag = liste.first, Self.istPDF(eintrag.url) {
            return await pdfOeffnen(eintrag.url)
        }
        for eintrag in liste where !eintrag.istOrdner { mitProgrammOeffnen(eintrag.url, programm: nil) }
    }

    /// Die Programme, die `url` öffnen können; das Standardprogramm zuerst, dann nach Namen.
    func programme(fuer url: URL) -> [Programm] {
        let arbeitsplatz = NSWorkspace.shared
        let standard = arbeitsplatz.urlForApplication(toOpen: url)?.standardizedFileURL
        var gesehen = Set<String>()
        let alle = ([standard].compactMap { $0 } + arbeitsplatz.urlsForApplications(toOpen: url)).filter {
            gesehen.insert($0.standardizedFileURL.path).inserted
        }
        let programme = alle.map { app in
            Programm(url: app, name: FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: ""),
                     standard: app.standardizedFileURL == standard)
        }
        return programme.prefix(1).filter(\.standard) + programme.filter { !$0.standard }.sorted { Dateimanager.vorher($0.name, $1.name) }
    }

    /// Öffnet `url` mit `programm` oder dem Standardprogramm.
    func mitProgrammOeffnen(_ url: URL, programm: URL?) {
        if testlauf {
            Self.geoeffnetImPruefLauf.append((url, programm))
            return
        }
        if let programm {
            NSWorkspace.shared.open([url], withApplicationAt: programm, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    /// Ablage > Im Finder zeigen: das Gewählte, ohne Auswahl der offene Ordner.
    func imFinderZeigen() {
        let ziele = gewaehlteEintraege.map(\.url)
        if ModelleTestModus.isOn {
            FinderZeigen.zeigen(ziele.first ?? ordner)
        } else if ziele.isEmpty {
            NSWorkspace.shared.activateFileViewerSelecting([ordner])
        } else {
            NSWorkspace.shared.activateFileViewerSelecting(ziele)
        }
    }
}

/// Das Kontextmenü eines Objekts in Liste und Symbolen (wie der Rechtsklick im Finder). `ziele` ist das, worauf
/// geklickt wurde: die Auswahl, wenn das Objekt dazugehört, sonst nur das Objekt.
struct DateienKontextmenue: View {
    @Environment(AppModel.self) private var model
    let ziele: Set<URL>

    var body: some View {
        let dateien = model.dateien
        let eintraege = dateien.eintraege.filter { ziele.contains($0.url) }
        // Rechtsklick ins Leere: was im offenen Ordner geht.
        if eintraege.isEmpty {
            DateienOrdnenKnoepfe(mitAuswahl: false)
        }
        if !eintraege.isEmpty {
            Button("Öffnen") {
                dateien.auswahl = ziele
                Task { await dateien.oeffnenGewaehlte() }
            }
            if eintraege.count == 1, let eintrag = eintraege.first, !eintrag.istOrdner {
                DateienOeffnenMit(url: eintrag.url)
            }
            Divider()
            Button("Übersicht") {
                dateien.auswahl = ziele
                dateien.uebersichtUmschalten()
            }
            Button("Im Finder zeigen") {
                dateien.auswahl = ziele
                dateien.imFinderZeigen()
            }
            Divider()
            // S-099: wirkt auf das, worauf geklickt wurde.
            Button("Umbenennen") {
                dateien.auswahl = ziele
                dateien.umbenennenBeginnen()
            }
            .disabled(ziele.count != 1)
            Button("Duplizieren") {
                dateien.auswahl = ziele
                Task { await dateien.duplizieren(undo: Hauptfenster.undo) }
            }
            // Feintuning 13: Text, Markdown, Word, RTF, HTML und Bilder als PDF oder HTML.
            if eintraege.count == 1, let eintrag = eintraege.first, !eintrag.istOrdner {
                let art = Dokumentart(endung: eintrag.url.pathExtension)
                if art.alsPDF { Button(Exportart.pdf.titel) { dateien.exportieren(.pdf, quelle: eintrag.url) } }
                if art.alsHTML { Button(Exportart.html.titel) { dateien.exportieren(.html, quelle: eintrag.url) } }
            }
            // S-107: die KI zu diesen Dateien fragen.
            if eintraege.contains(where: { !$0.istOrdner }) {
                Button("KI fragen") { model.dateienKIFragen(eintraege.filter { !$0.istOrdner }.map(\.url)) }
            }
            Divider()
            // S-105: Tags wie im Finder.
            DateienTagMenue(urls: eintraege.map(\.url))
            Divider()
            Button("In den Papierkorb legen") {
                dateien.auswahl = ziele
                Task { await dateien.inDenPapierkorb(undo: Hauptfenster.undo) }
            }
        }
    }
}

/// „Öffnen mit“: das Standardprogramm zuerst (mit „(Standard)“), dann die anderen.
struct DateienOeffnenMit: View {
    @Environment(AppModel.self) private var model
    let url: URL

    var body: some View {
        let dateien = model.dateien
        Menu("Öffnen mit") {
            let programme = dateien.programme(fuer: url)
            if programme.isEmpty {
                Text("Kein passendes Programm")
            }
            ForEach(programme) { programm in
                Button {
                    dateien.mitProgrammOeffnen(url, programm: programm.url)
                } label: {
                    Label {
                        Text(programm.standard ? String(localized: "\(programm.name) (Standard)") : programm.name)
                    } icon: {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: programm.url.path(percentEncoded: false)))
                    }
                }
                if programm.standard && programme.count > 1 { Divider() }
            }
        }
    }
}
