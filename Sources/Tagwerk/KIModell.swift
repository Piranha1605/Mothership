import AppKit
import FoundationModels
import SwiftUI
import TagwerkKit

/// Die KI von Mothership (Version 3): Einstellungen und Zustand. Alles geht auch ohne KI.
@Observable
final class KIModell {
    var einstellungen: KIEinstellungen = Preferences.json(.ki) ?? KIEinstellungen() {
        didSet {
            Preferences.saveJSON(einstellungen, for: .ki)
            // Eine kleinere Speichergrenze gilt sofort: zu große Modelle verlieren ihre Aufgaben, mit Satz.
            if einstellungen.speichergrenzeGB != oldValue.speichergrenzeGB {
                var v = verwaltung
                let weg = v.grenzeAnwenden(einstellungen.speichergrenzeGB)
                if !weg.isEmpty {
                    verwaltung = v
                    let satz = String(localized: "Zu groß für die neue Grenze; jetzt ohne Modell: \(weg.map(\.name).joined(separator: ", ")).")
                    modellHinweis = satz
                    grenzHinweis = satz
                    AccessibilityNotification.Announcement(satz).post()
                } else {
                    grenzHinweis = nil
                }
            }
        }
    }
    private(set) var appleStand: AppleKIStand = .anderer

    /// Die Modelle und ihre Aufgaben (S-028).
    var verwaltung: Modellverwaltung = Preferences.json(.modelle) ?? Modellverwaltung() {
        didSet {
            Preferences.saveJSON(verwaltung, for: .modelle)
            geaendert()
        }
    }
    /// Wie es um das eigene KI-Programm steht.
    var programmStand: ProgrammStand = .ohne
    /// Warum eine Zuordnung nicht ging, unter den Aufgaben.
    var modellHinweis: String?
    /// Was die letzte Änderung der Speichergrenze bewirkt hat, unter der Grenze.
    var grenzHinweis: String?
    /// Meldet dem AppModel, dass sich das Modell für den Chat geändert haben kann.
    @ObservationIgnored var geaendert: () -> Void = {}
    /// Im Prüfmodus eine Attrappe; der Selbsttest von S-050 legt kurz die echte Leitung zum Schein-KI-Programm an.
    @ObservationIgnored var leitung: ProgrammLeitung = Store.isOverridden ? TestLeitung() : NetzLeitung()

    var zustand: KIZustand { KIPruefung.zustand(einstellungen, apple: appleStand, chat: verwaltung.modell(fuer: .chat)) }

    init() {
        standLesen()
        // Zurück aus den Systemeinstellungen (Apple Intelligence eingeschaltet?): neu lesen.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.standLesen() }
        }
    }

    /// Nur für Bilder und Selbsttest: einen Stand vorgeben.
    func standVorgeben(_ stand: AppleKIStand) {
        guard Store.isOverridden else { return }
        appleStand = stand
    }

    /// Fragt Apples KI, ob sie bereit ist. Im Prüfmodus fest „bereit“, mit APP_KI=… ein anderer Stand für Bilder.
    func standLesen() {
        if Store.isOverridden {
            appleStand = switch ProcessInfo.processInfo.environment["APP_KI"] {
            case "ungeeignet": .geraetUngeeignet
            case "aus": .appleIntelligenceAus
            case "laedt": .modellNichtBereit
            default: .verfuegbar
            }
            return
        }
        appleStand = switch SystemLanguageModel.default.availability {
        case .available: .verfuegbar
        case .unavailable(.deviceNotEligible): .geraetUngeeignet
        case .unavailable(.appleIntelligenceNotEnabled): .appleIntelligenceAus
        case .unavailable(.modelNotReady): .modellNichtBereit
        // Gründe, die Apple später dazunimmt, landen hier: „gerade nicht verfügbar“, ohne falsches Versprechen.
        case .unavailable: .anderer
        }
    }

    /// Solange die Apple-KI vorbereitet wird, schaut Mothership alle zehn Sekunden nach (nur während die Einstellungen
    /// oder der Chat zu sehen sind).
    func warten() async {
        while !Task.isCancelled, appleStand == .modellNichtBereit {
            try? await Task.sleep(for: .seconds(10))
            standLesen()
        }
    }
}

extension Antwortsprache {
    var name: String {
        switch self {
        case .automatisch: String(localized: "Wie der Mac")
        case .deutsch: String(localized: "Deutsch")
        case .englisch: String(localized: "Englisch")
        }
    }
}

/// Einstellungen > KI (S-023).
struct KISettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var ki = model.ki
        let zustand = ki.zustand
        Section {
            VStack(alignment: .leading, spacing: Space.xs) {
                Label {
                    Text(Self.satz(zustand, chat: ki.verwaltung.modell(fuer: .chat))).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: zustand == .bereit ? "checkmark.circle.fill" : "info.circle")
                        .foregroundStyle(zustand == .bereit ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                }
                if zustand == .nichtVerfuegbar(.appleIntelligenceAus) {
                    Button("Systemeinstellungen öffnen") { Self.appleIntelligenceEinstellungen() }
                }
            }
            Toggle("KI verwenden", isOn: $ki.einstellungen.an)
        }
        Group {
            ModelleSettings()
            ClaudeAboSettings()
            KIDateienSettings()
        }
        .disabled(!ki.einstellungen.an)
        Section {
            Picker("Speichergrenze", selection: $ki.einstellungen.speichergrenzeGB) {
                ForEach(KIEinstellungen.speichergrenzen, id: \.self) { gb in Text("\(gb) GB").tag(gb) }
            }
            Picker("Sprache der Antworten", selection: $ki.einstellungen.sprache) {
                ForEach(Antwortsprache.allCases, id: \.self) { sprache in Text(sprache.name).tag(sprache) }
            }
        } footer: {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Höchstens so viel Arbeitsspeicher darf ein Modell aus deinem KI-Programm brauchen; dieser Mac hat \(Self.arbeitsspeicherGB) GB. Die Apple-KI teilt sich den Speicher selbst ein.")
                    .foregroundStyle(.secondary)
                if let hinweis = ki.grenzHinweis { Text(hinweis).foregroundStyle(.red) }
            }
        }
        .disabled(!ki.einstellungen.an)
        .onAppear { ki.standLesen() }
        .task(id: ki.appleStand == .modellNichtBereit) { await ki.warten() }
    }

    /// Der Arbeitsspeicher dieses Mac in GB (im Prüfmodus fest, damit Bilder gleich bleiben).
    static var arbeitsspeicherGB: Int { Store.isOverridden ? 16 : Int(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) }

    /// Der Satz oben: bei einem Modell aus dem eigenen Programm dessen Name statt der Apple-KI.
    static func satz(_ zustand: KIZustand, chat: Modelleintrag?) -> String {
        if zustand == .bereit, let chat, chat.herkunft == .claude {
            return String(localized: "Der Chat nutzt Claude über dein Abo. Fragen gehen über Claude Code ins Internet; jede steht in der Internet-Leuchte.")
        }
        if zustand == .bereit, let chat, chat.herkunft == .programm {
            return String(localized: "Der Chat nutzt „\(chat.name)“ aus deinem KI-Programm auf diesem Mac. Nichts geht ins Internet.")
        }
        return KIPruefung.satz(zustand)
    }

    /// Apple Intelligence in den Systemeinstellungen; geht das nicht, die Systemeinstellungen selbst.
    static func appleIntelligenceEinstellungen() {
        let ziele = ["x-apple.systempreferences:com.apple.Siri-Settings.extension", "x-apple.systempreferences:"]
        for ziel in ziele {
            if let url = URL(string: ziel), NSWorkspace.shared.open(url) { return }
        }
    }
}
