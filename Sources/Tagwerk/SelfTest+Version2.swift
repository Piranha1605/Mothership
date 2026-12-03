import AppKit
import PDFKit
import TagwerkKit

/// Selbsttest für Version 2: Notizen (S-017 bis S-022).
extension SelfTest {
    static func version2(model: AppModel) async {
        // S-017: Notiz anlegen, schreiben, formatieren, von selbst sichern, löschen und zurückholen.
        let notizen = model.notizen
        model.sidebar = .notizen
        check("S-017 die Notizen-Liste zeigt die Beispielnotizen, zuletzt geänderte zuerst",
              notizen.liste.map(\.titel) == ["Besprechung Kunde Meier", "Ideen für 2027", "Einkauf"],
              notizen.liste.map(\.titel).joined(separator: ", "))
        guard let id = notizen.neu() else { return check("S-017 „Neue Notiz“ legt eine Notiz an", false) }
        await warten(bis: { notizen.steuerung.textfeld != nil && notizen.steuerung.notiz == id })
        guard let feld = notizen.steuerung.textfeld else { return check("S-017 die neue Notiz steht im Editor", false) }
        check("S-017 „Neue Notiz“ öffnet eine leere Notiz im Editor", feld.string.isEmpty && notizen.gewaehlt == id)
        /// Die Schrift am Anfang eines Worts im Editor; nil, wenn das Wort fehlt.
        func schrift(_ wort: String) -> NSFont? {
            let r = (feld.string as NSString).range(of: wort)
            guard r.location != NSNotFound, let speicher = feld.textStorage else { return nil }
            return speicher.attribute(.font, at: r.location, effectiveRange: nil) as? NSFont
        }
        // Jeder Schritt ist ein eigener Rückgängig-Schritt, wie getrennte Tastendrücke. Im Hintergrund schließt die
        // Ereignisschleife die Gruppen nicht verlässlich; darum fasst der Test sie selbst.
        guard let rueckEditor = feld.undoManager else { return check("S-017 der Editor hat Rückgängig", false) }
        await warten(bis: { rueckEditor.groupingLevel == 0 })
        rueckEditor.groupsByEvent = false
        func schritt(_ aktion: () -> Void) {
            rueckEditor.beginUndoGrouping()
            aktion()
            rueckEditor.endUndoGrouping()
        }
        func runde() async { try? await Task.sleep(for: .milliseconds(100)) }
        // Tippen wie eine Person: die erste Zeile ist Titel, nach Return geht es als Text weiter.
        schritt {
            feld.insertText("Wochenplan", replacementRange: feld.selectedRange())
            feld.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            feld.insertText("Montag Bericht", replacementRange: feld.selectedRange())
        }
        check("S-017 eine neue Notiz beginnt mit dem Stil Titel, nach Return geht es als Text weiter",
              schrift("Wochenplan")?.pointSize == 26 && schrift("Montag")?.pointSize == 14)
        feld.setSelectedRange((feld.string as NSString).range(of: "Montag"))
        schritt { notizen.steuerung.liste(.haekchen) }
        feld.setSelectedRange((feld.string as NSString).range(of: "Bericht"))
        schritt { notizen.steuerung.merkmal(.fett) }
        await runde()
        check("S-017 Fett, Titel und Häkchen-Liste wirken im Editor",
              schrift("Wochenplan")?.pointSize == 26 && schrift("Bericht")?.fontDescriptor.symbolicTraits.contains(.bold) == true)
        rueckEditor.undo()
        check("S-017 ⌘Z nimmt nur das Fett zurück",
              schrift("Bericht")?.fontDescriptor.symbolicTraits.contains(.bold) == false && schrift("Wochenplan")?.pointSize == 26)
        rueckEditor.redo()
        feld.setSelectedRange((feld.string as NSString).range(of: "Montag"))
        schritt { notizen.steuerung.haekchenUmschalten() }
        rueckEditor.groupsByEvent = true
        try? await Task.sleep(for: .milliseconds(1500))
        let gesichert = notizen.text(id)
        var haekchen: [Bool] = []
        gesichert.enumerateAttribute(.attachment, in: NSRange(location: 0, length: gesichert.length)) { wert, _, _ in
            if let a = wert as? NSTextAttachment, let an = Textformat.istHaekchen(a) { haekchen.append(an) }
        }
        let titelSchrift = gesichert.length > 0 ? gesichert.attribute(.font, at: 0, effectiveRange: nil) as? NSFont : nil
        let bericht = (gesichert.string as NSString).range(of: "Bericht")
        let fett = bericht.location == NSNotFound ? nil : gesichert.attribute(.font, at: bericht.location, effectiveRange: nil) as? NSFont
        check("S-017 eine Sekunde nach der letzten Änderung ist die Notiz mit allen Formatierungen gesichert",
              titelSchrift?.pointSize == 26 && haekchen == [true] && fett?.fontDescriptor.symbolicTraits.contains(.bold) == true,
              "Titel \(titelSchrift?.pointSize ?? 0), Häkchen \(haekchen)")
        check("S-017 die erste Zeile ist der Titel in der Liste", notizen.liste.first?.titel == "Wochenplan")
        feld.setSelectedRange(NSRange(location: (feld.string as NSString).length, length: 0))
        rueckEditor.groupsByEvent = false
        schritt { notizen.steuerung.tabelleEinfuegen() }
        rueckEditor.groupsByEvent = true
        var zellen = 0
        feld.textStorage?.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: feld.textStorage?.length ?? 0)) { wert, _, _ in
            if (wert as? NSParagraphStyle)?.textBlocks.first is NSTextTableBlock { zellen += 1 }
        }
        check("S-017 „Tabelle einfügen“ fügt eine Tabelle mit sechs Zellen ein", zellen == 6, "\(zellen) Zellen")
        let rueck = UndoManager()
        rueck.groupsByEvent = false
        rueck.beginUndoGrouping(); notizen.loeschen(id, undo: rueck); rueck.endUndoGrouping()
        check("S-017 „Notiz löschen“ nimmt sie aus der Liste", !notizen.liste.contains { $0.id == id } && notizen.gewaehlt == nil)
        rueck.undo()
        check("S-017 ⌘Z holt die gelöschte Notiz mit Text zurück",
              notizen.liste.first { $0.id == id }?.titel == "Wochenplan" && notizen.gewaehlt == id)

        // S-018: die Suche findet Wörter im Text von Notizen; ein Treffer öffnet die Notiz.
        let suche = model.suche
        suche.text = "freitag"
        let gefunden = model.suchtreffer
        check("S-018 die Suche findet „Freitag“ im Text der Notiz „Besprechung Kunde Meier“",
              gefunden.notizen.map(\.titel) == ["Besprechung Kunde Meier"], gefunden.notizen.map(\.titel).joined(separator: ", "))
        if let notiz = gefunden.notizen.first {
            model.oeffne(.notiz(notiz.id))
            check("S-018 ein Treffer öffnet die Notiz auf der Seite Notizen",
                  model.sidebar == .notizen && notizen.gewaehlt == notiz.id && !suche.aktiv)
        }
        suche.text = "Wochenplan"
        check("S-018 eine neu geschriebene Notiz ist sofort zu finden", model.suchtreffer.notizen.map(\.titel) == ["Wochenplan"])
        suche.beenden()

        // S-019: Diagramm einfügen, als Mermaid gesichert, per Doppelklick ändern, mit Rückgängig.
        model.sidebar = .notizen
        guard let dId = notizen.neu() else { return check("S-019 eine Notiz für das Diagramm", false) }
        await warten(bis: { notizen.steuerung.textfeld != nil && notizen.steuerung.notiz == dId })
        guard let dFeld = notizen.steuerung.textfeld, let dRueck = dFeld.undoManager else { return check("S-019 Editor bereit", false) }
        await warten(bis: { dRueck.groupingLevel == 0 })
        dRueck.groupsByEvent = false
        notizen.steuerung.diagrammEinfuegen()
        check("S-019 „Diagramm einfügen“ öffnet das Blatt mit einem Kästchen",
              notizen.steuerung.diagrammBearbeitung?.diagramm.kaesten.count == 1)
        var neu = notizen.steuerung.diagrammBearbeitung?.diagramm ?? .neu()
        neu.kaesten[0].text = "Idee"
        neu.kastenHinzufuegen(text: "Plan", unter: "k1")
        var b = notizen.steuerung.diagrammBearbeitung
        b?.diagramm = neu
        dRueck.beginUndoGrouping(); notizen.steuerung.diagrammUebernehmen(b); dRueck.endUndoGrouping()
        func anhaenge(_ text: NSAttributedString) -> [(NSTextAttachment, Diagramm)] {
            var liste: [(NSTextAttachment, Diagramm)] = []
            text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { wert, _, _ in
                if let a = wert as? NSTextAttachment, let d = DiagrammAnhang.diagramm(a) { liste.append((a, d)) }
            }
            return liste
        }
        func diagramme(_ text: NSAttributedString) -> [Diagramm] { anhaenge(text).map(\.1) }
        check("S-019 „Fertig“ setzt das Diagramm als Bild in die Notiz",
              diagramme(dFeld.attributedString()) == [neu] && dFeld.string.contains("\u{FFFC}")
              && !dFeld.string.contains("flowchart"))
        try? await Task.sleep(for: .milliseconds(1500))
        check("S-019 gesichert wird das Diagramm als Mermaid, der Text dahinter ist nicht zu sehen",
              diagramme(notizen.text(dId)) == [neu] && !(notizen.liste.first { $0.id == dId }?.volltext.contains("flowchart") ?? true))
        if let (anhang, alt) = anhaenge(dFeld.attributedString()).first {
            // Text davor ändert die Stelle des Diagramms; es wird trotzdem das richtige ersetzt.
            dRueck.beginUndoGrouping()
            dFeld.insertText("Vorne ", replacementRange: NSRange(location: 0, length: 0))
            dRueck.endUndoGrouping()
            notizen.steuerung.diagrammBearbeiten(anhang)
            var geaendert = alt
            geaendert.kastenHinzufuegen(text: "Umsetzung", unter: "k2")
            var b2 = notizen.steuerung.diagrammBearbeitung
            b2?.diagramm = geaendert
            dRueck.beginUndoGrouping(); notizen.steuerung.diagrammUebernehmen(b2); dRueck.endUndoGrouping()
            check("S-019 Doppelklick und „Fertig“ ersetzen das Diagramm, statt ein zweites einzufügen",
                  diagramme(dFeld.attributedString()) == [geaendert])
            dRueck.undo()
            check("S-019 ⌘Z holt das vorige Diagramm zurück", diagramme(dFeld.attributedString()) == [neu])
            if let (zurueck, _) = anhaenge(dFeld.attributedString()).first { notizen.steuerung.diagrammBearbeiten(zurueck) }
            notizen.steuerung.diagrammUebernehmen(nil)
            check("S-019 „Abbrechen“ lässt das Diagramm, wie es war", diagramme(dFeld.attributedString()) == [neu]
                  && notizen.steuerung.diagrammBearbeitung == nil)
        }
        dRueck.groupsByEvent = true

        // S-020: Export als HTML und PDF, Diagramme als Bild.
        if let ideen = notizen.liste.first(where: { $0.titel == "Ideen für 2027" }) {
            let ziel = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Mothership-Export-\(UUID().uuidString)")
            try? FileManager.default.createDirectory(at: ziel, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: ziel) }
            let htmlDatei = ziel.appendingPathComponent("Ideen.html"), pdfDatei = ziel.appendingPathComponent("Ideen.pdf")
            let htmlGing = notizen.exportieren(.html, id: ideen.id, nach: htmlDatei)
            let html = (try? String(contentsOf: htmlDatei, encoding: .utf8)) ?? ""
            check("S-020 der HTML-Export enthält den Text und das Diagramm als eingebettetes Bild",
                  htmlGing && html.contains("Ideen für 2027") && html.contains("data:image/png;base64,") && !html.contains("flowchart"))
            let pdfGing = notizen.exportieren(.pdf, id: ideen.id, nach: pdfDatei)
            let pdf = PDFDocument(url: pdfDatei)
            check("S-020 der PDF-Export ist eine lesbare PDF-Datei mit dem Text der Notiz",
                  pdfGing && (pdf?.pageCount ?? 0) >= 1 && (pdf?.string?.contains("Ideen für 2027") ?? false),
                  "Seiten \(pdf?.pageCount ?? 0)")
        }

        // S-021: alle Notizen sichern, eine löschen, aus der Sicherung zurückholen.
        let paketOrt = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Mothership-Sicherung-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: paketOrt, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: paketOrt) }
        let paket = paketOrt.appendingPathComponent("Mothership Notizen.\(Notizsicherung.endung)")
        check("S-021 „Notizen sichern“ schreibt ein Paket mit jeder Notiz unter ihrem Titel",
              notizen.sicherungSchreiben(nach: paket)
              && ((try? FileManager.default.contentsOfDirectory(atPath: paket.path)) ?? []).contains("Einkauf.rtfd"))
        // Erst nach dem Sichern lesen: Sichern schreibt vorher noch offene Änderungen.
        let titelVorher = Set(notizen.liste.map(\.titel))
        if let einkauf = notizen.liste.first(where: { $0.titel == "Einkauf" }) {
            notizen.loeschen(einkauf.id, undo: nil)
            notizen.sicherungPruefen(paket)
            check("S-021 vor dem Wiederherstellen fragt Mothership, was dazukommt",
                  notizen.offeneWiederherstellung?.plan == Wiederherstellung(neu: 1, ersetzt: 0, gleich: titelVorher.count - 1))
            notizen.sicherungEinspielen()
            check("S-021 „Wiederherstellen“ holt die gelöschte Notiz zurück, die anderen bleiben",
                  Set(notizen.liste.map(\.titel)) == titelVorher && notizen.offeneWiederherstellung == nil,
                  "vorher \(titelVorher.sorted()), jetzt \(notizen.liste.map(\.titel).sorted())")
            notizen.sicherungPruefen(paket)
            check("S-021 ist schon alles da, fragt Mothership nicht", notizen.offeneWiederherstellung == nil)
        }

        // S-022: Letzte Notizen und „Neue Notiz“ von überall.
        let anzahl = notizen.liste.count
        model.sidebar = .kalender
        model.neueNotiz()
        check("S-022 „Neue Notiz“ legt eine Notiz an und zeigt sie",
              model.sidebar == .notizen && notizen.liste.count == anzahl + 1 && notizen.gewaehlt != nil)
        // Eine ältere Notiz öffnen: sie steht danach oben.
        if let einkauf = notizen.liste.first(where: { $0.titel == "Einkauf" }) {
            model.oeffne(notiz: einkauf)
            check("S-022 „Letzte Notizen“ zeigt die zuletzt geöffnete oben",
                  Notizablage.zuletztGeoeffnet(notizen.liste, anzahl: 5).first?.id == einkauf.id)
        }
    }
}
