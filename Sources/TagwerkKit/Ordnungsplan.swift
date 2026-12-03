import Foundation

// S-061: Archivieren, Löschen, In Ordner verschieben, mit ⌘Z. Der Plan hängt am Server (docs/research/email.md §4):
// mit MOVE ein Befehl; ohne MOVE, aber mit UIDPLUS: COPY, \Deleted, UID EXPUNGE nur für diese UIDs; ohne beides nichts
// (ein einfaches EXPUNGE löschte alle \Deleted im Ordner). Gmail (X-GM-EXT-1) kennt Ordner als Labels: Archivieren nimmt
// das Label des Eingangs weg, Löschen kopiert in den Papierkorb (Gmail verschiebt dabei), nie \Deleted+EXPUNGE.

public enum Ordnungsart: Equatable, Sendable {
    case archivieren
    case loeschen
    case verschieben(ziel: String)
}

/// Was der Server tun soll, und wie es rückgängig geht.
public struct Ordnungsplan: Equatable, Sendable {
    public enum Weg: Equatable, Sendable {
        /// Die Mails liegen danach in `ziel` (mit neuen UIDs).
        case verschieben
        /// Gmail: Labels weg und dazu; die Mails bleiben dieselben, gefunden werden sie in `ziel`.
        case labels(weg: [String], dazu: [String])
    }
    public var quelle: String
    /// Wo die Mails danach zu finden sind (für ⌘Z).
    public var ziel: String
    public var weg: Weg
    /// Die Befehle für eine UID-Menge („3:5,9“), in dieser Reihenfolge, im SELECT-geöffneten `quelle`.
    public var befehle: [String]
}

public enum Ordnungsproblem: Error, Equatable, Sendable {
    case keinArchiv, keinPapierkorb, gleicherOrdner, schonArchiviert, unsicher, unbekannterOrdner
}

public enum Ordnen {
    static func zitat(_ pfad: String) -> String { IMAP.zitat(pfad) ?? "\"\(pfad)\"" }

    /// Gmails Label für einen Ordner: INBOX ist \Inbox, der Papierkorb \Trash, sonst der Name.
    static func label(_ pfad: String, _ ordner: [Mailordner]) -> String {
        if pfad.uppercased() == "INBOX" { return "\\Inbox" }
        switch ordner.first(where: { $0.pfad == pfad })?.rolle {
        case .papierkorb: return "\\Trash"
        case .spam: return "\\Spam"
        case .entwuerfe: return "\\Draft"
        case .gesendet: return "\\Sent"
        case .wichtig: return "\\Important"
        default: return zitat(pfad)
        }
    }

    static func rolle(_ r: Ordnerrolle, _ ordner: [Mailordner]) -> String? { ordner.first { $0.rolle == r }?.pfad }

    public static func plan(_ art: Ordnungsart, quelle: String, uids: [Int], ordner: [Mailordner],
                            faehigkeiten: Set<String>) -> Result<Ordnungsplan, Ordnungsproblem> {
        let menge = Mailliste.menge(uids)
        let gmail = faehigkeiten.contains("X-GM-EXT-1")
        let ziel: String
        switch art {
        case .archivieren:
            if gmail {
                // Wie Gmail selbst: Archivieren nimmt nur \Inbox weg. Außerhalb des Eingangs ist schon archiviert; eigene Labels
                // nimmt Mothership nie weg.
                guard let alle = rolle(.alle, ordner) else { return .failure(.keinArchiv) }
                guard quelle.uppercased() == "INBOX" else { return .failure(.schonArchiviert) }
                return .success(Ordnungsplan(quelle: quelle, ziel: alle, weg: .labels(weg: ["\\Inbox"], dazu: []),
                                             befehle: ["UID STORE \(menge) -X-GM-LABELS (\\Inbox)"]))
            }
            guard let archiv = rolle(.archiv, ordner) else { return .failure(.keinArchiv) }
            ziel = archiv
        case .loeschen:
            guard let papierkorb = rolle(.papierkorb, ordner) else { return .failure(.keinPapierkorb) }
            ziel = papierkorb
            if gmail, !faehigkeiten.contains("MOVE") {
                guard quelle != ziel else { return .failure(.gleicherOrdner) }
                return .success(Ordnungsplan(quelle: quelle, ziel: ziel, weg: .labels(weg: [label(quelle, ordner)], dazu: ["\\Trash"]),
                                             befehle: ["UID COPY \(menge) \(zitat(ziel))"]))
            }
        case .verschieben(let z):
            guard ordner.contains(where: { $0.pfad == z }) || z.uppercased() == "INBOX" else { return .failure(.unbekannterOrdner) }
            ziel = z
            if gmail, !faehigkeiten.contains("MOVE") {
                guard quelle != ziel else { return .failure(.gleicherOrdner) }
                let alle = rolle(.alle, ordner)
                let lq = label(quelle, ordner), lz = label(ziel, ordner)
                var befehle = ["UID COPY \(menge) \(zitat(ziel))"]
                // Aus „Alle Nachrichten“ kopieren heißt nur: Label dazu; sonst verliert die Mail das Label der Quelle.
                if quelle != alle { befehle.append("UID STORE \(menge) -X-GM-LABELS (\(lq))") }
                return .success(Ordnungsplan(quelle: quelle, ziel: ziel, weg: .labels(weg: quelle == alle ? [] : [lq], dazu: [lz]), befehle: befehle))
            }
        }
        guard quelle != ziel else { return .failure(.gleicherOrdner) }
        if faehigkeiten.contains("MOVE") {
            return .success(Ordnungsplan(quelle: quelle, ziel: ziel, weg: .verschieben, befehle: ["UID MOVE \(menge) \(zitat(ziel))"]))
        }
        if faehigkeiten.contains("UIDPLUS") {
            return .success(Ordnungsplan(quelle: quelle, ziel: ziel, weg: .verschieben, befehle: [
                "UID COPY \(menge) \(zitat(ziel))", "UID STORE \(menge) +FLAGS.SILENT (\\Deleted)", "UID EXPUNGE \(menge)",
            ]))
        }
        return .failure(.unsicher)
    }

    /// ⌘Z: die Mails, jetzt in `plan.ziel` unter `uids`, wieder dorthin, wo sie waren.
    public static func zurueck(_ plan: Ordnungsplan, uids: [Int], ordner: [Mailordner],
                               faehigkeiten: Set<String>) -> Result<Ordnungsplan, Ordnungsproblem> {
        switch plan.weg {
        case .verschieben:
            return Ordnen.plan(.verschieben(ziel: plan.quelle), quelle: plan.ziel, uids: uids, ordner: ordner, faehigkeiten: faehigkeiten)
        case .labels(let weg, let dazu):
            let menge = Mailliste.menge(uids)
            var befehle: [String] = []
            if !weg.isEmpty { befehle.append("UID STORE \(menge) +X-GM-LABELS (\(weg.joined(separator: " ")))") }
            if !dazu.isEmpty { befehle.append("UID STORE \(menge) -X-GM-LABELS (\(dazu.joined(separator: " ")))") }
            return .success(Ordnungsplan(quelle: plan.ziel, ziel: plan.quelle, weg: .labels(weg: dazu, dazu: weg), befehle: befehle))
        }
    }

    /// S-060: ein alter Entwurf nach dem Senden oder neuen Sichern. Mit UIDPLUS endgültig (\Deleted, UID EXPUNGE nur für
    /// diese UID), Gmail in den Papierkorb (nie \Deleted), sonst mit MOVE in den Papierkorb; ohne all das bleibt er liegen.
    public static func entwurfEntfernen(uid: Int, ordner: [Mailordner], faehigkeiten: Set<String>) -> [String]? {
        if faehigkeiten.contains("X-GM-EXT-1") {
            return rolle(.papierkorb, ordner).map { ["UID COPY \(uid) \(zitat($0))"] }
        }
        if faehigkeiten.contains("UIDPLUS") { return ["UID STORE \(uid) +FLAGS.SILENT (\\Deleted)", "UID EXPUNGE \(uid)"] }
        if faehigkeiten.contains("MOVE"), let papierkorb = rolle(.papierkorb, ordner) { return ["UID MOVE \(uid) \(zitat(papierkorb))"] }
        return nil
    }

    /// Gmail: X-GM-MSGID bleibt über alle Ordner gleich (docs/research/email.md §4); so findet ⌘Z die Mail im Ziel.
    public static func suche(gmailID: String) -> String? {
        gmailID.allSatisfy(\.isNumber) && !gmailID.isEmpty ? "UID SEARCH X-GM-MSGID \(gmailID)" : nil
    }

    /// „UID SEARCH HEADER Message-ID "<id>"“: so findet ⌘Z eine Mail ohne UIDPLUS wieder.
    public static func suche(messageID: String) -> String? {
        IMAP.zitat("<\(messageID)>").map { "UID SEARCH HEADER Message-ID \($0)" }
    }
}

extension IMAP {
    /// COPYUID (RFC 4315 §3) aus den Zeilen einer Antwort, auch der Statuszeile: alte UID → neue UID.
    public static func kopieUIDs(_ zeilen: [String]) -> [Int: Int] {
        for z in zeilen {
            guard let r = z.range(of: "[COPYUID ", options: .caseInsensitive) else { continue }
            let teile = z[r.upperBound...].prefix { $0 != "]" }.split(separator: " ")
            guard teile.count == 3 else { continue }
            let alt = aufloesen(String(teile[1])), neu = aufloesen(String(teile[2]))
            guard alt.count == neu.count else { continue }
            return Dictionary(zip(alt, neu), uniquingKeysWith: { a, _ in a })
        }
        return [:]
    }

    /// Die UIDVALIDITY des Zielordners aus COPYUID: nur solange sie gilt, meinen die neuen UIDs diese Mails.
    public static func kopieGueltigkeit(_ zeilen: [String]) -> Int? {
        for z in zeilen {
            guard let r = z.range(of: "[COPYUID ", options: .caseInsensitive) else { continue }
            return Int(z[r.upperBound...].prefix { $0.isNumber })
        }
        return nil
    }

    /// APPENDUID (RFC 4315 §3): die UID der eben abgelegten Nachricht.
    public static func anhaengeUID(_ zeile: String) -> Int? {
        guard let r = zeile.range(of: "[APPENDUID ", options: .caseInsensitive) else { return nil }
        let teile = zeile[r.upperBound...].prefix { $0 != "]" }.split(separator: " ")
        return teile.count == 2 ? Int(teile[1]) : nil
    }

    /// „3:5,9“ → [3, 4, 5, 9] (höchstens 10 000).
    static func aufloesen(_ menge: String) -> [Int] {
        var uids: [Int] = []
        for teil in menge.split(separator: ",") {
            let ab = teil.split(separator: ":").compactMap { Int($0) }
            if ab.count == 2, ab[0] <= ab[1], ab[1] - ab[0] < 10_000 { uids += Array(ab[0]...ab[1]) } else if ab.count == 1 { uids.append(ab[0]) }
        }
        return uids
    }

    /// UIDNEXT aus „* STATUS "INBOX" (UIDNEXT 4392 UNSEEN 2)“.
    public static func naechsteUID(_ antworten: [IMAP.Antwort]) -> Int? {
        for a in antworten {
            guard let r = a.zeile.range(of: "UIDNEXT ", options: .caseInsensitive) else { continue }
            if let n = Int(a.zeile[r.upperBound...].prefix { $0.isNumber }) { return n }
        }
        return nil
    }
}

/// S-062: was beim regelmäßigen Nachsehen neu ist.
public enum Eingangswache {
    /// Die UIDs, nach denen gefragt wird: von der zuletzt bekannten nächsten UID an; beim ersten Mal nichts (sonst käme
    /// beim Start eine Mitteilung für jede alte ungelesene Mail).
    public static func neue(bekannt: Int?, jetzt: Int?) -> ClosedRange<Int>? {
        guard let bekannt, let jetzt, jetzt > bekannt else { return nil }
        return bekannt...(jetzt - 1)
    }

    /// Wie oft Mothership nachsieht (ohne IDLE): alle fünf Minuten (docs/research/email.md §8, 5–15 min).
    public static let abstand: Duration = .seconds(300)
}
