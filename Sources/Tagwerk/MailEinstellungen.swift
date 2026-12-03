import SwiftUI
import TagwerkKit

/// S-054: Einstellungen > E-Mail: die Postfächer, eins gewählt mit seinen Angaben; hinzufügen, prüfen, entfernen.
struct EmailSettings: View {
    @Environment(AppModel.self) private var model
    @State private var hinzufuegen = false
    @State private var entfernenFragen = false

    var body: some View {
        @Bindable var mail = model.mail
        Section {
            if mail.konten.isEmpty {
                Text("Noch kein Postfach. Mothership liest Gmail, IONOS und andere Postfächer mit IMAP.")
                    .foregroundStyle(.secondary)
            } else {
                List(selection: $mail.einstellungenGewaehlt) {
                    ForEach(mail.konten) { konto in
                        PostfachZeile(konto: konto, pruefung: mail.pruefungen[konto.id], mitPasswort: mail.mitPasswort.contains(konto.id))
                            .tag(konto.id as UUID?)
                    }
                }
                .frame(height: CGFloat(min(mail.konten.count, 4)) * 44)
                .onDeleteCommand { if mail.einstellungenGewaehlt != nil { entfernenFragen = true } }
            }
        } header: {
            Text("Postfächer")
        } footer: {
            HStack(spacing: Space.sm) {
                Button("Postfach hinzufügen…", systemImage: "plus") { hinzufuegen = true }
                    .labelStyle(.iconOnly)
                    .help("Postfach hinzufügen…")
                Button("Postfach entfernen…", systemImage: "minus") { entfernenFragen = true }
                    .labelStyle(.iconOnly)
                    .disabled(mail.einstellungenGewaehlt == nil)
                    .help("Das gewählte Postfach entfernen (Entf)")
                Spacer()
                if mail.konten.isEmpty {
                    Button("Postfach hinzufügen…") { hinzufuegen = true }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .onAppear { if mail.einstellungenGewaehlt == nil { mail.einstellungenGewaehlt = mail.konten.first?.id } }
        .sheet(isPresented: $hinzufuegen) { PostfachHinzufuegen() }
        .confirmationDialog(String(localized: "Postfach entfernen?"), isPresented: $entfernenFragen) {
            Button("Entfernen", role: .destructive) {
                if let id = mail.einstellungenGewaehlt {
                    mail.entfernen(id)
                    mail.einstellungenGewaehlt = mail.konten.first?.id
                }
            }
        } message: {
            Text("Adresse und Passwort werden aus Mothership und dem Schlüsselbund gelöscht. Deine Mails bleiben, wo sie sind.")
        }
        if let id = mail.einstellungenGewaehlt, let konto = mail.konten.first(where: { $0.id == id }) {
            PostfachAngaben(konto: konto, entfernen: { entfernenFragen = true })
                .id(konto.id)
        }
        if !mail.konten.isEmpty, !model.agenten.liste.agenten.contains(where: { $0.rechte.contains(.mails) }) {
            Section {
                Button("Agenten für E-Mails anlegen") { model.mailAgentAnlegen() }
                    .help("Ein Agent, der jeden Morgen um 8 Uhr deine neuen Mails durchsieht und Aufgaben vorschlägt")
            }
        }
    }
}

/// Eine Zeile der Postfach-Liste: Name, Adresse, Ausgang der letzten Prüfung.
struct PostfachZeile: View {
    let konto: Mailkonto
    let pruefung: MailModell.Pruefung?
    let mitPasswort: Bool

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: "envelope")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 0) {
                Text(konto.bezeichnung)
                Text(konto.adresse)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer()
            if !mitPasswort {
                Image(systemName: "key")
                    .foregroundStyle(.orange)
                    .help("Das Passwort fehlt im Schlüsselbund; gib es unten neu ein.")
            } else if case .fehler = pruefung?.imap {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .help("Die letzte Prüfung ging nicht.")
            } else if case .fehler = pruefung?.smtp {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .help("Die letzte Prüfung ging nicht.")
            } else if case .ok = pruefung?.imap {
                Image(systemName: "checkmark.circle")
                    .foregroundStyle(.green)
                    .help("Verbunden")
            }
        }
    }
}

/// Die Angaben eines Postfachs: Namen, Passwort, Signatur, Ablage, Server; „Verbindung prüfen“.
struct PostfachAngaben: View {
    @Environment(AppModel.self) private var model
    let konto: Mailkonto
    let entfernen: () -> Void
    @State private var passwort = ""
    @State private var fehler: String?
    /// Server, die gerade getippt werden: übernommen erst mit Return, beim Verlassen des Felds oder mit „Übernehmen“,
    /// damit Mothership sich nie mit einem halben Servernamen (und dem Passwort) anmeldet.
    @State private var imapEntwurf: Mailserver?
    @State private var smtpEntwurf: Mailserver?
    private enum Feld: Hashable { case imapHost, imapPort, smtpHost, smtpPort }
    @FocusState private var feld: Feld?

    /// Name, Absendername, Signatur und Ablage gelten gleich (sie ändern nichts an der Verbindung).
    private var k: Binding<Mailkonto> {
        let mail = model.mail
        return Binding(get: { mail.konten.first { $0.id == konto.id } ?? konto }, set: { neu in
            var ohneServer = neu
            let jetzt = mail.konten.first { $0.id == konto.id } ?? konto
            ohneServer.imap = jetzt.imap
            ohneServer.smtp = jetzt.smtp
            fehler = mail.aendern(ohneServer)
        })
    }

    private func server(_ pfad: WritableKeyPath<Mailkonto, Mailserver>, _ entwurf: Binding<Mailserver?>) -> Binding<Mailserver> {
        Binding(get: { entwurf.wrappedValue ?? k.wrappedValue[keyPath: pfad] }, set: { entwurf.wrappedValue = $0 })
    }

    private var serverGeaendert: Bool {
        (imapEntwurf.map { $0 != k.wrappedValue.imap } ?? false) || (smtpEntwurf.map { $0 != k.wrappedValue.smtp } ?? false)
    }

    private func serverUebernehmen() {
        guard serverGeaendert else { imapEntwurf = nil; smtpEntwurf = nil; return }
        var neu = k.wrappedValue
        if let i = imapEntwurf { neu.imap = i }
        if let s = smtpEntwurf { neu.smtp = s }
        fehler = model.mail.aendern(neu)
        if fehler == nil { imapEntwurf = nil; smtpEntwurf = nil }
    }

    var body: some View {
        let mail = model.mail
        let k = self.k
        Section {
            // Oben, damit das Ergebnis ohne Rollen zu sehen ist.
            HStack {
                Button("Verbindung prüfen") { Task { await mail.pruefen(konto.id) } }
                    .buttonStyle(.borderedProminent)
                    .disabled(mail.pruefungen[konto.id]?.imap == .laeuft)
                Spacer()
                Button("Postfach entfernen…", role: .destructive) { entfernen() }
            }
            if let p = mail.pruefungen[konto.id] {
                PruefZeile(stand: p.imap)
                PruefZeile(stand: p.smtp)
            }
            TextField("Name in der Seitenleiste", text: k.bezeichnung)
            TextField("Dein Name", text: k.absendername, prompt: Text("Steht beim Senden vor deiner Adresse"))
            LabeledContent("Adresse", value: konto.adresse)
            LabeledContent("Anbieter", value: konto.anbieter.name)
            HStack {
                SecureField(konto.istGmail ? String(localized: "App-Passwort") : String(localized: "Passwort"), text: $passwort,
                            prompt: Text(mail.mitPasswort.contains(konto.id) ? String(localized: "im Schlüsselbund gesichert") : String(localized: "fehlt")))
                    .onSubmit { passwortSichern() }
                if !passwort.isEmpty {
                    Button("Sichern") { passwortSichern() }
                }
            }
            TextField("Signatur", text: k.signatur, prompt: Text("Kommt unter jede neue Mail"), axis: .vertical)
                .lineLimit(2...6)
            Toggle("Gesendete Mails selbst in „Gesendet“ ablegen", isOn: k.gesendetAblegen)
            // S-062: erst beim Einschalten fragt Mothership den Mac um Erlaubnis für Mitteilungen.
            Toggle("Mitteilung bei neuer Mail", isOn: Binding(get: { k.wrappedValue.mitteilungen }, set: { an in
                guard an else { var neu = k.wrappedValue; neu.mitteilungen = false; k.wrappedValue = neu; return }
                Task {
                    if await model.post.mitteilungen.erlauben() {
                        var neu = k.wrappedValue
                        neu.mitteilungen = true
                        k.wrappedValue = neu
                    } else {
                        fehler = String(localized: "Mitteilungen sind für Mothership aus. Erlaube sie in den Systemeinstellungen unter „Mitteilungen“.")
                    }
                }
            }))
            .help("Solange Mothership offen ist, sieht es alle fünf Minuten im Eingang nach und meldet neue Mails")
            DisclosureGroup("Server") {
                TextField("Empfangen (IMAP)", text: server(\.imap, $imapEntwurf).host)
                    .focused($feld, equals: .imapHost)
                TextField("Port", value: server(\.imap, $imapEntwurf).port, format: .number.grouping(.never))
                    .focused($feld, equals: .imapPort)
                TextField("Senden (SMTP)", text: server(\.smtp, $smtpEntwurf).host)
                    .focused($feld, equals: .smtpHost)
                TextField("Port", value: server(\.smtp, $smtpEntwurf).port, format: .number.grouping(.never))
                    .focused($feld, equals: .smtpPort)
                if serverGeaendert {
                    HStack {
                        Spacer()
                        Button("Zurücksetzen") { imapEntwurf = nil; smtpEntwurf = nil }
                        Button("Server übernehmen") { serverUebernehmen() }
                    }
                }
            }
            .onSubmit { serverUebernehmen() }
            .onChange(of: feld) { alt, neu in if alt != nil, neu != alt { serverUebernehmen() } }
        } header: {
            Text(konto.bezeichnung)
        } footer: {
            VStack(alignment: .leading, spacing: Space.xs) {
                if let fehler { Text(fehler).foregroundStyle(.red) }
                (konto.istGmail ? Text("Gmail legt gesendete Mails selbst in „Gesendet“ ab; lass das Ablegen aus, sonst liegen sie doppelt da.")
                 : Text("IONOS und die meisten anderen legen gesendete Mails nicht selbst ab; Mothership tut es, wenn das Ablegen an ist."))
                Text("Mothership markiert eine Mail als gelesen, wenn du sie öffnest, und markiert sie, wenn du es sagst; sonst ändert es nichts in deinem Postfach und sendet nichts. Das Passwort liegt im Schlüsselbund.")
            }
            .foregroundStyle(.secondary)
            .font(.callout)
        }
    }

    private func passwortSichern() {
        guard !passwort.isEmpty else { return }
        fehler = model.mail.passwortSetzen(konto.id, passwort)
        if fehler == nil { passwort = "" }
    }
}

/// Eine Zeile „Empfangen: …“ oder „Senden: …“ nach „Verbindung prüfen“.
struct PruefZeile: View {
    let stand: MailModell.Stand

    var body: some View {
        switch stand {
        case .nie: EmptyView()
        case .laeuft:
            HStack(spacing: Space.sm) {
                ProgressView().controlSize(.small)
                Text("Prüfe …").foregroundStyle(.secondary)
            }
            .font(.callout)
        case .ok(let satz):
            Label(satz, systemImage: "checkmark.circle").foregroundStyle(.green).font(.callout)
        case .fehler(let satz):
            Label(satz, systemImage: "exclamationmark.triangle").foregroundStyle(.red).font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Das Blatt „Postfach hinzufügen“: Adresse, Anbieter (erkannt, änderbar), Passwort, bei anderen Anbietern die Server.
struct PostfachHinzufuegen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var adresse = ""
    @State private var anbieter = Mailanbieter.gmail
    @State private var anbieterVonHand = false
    @State private var passwort = ""
    @State private var imap = Mailserver("", 993)
    @State private var smtp = Mailserver("", 465)
    @State private var fehler: String?

    private var entwurf: Mailkonto {
        var k = Mailkonto.neu(adresse: adresse, anbieter: anbieter)
        if anbieter == .eigener { k.imap = imap; k.smtp = smtp }
        return k
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section {
                    TextField("E-Mail-Adresse", text: $adresse, prompt: Text("name@gmail.com"))
                        .textContentType(.emailAddress)
                        .onChange(of: adresse) { _, neu in
                            if !anbieterVonHand { anbieter = Mailkonto.erkennen(neu) }
                            vorschlagen()
                            fehler = nil
                        }
                    Picker("Anbieter", selection: Binding(get: { anbieter }, set: { anbieter = $0; anbieterVonHand = true; vorschlagen() })) {
                        ForEach(Mailanbieter.allCases) { Text($0.name).tag($0) }
                    }
                    SecureField(anbieter == .gmail ? String(localized: "App-Passwort") : String(localized: "Passwort"), text: $passwort)
                } footer: {
                    switch anbieter {
                    case .gmail:
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text("Gmail braucht ein App-Passwort: Bestätigung in zwei Schritten einschalten, dann ein App-Passwort für „Mothership“ erzeugen.")
                            Link("App-Passwort bei Google erzeugen", destination: URL(string: "https://myaccount.google.com/apppasswords")!)
                        }
                        .font(.callout).foregroundStyle(.secondary)
                    case .ionos:
                        Text("IONOS: dieselbe Adresse und dasselbe Passwort wie im Webmail. Auch für eine eigene Domain bei IONOS.")
                            .font(.callout).foregroundStyle(.secondary)
                    case .eigener:
                        Text("Die Server stehen meist in der Hilfe deines Anbieters. Mothership verbindet nur verschlüsselt (Ports 993 und 465).")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                if anbieter == .eigener {
                    Section("Server") {
                        TextField("Empfangen (IMAP)", text: $imap.host, prompt: Text("imap.example.com"))
                        TextField("Port", value: $imap.port, format: .number.grouping(.never))
                        TextField("Senden (SMTP)", text: $smtp.host, prompt: Text("smtp.example.com"))
                        TextField("Port", value: $smtp.port, format: .number.grouping(.never))
                    }
                }
                if let fehler {
                    Text(fehler).foregroundStyle(.red).font(.callout)
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Abbrechen") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Hinzufügen") { sichern() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(adresse.isEmpty || passwort.isEmpty)
            }
            .padding(Space.lg)
        }
        .frame(width: 440)
        .fitsContent()
        .noInitialFocus()
    }

    private func vorschlagen() {
        let k = Mailkonto.neu(adresse: adresse, anbieter: .eigener)
        imap = k.imap
        smtp = k.smtp
    }

    private func sichern() {
        let neu = entwurf
        fehler = model.mail.hinzufuegen(neu, passwort: passwort)
        guard fehler == nil else { return }
        model.mail.einstellungenGewaehlt = neu.id
        dismiss()
        Task { await model.mail.pruefen(neu.id) }
    }
}
