import AppKit
import SwiftUI
import TagwerkKit

/// Aus einer Notiz werden Aufgaben (S-026): die KI liest die Notiz, die Person wählt aus. Ohne KI zählen
/// offene Häkchen und Listenpunkte.
@Observable
final class NotizAufgabenModell {
    enum Zustand: Equatable { case liest, fertig }

    struct Zeile: Identifiable {
        let id = UUID()
        var aufgabe: Aufgabe
        var gewaehlt = true
    }

    /// Das Blatt ist offen.
    private(set) var offen = false
    private(set) var notizTitel = ""
    private(set) var zustand = Zustand.liest
    var zeilen: [Zeile] = []
    /// Die Vorschläge kommen von der KI; sonst aus Häkchen und Listenpunkten.
    private(set) var mitKI = true
    /// Warum die KI nicht half (nicht bereit, Fehler); nil, wenn sie half.
    private(set) var ohneKIGrund: String?
    /// Warum das Anlegen nicht ging, unter der Liste; VoiceOver sagt es auch.
    var anlegenFehler: String? {
        didSet { if let anlegenFehler { AccessibilityNotification.Announcement(anlegenFehler).post() } }
    }
    /// Die Notiz war länger, als die KI liest: sie bekam nur den Anfang.
    private(set) var gekuerzt = false
    /// Die Notiz hat keinen Text.
    private(set) var leer = false

    @ObservationIgnored private var laufend: Task<Void, Never>?

    var anzahlGewaehlt: Int { zeilen.filter(\.gewaehlt).count }

    /// Öffnet das Blatt und liest die Notiz: mit `ki` über die KI, sonst ohne.
    func starten(titel: String, text: NSAttributedString, ki: KIAnbieter?, kiGrund: String?, vorhanden: [Aufgabe]) {
        laufend?.cancel()
        notizTitel = titel
        zeilen = []
        anlegenFehler = nil
        offen = true
        let fuerKI = Notizaufgaben.fuerKI(text)
        leer = fuerKI.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        gekuerzt = false
        // Eine leere Notiz geht nicht an die KI: sie könnte sich sonst etwas ausdenken.
        guard let ki, !leer else {
            fertig(Notizaufgaben.ohneKI(text, vorhanden: vorhanden), mitKI: false, grund: leer ? nil : kiGrund)
            return
        }
        gekuerzt = Notizaufgaben.gekuerzt(text)
        zustand = .liest
        mitKI = true
        ohneKIGrund = nil
        AccessibilityNotification.Announcement(String(localized: "KI liest die Notiz")).post()
        let jetzt = Date.now
        laufend = Task { [weak self] in
            do {
                let gelesen = try await ki.aufgabenLesen(fuerKI, jetzt: jetzt)
                guard let self, !Task.isCancelled else { return }
                fertig(Notizaufgaben.vorschlaege(aus: gelesen, vorhanden: vorhanden, jetzt: jetzt), mitKI: true, grund: nil)
            } catch {
                guard let self, !Task.isCancelled else { return }
                fertig(Notizaufgaben.ohneKI(text, vorhanden: vorhanden), mitKI: false, grund: String(localized: "Die KI konnte die Notiz nicht lesen."))
            }
        }
    }

    private func fertig(_ aufgaben: [Aufgabe], mitKI: Bool, grund: String?) {
        zeilen = aufgaben.map { Zeile(aufgabe: $0) }
        self.mitKI = mitKI
        ohneKIGrund = mitKI ? nil : grund
        zustand = .fertig
        AccessibilityNotification.Announcement(aufgaben.isEmpty ? String(localized: "Keine Aufgaben gefunden")
                                               : aufgaben.count == 1 ? String(localized: "\(aufgaben.count) Aufgabe gefunden")
                                               : String(localized: "\(aufgaben.count) Aufgaben gefunden")).post()
    }

    func schliessen() {
        laufend?.cancel()
        laufend = nil
        offen = false
    }
}

extension AppModel {
    /// Warum Mothership gerade nichts in den Kalender oder die Erinnerungen eintragen kann; nil, wenn es geht.
    func eintragsFehler(_ quelle: Datenquelle) -> String? {
        let darf: [Zugriff] = [.erlaubt, .nurSchreiben]
        switch quelle {
        case .kalender:
            if !darf.contains(zugriff[.kalender] ?? .nieGefragt) {
                return String(localized: "Mothership darf nicht in deinen Kalender eintragen. Erlauben kannst du es in den Systemeinstellungen unter „Datenschutz & Sicherheit“.")
            }
            return kalenderListe.isEmpty ? String(localized: "Es gibt keinen Kalender, in den Mothership eintragen darf.") : nil
        case .erinnerungen:
            if !darf.contains(zugriff[.erinnerungen] ?? .nieGefragt) {
                return String(localized: "Mothership darf nicht in deine Erinnerungen eintragen. Erlauben kannst du es in den Systemeinstellungen unter „Datenschutz & Sicherheit“.")
            }
            return erinnerungsListen.isEmpty ? String(localized: "Es gibt keine Liste in den Erinnerungen, in die Mothership eintragen darf.") : nil
        }
    }

    /// Rechtsklick > „Aufgaben daraus machen…“ und Ablage > „Aufgaben aus Notiz machen…“.
    func aufgabenAusNotiz(_ id: UUID? = nil) {
        guard let id = id ?? (sidebar == .notizen ? notizen.gewaehlt : nil),
              let info = notizen.liste.first(where: { $0.id == id }) else {
            hinweis = String(localized: "Wähle zuerst eine Notiz.")
            return
        }
        notizen.jetztSichern()
        let bereit = ki.zustand == .bereit
        notizaufgaben.starten(titel: info.titel, text: notizen.text(id), ki: bereit ? anbieterAufDemMac : nil,
                              kiGrund: bereit ? nil : KIPruefung.satz(ki.zustand), vorhanden: aufgaben)
    }

    /// „Anlegen“ im Blatt: die gewählten Aufgaben in die erste Liste; ein ⌘Z nimmt alle zurück.
    func notizAufgabenAnlegen(undo: UndoManager? = Hauptfenster.undo) {
        let blatt = notizaufgaben
        let gewaehlt = blatt.zeilen.filter(\.gewaehlt).map(\.aufgabe)
        guard !gewaehlt.isEmpty else { return }
        if let fehler = eintragsFehler(.erinnerungen) {
            blatt.anlegenFehler = fehler
            return
        }
        guard let liste = erinnerungsListen.first else { return }
        var angelegt: [UUID] = []
        for zeile in blatt.zeilen where zeile.gewaehlt {
            var aufgabe = zeile.aufgabe
            aufgabe.listeID = liste.id
            aufgabe.liste = liste.titel
            aufgabe.notiz = String(localized: "Aus der Notiz „\(blatt.notizTitel)“")
            if (try? aufgabeEintragen(aufgabe, undo: undo)) != nil { angelegt.append(zeile.id) }
        }
        if !angelegt.isEmpty { undo?.setActionName(angelegt.count == 1 ? String(localized: "Aufgabe anlegen") : String(localized: "Aufgaben anlegen")) }
        let n = angelegt.count
        guard n == gewaehlt.count else {
            // Was nicht ging, bleibt im Blatt zum nochmal Versuchen; das Angelegte ist raus.
            blatt.zeilen.removeAll { angelegt.contains($0.id) }
            blatt.anlegenFehler = n == 0
                ? String(localized: "Die Aufgaben ließen sich nicht sichern. Versuch es noch einmal.")
                : String(localized: "\(n) von \(gewaehlt.count) Aufgaben angelegt. Die übrigen ließen sich nicht sichern; versuch es noch einmal.")
            return
        }
        blatt.schliessen()
        hinweis = n == 1 ? String(localized: "\(n) Aufgabe angelegt.") : String(localized: "\(n) Aufgaben angelegt.")
    }
}

/// Das Blatt „Aufgaben aus …“: erst die Denk-Anzeige, dann die Vorschläge zum Abhaken.
struct NotizAufgabenBlatt: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var blatt = model.notizaufgaben
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("Aufgaben aus „\(blatt.notizTitel)“").font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .gridProbe("notizaufgaben-titel", area: "notizaufgaben")
            switch blatt.zustand {
            case .liest:
                DenkAnzeige()
                Text("Die KI liest die Notiz und sucht, was zu tun ist.").foregroundStyle(.secondary)
                    .gridProbe("notizaufgaben-satz", area: "notizaufgaben")
            case .fertig:
                if let grund = blatt.ohneKIGrund {
                    Label("\(grund) Hier sind die noch nicht abgehakten Punkte und die Listenpunkte der Notiz.", systemImage: "info.circle")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if blatt.gekuerzt {
                    Label("Die Notiz ist lang; die KI hat nur den Anfang gelesen.", systemImage: "info.circle")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if blatt.zeilen.isEmpty {
                    ContentUnavailableView("Keine Aufgaben gefunden", systemImage: "checklist",
                                           description: Text(blatt.leer ? String(localized: "Diese Notiz ist leer.")
                                                             : blatt.mitKI ? String(localized: "In dieser Notiz steht nichts, was nach einer Aufgabe klingt.")
                                                             : String(localized: "Diese Notiz hat keine Punkte zum Abhaken und keine Listenpunkte.")))
                } else {
                    liste(blatt)
                    if let ziel = model.erinnerungsListen.first?.titel {
                        Text("Die Aufgaben kommen in die Liste „\(ziel)“.").font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            if let fehler = blatt.anlegenFehler {
                Text(fehler).font(.callout).foregroundStyle(.red)
            }
            HStack(spacing: Space.sm) {
                Spacer()
                Button("Abbrechen", role: .cancel) { blatt.schliessen() }
                    .keyboardShortcut(.cancelAction)
                let n = blatt.anzahlGewaehlt
                Button(blatt.zustand == .liest ? String(localized: "Aufgaben anlegen") : n == 1 ? String(localized: "1 Aufgabe anlegen") : String(localized: "\(n) Aufgaben anlegen")) {
                    model.notizAufgabenAnlegen()
                }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(blatt.zustand != .fertig || n == 0)
            }
        }
        .padding(Space.xl)
        .gridArea("notizaufgaben", inset: Space.xl)
        .frame(width: 460)
        .noInitialFocus()
    }

    private func liste(_ blatt: NotizAufgabenModell) -> some View {
        @Bindable var blatt = blatt
        return ScrollView {
            VStack(alignment: .leading, spacing: Space.sm) {
                ForEach($blatt.zeilen) { $zeile in
                    let text = EintragVorschlag.aufgabe(zeile.aufgabe).text(ort: "", kalender: model.kalender)
                    Toggle(isOn: $zeile.gewaehlt) {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(zeile.aufgabe.titel)
                            Text(text.wann).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.checkbox)
                    .accessibilityLabel("\(zeile.aufgabe.titel), \(text.wann)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // So hoch wie die Vorschläge, höchstens 320 Punkte; das Blatt wächst mit, wenn sie kommen.
        .fitsContent(max: 320)
    }
}
