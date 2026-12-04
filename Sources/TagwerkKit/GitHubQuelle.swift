import Foundation

/// Ein beobachtetes GitHub-Repo ("besitzer/name").
public struct Quellrepo: Codable, Equatable, Sendable, Identifiable {
    public var name: String
    public var pullRequests: Bool
    public var id: String { name }
    public init(name: String, pullRequests: Bool) {
        self.name = name
        self.pullRequests = pullRequests
    }
}

public enum Neuigkeitsart: String, Codable, Sendable { case release, pullRequest }

/// Eine Neuigkeit aus einer Quelle: ein Release oder ein gemischter Pull Request.
public struct Neuigkeit: Codable, Equatable, Sendable, Identifiable {
    /// "besitzer/name@tag" oder "besitzer/name#nummer"
    public var id: String
    public var quelle: String
    public var art: Neuigkeitsart
    public var titel: String
    public var link: URL
    public var datum: Date
    public var vorab: Bool
    public var nummer: Int?
    public var text: String
    public var dateien: [String]
    public init(id: String, quelle: String, art: Neuigkeitsart, titel: String, link: URL, datum: Date,
                vorab: Bool = false, nummer: Int? = nil, text: String = "", dateien: [String] = []) {
        self.id = id; self.quelle = quelle; self.art = art; self.titel = titel; self.link = link
        self.datum = datum; self.vorab = vorab; self.nummer = nummer; self.text = text; self.dateien = dateien
    }
}

/// Adressen und Antworten der GitHub-REST-Schnittstelle (rein, ohne Netz).
public enum GitHubQuelle {
    public static let textGrenze = 4000

    public static func gueltig(_ repo: String) -> Bool {
        let teile = repo.split(separator: "/", omittingEmptySubsequences: false)
        guard teile.count == 2 else { return false }
        let erlaubt = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-")
        return teile.allSatisfy { !$0.isEmpty && $0.allSatisfy { erlaubt.contains($0) } }
    }

    private static func api(_ repo: String, _ rest: String = "") -> URL {
        URL(string: "https://api.github.com/repos/\(repo)\(rest)")!
    }
    public static func repoURL(_ repo: String) -> URL { api(repo) }
    public static func releasesURL(_ repo: String) -> URL { api(repo, "/releases?per_page=30") }
    public static func pullsURL(_ repo: String, seite: Int) -> URL {
        api(repo, "/pulls?state=closed&sort=updated&direction=desc&per_page=100&page=\(seite)")
    }
    public static func pullURL(_ repo: String, nummer: Int) -> URL { api(repo, "/pulls/\(nummer)") }
    public static func pullDateienURL(_ repo: String, nummer: Int) -> URL { api(repo, "/pulls/\(nummer)/files?per_page=100") }
    public static func archivURL(_ repo: String, zweig: String) -> URL {
        URL(string: "https://codeload.github.com/\(repo)/tar.gz/refs/heads/\(zweig)")!
    }

    // MARK: Parser

    private static func datum(_ s: Any?) -> Date? {
        guard let s = s as? String else { return nil }
        return ISO8601DateFormatter().date(from: s)
    }

    private static func gekuerzt(_ s: String) -> String {
        s.count > textGrenze ? String(s.prefix(textGrenze)) + "…" : s
    }

    private static func liste(_ json: Data) -> [[String: Any]] {
        (try? JSONSerialization.jsonObject(with: json)) as? [[String: Any]] ?? []
    }

    public static func standardzweig(_ json: Data) -> String? {
        let o = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any]
        guard let z = o?["default_branch"] as? String, !z.isEmpty else { return nil }
        return z
    }

    public static func releases(_ json: Data, quelle: String, seit: Date) -> [Neuigkeit] {
        liste(json).compactMap { r in
            guard (r["draft"] as? Bool) != true,
                  let tag = r["tag_name"] as? String,
                  let link = (r["html_url"] as? String).flatMap(URL.init(string:)),
                  let d = datum(r["published_at"]), d > seit else { return nil }
            // Titel stehen je in einer Zeile der Fragen an Claude und in der Ansicht: ohne Zeilenumbrüche.
            let name = Quellenwache.einzeilig((r["name"] as? String) ?? "", hoechstens: Quellenwache.feldGrenze)
            return Neuigkeit(id: "\(quelle)@\(tag)", quelle: quelle, art: .release,
                             titel: name.isEmpty ? Quellenwache.einzeilig(tag, hoechstens: Quellenwache.feldGrenze) : name, link: link, datum: d,
                             vorab: (r["prerelease"] as? Bool) ?? false,
                             text: gekuerzt((r["body"] as? String) ?? ""))
        }
    }

    public static func pullRequests(_ json: Data, quelle: String, seit: Date) -> (neu: [Neuigkeit], weiter: Bool) {
        let eintraege = liste(json)
        let neu: [Neuigkeit] = eintraege.compactMap { p in
            guard let nr = p["number"] as? Int,
                  let d = datum(p["merged_at"]), d > seit,
                  let link = (p["html_url"] as? String).flatMap(URL.init(string:)) else { return nil }
            return Neuigkeit(id: "\(quelle)#\(nr)", quelle: quelle, art: .pullRequest,
                             titel: (p["title"] as? String).map { Quellenwache.einzeilig($0, hoechstens: Quellenwache.feldGrenze) } ?? "#\(nr)",
                             link: link, datum: d,
                             nummer: nr, text: gekuerzt((p["body"] as? String) ?? ""))
        }
        let aeltester = eintraege.compactMap { datum($0["updated_at"]) }.min()
        let weiter = eintraege.count == 100 && (aeltester.map { $0 > seit } ?? false)
        return (neu, weiter)
    }

    public static func pullText(_ json: Data) -> String {
        let o = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any]
        return gekuerzt((o?["body"] as? String) ?? "")
    }

    public static func dateien(_ json: Data) -> [String] {
        liste(json).compactMap { $0["filename"] as? String }
    }
}
