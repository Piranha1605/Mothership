import AppKit
import SwiftUI
import TagwerkKit

// S-061: Archivieren, Löschen, In Ordner verschieben; mehrere Mails auf einmal; ⌘Z. Sichtbar sofort, der Server danach
// (in der Reihe des Postfachs); geht es dort nicht, kommen die Mails zurück in die Liste und ein Satz sagt warum.

/// Was ⌘Z braucht: der Plan und wo die Mails jetzt sind (neue UIDs aus COPYUID, sonst ihre Message-IDs).
final class Ordnungseintrag {
    let konto: UUID
    let koepfe: [Mailkopf]
    var plan: Ordnungsplan?
    var zielUIDs: [Int]?
    /// UIDVALIDITY des Zielordners aus COPYUID: ⌘Z wirkt auf `zielUIDs` nur, solange sie gilt.
    var zielGueltigkeit: Int?
    /// Gmail: X-GM-MSGID je Mail, vor dem Verschieben gelesen (ohne UIDPLUS findet ⌘Z die Mails damit wieder).
    var gmailIDs: [String] = []
    var gueltigkeit: Int?
    var aufgabe: Task<Bool, Never>?

    init(konto: UUID, koepfe: [Mailkopf]) { self.konto = konto; self.koepfe = koepfe }
}

extension Ordnungsproblem {
    var satz: String {
        switch self {
        case .keinArchiv: String(localized: "Dieses Postfach hat keinen Ordner „Archiv“.")
        case .keinPapierkorb: String(localized: "Dieses Postfach hat keinen Papierkorb.")
        case .gleicherOrdner: String(localized: "Die E-Mail liegt schon dort.")
        case .schonArchiviert: String(localized: "Die E-Mail ist schon archiviert.")
        case .unsicher: String(localized: "Dieses Postfach kann nicht sicher verschieben (es kennt weder MOVE noch UIDPLUS); Mothership lässt die Mails, wo sie sind.")
        case .unbekannterOrdner: String(localized: "Diesen Ordner gibt es in diesem Postfach nicht.")
        }
    }

    var titel: String {
        switch self {
        case .keinArchiv, .schonArchiviert: String(localized: "Archivieren")
        case .keinPapierkorb: String(localized: "Löschen")
        default: String(localized: "Verschieben")
        }
    }
}

extension Ordnungsart {
    var name: String {
        switch self {
        case .archivieren: String(localized: "Archivieren")
        case .loeschen: String(localized: "Löschen")
        case .verschieben: String(localized: "Verschieben")
        }
    }
}

extension PostModell {
    /// Die Mails, auf die ein Befehl wirkt: alle gewählten (mehrere), sonst die eine.
    var gewaehlteKoepfe: [Mailkopf] {
        let ids = gewaehlt.isEmpty ? Set([auswahl].compactMap { $0 }) : gewaehlt
        return koepfe.filter { ids.contains($0.id) }
    }

    /// Ordner, in die die gewählten Mails verschoben werden können (Menü „In Ordner verschieben“).
    var verschiebeZiele: [Mailordner] { verschiebeZiele(fuer: gewaehlteKoepfe) }

    /// Nur wenn alle aus demselben Ordner desselben Postfachs kommen (sonst gibt es kein gemeinsames Ziel).
    func verschiebeZiele(fuer koepfe: [Mailkopf]) -> [Mailordner] {
        guard let k = koepfe.first, koepfe.allSatisfy({ $0.konto == k.konto && $0.ordner == k.ordner }) else { return [] }
        return (ordner[k.konto] ?? []).filter { $0.pfad != k.ordner && ![.alle, .markiert, .wichtig].contains($0.rolle) }
    }

    /// Archivieren (⌃⌘A), Löschen (⌫), In Ordner verschieben; mehrere auf einmal, mit ⌘Z.
    @discardableResult
    func ordnen(_ art: Ordnungsart, ids: Set<String>? = nil, undo: UndoManager? = Hauptfenster.undo) -> [Ordnungseintrag] {
        guard ort != nil else { app?.hinweis = String(localized: "Wähle zuerst eine E-Mail."); return [] }
        let betroffen = ids.map { i in koepfe.filter { i.contains($0.id) } } ?? gewaehlteKoepfe
        guard !betroffen.isEmpty else { app?.hinweis = String(localized: "Wähle zuerst eine E-Mail."); return [] }
        // Sofort aus der Liste: die Auswahl geht auf die nächste Mail (wie in Apple Mail).
        let weg = Set(betroffen.map(\.id))
        let naechste = zeilen.firstIndex { weg.contains($0.id) }.flatMap { i in zeilen[i...].first { !weg.contains($0.id) } ?? zeilen[..<i].last { !weg.contains($0.id) } }
        entfernenLokal(weg)
        auswahl = naechste?.id
        var eintraege: [Ordnungseintrag] = []
        for (schluessel, gruppe) in Dictionary(grouping: betroffen, by: { "\($0.konto)|\($0.ordner)" }).sorted(by: { $0.key < $1.key }) {
            _ = schluessel
            guard let konto = konto(gruppe[0].konto) else { continue }
            let e = Ordnungseintrag(konto: konto.id, koepfe: gruppe)
            e.aufgabe = einreihen(konto.id) { [weak self] in await self?.ordnenJetzt(art, e, konto: konto) ?? false }
            eintraege.append(e)
        }
        if let undo {
            undo.registerUndo(withTarget: self) { post in post.rueckgaengig(eintraege) }
            undo.setActionName(betroffen.count == 1 ? art.name : String(localized: "\(art.name) (\(betroffen.count) E-Mails)"))
        }
        return eintraege
    }

    private func ordnenJetzt(_ art: Ordnungsart, _ e: Ordnungseintrag, konto: Mailkonto) async -> Bool {
        guard let app else { return false }
        let quelle = e.koepfe[0].ordner
        do {
            if ordner[konto.id] == nil { await ordnerLaden(konto) }
            let liste = ordner[konto.id] ?? []
            try await app.mail.sitzung(konto, was: String(localized: "\(art.name): \(e.koepfe.count) E-Mail(s) in „\(ordnerName(konto.id, quelle))“"),
                                       fragen: true) { v in
                try await v.ordnerOeffnen(quelle, schreibend: true, erwartet: e.koepfe[0].uidGueltigkeit)
                let plan: Ordnungsplan
                switch Ordnen.plan(art, quelle: quelle, uids: e.koepfe.map(\.uid), ordner: liste, faehigkeiten: v.faehigkeiten) {
                case .success(let p): plan = p
                case .failure(let problem): throw MailFehler.ordnen(problem.satz)
                }
                if v.faehigkeiten.contains("X-GM-EXT-1") {
                    let (_, z) = try await v.befehl("UID FETCH \(Mailliste.menge(e.koepfe.map(\.uid))) (UID X-GM-MSGID)")
                    e.gmailIDs = z.compactMap { Fetchdaten($0)?.gmailNachricht }
                }
                var zeilen: [String] = []
                for b in plan.befehle {
                    let (s, z) = try await v.befehl(b)
                    guard case .ok = s else { throw MailFehler.server(b.split(separator: " ").prefix(2).joined(separator: " ")) }
                    zeilen += z.map(\.zeile) + [v.letzterStatus]
                }
                e.plan = plan
                let neu = IMAP.kopieUIDs(zeilen)
                e.zielUIDs = neu.isEmpty ? nil : e.koepfe.compactMap { neu[$0.uid] }
                e.zielGueltigkeit = IMAP.kopieGueltigkeit(zeilen)
            }
            await ordnerLaden(konto)
            return true
        } catch MailFehler.veraltet {
            einfuegenLokal(e.koepfe)
            app.hinweis = MailFehler.veraltet.satz
            neuLadenStarten()
            return false
        } catch {
            // Nichts ist passiert: die Mails kommen zurück in die Liste.
            einfuegenLokal(e.koepfe)
            app.hinweis = MailModell.satz(error)
            return false
        }
    }

    /// ⌘Z: die Mails dorthin zurück, wo sie waren (Ziel-UIDs aus COPYUID, sonst über ihre Message-ID gesucht).
    func rueckgaengig(_ eintraege: [Ordnungseintrag]) {
        for e in eintraege {
            guard let konto = konto(e.konto) else { continue }
            _ = einreihen(konto.id) { [weak self] in
                guard let self, let app = self.app, await e.aufgabe?.value == true, let plan = e.plan else { return false }
                do {
                    try await app.mail.sitzung(konto, was: String(localized: "Rückgängig: \(e.koepfe.count) E-Mail(s) zurück nach „\(self.ordnerName(konto.id, plan.quelle))“"),
                                               fragen: true) { v in
                        // Mit Ziel-UIDs aus COPYUID nur, solange deren UIDVALIDITY gilt (sonst meinten sie andere Mails).
                        try await v.ordnerOeffnen(plan.ziel, schreibend: true, erwartet: e.zielUIDs == nil ? nil : e.zielGueltigkeit)
                        var uids = e.zielUIDs ?? []
                        if e.zielUIDs == nil, !e.gmailIDs.isEmpty {
                            for id in e.gmailIDs {
                                guard let suche = Ordnen.suche(gmailID: id) else { continue }
                                uids += IMAP.uids(try await v.befehl(suche).1.first { $0.zeile.uppercased().hasPrefix("* SEARCH") }?.zeile ?? "")
                            }
                        } else if e.zielUIDs == nil {
                            for k in e.koepfe {
                                guard let id = k.messageID, let suche = Ordnen.suche(messageID: id) else { continue }
                                // Nur die neueste Mail mit dieser Message-ID (die eben verschobene), nie alle Kopien.
                                if let neueste = IMAP.uids(try await v.befehl(suche).1.first { $0.zeile.uppercased().hasPrefix("* SEARCH") }?.zeile ?? "").max() {
                                    uids.append(neueste)
                                }
                            }
                        }
                        guard !uids.isEmpty else { throw MailFehler.ordnen(String(localized: "Mothership findet die E-Mails im Ziel nicht mehr.")) }
                        switch Ordnen.zurueck(plan, uids: uids, ordner: self.ordner[konto.id] ?? [], faehigkeiten: v.faehigkeiten) {
                        case .success(let z):
                            for b in z.befehle {
                                guard case .ok = try await v.befehl(b).0 else { throw MailFehler.server("UNDO") }
                            }
                        case .failure(let p): throw MailFehler.ordnen(p.satz)
                        }
                    }
                    self.neuLadenStarten()
                    await self.ordnerLaden(konto)
                    return true
                } catch {
                    app.hinweis = MailModell.satz(error)
                    return false
                }
            }
        }
    }

    /// Ziehen auf einen Ordner der Seitenleiste: die gezogene Mail, und wenn sie zu den gewählten gehört, alle gewählten.
    func ziehen(_ ids: [String], nach konto: UUID, pfad: String) -> Bool {
        var alle = Set(ids)
        if !alle.isDisjoint(with: gewaehlt) { alle.formUnion(gewaehlt) }
        let passend = koepfe.filter { alle.contains($0.id) }
        guard !passend.isEmpty else { return false }
        guard passend.allSatisfy({ $0.konto == konto }) else {
            app?.hinweis = String(localized: "Mails lassen sich nur innerhalb ihres Postfachs verschieben.")
            return false
        }
        ordnen(.verschieben(ziel: pfad), ids: Set(passend.map(\.id)))
        return true
    }
}

/// Mehrere Mails gewählt: was mit allen geht.
struct MehrfachAnsicht: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let post = model.post
        ContentUnavailableView {
            Label(String(localized: "\(post.gewaehlteKoepfe.count) E-Mails gewählt"), systemImage: "tray.full")
        } description: {
            Text("Archivieren, löschen oder in einen Ordner verschieben; ⌘Z nimmt es zurück.")
        } actions: {
            HStack {
                Button("Archivieren") { post.ordnen(.archivieren) }
                    .help("Archivieren (⌃⌘A)")
                Button("Löschen", role: .destructive) { post.ordnen(.loeschen) }
                    .help("In den Papierkorb (⌫)")
                VerschiebenMenue()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// „In Ordner verschieben“ mit den Ordnern des Postfachs der gewählten Mails.
struct VerschiebenMenue: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let post = model.post
        Menu {
            ForEach(post.verschiebeZiele) { o in
                Button(o.name) { post.ordnen(.verschieben(ziel: o.pfad)) }
            }
        } label: {
            Label("In Ordner verschieben", systemImage: "folder")
        }
        .disabled(post.verschiebeZiele.isEmpty)
        .help("In einen Ordner verschieben; auch durch Ziehen auf einen Ordner der Seitenleiste")
    }
}
