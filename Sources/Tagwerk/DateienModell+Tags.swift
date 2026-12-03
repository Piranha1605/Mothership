import AppKit
import SwiftUI
import TagwerkKit

/// S-105: die Tags des Finders. macOS speichert sie an der Datei, darum sieht der Finder dieselben Namen und Farben.
/// Vergeben im Rechtsklick und in Info (mit ⌘Z), in den Orten die Tags mit Farbe; ein Klick zeigt alle Dateien mit dem
/// Tag (Spotlight, im Prüflauf der Ersatz im Test-Benutzerordner).
extension DateienModell {
    /// Ein Tag mit seiner Farbe (die farbigen Tags des Finders; eigene Tags haben keine Farbe).
    struct Tag: Identifiable, Hashable {
        var id: String { name }
        let name: String
        let farbe: NSColor?
    }

    /// Die farbigen Tags des Finders, in der Sprache des Mac (Rot, Orange, Gelb, Grün, Blau, Lila, Grau).
    static var farbTags: [Tag] {
        let namen = NSWorkspace.shared.fileLabels
        let farben = NSWorkspace.shared.fileLabelColors
        // Index 0 ist „Keine“; der Finder zeigt die Farben in dieser Reihenfolge.
        let reihenfolge = [6, 7, 5, 2, 4, 3, 1]
        return reihenfolge.compactMap { i in
            i < namen.count && i < farben.count ? Tag(name: namen[i], farbe: farben[i]) : nil
        }
    }

    /// Ein Tag mit Farbe, wenn es eines der farbigen ist.
    static func tag(_ name: String) -> Tag {
        farbTags.first { $0.name == name } ?? Tag(name: name, farbe: nil)
    }

    /// Die Tags für Menüs: die farbigen, dann die übrigen im offenen Ordner.
    var bekannteTags: [Tag] {
        let farbig = Self.farbTags
        let namen = Set(farbig.map(\.name))
        let eigene = Set(eintraege.prefix(500).flatMap { Dateimanager.tags($0.url) }).subtracting(namen)
        return farbig + eigene.sorted { Dateimanager.vorher($0, $1) }.map { Tag(name: $0, farbe: nil) }
    }

    /// Ein Tag an den Objekten an- oder abschalten (haben es alle, geht es weg); mit ⌘Z.
    func tagUmschalten(_ tag: String, fuer urls: [URL], undo: UndoManager?) {
        guard !urls.isEmpty else { return }
        let vorher = urls.map { Dateimanager.tags($0) }
        tagsSetzen(Array(zip(urls, Dateimanager.tagUmgeschaltet(tag, vorher: vorher))), undo: undo)
    }

    /// Setzt die Tags und merkt sich die alten für ⌘Z (das Rückgängig merkt sich wieder die neuen fürs Wiederholen).
    func tagsSetzen(_ neu: [(URL, [String])], undo: UndoManager?) {
        guard imPruefLaufErlaubt(neu.map(\.0)) else { return melden(Self.nurTestordner) }
        var alt: [(URL, [String])] = []
        for (url, tags) in neu {
            let vorher = Dateimanager.tags(url)
            do {
                try Dateimanager.tagsSetzen(tags, an: url)
                alt.append((url, vorher))
            } catch {
                melden(Self.fehlertext(error))
            }
        }
        tagStand += 1
        guard let undo, !alt.isEmpty else { return }
        undo.registerUndo(withTarget: self) { modell in
            MainActor.assumeIsolated {
                modell.zeigen()
                modell.tagsSetzen(alt, undo: undo)
                if modell.tagFilter != nil { Task { await modell.laden() } }
            }
        }
        undo.setActionName(String(localized: "Tags ändern"))
    }

    /// Ein Tag in den Orten: alle Dateien mit diesem Tag zeigen (nil: wieder den Ordner).
    func tagZeigen(_ tag: String?) async {
        if !suchtext.isEmpty { suchtext = "" }
        tabelleSchliessen()
        tagFilter = tag
        auswahl = []
        await laden()
    }

    /// Ein Tag als Zeile in den Orten (die Liste wählt URLs).
    static func tagAdresse(_ name: String) -> URL {
        var teile = URLComponents()
        teile.scheme = "tag"
        teile.path = name
        return teile.url ?? URL(fileURLWithPath: "/")
    }

    static func tagName(_ adresse: URL) -> String? {
        guard adresse.scheme == "tag" else { return nil }
        return URLComponents(url: adresse, resolvingAgainstBaseURL: false)?.path
    }

    /// Die Dateien mit dem Tag als Einträge.
    func tagergebnis(_ tag: String) async -> [Dateimanager.Eintrag] {
        let urls = await sucher.mitTag(tag, in: testlauf ? heim : nil)
        return await Task.detached { urls.compactMap { Dateimanager.eintrag($0) } }.value
    }
}

/// Ein farbiger Punkt für ein Tag (in Menüs als Bild, weil Menüs SF Symbols einfärben).
enum Tagpunkt {
    static func bild(_ farbe: NSColor?, kante: CGFloat = 12) -> NSImage {
        let bild = NSImage(size: NSSize(width: kante, height: kante), flipped: false) { rahmen in
            let kreis = NSBezierPath(ovalIn: rahmen.insetBy(dx: 1, dy: 1))
            if let farbe {
                farbe.setFill()
                kreis.fill()
            } else {
                NSColor.secondaryLabelColor.setStroke()
                kreis.lineWidth = 1
                kreis.stroke()
            }
            return true
        }
        bild.isTemplate = false
        return bild
    }
}

/// „Tags“ im Rechtsklick und in Info: je Tag ein Häkchen (haben es alle Gewählten), dazu „Neues Tag …“.
struct DateienTagMenue: View {
    @Environment(AppModel.self) private var model
    let urls: [URL]
    var titel: LocalizedStringKey = "Tags"

    var body: some View {
        let dateien = model.dateien
        let _ = dateien.tagStand
        let vorhanden = urls.map { Dateimanager.tags($0) }
        Menu(titel) {
            ForEach(dateien.bekannteTags) { tag in
                let alle = !vorhanden.isEmpty && vorhanden.allSatisfy { $0.contains(tag.name) }
                Toggle(isOn: Binding(get: { alle }, set: { _ in dateien.tagUmschalten(tag.name, fuer: urls, undo: Hauptfenster.undo) })) {
                    Label {
                        Text(tag.name)
                    } icon: {
                        Image(nsImage: Tagpunkt.bild(tag.farbe))
                    }
                }
            }
            Divider()
            Button("Neues Tag …") { dateien.neuesTagFuer = urls }
        }
        .disabled(urls.isEmpty)
    }
}

/// Der Name eines neuen Tags (wie „Neues Tag …“ im Finder); es kommt gleich an die gewählten Objekte.
struct DateienNeuesTag: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var name = ""

    func body(content: Content) -> some View {
        let dateien = model.dateien
        content.alert("Neues Tag", isPresented: Binding(get: { dateien.neuesTagFuer != nil }, set: { if !$0 { dateien.neuesTagFuer = nil } })) {
            TextField("Name", text: $name)
            Button("Hinzufügen") {
                let text = name.trimmingCharacters(in: .whitespaces)
                if let urls = dateien.neuesTagFuer, !text.isEmpty { dateien.tagUmschalten(text, fuer: urls, undo: Hauptfenster.undo) }
                dateien.neuesTagFuer = nil
                name = ""
            }
            .keyboardShortcut(.defaultAction)
            Button("Abbrechen", role: .cancel) {
                dateien.neuesTagFuer = nil
                name = ""
            }
        } message: {
            Text("Das Tag kommt an die gewählten Objekte; der Finder zeigt es auch.")
        }
    }
}

/// Die Tags eines Objekts als Punkte mit Namen (Info).
struct DateienTagZeile: View {
    let tags: [String]

    var body: some View {
        HStack(spacing: Space.sm) {
            ForEach(tags, id: \.self) { name in
                HStack(spacing: Space.xs) {
                    Image(nsImage: Tagpunkt.bild(DateienModell.tag(name).farbe))
                    Text(name)
                }
            }
        }
    }
}
