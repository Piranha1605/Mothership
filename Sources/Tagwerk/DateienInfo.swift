import AppKit
import CoreServices
import KIFinderKit
import SwiftUI
import TagwerkKit

/// S-098: Info in der rechten Spalte für die Seite Dateien: große Vorschau, Name, Art, Größe (Ordner im Hintergrund
/// gerechnet), erstellt, geändert, zuletzt geöffnet, Ort, Tags, Öffnen mit. Mehrere gewählt: Anzahl und Gesamtgröße.
/// Nichts gewählt: der offene Ordner.
struct DateienInfo: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let dateien = model.dateien
        let gewaehlt = dateien.gewaehlteEintraege
        if gewaehlt.count > 1 {
            DateienMehrereInfo(eintraege: gewaehlt)
        } else if let eintrag = gewaehlt.first ?? Dateimanager.eintrag(dateien.ordner) {
            DateiEinzelInfo(eintrag: eintrag)
                .id(eintrag.url)
        } else {
            ContentUnavailableView("Keine Info", systemImage: "info.circle")
                .frame(maxHeight: .infinity)
        }
    }
}

/// Größen, die Info im Hintergrund rechnet (Ordner, mehrere Objekte).
enum DateienGroesse {
    /// Die Größe eines Ordners nach KIFinders Regel (jede Datei einmal); nil, wenn abgebrochen oder unlesbar.
    @concurrent nonisolated static func ordner(_ url: URL) async -> FolderSize.Result? {
        FolderSize.measure(url) { Task.isCancelled }
    }

    /// Die Größe von Dateien und Ordnern zusammen.
    @concurrent nonisolated static func zusammen(_ urls: [URL]) async -> Int64? {
        var summe: Int64 = 0
        for url in urls {
            if Task.isCancelled { return nil }
            if let datei = ModelFile(url: url) {
                summe += datei.size
            } else if let ordner = FolderSize.measure(url, isCancelled: { Task.isCancelled }) {
                summe += ordner.bytes
            }
        }
        return summe
    }

    static func text(_ bytes: Int64) -> String {
        let kurz = bytes.formatted(.byteCount(style: .file))
        return bytes < 1_000 ? kurz : String(localized: "\(kurz) (\(bytes.formatted()) Byte)")
    }
}

/// Info zu einem Objekt.
struct DateiEinzelInfo: View {
    @Environment(AppModel.self) private var model
    let eintrag: Dateimanager.Eintrag
    @State private var ordnerGroesse: FolderSize.Result?
    @State private var rechnet = false
    /// S-103: Maße, Kamera und Aufnahmedatum, wenn es ein Bild ist.
    @State private var bild: Bildangaben?

    var body: some View {
        let dateien = model.dateien
        let _ = dateien.tagStand
        let werte = try? eintrag.url.resourceValues(forKeys: [.creationDateKey, .isPackageKey])
        let tags = Dateimanager.tags(eintrag.url)
        let datum = Date.FormatStyle(date: .abbreviated, time: .shortened, locale: .tagwerk)
        Form {
            Section {
                VStack(spacing: Space.sm) {
                    DateiVorschau(eintrag: eintrag, kante: 128)
                    Text(dateien.anzeigename(eintrag.url))
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Space.sm)
            }
            Section {
                LabeledContent("Art", value: eintrag.art)
                LabeledContent("Größe") {
                    if let groesse = eintrag.groesse {
                        Text(DateienGroesse.text(groesse))
                    } else if let ordnerGroesse {
                        Text(String(localized: "\(DateienGroesse.text(ordnerGroesse.bytes)) für \(ordnerGroesse.items) Objekte"))
                    } else if rechnet {
                        Text("Wird berechnet …").foregroundStyle(.secondary)
                    } else {
                        Text("--").foregroundStyle(.secondary)
                    }
                }
                if let bild {
                    LabeledContent("Maße", value: String(localized: "\(bild.breite) × \(bild.hoehe) Pixel"))
                    if let kamera = bild.kamera { LabeledContent("Kamera", value: kamera) }
                    if let aufgenommen = bild.aufgenommen { LabeledContent("Aufgenommen", value: aufgenommen.formatted(datum)) }
                }
                LabeledContent("Erstellt", value: werte?.creationDate?.formatted(datum) ?? "--")
                LabeledContent("Geändert", value: eintrag.geaendert.formatted(datum))
                LabeledContent("Zuletzt geöffnet", value: Self.zuletztGeoeffnet(eintrag.url)?.formatted(datum) ?? "--")
                LabeledContent("Ort") {
                    Text(eintrag.url.deletingLastPathComponent().path(percentEncoded: false))
                        .lineLimit(3)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                // S-105: die Tags mit Farbe; ändern über das Menü daneben (mit ⌘Z).
                LabeledContent("Tags") {
                    HStack(spacing: Space.sm) {
                        if tags.isEmpty {
                            Text("Keine").foregroundStyle(.secondary)
                        } else {
                            DateienTagZeile(tags: tags)
                        }
                        DateienTagMenue(urls: [eintrag.url], titel: "Ändern")
                            .fixedSize()
                            .help("Tags vergeben oder entfernen")
                    }
                }
            }
            if !eintrag.istOrdner {
                Section {
                    LabeledContent("Öffnen mit") {
                        let programme = dateien.programme(fuer: eintrag.url)
                        if let standard = programme.first {
                            Menu(standard.standard ? String(localized: "\(standard.name) (Standard)") : standard.name) {
                                ForEach(programme) { programm in
                                    Button(programm.name) { dateien.mitProgrammOeffnen(eintrag.url, programm: programm.url) }
                                }
                            }
                            .fixedSize()
                            .help("Mit einem dieser Programme öffnen")
                        } else {
                            Text("Kein passendes Programm").foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    // S-106: CSV-Dateien öffnet Mothership selbst als Tabelle.
                    // Feintuning 13: Text, Markdown und PDF ebenso, im Editor und mit den PDF-Werkzeugen.
                    Text(DateienModell.istTabelle(eintrag.url)
                         ? "Öffnen zeigt die Datei in Mothership als Tabelle; hier wählst du ein anderes Programm."
                         : DateienModell.istText(eintrag.url)
                         ? "Öffnen zeigt die Datei in Mothership im Editor; hier wählst du ein anderes Programm."
                         : DateienModell.istPDF(eintrag.url)
                         ? "Öffnen zeigt die PDF in Mothership mit Werkzeugen zum Markieren, Ausfüllen und Unterschreiben; hier wählst du ein anderes Programm."
                         : "Word- und Excel-Dateien öffnen sich in Pages, Numbers oder Office; Mothership bearbeitet sie nicht.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .task(id: eintrag.url) {
            ordnerGroesse = nil
            let url = eintrag.url
            bild = eintrag.istOrdner ? nil : await Task.detached { Bildangaben.lesen(url) }.value
            // Ordner und Pakete (Apps) rechnet Info im Hintergrund aus.
            guard eintrag.groesse == nil else { return }
            rechnet = true
            let ergebnis = await DateienGroesse.ordner(eintrag.url)
            guard !Task.isCancelled else { return }
            ordnerGroesse = ergebnis
            rechnet = false
        }
    }

    /// Wann die Datei zuletzt geöffnet wurde (Spotlight); nil, wenn macOS es nicht weiß.
    static func zuletztGeoeffnet(_ url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(nil, url as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }
}

/// Info zu mehreren Objekten: Anzahl und Gesamtgröße.
struct DateienMehrereInfo: View {
    let eintraege: [Dateimanager.Eintrag]
    @State private var summe: Int64?

    var body: some View {
        Form {
            Section {
                LabeledContent("Gewählt", value: String(localized: "\(eintraege.count) Objekte"))
                LabeledContent("Größe") {
                    if let summe {
                        Text(DateienGroesse.text(summe))
                    } else {
                        Text("Wird berechnet …").foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Mehrere Objekte")
            }
        }
        .formStyle(.grouped)
        .task(id: eintraege.map(\.url)) {
            summe = nil
            let ergebnis = await DateienGroesse.zusammen(eintraege.map(\.url))
            guard !Task.isCancelled else { return }
            summe = ergebnis
        }
    }
}
