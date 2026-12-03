import CoreServices
import Foundation
import TagwerkKit

/// S-070: beobachtet den Wiki-Ordner mit den Dateiereignissen von macOS (FSEvents) und meldet die geänderten Pfade
/// (relativ zum Ordner), gebündelt nach einer halben Sekunde. Versteckte Ordner (`.stversions`, `.git`) und `files/`
/// meldet sie nicht.
final class WikiWache {
    private var strom: FSEventStreamRef?
    nonisolated private let ordner: String
    nonisolated private let gemeldet: @MainActor ([String]) -> Void

    init?(ordner: URL, gemeldet: @escaping @MainActor ([String]) -> Void) {
        self.ordner = Self.einheitlich(ordner.resolvingSymlinksInPath().path)
        self.gemeldet = gemeldet
        var kontext = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let rueckruf: FSEventStreamCallback = { _, info, anzahl, pfade, merkmale, _ in
            guard let info else { return }
            let wache = Unmanaged<WikiWache>.fromOpaque(info).takeUnretainedValue()
            let liste = Array(unsafeBitCast(pfade, to: NSArray.self).compactMap { $0 as? String }.prefix(anzahl))
            // Hat macOS Ereignisse zusammengefasst oder verloren, oder ist der Ordner selbst betroffen: alles neu lesen.
            let alles = UInt32(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped
                               | kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagRootChanged)
            let neuLesen = (0..<anzahl).contains { merkmale[$0] & alles != 0 }
            wache.empfangen(liste, allesNeu: neuLesen)
        }
        guard let strom = FSEventStreamCreate(nil, rueckruf, &kontext, [self.ordner] as CFArray,
                                              FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.5,
                                              FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes
                                                                       | kFSEventStreamCreateFlagWatchRoot))
        else { return nil }
        self.strom = strom
        FSEventStreamSetDispatchQueue(strom, .main)
        FSEventStreamStart(strom)
    }

    /// Läuft auf der Hauptwarteschlange (`FSEventStreamSetDispatchQueue(.main)`); `""` heißt: alles neu lesen.
    nonisolated private func empfangen(_ pfade: [String], allesNeu: Bool) {
        var relativ = pfade.compactMap { pfad -> String? in
            // Nicht über die Platte auflösen: eine gelöschte Datei gibt es nicht mehr, ihr Pfad bliebe sonst anders geschrieben.
            let rein = Self.einheitlich(pfad)
            if rein == ordner { return "" }
            guard rein.hasPrefix(ordner + "/") else { return nil }
            let rest = String(rein.dropFirst(ordner.count + 1))
            let teile = rest.split(separator: "/")
            // S-082: auch `files/` (für den Suchindex der Dateien); was im privaten Ordner geschieht, meldet die Wache nie.
            let klein = rest.lowercased()
            guard !teile.contains(where: { $0.hasPrefix(".") }), klein != Dateiregeln.privat,
                  !klein.hasPrefix(Dateiregeln.privat + "/") else { return nil }
            return rest
        }
        if allesNeu { relativ.append("") }
        guard !relativ.isEmpty else { return }
        MainActor.assumeIsolated { gemeldet(relativ) }
    }

    /// `/private/tmp/…` und `/tmp/…` (ebenso `/private/var`) sind derselbe Ort; macOS meldet die eine Form.
    nonisolated static func einheitlich(_ pfad: String) -> String {
        var rein = (pfad as NSString).standardizingPath
        for (lang, kurz) in [("/private/tmp", "/tmp"), ("/private/var", "/var")] where rein == lang || rein.hasPrefix(lang + "/") {
            rein = kurz + rein.dropFirst(lang.count)
        }
        return rein
    }

    func stoppen() {
        guard let strom else { return }
        FSEventStreamStop(strom)
        FSEventStreamInvalidate(strom)
        FSEventStreamRelease(strom)
        self.strom = nil
    }

    isolated deinit { stoppen() }
}
