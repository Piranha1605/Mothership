import SwiftUI
import TagwerkKit

/// Das kleine Fenster für einen Termin: Titel, ganztägig, Beginn, Ende, Ort, Notiz, Kalender.
/// Neu: Return legt an, Escape bricht ab. Bearbeiten: Änderungen gelten beim Schließen; „Termin löschen“.
struct TerminFormular: View {
    @Environment(AppModel.self) private var model
    @FocusState private var titelFokus: Bool

    var body: some View {
        if let entwurf = model.entwurf {
            let termin = Binding(get: { model.entwurf ?? entwurf }, set: { model.entwurf = $0 })
            let neu = model.bearbeitungsOriginal == nil
            let gesperrt = Verschieben.sperrgrund(entwurf)
            Form {
                Section(neu ? String(localized: "Neuer Termin") : String(localized: "Termin")) {
                    TextField("Titel", text: termin.titel)
                        .focused($titelFokus)
                        .accessibilityLabel(neu ? String(localized: "Titel des neuen Termins") : String(localized: "Titel des Termins"))
                        .onChange(of: termin.wrappedValue.titel) { model.entwurfFehler = nil }
                    if let gesperrt {
                        Text(gesperrt.formularText).font(.callout).foregroundStyle(.secondary)
                    }
                    if model.entwurfFehler == .titelFehlt {
                        Text(EntwurfFehler.titelFehlt.text).font(.callout).foregroundStyle(.red)
                    }
                    Picker("Art", selection: art(termin)) {
                        ForEach(Terminart.allCases) { art in
                            Label(art.name, systemImage: art.symbol ?? "calendar").tag(art)
                        }
                    }
                    .disabled(entwurf.eigeneAdresse)
                    if entwurf.eigeneAdresse {
                        Text("Am Termin steht schon eine Internetadresse; dort kann Mothership die Art nicht vermerken.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Toggle("Ganztägig", isOn: ganztaegig(termin))
                    DatePicker("Beginn", selection: beginn(termin),
                               displayedComponents: entwurf.ganztaegig ? [.date] : [.date, .hourAndMinute])
                    DatePicker("Ende", selection: ende(termin), in: entwurf.beginn...,
                               displayedComponents: entwurf.ganztaegig ? [.date] : [.date, .hourAndMinute])
                    if model.entwurfFehler == .endeVorBeginn {
                        Text(EntwurfFehler.endeVorBeginn.text).font(.callout).foregroundStyle(.red)
                    }
                    Picker("Wiederholen", selection: termin.rhythmus) {
                        ForEach(Rhythmus.waehlbar) { Text($0.name).tag($0) }
                        if entwurf.rhythmus == .eigener { Text(Rhythmus.eigener.name).tag(Rhythmus.eigener) }
                    }
                    if !neu, entwurf.wiederkehrend, let original = model.bearbeitungsOriginal,
                       entwurf.rhythmus != original.rhythmus || entwurf.art != original.art {
                        Text("Deine Änderungen gelten ab diesem Termin für alle folgenden.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    TextField("Ort", text: termin.ort)
                        .accessibilityLabel("Ort")
                    TextField("Notiz", text: termin.notiz, axis: .vertical)
                        .lineLimit(1...4)
                        .accessibilityLabel("Notiz")
                    if gesperrt != nil || (!neu && entwurf.wiederkehrend) {
                        // Ein Vorkommen einer Serie kann nicht allein in einen anderen Kalender wechseln.
                        LabeledContent("Kalender", value: entwurf.kalender)
                    } else if !model.kalenderListe.isEmpty {
                        Picker("Kalender", selection: termin.kalenderID) {
                            ForEach(model.kalenderListe) { Text($0.titel).tag($0.id) }
                        }
                    }
                }
            }
            .disabled(gesperrt != nil)
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .frame(width: 320)
            .fitsContent()
            .safeAreaInset(edge: .bottom) {
                // Rückgängig gehört zum Hauptfenster, nicht zum kleinen Fenster, das gleich verschwindet.
                HStack {
                    if neu {
                        Spacer()
                        Button("Abbrechen", role: .cancel) { model.entwurf = nil }
                            .keyboardShortcut(.cancelAction)
                        Button("Anlegen") { model.anlegen(undo: Hauptfenster.undo) }
                            .keyboardShortcut(.defaultAction)
                            .buttonStyle(.borderedProminent)
                    } else {
                        if gesperrt == nil {
                            Button("Termin löschen", role: .destructive) { model.loeschen(entwurf.id, undo: Hauptfenster.undo) }
                        }
                        Spacer()
                        Button("Fertig") { model.bearbeitungBeenden(undo: Hauptfenster.undo) }
                            .keyboardShortcut(.defaultAction)
                            .buttonStyle(.borderedProminent)
                    }
                }
                .padding([.horizontal, .bottom], Space.lg)
            }
            .onAppear { titelFokus = neu }
        }
    }

    /// Beginn ändern verschiebt das Ende mit, die Dauer bleibt.
    private func beginn(_ termin: Binding<Termin>) -> Binding<Date> {
        Binding(get: { termin.wrappedValue.beginn }, set: { neu in
            let dauer = termin.wrappedValue.ende.timeIntervalSince(termin.wrappedValue.beginn)
            termin.wrappedValue.beginn = neu
            termin.wrappedValue.ende = neu.addingTimeInterval(dauer)
            model.entwurfFehler = nil
        })
    }

    /// Ganztägig zeigt das Ende als letzten Tag; gespeichert wird bis Mitternacht danach.
    private func ende(_ termin: Binding<Termin>) -> Binding<Date> {
        Binding(get: {
            let t = termin.wrappedValue
            return t.ganztaegig ? (model.kalender.date(byAdding: .day, value: -1, to: t.ende) ?? t.ende) : t.ende
        }, set: { neu in
            termin.wrappedValue.ende = termin.wrappedValue.ganztaegig
                ? (model.kalender.date(byAdding: .day, value: 1, to: model.kalender.startOfDay(for: neu)) ?? neu)
                : neu
            model.entwurfFehler = nil
        })
    }

    /// Geburtstag und Betriebsjubiläum werden jährlich und ganztägig (S-036).
    private func art(_ termin: Binding<Termin>) -> Binding<Terminart> {
        Binding(get: { termin.wrappedValue.art }, set: { neu in
            termin.wrappedValue = Wiederkehr.mitArt(termin.wrappedValue, neu, kalender: model.kalender)
            model.entwurfFehler = nil
        })
    }

    /// Ganztägig: von 0:00 bis 0:00 des nächsten Tages; zurück: 9:00 bis 10:00.
    private func ganztaegig(_ termin: Binding<Termin>) -> Binding<Bool> {
        Binding(get: { termin.wrappedValue.ganztaegig }, set: { an in
            let tag = model.kalender.startOfDay(for: termin.wrappedValue.beginn)
            let vorschlag = NeuerTermin.vorschlag(tag: tag, minuten: an ? 0 : nil, kalender: model.kalender)
            termin.wrappedValue.ganztaegig = an
            termin.wrappedValue.beginn = an ? tag : vorschlag.beginn
            termin.wrappedValue.ende = an ? (model.kalender.date(byAdding: .day, value: 1, to: tag) ?? tag) : vorschlag.ende
            model.entwurfFehler = nil
        })
    }
}

extension Sperrgrund {
    /// Der Satz im Bearbeiten-Fenster eines gesperrten Termins.
    var formularText: String {
        switch self {
        case .eingeladen: String(localized: "Zu diesem Termin bist du eingeladen.")
        case .kalenderGesperrt: String(localized: "Dieser Kalender lässt sich nicht ändern.")
        }
    }
}

extension Terminart {
    /// Der Name im Termin-Fenster.
    var name: String {
        switch self {
        case .termin: String(localized: "Termin")
        case .geburtstag: String(localized: "Geburtstag")
        case .jubilaeum: String(localized: "Betriebsjubiläum")
        }
    }
}

extension Rhythmus {
    /// Der Name im Menü „Wiederholen“.
    var name: String {
        switch self {
        case .nie: String(localized: "Nie")
        case .taeglich: String(localized: "Täglich")
        case .woechentlich: String(localized: "Wöchentlich")
        case .monatlich: String(localized: "Monatlich")
        case .jaehrlich: String(localized: "Jährlich")
        case .eigener: String(localized: "Eigene Regel")
        }
    }
}

extension Termin {
    /// „Geburtstag: “ vor dem Titel, für VoiceOver; leer bei gewöhnlichen Terminen.
    var artVorlesen: String { art == .termin ? "" : String(localized: "\(art.name): ") }
}

/// Vor dem Titel eines Termins: das Icon der Art (Geburtstag, Jubiläum) oder der Punkt in der Kalenderfarbe.
struct TerminPunkt: View {
    let termin: Termin

    var body: some View {
        if let symbol = termin.art.symbol {
            Image(systemName: symbol)
                .imageScale(.small)
                .foregroundStyle(termin.farbeSwiftUI)
                .frame(width: 12)
                .accessibilityHidden(true)
        } else {
            Circle().fill(termin.farbeSwiftUI).frame(width: 8, height: 8)
        }
    }
}
