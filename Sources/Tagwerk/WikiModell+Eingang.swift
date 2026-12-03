import AppKit
import TagwerkKit

/// S-085: der Eingang des Wikis. Neue Quellen stehen oben in der Liste; „Quellseite anlegen …“ öffnet „Neue Wiki-Seite“
/// mit Art Quelle, dem Titel aus der Datei und ihrem Pfad im Text. Ohne KI ist das der ganze Weg.
extension WikiModell {
    /// Feintuning 2: im Graphen angebundene Ordner; ihre Dateien zählen wie der Eingang.
    var angebunden: [String] { graph.einstellung.angebunden }

    /// Einen Ordner anbinden oder lösen; der Eingang folgt sofort.
    func anbindungAendern(_ ordner: String, an: Bool) {
        guard !an || Wikieingang.anbindbar(ordner) else { return }
        var e = graph.einstellung
        e.angebunden.removeAll { $0 == ordner }
        if an { e.angebunden.append(ordner) }
        graph.einstellung = e
        eingangNeu()
    }

    /// Der Titel einer Quelle im Eingang: ihre erste Überschrift, sonst der Dateiname.
    func quellenTitel(_ pfad: String) -> String {
        neueQuellenTitel[pfad] ?? Wikieingang.titel(pfad: pfad, text: wiki?.texte[pfad])
    }

    /// Das Wiki hat einen Eingang (`raw/`), auch wenn gerade nichts Neues darin liegt.
    var hatEingang: Bool {
        !neueQuellen.isEmpty || wiki?.dateien.contains(where: { Wikieingang.istQuelle($0, angebunden: angebunden) }) == true
    }

    /// Die gewählte Datei liegt im Eingang und ist noch von keiner Seite genannt.
    var gewaehlteIstNeueQuelle: Bool {
        gewaehlt.map { neueQuellen.contains($0) } ?? false
    }

    /// Öffnet „Neue Wiki-Seite“ für eine Quelle aus dem Eingang (ohne Angabe: die gewählte).
    func quellseiteAnlegen(_ pfad: String? = nil) {
        guard let pfad = pfad ?? (imEingang ? gewaehlt : nil), Wikieingang.istQuelle(pfad, angebunden: angebunden), !bearbeitet else { return }
        neueSeiteOeffnen(titel: quellenTitel(pfad))
        guard neueSeite != nil else { return }
        neueSeite?.art = .source
        neueSeite?.quelle = pfad
        // Ein Thema für Quellen, wenn das Wiki eines hat; sonst das vorgeschlagene.
        if let quellen = wiki?.themen.first(where: { ["quellen", "sources", "source"].contains($0.ordner.lowercased()) }) {
            neueSeite?.thema = quellen
        }
    }

    /// Eine Quelle lässt sich im passenden Programm öffnen: ein Dokument, kein Programm und kein Skript.
    func quelleDarfOeffnen(_ pfad: String) -> Bool {
        Wikieingang.istQuelle(pfad, angebunden: angebunden) && Wikidatei.darfOeffnen(pfad, dateien: wiki?.dateien ?? [])
    }

    /// Eine Datei des Eingangs, die Mothership nicht als Text zeigt, im passenden Programm öffnen: nur Dokumente, nie
    /// Programme oder Skripte (S-068), keine Verknüpfung, nie der private Ordner. Unabhängig von den Ausnahmen der Dateisuche.
    func quelleOeffnen(_ pfad: String) {
        guard quelleDarfOeffnen(pfad), let url = quelleAdresse(pfad) else { return }
        if Store.isOverridden { Self.quellenGeoeffnetImPruefLauf.append(pfad) } else { NSWorkspace.shared.open(url) }
    }

    /// Eine Datei des Eingangs im Finder zeigen.
    func quelleImFinderZeigen(_ pfad: String) {
        guard Wikieingang.istQuelle(pfad, angebunden: angebunden), let url = quelleAdresse(pfad), !Store.isOverridden else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Die Adresse einer Datei des Eingangs, nur wenn sie wirklich im Wiki-Ordner liegt (keine Verknüpfung hinaus).
    private func quelleAdresse(_ pfad: String) -> URL? {
        guard let ordner, wiki?.dateien.contains(pfad) == true, Dateiregeln.sicher(pfad, ordner: ordner) else { return nil }
        return ordner.appendingPathComponent(pfad)
    }
}
