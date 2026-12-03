import Foundation

/// Ollama keeps `manifests/<registry>/<namespace>/<model>/<tag>` (JSON) and
/// `blobs/sha256-<hex>` (no extension). Each manifest is one **Modell**; its name comes
/// from the path, its files are the blobs it lists, and several manifests may list the
/// same blob. Default folder `~/.ollama/models`; OLLAMA_MODELS replaces it.
struct OllamaLocator: ProgramLocator {
    /// S-013: Msty keeps an Ollama store of its own.
    var program = Program.ollama
    var defaultFolders = [".ollama/models"]
    var variables = [FolderVariable("OLLAMA_MODELS")]

    func models(in folder: URL) -> [Model] {
        let manifests = folder.appending(path: "manifests", directoryHint: .isDirectory)
        guard let walk = FileManager.default.enumerator(
            at: manifests, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var models: [Model] = []
        for case let url as URL in walk {
            // registry / namespace / model / tag; deeper folders are no Ollama layout.
            let parts = Array(url.pathComponents.suffix(walk.level))
            if parts.count >= 4 { walk.skipDescendants() }
            guard parts.count == 4, let model = model(manifest: url, parts: parts, blobs: folder.appending(path: "blobs"))
            else { continue }
            models.append(model)
        }
        return models
    }

    /// "llama3.3:70b" for the official library, "namespace/model:tag" and
    /// "hf.co/org/repo:tag" for the rest, as `ollama list` shows them.
    static func name(registry: String, namespace: String, model: String, tag: String) -> String {
        switch (registry, namespace) {
        case ("registry.ollama.ai", "library"): "\(model):\(tag)"
        case ("registry.ollama.ai", _): "\(namespace)/\(model):\(tag)"
        default: "\(registry)/\(namespace)/\(model):\(tag)"
        }
    }

    private struct Manifest: Decodable {
        struct Layer: Decodable {
            let mediaType: String
            let digest: String
        }
        let config: Layer?
        let layers: [Layer]
    }

    private static let modelLayer = "application/vnd.ollama.image.model"
    /// Real manifests are a few kB.
    private static let maxManifestSize = 1 << 20

    private func model(manifest url: URL, parts: [String], blobs: URL) -> Model? {
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values?.isRegularFile == true, (values?.fileSize ?? .max) <= Self.maxManifestSize,
              let data = try? Data(contentsOf: url),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else { return nil }
        let layers = (manifest.config.map { [$0] } ?? []) + manifest.layers
        let files = layers.compactMap { blob(for: $0.digest, in: blobs).flatMap(ModelFile.init(url:)) }
        // Without its weights a manifest is a leftover, not a model.
        guard let weights = manifest.layers.first(where: { $0.mediaType == Self.modelLayer }),
              let location = blob(for: weights.digest, in: blobs),
              files.contains(where: { $0.url == location }) else { return nil }
        return Model(id: url.path,
                     name: Self.name(registry: parts[0], namespace: parts[1], model: parts[2], tag: parts[3]),
                     program: program, files: files, location: location, info: .read(fileAt: location))
    }

    /// `blobs/sha256-<64 hex>` for a digest "sha256:<64 hex>"; nil for anything else,
    /// so a manifest can never point outside the blobs folder.
    private func blob(for digest: String, in blobs: URL) -> URL? {
        let parts = digest.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0] == "sha256", parts[1].count == 64,
              parts[1].allSatisfy(\.isHexDigit) else { return nil }
        return blobs.appending(path: "sha256-\(parts[1])")
    }
}
