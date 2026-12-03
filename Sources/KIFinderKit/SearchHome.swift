import Foundation

/// The one rule for which home folder KIFinder searches under (~/.ollama, ~/.cache, …).
/// Internal word, not shown in the app: the default **Suchordner** of each **Programm** lie below it.
///
/// A normal start searches the person's home folder. Every test run (self-test,
/// snapshots, click probe) sets APP_STORE or APP_HOME and then searches a fixture
/// folder in /tmp: APP_HOME when it lies in /tmp, else `fallback`. A test run never
/// reaches the person's own folders, even when APP_HOME points there by mistake
/// or through a symbolic link.
public enum SearchHome {
    /// The fixture home of a test run without a usable APP_HOME.
    public static let fallback = URL(fileURLWithPath: "/tmp/KIFinder-home", isDirectory: true)

    /// A test run sets APP_STORE or APP_HOME.
    public static func isTestRun(environment: [String: String]) -> Bool {
        !(environment["APP_STORE"] ?? "").isEmpty || !(environment["APP_HOME"] ?? "").isEmpty
    }

    public static func resolve(environment: [String: String], home: URL) -> URL {
        guard isTestRun(environment: environment) else { return home }
        let fixture = environment["APP_HOME"] ?? ""
        let candidate = URL(fileURLWithPath: fixture, isDirectory: true).standardized
        return !fixture.isEmpty && isInTmp(candidate) ? candidate : fallback
    }

    /// The one /tmp rule: the path, links resolved, lies under /tmp.
    public static func isInTmp(_ url: URL) -> Bool {
        let path = url.standardized.resolvingSymlinksInPath().path
        return path.hasPrefix("/tmp/") || path.hasPrefix("/private/tmp/")
    }
}

extension SearchHome {
    /// The environment the search reads its folder variables from (OLLAMA_MODELS, HF_HOME, …).
    /// A normal start uses it as it is. A test run keeps only values that lie in /tmp,
    /// so a variable the person set for their own tools never leads a test into their folders.
    public static func searchEnvironment(_ environment: [String: String]) -> [String: String] {
        guard isTestRun(environment: environment) else { return environment }
        return environment.filter { _, value in
            value.hasPrefix("/") && isInTmp(URL(fileURLWithPath: value).standardized)
        }
    }
}

extension SearchHome {
    /// Where „In den Papierkorb legen“ puts things in a test run: a folder next to the test home
    /// in /tmp („/tmp/KIFinder-self-home-Papierkorb“), never the real Papierkorb. Nil outside test runs.
    public static func trashFolder(environment: [String: String], home: URL) -> URL? {
        guard isTestRun(environment: environment) else { return nil }
        let testHome = resolve(environment: environment, home: home)
        return URL(fileURLWithPath: testHome.path + "-Papierkorb", isDirectory: true)
    }
}

extension SearchHome {
    /// The home folder the **Festplattenvollzugriff** probes (`DiskAccess`) look below: the person's own,
    /// or in every test run a folder in /tmp next to the test home („/tmp/KIFinder-self-home-Zugriff“),
    /// so a test never looks into the person's Library, and Ganzen Mac durchsuchen over the test home
    /// never meets it. The tools give it its rights back and delete it before each run.
    public static func accessHome(environment: [String: String], home: URL) -> URL {
        guard isTestRun(environment: environment) else { return home }
        return URL(fileURLWithPath: resolve(environment: environment, home: home).path + "-Zugriff", isDirectory: true)
    }
}

extension SearchHome {
    /// Where Settings › Ordner keeps the person's changes (`FolderSettings`): in
    /// ~/Library/Application Support/KIFinder/Suchordner.json, or in every test run the file
    /// APP_STORE names when it lies in /tmp (else /tmp/KIFinder-Suchordner.json). A test run never
    /// reads or writes the person's settings; the tools set APP_STORE and delete it before each run.
    public static func settingsFile(environment: [String: String], home: URL) -> URL {
        guard isTestRun(environment: environment) else {
            return home.appending(path: "Library/Application Support/KIFinder/Suchordner.json")
        }
        let store = URL(fileURLWithPath: environment["APP_STORE"] ?? "")
        return !(environment["APP_STORE"] ?? "").isEmpty && isInTmp(store) ? store : URL(fileURLWithPath: "/tmp/KIFinder-Suchordner.json")
    }
}

extension SearchHome {
    /// The folder settings a search uses. A normal start uses them as they are; a test run keeps
    /// only own and moved folders in /tmp, so a stale or edited test file never leads a test into
    /// the person's folders (like `searchEnvironment`).
    public static func searchSettings(_ settings: FolderSettings, environment: [String: String]) -> FolderSettings {
        guard isTestRun(environment: environment) else { return settings }
        var limited = settings
        limited.added = settings.added.filter { isInTmp(URL(fileURLWithPath: $0.path)) }
        limited.moved = settings.moved.filter { isInTmp(URL(fileURLWithPath: $0.value)) }
        return limited
    }
}


extension SearchHome {
    /// Where **Ganzen Mac durchsuchen** starts: every local volume (`volumes`, normally
    /// `WholeMacSearch.localVolumes`), or in every test run only the test home in /tmp, never „/“
    /// or /Volumes. `volumes` is not even asked in a test run.
    public static func wholeMacRoots(environment: [String: String], home: URL, volumes: () -> [URL]) -> [URL] {
        isTestRun(environment: environment) ? [resolve(environment: environment, home: home)] : volumes()
    }
}

extension SearchHome {
    /// S-012: the root Apple Intelligence lies below (`System/Library/AssetsV2`): „/“ in a normal start, in every
    /// test run a folder in /tmp next to the test home („/tmp/KIFinder-self-home-System“), never /System.
    /// The tools give it its rights back and delete it before each run.
    public static func systemRoot(environment: [String: String], home: URL) -> URL {
        guard isTestRun(environment: environment) else { return URL(fileURLWithPath: "/", isDirectory: true) }
        return URL(fileURLWithPath: resolve(environment: environment, home: home).path + "-System", isDirectory: true)
    }
}

extension SearchHome {
    /// S-013: a folder a program's own settings file names (ComfyUI `base_path`, Pinokio `home`): „~/…“ below
    /// `home`, or an absolute path; a relative one counts as none. A test run's home lies in /tmp, and then the
    /// folder counts only in /tmp too, so a test never reads the person's folders.
    public static func configuredFolder(_ value: String, home: URL) -> URL? {
        let folder = value.hasPrefix("~/") ? home.appending(path: String(value.dropFirst(2)), directoryHint: .isDirectory)
            : value.hasPrefix("/") ? URL(fileURLWithPath: value, isDirectory: true) : nil
        guard let folder, !(isInTmp(home) && !isInTmp(folder)) else { return nil }
        return folder
    }
}
