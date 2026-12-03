import Foundation

/// **Festplattenvollzugriff**: whether KIFinder lacks it, and which known model places it hides then.
///
/// macOS does not tell an app whether it has Full Disk Access. KIFinder tries to list folders that
/// only Full Disk Access opens (`probes`); macOS answers with a plain „not permitted“, without asking
/// the person. The known model places (`protectedPlaces`) are only checked for existence, never
/// opened: looking inside another app's container could make macOS ask the person.
/// Every path is below a home folder: the person's, or in every test run a folder in /tmp
/// (`SearchHome.accessHome`).
public enum DiskAccess {
    /// What a look into one folder gave.
    public enum Look: Equatable, Sendable {
        /// Its entries could be listed.
        case readable
        /// It is there, but macOS (or its rights) refused the listing.
        case denied
        /// It is not on this Mac.
        case absent
    }

    /// A known place where a **Programm** keeps its models and that only Full Disk Access opens.
    public struct ProtectedPlace: Equatable, Sendable {
        /// How the hint names it: „Draw Things“, „MacWhisper aus dem App Store“.
        public let name: String
        /// Below the home folder, e.g. „Library/Containers/com.liuliu.draw-things“.
        public let path: String

        public init(name: String, path: String) {
            self.name = name
            self.path = path
        }
    }

    /// Folders below the home folder that only Full Disk Access opens and that every Mac has: the
    /// person's own privacy database, Safari's and Mail's data. macOS refuses them without a question.
    /// Not the container of another app (such as com.apple.stocks): since macOS 14 it may ask the
    /// person „… möchte auf Daten anderer Apps zugreifen“, and that answer opens it without Full Disk
    /// Access (docs/research/anbieter-und-speicherorte.md, section 3).
    public static let probes = ["Library/Application Support/com.apple.TCC", "Library/Safari", "Library/Mail"]

    /// The known model places only Full Disk Access opens (docs/research/anbieter-und-speicherorte.md).
    /// The hint names those that are on this Mac. S-011, S-012 and S-013 add their programs here.
    public static let protectedPlaces: [ProtectedPlace] = [
        ProtectedPlace(name: "Draw Things", path: "Library/Containers/com.liuliu.draw-things"),
        ProtectedPlace(name: "MacWhisper aus dem App Store", path: "Library/Containers/com.goodsnooze.MacWhisper"),
        ProtectedPlace(name: "Private LLM", path: "Library/Containers/ie.numen.personalgpt"),
    ]

    /// S-011: the folders below the home folder that hold other apps' containers. Since macOS 14 (Group
    /// Containers: 15) looking into them without Full Disk Access makes macOS ask the person „… möchte auf
    /// Daten anderer Apps zugreifen“ (docs/research/anbieter-und-speicherorte.md, section 3).
    public static let containerFolders = ["Library/Containers", "Library/Group Containers"]

    /// S-011: whether `folder` lies in another app's container below `home`. The search leaves such
    /// folders alone while the access is missing (`ModelSearch.run(searchProtected:)`).
    /// Links count as where they lead.
    public static func isProtected(_ folder: URL, home: URL) -> Bool {
        container(of: folder, home: home) != nil
    }

    /// The container `folder` lies in („~/Library/Containers/com.liuliu.draw-things“), or nil.
    public static func container(of folder: URL, home: URL) -> URL? {
        let base = home.standardized.resolvingSymlinksInPath().path
        let path = folder.standardized.resolvingSymlinksInPath().path
        for parent in containerFolders where path.hasPrefix("\(base)/\(parent)/") {
            let name = path.dropFirst(base.count + parent.count + 2).split(separator: "/").first.map(String.init) ?? ""
            return URL(fileURLWithPath: "\(base)/\(parent)/\(name)", isDirectory: true)
        }
        return nil
    }

    /// Tries to list a folder.
    public static func look(at url: URL) -> Look {
        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: url.path)
            return .readable
        } catch {
            return FileManager.default.fileExists(atPath: url.path) ? .denied : .absent
        }
    }

    /// The rule: access is missing when a probe was refused and none could be read (one readable
    /// probe shows the access works; another may be locked for reasons of its own). No probe on
    /// this Mac: it cannot be told, so no hint. `present` are the known places on this Mac.
    public static func hint(probes: [Look], present places: [ProtectedPlace]) -> DiskAccessHint? {
        guard probes.contains(.denied), !probes.contains(.readable) else { return nil }
        return DiskAccessHint(hiddenPlaces: places.map(\.name))
    }

    /// Looks at the disk below `home`: lists the probes, and checks which known places exist.
    public static func check(home: URL, probes: [String] = probes, places: [ProtectedPlace] = protectedPlaces) -> DiskAccessHint? {
        let looks = probes.map { look(at: home.appending(path: $0)) }
        let present = places.filter { FileManager.default.fileExists(atPath: home.appending(path: $0.path).path) }
        return hint(probes: looks, present: present)
    }
}

/// The hint above the list while the **Festplattenvollzugriff** is missing.
public struct DiskAccessHint: Equatable, Sendable {
    /// The known places on this Mac KIFinder cannot see, in the order of `DiskAccess.protectedPlaces`.
    public let hiddenPlaces: [String]

    public init(hiddenPlaces: [String]) {
        self.hiddenPlaces = hiddenPlaces
    }

    /// „KIFinder sieht die Modelle von Draw Things und MacWhisper aus dem App Store nicht.“
    public var message: String {
        guard let last = hiddenPlaces.last else {
            return "KIFinder kann geschützte Ordner nicht durchsuchen, etwa die von Apps aus dem App Store."
        }
        let names = hiddenPlaces.count == 1 ? last : hiddenPlaces.dropLast().joined(separator: ", ") + " und " + last
        return "KIFinder sieht die Modelle von \(names) nicht."
    }

    /// The line under it: what to do, and when the hint goes.
    public var detail: String {
        hiddenPlaces.isEmpty
            ? "Erlaube den Festplattenvollzugriff, dann sind sie beim nächsten Durchsuchen dabei."
            : "Erlaube den Festplattenvollzugriff, dann erscheinen sie beim nächsten Durchsuchen."
    }

    /// Systemeinstellungen › Datenschutz & Sicherheit › Festplattenvollzugriff.
    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!
}
