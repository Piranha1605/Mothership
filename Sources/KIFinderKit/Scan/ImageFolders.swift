import Foundation

/// The **Bild-Programme** sort their files into folders by what they do: ComfyUI `checkpoints/`,
/// `loras/`, `vae/`, `text_encoders/` …, Automatic1111 and Forge `Stable-diffusion/`, `Lora/`, `VAE/`,
/// `ESRGAN/` …, InvokeAI `main/`, `lora/`, `vae/` … (docs/research/anbieter-und-speicherorte.md).
/// The folder says what a file is when its head does not: a text encoder looks like any text model,
/// an upscaler like any network.
enum ImageFolders {
    /// What a typed folder holds.
    enum Role: Equatable {
        case image
        case addon(AddonRole)
    }

    /// Folder names, lower case, and what the files in them are.
    static let roles: [String: Role] = [
        "checkpoints": .image, "stable-diffusion": .image, "diffusion_models": .image, "unet": .image,
        "main": .image, "diffusers": .image,
        "loras": .addon(.lora), "lora": .addon(.lora), "lycoris": .addon(.lora),
        "vae": .addon(.vae), "vae_approx": .addon(.vae),
        "text_encoders": .addon(.textEncoder), "text_encoder": .addon(.textEncoder), "clip": .addon(.textEncoder),
        "t5_encoder": .addon(.textEncoder), "clip_embed": .addon(.textEncoder),
        "controlnet": .addon(.controlNet), "t2i_adapter": .addon(.controlNet),
        "upscale_models": .addon(.upscaler), "esrgan": .addon(.upscaler), "realesrgan": .addon(.upscaler),
        "swinir": .addon(.upscaler), "ldsr": .addon(.upscaler),
    ]

    /// The role of the nearest folder above `file`, below `root`, that has one.
    static func role(of file: URL, below root: URL) -> Role? {
        let parts = file.deletingLastPathComponent().pathComponents.dropFirst(root.pathComponents.count)
        return parts.reversed().lazy.compactMap { roles[$0.lowercased()] }.first
    }

    /// What the head says wins when it is sure: a LoRA, an image model, or a part it recognised
    /// (VAE, text encoder, ControlNet). Otherwise the folder decides; without one, the head.
    static func adjust(_ info: ModelFileInfo, file: URL, root: URL) -> ModelFileInfo {
        if info.kind == .image || (info.kind == .addon && info.addonRole != nil) { return info }
        guard let role = role(of: file, below: root) else { return info }
        var adjusted = info
        switch role {
        case .image:
            adjusted.kind = .image
            adjusted.addonRole = nil
        case .addon(let addon):
            adjusted.kind = .addon
            adjusted.addonRole = addon
        }
        return adjusted
    }
}

/// ComfyUI: the shared folder of Comfy Desktop (`~/ComfyUI-Shared`), a manual install (`~/ComfyUI/models`,
/// unconfirmed), and the `base_path` of every older Comfy Desktop install its `extra_models_config.yaml` names.
struct ComfyUILocator: ProgramLocator {
    let program = Program.comfyUI
    let defaultFolders = ["ComfyUI-Shared", "ComfyUI/models"]
    let variables: [FolderVariable] = []
    /// The settings files that name older installs, below the home folder.
    static let configFiles = ["Library/Application Support/ComfyUI/extra_models_config.yaml",
                              "Library/Application Support/Comfy Desktop/extra_models_config.yaml"]

    func models(in folder: URL) -> [Model] {
        ModelFolder.models(in: folder, program: program, layout: .images)
    }

    func sourcedFolders(home: URL, environment: [String: String]) -> [(url: URL, source: SearchFolder.Source)] {
        var folders = defaultFolders.map { (url: home.appending(path: $0, directoryHint: .isDirectory), source: SearchFolder.Source.standard) }
        for file in Self.configFiles {
            for base in Self.basePaths(in: home.appending(path: file), home: home) {
                let models = base.appending(path: "models", directoryHint: .isDirectory)
                if !folders.contains(where: { $0.url.standardized.path == models.standardized.path }) {
                    folders.append((models, .configured("extra_models_config.yaml")))
                }
            }
        }
        return folders
    }

    /// Every `base_path:` in the YAML file, quotes and „~/“ read; a relative path counts as none, and in a
    /// test run one outside /tmp (`SearchHome.configuredFolder`). Only these lines are read, never the whole YAML.
    static func basePaths(in file: URL, home: URL) -> [URL] {
        guard let info = ModelFile.regularFile(at: file), info.st_size <= ModelConfig.maxFileSize,
              let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).compactMap { line -> URL? in
            guard let match = line.wholeMatch(of: /\s*base_path:\s*(.+?)\s*/) else { return nil }
            var value = String(match.1)
            if let quote = value.first, quote == "'" || quote == "\"", value.count >= 2, value.last == quote {
                value = String(value.dropFirst().dropLast())
            }
            return SearchHome.configuredFolder(value, home: home)
        }
    }
}

/// Sogni Studio, an App Store app: a folder per model (Core ML) in `sd-models` in its container. Its
/// bundle ID is not known (docs/research), so its folder is the Application Support folder of every
/// container whose name says „sogni“. Listing the names of the containers asks nothing of macOS;
/// looking into one needs the **Festplattenvollzugriff** (`DiskAccess.isProtected`).
struct SogniLocator: ProgramLocator {
    let program = Program.sogni
    let defaultFolders: [String] = []
    let variables: [FolderVariable] = []

    func models(in folder: URL) -> [Model] {
        ModelFolder.models(in: folder, program: program, layout: .images)
    }

    func sourcedFolders(home: URL, environment: [String: String]) -> [(url: URL, source: SearchFolder.Source)] {
        let containers = home.appending(path: "Library/Containers")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: containers.path)) ?? []
        return names.sorted().filter { $0.localizedCaseInsensitiveContains("sogni") }.map {
            (containers.appending(path: "\($0)/Data/Library/Application Support", directoryHint: .isDirectory), .standard)
        }
    }
}
