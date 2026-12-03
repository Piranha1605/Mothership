import Foundation
import Testing
import KIFinderKit

/// The paths of `urls` below `root`, as „a/b.gguf“.
private func relative(_ urls: [URL], to root: URL) -> Set<String> {
    Set(urls.map { $0.path.replacingOccurrences(of: root.path + "/", with: "") })
}

private let twoMegabytes = 2_000_000

@Test("S-009 Eine Datei mit .bin-Endung, aber GGUF-Kopf wird erkannt; eine ZIP ohne Modellinhalt nicht")
func wholeMacFindsGGUFByItsHeadNotByItsName() throws {
    let root = try makeTempFolder("wholemac-head")
    defer { try? FileManager.default.removeItem(at: root) }
    let head = ggufBytes(pairs: textModelPairs(arch: "phi3", name: "Phi 3 Mini", sizeLabel: "4B", fileType: 15))
    try writeFile(root.appending(path: "Projekte/alt/.versteckt/phi-3-mini.bin"), bytes: head, size: twoMegabytes)
    // A zip archive: "PK\3\4", then a first entry that is no model.
    try writeFile(root.appending(path: "Projekte/Archiv/fotos.zip"), bytes: Array("PK\u{3}\u{4}".utf8) + Array(repeating: 0, count: 26)
                  + Array("urlaub/bild-001.jpg".utf8), size: twoMegabytes)

    let outcome = WholeMacSearch.walk(roots: [root])

    #expect(relative(outcome.finds, to: root) == ["Projekte/alt/.versteckt/phi-3-mini.bin"])
}

@Test("S-009 Funde in einem neuen Ordner ergeben genau einen neuen Suchordner; Funde in bekannten Ordnern keinen")
func wholeMacAddsOneFolderPerNewPlaceAndNoneForKnownOnes() throws {
    let home = try makeTempFolder("wholemac-folders")
    defer { try? FileManager.default.removeItem(at: home) }
    let pairs = textModelPairs(arch: "llama", name: "Mistral Nemo", sizeLabel: "12B", fileType: 15)
    let platte = home.appending(path: "Externe Platte/KI")
    let finds = [
        try writeFile(platte.appending(path: "Mistral-Nemo-Q4_K_M-00001-of-00002.gguf"), bytes: ggufBytes(pairs: pairs), size: twoMegabytes),
        try writeFile(platte.appending(path: "Mistral-Nemo-Q4_K_M-00002-of-00002.gguf"), bytes: ggufBytes(pairs: []), size: twoMegabytes),
        try writeFile(platte.appending(path: "phi-4.gguf"), bytes: ggufBytes(pairs: pairs), size: twoMegabytes),
        // Below a program's Suchordner: known already.
        try writeFile(home.appending(path: ".lmstudio/models/bartowski/x/x.gguf"), bytes: ggufBytes(pairs: pairs), size: twoMegabytes),
    ]
    let known = ModelSearch.searchFolders(home: home, environment: [:])

    let folders = WholeMacSearch.newFolders(for: finds, known: known)

    #expect(folders.map(\.path) == [platte.path])
}

@Test("S-009 Zu kleine Dateien, Papierkorb, App-Pakete und bekannte Suchordner werden übersprungen; Ordner ohne Zugriff werden gezählt")
func wholeMacSkipsWhatItMustAndCountsLockedFolders() throws {
    let root = try makeTempFolder("wholemac-skip")
    let locked = root.appending(path: "Gesperrt")
    defer { chmod(locked.path, 0o755); try? FileManager.default.removeItem(at: root) }
    let head = ggufBytes(pairs: textModelPairs(arch: "llama", name: "X", sizeLabel: "1B", fileType: 15))
    try writeFile(root.appending(path: "Projekte/gross.gguf"), bytes: head, size: twoMegabytes)
    try writeFile(root.appending(path: "Projekte/klein.gguf"), bytes: head, size: 200_000)
    try writeFile(root.appending(path: ".Trash/alt.gguf"), bytes: head, size: twoMegabytes)
    try writeFile(root.appending(path: "Werkzeug.app/Contents/Resources/eingebaut.gguf"), bytes: head, size: twoMegabytes)
    try writeFile(root.appending(path: "Bekannt/schon-da.gguf"), bytes: head, size: twoMegabytes)
    try writeFile(locked.appending(path: "geheim.gguf"), bytes: head, size: twoMegabytes)
    chmod(locked.path, 0)

    let outcome = WholeMacSearch.walk(roots: [root], skipping: [root.appending(path: "Bekannt")])

    #expect(relative(outcome.finds, to: root) == ["Projekte/gross.gguf"] && outcome.unreadableFolders == 1 && !outcome.stopped)
}

@Test("S-009 Stopp beendet die Suche sofort und behält, was sie bis dahin fand")
func wholeMacStopsWhenAsked() throws {
    let root = try makeTempFolder("wholemac-stop")
    defer { try? FileManager.default.removeItem(at: root) }
    try writeFile(root.appending(path: "a/modell.gguf"), bytes: ggufBytes(pairs: []), size: twoMegabytes)

    let outcome = WholeMacSearch.walk(roots: [root], shouldStop: { true })

    #expect(outcome.stopped && outcome.finds.isEmpty)
}

@Test("S-009 Ein entfernter Fundordner kommt bei der nächsten Ganze-Mac-Suche nicht wieder; von Hand hinzufügen geht")
func removedFoundFolderStaysAway() throws {
    let home = try makeTempFolder("wholemac-dismissed")
    defer { try? FileManager.default.removeItem(at: home) }
    let found = home.appending(path: "Externe Platte/KI")
    let file = try writeFile(found.appending(path: "phi-4.gguf"), bytes: ggufBytes(pairs: []), size: twoMegabytes)
    let known = ModelSearch.searchFolders(home: home, environment: [:])
    var settings = FolderSettings()
    settings.add(found, origin: .wholeMacSearch, besides: known)
    settings.remove(key: found.path)
    let file2 = home.appending(path: "Einstellungen/Suchordner.json")
    try settings.save(to: file2)
    var loaded = FolderSettings.load(from: file2)

    let foundAgain = WholeMacSearch.newFolders(for: [file], known: known, dismissed: loaded.dismissed)
    let addedAgain = loaded.add(found, origin: .wholeMacSearch, besides: known)
    let addedByHand = loaded.add(found, origin: .person, besides: known)

    #expect(foundAgain.isEmpty && !addedAgain && addedByHand && loaded.dismissed.isEmpty)
}

@Test("S-009 Ein abgeschalteter Suchordner bleibt bei „Ganzen Mac durchsuchen“ aus: kein neuer Fundordner, sein Modell nicht unter „Sonstige“")
func switchedOffFolderStaysOffInWholeMacSearch() throws {
    let home = try makeTempFolder("wholemac-off")
    defer { try? FileManager.default.removeItem(at: home) }
    let head = ggufBytes(pairs: textModelPairs(arch: "llama", name: "Llama 3.2 3B Instruct", sizeLabel: "3B", fileType: 15))
    try writeFile(home.appending(path: "Library/Caches/llama.cpp/Llama-3.2-3B-Instruct-Q4_K_M.gguf"), bytes: head, size: twoMegabytes)
    let newFile = try writeFile(home.appending(path: "Externe Platte/KI/phi-4.gguf"), bytes: head, size: twoMegabytes)
    var settings = FolderSettings()
    let llama = try #require(ModelSearch.searchFolders(home: home, environment: [:]).first { $0.program == .llamaCpp })
    settings.setOn(false, key: llama.key)
    let known = ModelSearch.searchFolders(home: home, environment: [:], settings: settings)

    let outcome = WholeMacSearch.walk(roots: [home], skipping: known.map(\.url))
    let folders = WholeMacSearch.newFolders(for: outcome.finds, known: known)
    let models = ModelSearch.run(home: home, environment: [:], settings: settings).models

    #expect(outcome.finds.map(\.path) == [newFile.path] && folders.map(\.path) == [newFile.deletingLastPathComponent().path]
            && !models.contains { $0.program == .llamaCpp || $0.name == "Llama 3.2 3B Instruct" })
}

@Test("S-009 Im Testlauf durchsucht „Ganzen Mac durchsuchen“ nur den Testordner in /tmp, nie / oder /Volumes")
func wholeMacRootsStayInTmpInTestRuns() {
    let home = URL(fileURLWithPath: "/Users/someone")
    let volumes = { [URL(fileURLWithPath: "/"), URL(fileURLWithPath: "/Volumes/Platte")] }

    let test = SearchHome.wholeMacRoots(environment: ["APP_STORE": "/tmp/x.store", "APP_HOME": "/tmp/KIFinder-x-home"], home: home, volumes: volumes)
    let wrongHome = SearchHome.wholeMacRoots(environment: ["APP_HOME": "/Users/someone"], home: home, volumes: volumes)
    let normal = SearchHome.wholeMacRoots(environment: [:], home: home, volumes: volumes)

    #expect(test.map(\.path) == ["/tmp/KIFinder-x-home"] && wrongHome.map(\.path) == [SearchHome.fallback.path]
            && normal.map(\.path) == ["/", "/Volumes/Platte"])
}

@Test("S-009 Die Meldung am Ende nennt die neuen Modelle und die Ordner ohne Zugriff")
func wholeMacSummaryWords() {
    let three = WholeMacSummary(newModels: 3, unreadableFolders: 4, stopped: false)
    let one = WholeMacSummary(newModels: 1, unreadableFolders: 1, stopped: false)
    let none = WholeMacSummary(newModels: 0, unreadableFolders: 0, stopped: false)
    let stopped = WholeMacSummary(newModels: 0, unreadableFolders: 0, stopped: true)

    #expect([three.message, three.detail, one.message, one.detail, none.message, none.detail, stopped.message]
            == ["3 neue Modelle gefunden", "4 Ordner ohne Zugriff übersprungen", "1 neues Modell gefunden",
                "1 Ordner ohne Zugriff übersprungen", "Keine neuen Modelle gefunden", nil,
                "Gestoppt: keine neuen Modelle gefunden"])
}

@Test("S-009 Der Fortschritt zeigt den Ordner mit „~“ und die Zahl der Funde")
func wholeMacProgressWords() {
    let home = URL(fileURLWithPath: "/Users/someone")

    let many = WholeMacSearch.Progress(folder: home.appending(path: "Projekte/alt"), finds: 12).text(home: home)
    let one = WholeMacSearch.Progress(folder: URL(fileURLWithPath: "/Volumes/Platte"), finds: 1).text(home: home)

    #expect([many, one] == ["Durchsuche ~/Projekte/alt … (12 Funde)", "Durchsuche /Volumes/Platte … (1 Fund)"])
}

/// A llamafile as llamafile 0.8 builds it: the APE program start, then a zip whose stored
/// `.gguf` entry holds the weights; ZIP64 is left out, the file is small. `entry` names the entry. Also used by S-013.
func llamafileBytes(entry: String, gguf: [UInt8], programSize: Int) -> [UInt8] {
    var bytes = Array("MZqFpD='\n".utf8)
    bytes += Array(repeating: 0, count: programSize - bytes.count)
    func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { bytes += $0 } }
    func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { bytes += $0 } }
    let name = Array(entry.utf8)
    let local = bytes.count
    u32(0x0403_4b50); u16(20); u16(0); u16(0); u16(0); u16(0); u32(0); u32(gguf.count); u32(gguf.count)
    u16(name.count); u16(0); bytes += name; bytes += gguf
    let central = bytes.count
    u32(0x0201_4b50); u16(20); u16(20); u16(0); u16(0); u16(0); u16(0); u32(0); u32(gguf.count); u32(gguf.count)
    u16(name.count); u16(0); u16(0); u16(0); u16(0); u32(0); u32(local); bytes += name
    let size = bytes.count - central
    u32(0x0605_4b50); u16(0); u16(0); u16(1); u16(1); u32(size); u32(central); u16(0)
    return bytes
}

@Test("S-009 Ein llamafile mit eingebetteten GGUF-Gewichten wird erkannt und gelesen; ein llamafile-Programm ohne Modell nicht")
func wholeMacFindsLlamafiles() throws {
    let root = try makeTempFolder("wholemac-llamafile")
    defer { try? FileManager.default.removeItem(at: root) }
    let gguf = ggufBytes(pairs: textModelPairs(arch: "llama", name: "TinyLlama 1.1B Chat", sizeLabel: "1.1B", fileType: 7))
    let model = try writeFile(root.appending(path: "Werkzeuge/TinyLlama-1.1B-Chat.llamafile"),
                              bytes: llamafileBytes(entry: "tinyllama.Q8_0.gguf", gguf: gguf, programSize: 1_200_000))
    try writeFile(root.appending(path: "Werkzeuge/llamafile-0.8.17"),
                  bytes: llamafileBytes(entry: ".args", gguf: Array("-m\nmodel.gguf\n".utf8), programSize: 1_200_000))

    let outcome = WholeMacSearch.walk(roots: [root])
    let info = ModelFileInfo.read(fileAt: model)

    #expect(relative(outcome.finds, to: root) == ["Werkzeuge/TinyLlama-1.1B-Chat.llamafile"]
            && info.format == .llamafile && info.name == "TinyLlama 1.1B Chat" && info.quantization == "Q8_0")
}

@Test("1.0.1 „Ganzen Mac durchsuchen“ übergeht die temporären Ordner eines Volumes (private/tmp, private/var), nicht Library/Caches")
func wholeMacSkipsTemporaryFoldersOfAVolume() throws {
    // The root stands for a volume: a tree with /private/tmp and /private/var beside real folders,
    // as on the start volume, where the test homes of the checks lie in /private/tmp.
    let volume = try makeTempFolder("wholemac-temp")
    defer { try? FileManager.default.removeItem(at: volume) }
    let head = ggufBytes(pairs: textModelPairs(arch: "phi3", name: "Phi 4", sizeLabel: "14B", fileType: 15))
    try writeFile(volume.appending(path: "private/tmp/KIFinder-click-home/Externe Platte/KI/phi-4.gguf"), bytes: head, size: twoMegabytes)
    try writeFile(volume.appending(path: "private/var/folders/ab/xyz/T/KIFinder-x/jan-nano.gguf"), bytes: head, size: twoMegabytes)
    try writeFile(volume.appending(path: "Users/p/Library/Caches/llama.cpp/llama.gguf"), bytes: head, size: twoMegabytes)
    try writeFile(volume.appending(path: "Users/p/Projekte/mistral.gguf"), bytes: head, size: twoMegabytes)

    let outcome = WholeMacSearch.walk(roots: [volume])

    #expect(relative(outcome.finds, to: volume) == ["Users/p/Library/Caches/llama.cpp/llama.gguf", "Users/p/Projekte/mistral.gguf"])
}

@Test("1.0.1 Temporär sind /tmp, /private/tmp, /private/var (mit /var/folders) und der temporäre Ordner, auch auf anderen Volumes; Library/Caches nicht")
func temporaryLocationsOnTheRealDisk() {
    let temporaryDirectory = FileManager.default.temporaryDirectory.appending(path: "KIFinder-x").path
    let temporary = ["/tmp/KIFinder-click-home/Externe Platte", "/private/tmp/KIFinder-snap-home", "/private/var/folders/ab/xyz/T/x",
                     "/var/folders/ab/xyz/T/x", temporaryDirectory, "/Volumes/Platte/private/tmp/x", "/private/tmp"]
    let lasting = ["/Users/p/Library/Caches/llama.cpp", "/Users/p/Projekte/tmp", "/Volumes/Platte/KI", "/Volumes/private/tmp",
                   "/private/etc", "/Users/p/private/tmp/x"]

    #expect(temporary.filter { !WholeMacSearch.isTemporary($0) } == [] && lasting.filter(WholeMacSearch.isTemporary) == [])
    let start = WholeMacSearch.temporaryFolders(of: URL(fileURLWithPath: "/"))
    #expect(start.isSuperset(of: ["/private/tmp", "/private/var"])
            && WholeMacSearch.temporaryFolders(of: URL(fileURLWithPath: "/Volumes/Platte")).contains("/Volumes/Platte/private/tmp"))
}

@Test("1.0.1 Liegt die Wurzel selbst in einem temporären Ordner (Testordner in /tmp), findet die Suche ihre Modelle weiter")
func wholeMacStillWalksARootInATemporaryFolder() throws {
    let inTmp = try makeTempFolder("wholemac-root-in-tmp")
    let inTemporaryDirectory = FileManager.default.temporaryDirectory.appending(path: "KIFinder-unit-root-\(getpid())")
    defer { try? FileManager.default.removeItem(at: inTmp); try? FileManager.default.removeItem(at: inTemporaryDirectory) }
    let head = ggufBytes(pairs: textModelPairs(arch: "llama", name: "X", sizeLabel: "1B", fileType: 15))
    try writeFile(inTmp.appending(path: "Projekte/alt/a.gguf"), bytes: head, size: twoMegabytes)
    try writeFile(inTemporaryDirectory.appending(path: "Projekte/b.gguf"), bytes: head, size: twoMegabytes)

    let outcome = WholeMacSearch.walk(roots: [inTmp, inTemporaryDirectory])

    #expect(outcome.finds.map(\.lastPathComponent) == ["a.gguf", "b.gguf"])
}
