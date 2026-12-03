import AppKit
import TagwerkKit

/// Bilder der Seite E-Mail (S-054 bis S-058) mit den Schein-Postfächern (tools/fake-imap.py): `mail-leer` (ohne Postfach),
/// `mail-seitenleiste` (Alle Eingänge, beide Postfächer mit Ordnern), `mail-liste` (Eingang von IONOS), `mail-lesen` (HTML-Mail mit
/// gesperrten Bildern), `mail-lesen-bilder` (nach „Bilder laden“), `mail-info` (Info rechts), `mail-anhaenge` (Mail mit cid-Bild
/// und Anhang), `mail-schmal` (kleinstes Fenster). `settings-mail` entsteht in der Schleife der Einstellungen, mit beiden Postfächern.
/// `APP_SNAPSHOT_PAGES=mail` macht nur diese.
extension Snapshot {
    static func mailBilder(model: AppModel, dir: String, mode: String, only: Set<String>?) async {
        let namen = ["mail-leer", "mail-seitenleiste", "mail-liste", "mail-lesen", "mail-lesen-bilder", "mail-info", "mail-anhaenge", "mail-schmal",
                     "mail-schreiben", "mail-antworten", "mail-entwuerfe", "mail-verschieben"]
        func gewollt(_ name: String) -> Bool { only == nil || only?.contains("mail") == true || only?.contains(name) == true }
        guard namen.contains(where: gewollt) || only?.contains("settings") == true else { return }
        let post = model.post, mail = model.mail
        let spalteVorher = model.rechteSpalte
        model.showsRightColumn = false

        if gewollt("mail-leer") {
            ScheinPost.alleEntfernen(model)
            post.ort = .alleEingaenge
            try? await Task.sleep(for: .seconds(0.8))
            capture(to: "\(dir)/mail-leer-\(mode).png")
        }
        guard ScheinPost.einrichten(model) else {
            print("SNAPSHOT keine Schein-Postfächer (APP_MAIL_PROBE): nur mail-leer")
            post.ort = nil
            model.sidebar = .startseite
            return
        }
        for k in mail.konten {
            await post.ordnerLaden(k)
            if mail.pruefungen[k.id] == nil { await mail.pruefen(k.id) }
        }
        mail.einstellungenGewaehlt = mail.konten.first?.id
        post.ort = .alleEingaenge
        await SelfTest.lange { !post.laedt && !post.zeilen.isEmpty }
        try? await Task.sleep(for: .seconds(0.6))
        if gewollt("mail-seitenleiste") { capture(to: "\(dir)/mail-seitenleiste-\(mode).png") }

        if gewollt("mail-liste"), let ionos = mail.konten.first(where: { $0.anbieter == .ionos }) {
            post.ort = .ordner(konto: ionos.id, pfad: "INBOX")
            await SelfTest.lange { !post.laedt && !post.zeilen.isEmpty }
            try? await Task.sleep(for: .seconds(0.6))
            capture(to: "\(dir)/mail-liste-\(mode).png")
            post.ort = .alleEingaenge
            await SelfTest.lange { !post.laedt && !post.zeilen.isEmpty }
        }

        let newsletter = post.koepfe.first { $0.betreff == "Newsletter November" }
        if let newsletter, ["mail-lesen", "mail-lesen-bilder", "mail-info"].contains(where: gewollt) {
            post.auswahl = newsletter.id
            await SelfTest.lange { post.inhalt?.id == newsletter.id }
            try? await Task.sleep(for: .seconds(1.2))
            if gewollt("mail-lesen") { capture(to: "\(dir)/mail-lesen-\(mode).png") }
            await post.bilderLaden()
            try? await Task.sleep(for: .seconds(1.2))
            if gewollt("mail-lesen-bilder") { capture(to: "\(dir)/mail-lesen-bilder-\(mode).png") }
            if gewollt("mail-info") {
                model.showsRightColumn = true
                model.rechteSpalte = .info
                try? await Task.sleep(for: .seconds(1))
                capture(to: "\(dir)/mail-info-\(mode).png")
                model.showsRightColumn = false
            }
        }
        if let fotos = post.koepfe.first(where: { $0.betreff == "Fotos vom Wochenende" }), gewollt("mail-anhaenge") || gewollt("mail-schmal") {
            post.auswahl = fotos.id
            await SelfTest.lange { post.inhalt?.id == fotos.id }
            try? await Task.sleep(for: .seconds(1.2))
            if gewollt("mail-anhaenge") { capture(to: "\(dir)/mail-anhaenge-\(mode).png") }
            if gewollt("mail-schmal"), let fenster = Hauptfenster.fenster {
                let vorher = fenster.frame
                model.showsRightColumn = true
                model.rechteSpalte = .info
                var rahmen = vorher
                rahmen.size.width = fenster.frameRect(forContentRect: NSRect(origin: .zero, size: fenster.contentMinSize)).width
                fenster.setFrame(rahmen, display: true)
                try? await Task.sleep(for: .seconds(1.2))
                capture(to: "\(dir)/mail-schmal-\(mode).png")
                fenster.setFrame(vorher, display: true)
                model.showsRightColumn = false
            }
        }
        await teilBBilder(model: model, dir: dir, mode: mode, gewollt: gewollt)
        // Für das nächste Bild (hell, dunkel) wie vorher: der Newsletter wieder ungelesen.
        if let n = newsletter, let jetzt = post.koepfe.first(where: { $0.id == n.id }), jetzt.gelesen { await post.setzen(jetzt, gelesen: false) }
        model.showsRightColumn = true
        model.rechteSpalte = spalteVorher
        model.sidebar = .startseite
        try? await Task.sleep(for: .seconds(0.4))
    }

    /// S-059 bis S-061: `mail-schreiben` (neues Schreibfenster), `mail-antworten` (Antwort mit Zitat), `mail-entwuerfe` (Ordner
    /// Entwürfe mit einem Entwurf), `mail-verschieben` (zwei Mails gewählt, rechts was mit beiden geht).
    static func teilBBilder(model: AppModel, dir: String, mode: String, gewollt: (String) -> Bool) async {
        let post = model.post, mail = model.mail
        guard let ionos = mail.konten.first(where: { $0.anbieter == .ionos }) else { return }
        if gewollt("mail-schreiben") {
            post.ort = .ordner(konto: ionos.id, pfad: "INBOX")
            await post.ladenAbwarten()
            if let m = post.neueMail() {
                m.entwurf.an = "Kunde Becker <becker@example.net>"
                m.entwurf.betreff = "Logo-Entwurf, dritte Fassung"
                m.entwurf.text = "Hallo Herr Becker,\n\nanbei die dritte Fassung.\n" + m.entwurf.text
                m.entwurf.anhaenge = [Anhangdatei(name: "Logo-Entwurf-3.pdf", typ: "application/pdf", daten: Data(count: 48_000))]
                try? await Task.sleep(for: .seconds(1.2))
                capture(to: "\(dir)/mail-schreiben-\(mode).png", window: SchreibFenster.offen.first { $0.modell === m }?.window)
                SchreibFenster.offen.first { $0.modell === m }?.ohneFrageSchliessen()
            }
        }
        if gewollt("mail-antworten") {
            post.ort = .ordner(konto: ionos.id, pfad: "INBOX")
            await post.ladenAbwarten()
            if let logo = post.koepfe.first(where: { $0.betreff == "AW: Logo-Entwurf" }) {
                post.auswahl = logo.id
                await SelfTest.lange { post.inhalt?.id == logo.id }
                if let a = await post.antworten(alle: true) {
                    try? await Task.sleep(for: .seconds(1.2))
                    capture(to: "\(dir)/mail-antworten-\(mode).png", window: SchreibFenster.offen.first { $0.modell === a }?.window)
                    SchreibFenster.offen.first { $0.modell === a }?.ohneFrageSchliessen()
                }
            }
        }
        if gewollt("mail-entwuerfe"), let entwuerfe = post.ordner[ionos.id]?.first(where: { $0.rolle == .entwuerfe }) {
            post.ort = .ordner(konto: ionos.id, pfad: entwuerfe.pfad)
            await post.ladenAbwarten()
            if !post.koepfe.contains(where: { $0.betreff == "Angebot Website 2027" }), let m = post.neueMail() {
                m.entwurf.an = "info@kanzlei-weber.de"
                m.entwurf.betreff = "Angebot Website 2027"
                m.entwurf.text = "Guten Tag,\n\nwie besprochen das Angebot für die neue Website …" + m.entwurf.text
                _ = await post.entwurfSichern(m)
                SchreibFenster.offen.first { $0.modell === m }?.ohneFrageSchliessen()
                post.neuLadenStarten()
                await post.ladenAbwarten()
            }
            post.auswahl = post.koepfe.first { $0.betreff == "Angebot Website 2027" }?.id
            await SelfTest.lange { post.inhalt != nil }
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/mail-entwuerfe-\(mode).png")
        }
        if gewollt("mail-verschieben") {
            post.ort = .ordner(konto: ionos.id, pfad: "INBOX")
            await post.ladenAbwarten()
            post.gewaehlt = Set(post.zeilen.prefix(2).map(\.id))
            try? await Task.sleep(for: .seconds(1))
            capture(to: "\(dir)/mail-verschieben-\(mode).png")
            post.gewaehlt = []
        }
    }
}
