import Foundation

/// Draw Things keeps its models as `.ckpt` files in its own format: SQLite databases (s4nnc) with
/// one table `tensors` (name, type, format, datatype, dim, data), sometimes with the data in a
/// `<file>-tensordata` file next to them (docs/research/dateiformate.md, „.ckpt“).
/// KIFinder never opens the database; it reads the SQLite head and its first page, where SQLite
/// keeps the list of tables.
public enum DrawThings {
    /// „SQLite format 3“ and a zero byte: the first 16 bytes of every SQLite database.
    static let sqliteMagic = Array("SQLite format 3\u{0}".utf8)
    /// In the first page's table list the row of the table reads „table“, its name and the name of
    /// the table it belongs to, one after the other: „tabletensorstensors“.
    static let tensorTableRow = Array("tabletensorstensors".utf8)
    /// SQLite pages are at most 64 KB.
    static let maxPageSize = 65_536

    static func isSQLite(prefix: [UInt8]) -> Bool {
        prefix.starts(with: sqliteMagic)
    }

    /// A regular file that starts with the SQLite head.
    static func isSQLite(fileAt url: URL) -> Bool {
        guard ModelFile.regularFile(at: url) != nil, let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: sqliteMagic.count)).map { isSQLite(prefix: Array($0)) } ?? false
    }

    /// What KIFinder knows of a Draw Things file: the format, Bild or a Zusatz with its role, and the
    /// Komprimierungsstufe from the name. The Modellgröße is in no head KIFinder reads.
    static func info(fileName: String, role: AddonRole?) -> ModelFileInfo {
        var info = ModelFileInfo(format: .drawThings, kind: role == nil ? .image : .addon, quantization: quantization(fileName: fileName))
        info.addonRole = role
        return info
    }

    /// A SQLite file whose first page lists the table `tensors`: a Draw Things model anywhere,
    /// also in the external model folder the person can choose.
    static func isTensorStore(fileAt url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 18), head.count == 18, isSQLite(prefix: Array(head)) else { return false }
        // Bytes 16 and 17, big endian; 1 stands for 65 536.
        let size = Int(head[16]) << 8 | Int(head[17])
        let pageSize = size == 1 ? maxPageSize : min(max(size, 512), maxPageSize)
        try? handle.seek(toOffset: 0)
        guard let page = try? handle.read(upToCount: pageSize) else { return false }
        return Array(page).firstRange(of: tensorTableRow) != nil
    }

    /// The **Komprimierungsstufe** from the name Draw Things gives its files: „_f16“ is F16,
    /// „_q6p_q8p“ (6 bit, some layers 8) „6 Bit“.
    static func quantization(fileName: String) -> String? {
        let name = fileName.lowercased()
        if let match = name.firstMatch(of: /_q(\d)p/) { return "\(match.1) Bit" }
        if let match = name.firstMatch(of: /_f(16|32)/) { return "F\(match.1)" }
        return nil
    }

    /// The role of a file from its name, as Draw Things names its downloads; nil for an image model.
    /// Whole words only: a checkpoint with a VAE baked in („…_v51vae_f16“) stays an image model.
    static func role(fileName: String) -> AddonRole? {
        let name = (fileName as NSString).deletingPathExtension.lowercased()
        if name.contains("_lora") { return .lora }
        if name.contains(/(^|_)vae(_|$)/) { return .vae }
        if ["clip_vit", "open_clip", "t5_xxl", "umt5", "_encoder"].contains(where: name.contains) { return .textEncoder }
        if name.contains("controlnet") || name.contains("_control_") { return .controlNet }
        if name.contains("esrgan") || name.contains("upscaler") { return .upscaler }
        return nil
    }
}

/// Draw Things: every `.ckpt` in its Models folder that is SQLite, named as its lists say.
/// `custom.json` names imported models and their VAE and text encoder; `custom_lora.json` and
/// `custom_controlnet.json` name LoRAs and ControlNets (layout from community sources, docs/research).
struct DrawThingsLocator: ProgramLocator {
    let program = Program.drawThings
    let defaultFolders = ["Library/Containers/com.liuliu.draw-things/Data/Documents/Models"]
    let variables: [FolderVariable] = []

    func models(in folder: URL) -> [Model] {
        let lists = Lists(folder: folder)
        return ModelFolder.entries(of: folder).files.compactMap { file -> Model? in
            // In its own folder the SQLite head is enough: the `.ckpt` name and the place say the rest.
            guard file.pathExtension.lowercased() == "ckpt", DrawThings.isSQLite(fileAt: file) else { return nil }
            let name = file.lastPathComponent
            // A model custom.json lists is an image model, whatever its name says.
            let role = lists.models.contains(name) ? nil : lists.roles[name] ?? DrawThings.role(fileName: name)
            let data = file.deletingLastPathComponent().appending(path: name + "-tensordata")
            let files = [file, data].compactMap(ModelFile.init(url:))
            return Model(id: file.path, name: lists.names[name] ?? file.deletingPathExtension().lastPathComponent, program: program,
                         files: files, location: file, info: DrawThings.info(fileName: name, role: role))
        }
    }

    /// Names and roles from the JSON lists next to the models.
    private struct Lists {
        var names: [String: String] = [:]
        var roles: [String: AddonRole] = [:]
        /// The image models custom.json lists.
        var models = Set<String>()

        init(folder: URL) {
            for (list, role) in [("custom.json", nil), ("custom_lora.json", AddonRole.lora), ("custom_controlnet.json", .controlNet)] {
                for entry in Self.entries(folder.appending(path: list)) {
                    guard let file = entry["file"] as? String else { continue }
                    if let name = entry["name"] as? String, !name.isEmpty { names[file] = name }
                    if let role { roles[file] = role } else { models.insert(file) }
                    if let vae = entry["autoencoder"] as? String { roles[vae] = .vae }
                    for key in ["text_encoder", "clip_encoder"] {
                        if let encoder = entry[key] as? String { roles[encoder] = .textEncoder }
                    }
                }
            }
        }

        private static func entries(_ url: URL) -> [[String: Any]] {
            guard let info = ModelFile.regularFile(at: url), info.st_size <= ModelConfig.maxFileSize,
                  let data = try? Data(contentsOf: url) else { return [] }
            return (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
        }
    }
}
