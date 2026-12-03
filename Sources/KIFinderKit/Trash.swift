import Foundation

/// Where „In den Papierkorb legen“ puts things: the real Papierkorb, or in every test run a
/// folder in /tmp (rule in `SearchHome.trashFolder`). A system boundary, so tests pass their own.
public protocol TrashCan: Sendable {
    func moveToTrash(_ url: URL) throws
}

/// The Papierkorb of the Mac (`FileManager.trashItem`); the person can put things back from the Finder.
public struct SystemTrash: TrashCan {
    public init() {}

    public func moveToTrash(_ url: URL) throws {
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }
}

/// The stand-in Papierkorb of a test run: a folder in /tmp. Moves only paths in /tmp, so a test
/// can never touch the person's files or their real Papierkorb.
public struct FolderTrash: TrashCan {
    public let folder: URL

    /// Nil unless `folder` lies in /tmp.
    public init?(folder: URL) {
        guard SearchHome.isInTmp(folder) else { return nil }
        self.folder = folder
    }

    public func moveToTrash(_ url: URL) throws {
        guard SearchHome.isInTmp(url.deletingLastPathComponent()) else { throw CocoaError(.fileWriteNoPermission) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Like the Papierkorb: a second item with the same name gets a number.
        var target = folder.appending(path: url.lastPathComponent)
        var number = 2
        while (try? target.checkResourceIsReachable()) == true || TrashPlan.isLink(target) {
            target = folder.appending(path: "\(url.lastPathComponent) \(number)")
            number += 1
        }
        try FileManager.default.moveItem(at: url, to: target)
    }
}

/// What happened when a `TrashPlan` ran.
public struct TrashOutcome: Sendable {
    public let moved: [URL]
    public let failed: [URL]
    /// Shown to the person when something could not move, nil when everything went.
    public let problem: String?
}

extension TrashPlan {
    /// „„llama3.3:70b“ in den Papierkorb legen?“
    public var question: String { "„\(model.name)“ in den Papierkorb legen?" }

    /// „42,5 GB werden frei.“, and which files stay.
    public var message: String {
        let freed = freedBytes > 0 ? "\(SizeText.format(freedBytes)) werden frei." : "Es wird kein Platz frei."
        // The reason only when it is true: a hardlink or a dataset's link is no other model.
        return switch (kept.count, keptForOtherModels) {
        case (0, _): freed
        case (1, true): "\(freed) 1 Datei bleibt, weil ein anderes Modell sie braucht."
        case (1, false): "\(freed) 1 Datei bleibt, weil sie noch woanders gebraucht wird."
        case (_, true): "\(freed) \(kept.count) Dateien bleiben, weil andere Modelle sie brauchen."
        case (_, false): "\(freed) \(kept.count) Dateien bleiben, weil sie noch woanders gebraucht werden."
        }
    }

    /// Moves every item into `trash`; goes on past a failure, so as much as possible is done.
    public func run(with trash: any TrashCan) -> TrashOutcome {
        var moved: [URL] = []
        var failed: [URL] = []
        var firstError: Error?
        for item in items {
            do {
                try trash.moveToTrash(item)
                moved.append(item)
            } catch {
                failed.append(item)
                firstError = firstError ?? error
            }
        }
        return TrashOutcome(moved: moved, failed: failed, problem: firstError.map(Self.problem))
    }

    /// The words for a failure; no permission points to Festplattenvollzugriff.
    static func problem(_ error: Error) -> String {
        let ns = error as NSError
        let posix = (ns.userInfo[NSUnderlyingErrorKey] as? NSError).flatMap { $0.domain == NSPOSIXErrorDomain ? $0.code : nil }
        let denied = [NSFileWriteNoPermissionError, NSFileReadNoPermissionError].contains(ns.code) && ns.domain == NSCocoaErrorDomain
            || [Int(EPERM), Int(EACCES)].contains(posix ?? -1)
        return denied
            ? "Konnte nicht in den Papierkorb legen: keine Berechtigung. Erlaube KIFinder den Festplattenvollzugriff."
            : "Konnte nicht in den Papierkorb legen: \(ns.localizedDescription)"
    }
}
