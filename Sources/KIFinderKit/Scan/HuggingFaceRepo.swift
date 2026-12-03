import Foundation

/// One repo in a Hugging Face cache, `models--<org>--<name>/`, as huggingface_hub, transformers,
/// mlx-lm, diffusers and llama.cpp (`-hf`) leave it:
///   refs/main                 the commit of the current snapshot
///   snapshots/<commit>/<path> relative links to ../../blobs/<hash> (or the files themselves
///                             with HF_HUB_DISABLE_SYMLINKS)
///   blobs/<hash>              the data; since huggingface_hub 2 often a link into the
///                             shared `hub/blobs/<prefix>/<hash>` store
/// The repo is one **Modell** named "org/name". Its files are everything its snapshots and
/// blobs lead to, links resolved, each piece of data once (several snapshots share blobs,
/// several repos share the store). A repo without weights (only configuration) is none.
enum HuggingFaceRepo {
    static let prefix = "models--"

    /// "mlx-community/Qwen3-4B-4bit" for `models--mlx-community--Qwen3-4B-4bit`.
    static func name(of folder: URL) -> String {
        String(folder.lastPathComponent.dropFirst(prefix.count)).replacingOccurrences(of: "--", with: "/")
    }

    /// `name` replaces "org/name" for the same layout under other folder names (S-013: RamaLama, ModelScope).
    static func model(at repo: URL, program: Program, name: String? = nil) -> Model? {
        let snapshots = ModelFolder.entries(of: repo.appending(path: "snapshots")).folders
        guard let current = currentSnapshot(of: repo, in: snapshots) else { return nil }
        let weights = { (snapshot: URL) in
            ModelFolder.files(below: snapshot).filter { FileFormat.detect(fileAt: $0) != nil }
        }
        // The current snapshot, or the first other one that has weights.
        guard let chosen = ([current] + snapshots).lazy.map({ (folder: $0, weights: weights($0)) })
            .first(where: { !$0.weights.isEmpty }) else { return nil }
        // Real paths, so the same data reached through a snapshot link and a blob is one file.
        let files = (snapshots + [repo.appending(path: "blobs")])
            .flatMap(ModelFolder.files(below:))
            .map { $0.resolvingSymlinksInPath() }
        return ModelFolder.folderModel(repo, name: name ?? self.name(of: repo), files: files, weights: chosen.weights,
                                       program: program, infoFolder: chosen.folder)
    }

    /// The snapshot `refs/main` names, else the newest one.
    private static func currentSnapshot(of repo: URL, in snapshots: [URL]) -> URL? {
        let refFile = repo.appending(path: "refs/main")
        // Only a small regular file: a pipe there would block the search, a huge file waste it.
        let ref = ModelFile.regularFile(at: refFile)
            .flatMap { $0.st_size <= 256 ? try? String(contentsOf: refFile, encoding: .utf8) : nil }
        let commit = ref?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let named = snapshots.first(where: { $0.lastPathComponent == commit }) { return named }
        return snapshots.max {
            let dates = [$0, $1].map { (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
            return dates[0] < dates[1]
        }
    }
}
