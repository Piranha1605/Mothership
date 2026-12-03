import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI
import TagwerkKit

/// S-038: Von überall schnell einen Termin oder eine Aufgabe anlegen.
/// Ein Tastenkürzel (Standard ⌃⌥⌘N) öffnet ein kleines Fenster über allen Programmen; dasselbe Fenster
/// gibt es im Hauptfenster über Ablage > „Schnell anlegen…“.
@MainActor
@Observable
final class SchnellModell {
    @ObservationIgnored weak var app: AppModel?

    /// Das Kürzel gilt überall; Mothership bleibt dafür nach dem Schließen des Fensters im Hintergrund offen.
    var an: Bool {
        didSet { Preferences.save(an, for: .schnellAn); anwenden() }
    }
    var kuerzel: Tastenkuerzel {
        didSet { Preferences.saveJSON(kuerzel, for: .schnellKuerzel); anwenden() }
    }
    /// Warum das Kürzel nicht gilt (vergeben, ungeeignet); nil, wenn alles stimmt.
    var kuerzelFehler: String?
    /// Wartet auf das neue Kürzel (Einstellungen > Allgemein > „Ändern…“).
    private(set) var nimmtAuf = false

    // Das kleine Fenster
    /// Mit jeder Eingabe rechnet Mothership von „jetzt“ aus, damit Vorschau und Anlegen dasselbe meinen.
    var text = "" { didSet { fehler = nil; jetzt = .now } }
    /// Von der Person gewählt; nil heißt: Mothership entscheidet (mit Uhrzeit ein Termin, sonst eine Aufgabe).
    var gewaehlteArt: Eintragsart?
    var fehler: String?
    /// Nach dem Anlegen: was angelegt wurde, kurz bevor das Fenster verschwindet.
    var angelegt: String?
    private(set) var offen = false
    private var jetzt = Date.now

    /// Hält Mothership nach dem Schließen des letzten Fensters offen, damit das Kürzel weiter gilt.
    static var haeltOffen = false

    @ObservationIgnored private let globales = GlobalesKuerzel()
    @ObservationIgnored private var fenster: SchnellPanel?
    @ObservationIgnored private var aufnahme: Any?
    /// Zählt das Öffnen: ein spätes „Schließen“ nach dem Anlegen trifft kein neu geöffnetes Fenster.
    @ObservationIgnored private var oeffnungen = 0
    /// Während Mothership um Zugriff fragt oder anlegt, zählt ein zweites Return nicht.
    private(set) var legtAn = false

    init() {
        an = Preferences.bool(.schnellAn) ?? true
        kuerzel = Preferences.json(.schnellKuerzel) ?? .standard
        globales.ausloesen = { [weak self] in self?.oeffnen() }
        anwenden()
    }

    var kalender: Calendar { app?.kalender ?? Monatsraster.kalender() }
    var gelesen: Schnelleintrag.Gelesen { Schnelleintrag.lesen(text, jetzt: jetzt, kalender: kalender) }
    var vorschlag: EintragVorschlag? { Schnelleintrag.vorschlag(gelesen, art: gewaehlteArt, jetzt: jetzt, kalender: kalender) }
    /// Die Art, die das Fenster gerade zeigt.
    var art: Eintragsart { gewaehlteArt ?? (gelesen.stunde == nil ? .aufgabe : .termin) }

    // MARK: Kürzel

    /// Meldet das Kürzel beim Mac an oder ab. Prüfläufe (APP_STORE) melden nie etwas an,
    /// damit sie dem Mothership der Person das Kürzel nicht wegnehmen.
    private func anwenden() {
        Self.haeltOffen = an
        kuerzelFehler = Tastenkuerzel.pruefen(kuerzel)?.satz
        guard !Store.isOverridden else { return }
        guard an, !nimmtAuf, kuerzelFehler == nil else { _ = globales.setzen(nil); return }
        if !globales.setzen(kuerzel) {
            kuerzelFehler = String(localized: "Dieses Kürzel nutzt schon ein anderes Programm. Wähl ein anderes.")
        }
    }

    /// Wartet auf die nächste Tastenkombination und nimmt sie als neues Kürzel; Escape bricht ab.
    func aufnehmen() {
        guard !nimmtAuf else { return }
        nimmtAuf = true
        anwenden()
        aufnahme = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ereignis in
            guard let self, self.nimmtAuf else { return ereignis }
            let flags = ereignis.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if ereignis.keyCode == UInt16(kVK_Escape), flags.intersection([.command, .option, .control]).isEmpty {
                self.aufnahmeBeenden()
                return nil
            }
            guard let taste = Self.tastenname(ereignis) else { return nil }
            let neu = Tastenkuerzel(taste: taste, tastencode: Int(ereignis.keyCode), steuer: flags.contains(.control),
                                    wahl: flags.contains(.option), befehl: flags.contains(.command),
                                    umschalt: flags.contains(.shift))
            if let problem = Tastenkuerzel.pruefen(neu) {
                // ⌘W, ⌘Q, ⌘, … sollen weiter tun, was sie tun: die Aufnahme endet, die Taste geht durch.
                if flags.contains(.command), problem == .braucht {
                    self.aufnahmeBeenden()
                    return ereignis
                }
                self.kuerzelFehler = problem.satz
                return nil
            }
            if let befehl = Self.menuBefehl(fuer: ereignis) {
                self.kuerzelFehler = String(localized: "Dieses Kürzel nutzt Mothership schon für „\(befehl)“. Wähl ein anderes.")
                return nil
            }
            self.aufnahmeBeenden()
            self.kuerzel = neu
            return nil
        }
    }

    func aufnahmeBeenden() {
        guard nimmtAuf else { return }
        if let aufnahme { NSEvent.removeMonitor(aufnahme) }
        aufnahme = nil
        nimmtAuf = false
        anwenden()
    }

    /// Der Menübefehl von Mothership mit genau diesem Kürzel (außer „Schnell anlegen…“ selbst).
    static func menuBefehl(fuer e: NSEvent) -> String? {
        let flags = e.modifierFlags.intersection([.command, .option, .control, .shift])
        let zeichen = e.charactersIgnoringModifiers?.lowercased() ?? ""
        func suche(_ menu: NSMenu) -> String? {
            for item in menu.items {
                if let sub = item.submenu, let hit = suche(sub) { return hit }
                guard !item.keyEquivalent.isEmpty, item.title != String(localized: "Schnell anlegen…") else { continue }
                if item.keyEquivalent.lowercased() == zeichen, item.keyEquivalentModifierMask.intersection([.command, .option, .control, .shift])
                    == flags.subtracting(item.keyEquivalent != item.keyEquivalent.lowercased() ? [.shift] : []) {
                    return item.title
                }
            }
            return nil
        }
        return NSApp.mainMenu.flatMap(suche)
    }

    /// Was auf der Taste steht, unabhängig von gedrückten Zusatztasten.
    static func tastenname(_ e: NSEvent) -> String? {
        let besondere: [Int: String] = [kVK_Space: String(localized: "Leertaste"), kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
                                        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
                                        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
                                        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"]
        if let name = besondere[Int(e.keyCode)] { return name }
        guard let zeichen = e.charactersIgnoringModifiers?.uppercased(), zeichen.count == 1,
              let erstes = zeichen.first, !erstes.isWhitespace, erstes.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value < 0xF700 })
        else { return nil }
        return zeichen
    }

    /// Das Kürzel für das Menü „Schnell anlegen…“, wenn es eine einfache Taste ist.
    var menuKuerzel: KeyboardShortcut? {
        guard kuerzel.taste.count == 1, let zeichen = kuerzel.taste.lowercased().first else { return nil }
        var mods: SwiftUI.EventModifiers = []
        if kuerzel.befehl { mods.insert(.command) }
        if kuerzel.wahl { mods.insert(.option) }
        if kuerzel.steuer { mods.insert(.control) }
        if kuerzel.umschalt { mods.insert(.shift) }
        return KeyboardShortcut(KeyEquivalent(zeichen), modifiers: mods)
    }

    // MARK: Beim Anmelden öffnen

    /// Im Prüfmodus nur ein Wert im Speicher; das echte Anmeldeobjekt des Mac bleibt unberührt.
    private var anmeldenTest = false
    var anmeldenFehler: String?

    var beimAnmelden: Bool {
        get { Store.isOverridden ? anmeldenTest : SMAppService.mainApp.status == .enabled }
        set {
            anmeldenFehler = nil
            guard !Store.isOverridden else { anmeldenTest = newValue; return }
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                if SMAppService.mainApp.status == .requiresApproval {
                    anmeldenFehler = String(localized: "Erlaube Mothership noch in den Systemeinstellungen unter „Allgemein > Anmeldeobjekte“.")
                }
            } catch {
                anmeldenFehler = String(localized: "Das ging nicht. Du kannst Mothership in den Systemeinstellungen unter „Allgemein > Anmeldeobjekte“ hinzufügen.")
            }
        }
    }

    // MARK: Fenster

    func oeffnen() {
        oeffnungen += 1
        legtAn = false
        jetzt = .now
        text = ""
        gewaehlteArt = nil
        fehler = nil
        angelegt = nil
        offen = true
        let panel = fenster ?? SchnellPanel(inhalt: SchnellAnsicht(schnell: self)) { [weak self] in self?.schliessen() }
        fenster = panel
        panel.zeigen(nimmtFokus: !Store.isOverridden)
    }

    func schliessen() {
        guard offen else { return }
        offen = false
        fenster?.orderOut(nil)
    }

    /// Return im Fenster: legt an, zeigt kurz, was angelegt wurde, und schließt. ⌘Z im Hauptfenster nimmt es zurück.
    /// Hat Mothership noch nie nach Kalender oder Erinnerungen gefragt, fragt es jetzt (wie macOS es zeigt).
    @discardableResult
    func anlegen() async -> Bool {
        guard let app, !legtAn, angelegt == nil else { return false }
        guard let vorschlag else {
            fehler = String(localized: "Schreib, was du anlegen möchtest, zum Beispiel „Morgen 10 Uhr Zahnarzt“.")
            return false
        }
        legtAn = true
        defer { legtAn = false }
        let quelle: Datenquelle = vorschlag.istTermin ? .kalender : .erinnerungen
        if (app.zugriff[quelle] ?? .nieGefragt) == .nieGefragt { await app.zugriffErbitten(quelle) }
        switch app.vorschlagAnlegen(vorschlag, undo: Hauptfenster.undo) {
        case .angelegt:
            let text = vorschlag.text(ort: "", kalender: kalender)
            angelegt = vorschlag.istTermin ? String(localized: "Termin angelegt: \(text.titel)")
                                           : String(localized: "Aufgabe angelegt: \(text.titel)")
            AccessibilityNotification.Announcement(angelegt ?? "").post()
            let nummer = oeffnungen
            Task {
                try? await Task.sleep(for: .milliseconds(900))
                if self.oeffnungen == nummer { self.schliessen() }
            }
            return true
        case .fehlgeschlagen(let grund):
            fehler = grund
            return false
        default:
            return false
        }
    }

    /// „Mehr…“: öffnet das große Fenster im Hauptfenster mit allem, was schon erkannt ist.
    func imHauptfenster(_ fensterOeffnen: () -> Void) {
        guard let app else { return }
        let vorschlag = self.vorschlag
        schliessen()
        fensterOeffnen()
        NSApp.activate()
        switch vorschlag {
        case .termin(let termin):
            app.neuerTermin(tag: termin.beginn)
            app.entwurf?.titel = termin.titel
            app.entwurf?.beginn = termin.beginn
            app.entwurf?.ende = termin.ende
            app.entwurf?.ganztaegig = termin.ganztaegig
        case .aufgabe(let aufgabe):
            app.sidebar = .aufgaben
            app.neueAufgabe(tag: aufgabe.faellig)
            app.aufgabenEntwurf?.titel = aufgabe.titel
            app.aufgabenEntwurf?.faellig = aufgabe.faellig
        case nil:
            if art == .termin { app.neuerTermin() } else { app.sidebar = .aufgaben; app.neueAufgabe() }
        }
    }
}

extension Tastenkuerzel.Problem {
    var satz: String {
        switch self {
        case .braucht: String(localized: "Nimm mindestens zwei der Tasten ⌘, ⌥ und ⌃, zum Beispiel ⌃⌥⌘N.")
        case .vergeben: String(localized: "Dieses Kürzel nutzt der Mac schon selbst. Wähl ein anderes.")
        }
    }
}

/// Der Inhalt des kleinen Fensters: ein Satz, darunter Termin oder Aufgabe und was daraus wird.
struct SchnellAnsicht: View {
    @Bindable var schnell: SchnellModell
    @FocusState private var fokus: Bool
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(spacing: Space.sm) {
                Image(systemName: schnell.art == .termin ? "calendar.badge.plus" : "checklist")
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                TextField("Morgen 10 Uhr Zahnarzt", text: $schnell.text)
                    .textFieldStyle(.plain)
                    .font(.title2)
                    .focused($fokus)
                    .onSubmit { Task { await schnell.anlegen() } }
                    .accessibilityLabel("Was möchtest du anlegen?")
            }
            Divider()
            HStack(spacing: Space.md) {
                Picker("Art", selection: Binding(get: { schnell.art }, set: { schnell.gewaehlteArt = $0 })) {
                    Text("Termin").tag(Eintragsart.termin)
                    Text("Aufgabe").tag(Eintragsart.aufgabe)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .help("Termin oder Aufgabe. Mit Uhrzeit wählt Mothership von selbst „Termin“.")
                zeile
                Spacer(minLength: 0)
                Button("Mehr Angaben…") { schnell.imHauptfenster { openWindow(id: "main") } }
                    .help("Im Hauptfenster mit allen Angaben öffnen")
            }
            .font(.callout)
            // Ein Fehler bekommt eine eigene Zeile, damit der ganze Satz zu lesen ist.
            if let fehler = schnell.fehler {
                Text(fehler).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Space.lg)
        .frame(width: 640)
        // Die unsichtbare Titelleiste soll keinen leeren Streifen oben lassen.
        .ignoresSafeArea()
        .onAppear { fokus = true }
        .onChange(of: schnell.offen) { _, offen in if offen { fokus = true } }
    }

    /// Was Return anlegen würde, was angelegt ist, oder was fehlt.
    @ViewBuilder private var zeile: some View {
        if let angelegt = schnell.angelegt {
            Label(angelegt, systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .lineLimit(1)
        } else if schnell.fehler != nil {
            EmptyView()
        } else if let vorschlag = schnell.vorschlag {
            let text = vorschlag.text(ort: "", kalender: schnell.kalender)
            Text("\(text.titel) · \(text.wann)")
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .accessibilityLabel(Self.vorlesen(text.vorlesen))
        } else {
            Text("Tag und Uhrzeit darfst du einfach dazuschreiben.")
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    /// „Vorschlag: Termin Zahnarzt, …“ wird zu „Return legt an: Termin Zahnarzt, …“.
    static func vorlesen(_ satz: String) -> String {
        let inhalt = satz.replacingOccurrences(of: String(localized: "Vorschlag: "), with: "")
        return String(localized: "Return legt an: \(inhalt)")
    }
}

/// Ein schwebendes Fenster, das Tastatur bekommt, ohne Mothership nach vorne zu holen (wie Spotlight).
final class SchnellPanel: NSPanel {
    private let beimSchliessen: () -> Void

    init(inhalt: some View, beimSchliessen: @escaping () -> Void) {
        self.beimSchliessen = beimSchliessen
        super.init(contentRect: NSRect(x: 0, y: 0, width: 640, height: 112),
                   styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
                   backing: .buffered, defer: false)
        title = String(localized: "Schnell anlegen")
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        for knopf in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(knopf)?.isHidden = true
        }
        let host = NSHostingView(rootView: inhalt)
        host.sizingOptions = [.intrinsicContentSize]
        contentView = host
    }

    override var canBecomeKey: Bool { true }

    /// Escape schließt.
    override func cancelOperation(_ sender: Any?) { beimSchliessen() }

    /// Ein Klick woanders schließt.
    override func resignKey() {
        super.resignKey()
        beimSchliessen()
    }

    /// Mittig auf dem Bildschirm mit dem Zeiger, im oberen Drittel.
    func zeigen(nimmtFokus: Bool) {
        let bildschirm = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let flaeche = bildschirm?.visibleFrame {
            let groesse = frame.size
            setFrameOrigin(NSPoint(x: flaeche.midX - groesse.width / 2, y: flaeche.maxY - flaeche.height / 3 - groesse.height / 2))
        }
        // Prüfläufe zeigen das Fenster nur, ohne der Person die Tastatur wegzunehmen.
        if nimmtFokus { makeKeyAndOrderFront(nil) } else { orderFrontRegardless() }
    }
}

/// Ein Tastenkürzel, das überall gilt (Carbon-Hotkey: braucht keine Bedienungshilfen-Erlaubnis und geht in der Sandbox).
final class GlobalesKuerzel {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    var ausloesen: () -> Void = {}

    /// Meldet das Kürzel an (nil: ab). Falsch, wenn der Mac es nicht annimmt.
    func setzen(_ k: Tastenkuerzel?) -> Bool {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        guard let k else { return true }
        einhaengen()
        var mods: UInt32 = 0
        if k.befehl { mods |= UInt32(cmdKey) }
        if k.wahl { mods |= UInt32(optionKey) }
        if k.steuer { mods |= UInt32(controlKey) }
        if k.umschalt { mods |= UInt32(shiftKey) }
        let kennung = EventHotKeyID(signature: OSType(0x5447_574B), id: 1) // „TGWK“
        // Exklusiv: hält ein anderes Programm dasselbe Kürzel, sagt der Mac nein, statt es still zu teilen.
        return RegisterEventHotKey(UInt32(k.tastencode), mods, kennung, GetEventDispatcherTarget(),
                                   OptionBits(kEventHotKeyExclusive), &ref) == noErr
    }

    private func einhaengen() {
        guard handler == nil else { return }
        var art = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selbst = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetEventDispatcherTarget(), { _, _, daten in
            guard let daten else { return noErr }
            // Carbon ruft auf dem Haupt-Thread auf.
            MainActor.assumeIsolated {
                Unmanaged<GlobalesKuerzel>.fromOpaque(daten).takeUnretainedValue().ausloesen()
            }
            return noErr
        }, 1, &art, selbst, &handler)
    }
}
