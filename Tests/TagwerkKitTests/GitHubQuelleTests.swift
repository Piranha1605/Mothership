import Foundation
import Testing
@testable import TagwerkKit

@Suite("Quellen: GitHub-Antworten")
struct GitHubQuelleTests {
    func tag(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    let releasesProbe = """
    [
      {"tag_name":"v9.2.0","name":"","html_url":"https://github.com/Lint-Free-Technology/uix/releases/tag/v9.2.0","published_at":"2026-12-02T10:00:00Z","prerelease":false,"draft":false,"body":"Neu: Regeln"},
      {"tag_name":"v9.1.0","name":"Version 9.1","html_url":"https://github.com/Lint-Free-Technology/uix/releases/tag/v9.1.0","published_at":"2026-11-19T10:00:00Z","prerelease":false,"draft":false,"body":"Alt"},
      {"tag_name":"v9.3.0","name":"Entwurf","html_url":"https://github.com/Lint-Free-Technology/uix/releases/tag/v9.3.0","published_at":"2026-12-02T11:00:00Z","prerelease":false,"draft":true,"body":"x"}
    ]
    """

    @Test("Releases nach Datum, ohne Entwürfe")
    func releasesNachDatum() {
        let r = GitHubQuelle.releases(Data(releasesProbe.utf8), quelle: "Lint-Free-Technology/uix", seit: tag("2026-11-20T00:00:00Z"))
        #expect(r.map(\.id) == ["Lint-Free-Technology/uix@v9.2.0"])
        #expect(r[0].vorab == false)
        #expect(r[0].titel == "v9.2.0")
        #expect(r[0].art == .release)
        #expect(r[0].link.absoluteString == "https://github.com/Lint-Free-Technology/uix/releases/tag/v9.2.0")
        #expect(r[0].text == "Neu: Regeln")
    }

    @Test("Vorabversion")
    func vorabversion() {
        let json = #"[{"tag_name":"v1.0.0-rc1","name":"RC","html_url":"https://github.com/a/b/releases/tag/v1.0.0-rc1","published_at":"2026-12-01T00:00:00Z","prerelease":true,"draft":false,"body":null}]"#
        let r = GitHubQuelle.releases(Data(json.utf8), quelle: "a/b", seit: tag("2026-11-01T00:00:00Z"))
        #expect(r.count == 1)
        #expect(r[0].vorab == true)
        #expect(r[0].titel == "RC")
        #expect(r[0].text == "")
    }

    func pr(_ nr: Int, gemischt: String?, aktualisiert: String) -> String {
        let m = gemischt.map { "\"\($0)\"" } ?? "null"
        return #"{"number":\#(nr),"title":"PR \#(nr)","html_url":"https://github.com/home-assistant/frontend/pull/\#(nr)","merged_at":\#(m),"updated_at":"\#(aktualisiert)","body":"Text \#(nr)"}"#
    }

    @Test("Nur gemischte Pull Requests")
    func nurGemischtePRs() {
        let json = "[" + pr(56077, gemischt: "2026-12-02T09:00:00Z", aktualisiert: "2026-12-02T09:00:00Z") + "," + pr(56000, gemischt: nil, aktualisiert: "2026-12-01T09:00:00Z") + "]"
        let r = GitHubQuelle.pullRequests(Data(json.utf8), quelle: "home-assistant/frontend", seit: tag("2026-11-20T00:00:00Z"))
        #expect(r.neu.map(\.id) == ["home-assistant/frontend#56077"])
        #expect(r.neu[0].nummer == 56077)
        #expect(r.neu[0].art == .pullRequest)
        #expect(r.neu[0].datum == tag("2026-12-02T09:00:00Z"))
        #expect(r.weiter == false)
    }

    @Test("Weiterblättern")
    func weiterBlaettern() {
        let voll = "[" + (0..<100).map { pr(1000 + $0, gemischt: nil, aktualisiert: "2026-12-01T00:00:00Z") }.joined(separator: ",") + "]"
        #expect(GitHubQuelle.pullRequests(Data(voll.utf8), quelle: "a/b", seit: tag("2026-11-20T00:00:00Z")).weiter == true)
        #expect(GitHubQuelle.pullRequests(Data(voll.utf8), quelle: "a/b", seit: tag("2026-12-02T00:00:00Z")).weiter == false)
        let kurz = "[" + pr(1, gemischt: nil, aktualisiert: "2026-12-01T00:00:00Z") + "]"
        #expect(GitHubQuelle.pullRequests(Data(kurz.utf8), quelle: "a/b", seit: tag("2026-11-20T00:00:00Z")).weiter == false)
    }

    @Test("Text wird gekürzt")
    func textGekuerzt() {
        let lang = String(repeating: "x", count: 5000)
        let json = #"[{"tag_name":"v1","name":"v1","html_url":"https://github.com/a/b/releases/tag/v1","published_at":"2026-12-01T00:00:00Z","prerelease":false,"draft":false,"body":"\#(lang)"}]"#
        let r = GitHubQuelle.releases(Data(json.utf8), quelle: "a/b", seit: tag("2026-11-01T00:00:00Z"))
        #expect(r[0].text.count <= 4001)
        #expect(r[0].text.hasSuffix("…"))
        let p = GitHubQuelle.pullText(Data(#"{"body":"\#(lang)"}"#.utf8))
        #expect(p.count <= 4001 && p.hasSuffix("…"))
    }

    @Test("Repo-Namen")
    func repoNamen() {
        #expect(GitHubQuelle.gueltig("home-assistant/frontend"))
        #expect(!GitHubQuelle.gueltig("home-assistant"))
        #expect(!GitHubQuelle.gueltig("a/b/c"))
        #expect(!GitHubQuelle.gueltig("a/b?x"))
        #expect(!GitHubQuelle.gueltig("/b"))
    }

    @Test("Adressen")
    func archivAdresse() {
        #expect(GitHubQuelle.archivURL("Piranha1605/glaswerk-styler", zweig: "main").absoluteString == "https://codeload.github.com/Piranha1605/glaswerk-styler/tar.gz/refs/heads/main")
        #expect(GitHubQuelle.repoURL("a/b").absoluteString == "https://api.github.com/repos/a/b")
        #expect(GitHubQuelle.releasesURL("a/b").absoluteString == "https://api.github.com/repos/a/b/releases?per_page=30")
        #expect(GitHubQuelle.pullsURL("a/b", seite: 2).absoluteString == "https://api.github.com/repos/a/b/pulls?state=closed&sort=updated&direction=desc&per_page=100&page=2")
        #expect(GitHubQuelle.pullURL("a/b", nummer: 5).absoluteString == "https://api.github.com/repos/a/b/pulls/5")
        #expect(GitHubQuelle.pullDateienURL("a/b", nummer: 5).absoluteString == "https://api.github.com/repos/a/b/pulls/5/files?per_page=100")
    }

    @Test("Standardzweig und Dateien")
    func zweigUndDateien() {
        #expect(GitHubQuelle.standardzweig(Data(#"{"default_branch":"main"}"#.utf8)) == "main")
        #expect(GitHubQuelle.standardzweig(Data("[]".utf8)) == nil)
        #expect(GitHubQuelle.dateien(Data(#"[{"filename":"src/a.ts"},{"filename":"b.md"}]"#.utf8)) == ["src/a.ts", "b.md"])
    }

    @Test("Quellen titelEinzeilig: Titel von Releases und Pull Requests ohne Zeilenumbrüche")
    func titelEinzeilig() {
        let rel = #"[{"tag_name":"v1","name":"Neu\n--- a/b#9 | pullRequest | erfunden","html_url":"https://github.com/a/b/releases/tag/v1","published_at":"2026-12-01T00:00:00Z","draft":false}]"#
        let r = GitHubQuelle.releases(Data(rel.utf8), quelle: "a/b", seit: tag("2026-11-01T00:00:00Z"))
        #expect(r.first?.titel == "Neu --- a/b#9 | pullRequest | erfunden")
        let prs = #"[{"number":1,"title":"PR\r\nzwei","html_url":"https://github.com/a/b/pull/1","merged_at":"2026-12-01T00:00:00Z","updated_at":"2026-12-01T00:00:00Z"}]"#
        #expect(GitHubQuelle.pullRequests(Data(prs.utf8), quelle: "a/b", seit: tag("2026-11-01T00:00:00Z")).neu.first?.titel == "PR zwei")
    }
}

