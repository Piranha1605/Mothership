import Foundation
import SQLite3
import Testing
import KIFinderKit

/// The Suchordner of one program, as paths relative to `home` where they lie below it.
private func folders(of program: Program, home: URL, _ environment: [String: String] = [:]) -> [String] {
    ModelSearch.searchFolders(home: home, environment: environment)
        .filter { $0.program == program }
        .map { $0.url.path.replacingOccurrences(of: home.path + "/", with: "~/") }
}

/// The models of one program, as „name (Art)“, sorted.
private func listed(_ result: ScanResult, _ program: Program) -> [String] {
    result.models.filter { $0.program == program }.map { "\($0.name) (\($0.kind.title))" }.sorted()
}

/// A real SQLite database with the table s4nnc (Draw Things) keeps its tensors in, made with SQLite
/// itself and padded with zeros to `size` bytes, as Draw Things leaves its `.ckpt` files.
/// `table` other than "tensors" makes an ordinary SQLite file.
@discardableResult
private func writeSQLite(_ url: URL, table: String = "tensors", size: Int) throws -> URL {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? FileManager.default.removeItem(at: url)
    var db: OpaquePointer?
    #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
    let schema = "CREATE TABLE IF NOT EXISTS \(table) (name TEXT, type INTEGER, format INTEGER, datatype INTEGER, "
        + "dim BLOB, data BLOB, PRIMARY KEY (name))"
    #expect(sqlite3_exec(db, schema, nil, nil, nil) == SQLITE_OK)
    sqlite3_close(db)
    let handle = try FileHandle(forWritingTo: url)
    try handle.truncate(atOffset: UInt64(size))
    try handle.close()
    return url
}

/// Tensor names as the Bild-Programme write them (docs/research/dateiformate.md, „Diffusionsmodelle“).
private let sdxlCheckpoint = [TensorSpec("model.diffusion_model.input_blocks.0.0.weight", "F16", [320, 4, 3, 3]),
                              TensorSpec("conditioner.embedders.0.transformer.text_model.final_layer_norm.weight", "F16", [768])]
private let loraTensors = [TensorSpec("lora_unet_down_blocks_0_attentions_0_proj_in.lora_down.weight", "F16", [8, 320]),
                           TensorSpec("lora_unet_down_blocks_0_attentions_0_proj_in.lora_up.weight", "F16", [320, 8])]
private let vaeTensors = [TensorSpec("decoder.up.0.block.0.conv1.weight", "F32", [128, 256, 3, 3]),
                          TensorSpec("encoder.down.0.block.0.conv1.weight", "F32", [128, 128, 3, 3])]
private let t5Tensors = [TensorSpec("encoder.block.0.layer.0.SelfAttention.k.weight", "F16", [4096, 4096]),
                         TensorSpec("shared.weight", "F16", [32128, 64])]
private let clipTensors = [TensorSpec("text_model.encoder.layers.0.mlp.fc1.weight", "F16", [3072, 768])]
private let controlNetTensors = [TensorSpec("control_model.input_hint_block.0.weight", "F16", [16, 3, 3, 3])]
private let upscalerTensors = [TensorSpec("model.0.weight", "F32", [64, 3, 3, 3])]

@Test("S-011 Ein safetensors mit LoRA-Schlüsseln ergibt Art Zusatz, ein SD-Checkpoint Art Bild")
func loraIsAnAddonAndACheckpointAnImage() throws {
    let home = try makeTempFolder("image-kinds")
    defer { try? FileManager.default.removeItem(at: home) }
    let shared = home.appending(path: "ComfyUI-Shared/models")
    try writeSafetensors(shared.appending(path: "checkpoints/sd_xl_base_1.0.safetensors"), tensors: sdxlCheckpoint)
    // A LoRA by its keys, even in the checkpoints folder.
    try writeSafetensors(shared.appending(path: "checkpoints/pixel-art-xl.safetensors"), tensors: loraTensors)
    let webui = home.appending(path: "stable-diffusion-webui/models")
    try writeSafetensors(webui.appending(path: "Stable-diffusion/realisticVision.safetensors"), tensors: sdxlCheckpoint)
    try writeSafetensors(webui.appending(path: "Lora/detail-tweaker.safetensors"), tensors: loraTensors)
    try writeSafetensors(home.appending(path: ".diffusionbee/downloads/dreamshaper_8.safetensors"), tensors: sdxlCheckpoint)

    let result = ModelSearch.run(home: home, environment: [:])

    #expect(listed(result, .comfyUI) == ["pixel-art-xl – LoRA (Zusatz)", "sd_xl_base_1.0 (Bild)"])
    #expect(listed(result, .automatic1111) == ["detail-tweaker – LoRA (Zusatz)", "realisticVision (Bild)"])
    #expect(listed(result, .diffusionBee) == ["dreamshaper_8 (Bild)"])
}

@Test("S-011 VAE, Text-Encoder, ControlNet und Hochskalierer sind Zusatz mit ihrer Rolle, aus dem Kopf oder dem Ordner")
func imagePartsCarryTheirRole() throws {
    let home = try makeTempFolder("image-roles")
    defer { try? FileManager.default.removeItem(at: home) }
    let shared = home.appending(path: "ComfyUI-Shared/models")
    // From the head, wherever the file lies.
    try writeSafetensors(shared.appending(path: "misc/ae.safetensors"), tensors: vaeTensors)
    try writeSafetensors(shared.appending(path: "misc/t5xxl_fp16.safetensors"), tensors: t5Tensors)
    try writeSafetensors(shared.appending(path: "misc/canny-sdxl.safetensors"), tensors: controlNetTensors)
    // From the folder, when the head says nothing about it.
    try writeSafetensors(shared.appending(path: "clip/clip_l.safetensors"), tensors: clipTensors)
    try writeSafetensors(shared.appending(path: "upscale_models/4x-UltraSharp.safetensors"), tensors: upscalerTensors)
    // A GGUF text model in text_encoders/ serves the image model.
    try writeFile(shared.appending(path: "text_encoders/umt5-xxl-encoder-Q8_0.gguf"),
                  bytes: ggufBytes(pairs: textModelPairs(arch: "t5encoder", name: "Umt5 Xxl", sizeLabel: "5.7B", fileType: 7)), size: 9_000)
    // A diffusion model as GGUF (ComfyUI-GGUF) is an image model.
    try writeFile(shared.appending(path: "unet/flux1-dev-Q4_K_S.gguf"),
                  bytes: ggufBytes(pairs: [("general.architecture", .string("flux"))]), size: 8_000)
    let invoke = home.appending(path: "invokeai/models/sdxl")
    try writeSafetensors(invoke.appending(path: "vae/sdxl-vae-fp16-fix.safetensors"), tensors: upscalerTensors)

    let result = ModelSearch.run(home: home, environment: [:])

    #expect(listed(result, .comfyUI) == [
        "4x-UltraSharp – Hochskalierer (Zusatz)", "Umt5 Xxl – Text-Encoder (Zusatz)", "ae – VAE (Zusatz)",
        "canny-sdxl – ControlNet (Zusatz)", "clip_l – Text-Encoder (Zusatz)", "flux1-dev-Q4_K_S (Bild)",
        "t5xxl_fp16 – Text-Encoder (Zusatz)",
    ])
    // The name says the role already: nothing is added.
    #expect(listed(result, .invokeAI) == ["sdxl-vae-fp16-fix (Zusatz)"])
}

@Test("S-011 Draw Things: SQLite-.ckpt werden erkannt, Namen aus custom.json, Rollen aus Liste und Dateiname")
func drawThingsModelsAreFound() throws {
    let home = try makeTempFolder("drawthings")
    defer { try? FileManager.default.removeItem(at: home) }
    let models = home.appending(path: "Library/Containers/com.liuliu.draw-things/Data/Documents/Models")
    try writeSQLite(models.appending(path: "juggernaut_xl_v9_q6p_q8p.ckpt"), size: 2_000_000)
    try writeSQLite(models.appending(path: "sd_v1.5_f16.ckpt"), size: 1_500_000)
    try writeFile(models.appending(path: "sd_v1.5_f16.ckpt-tensordata"), bytes: [1, 2, 3], size: 500_000)
    try writeSQLite(models.appending(path: "sdxl_vae_v1.0_f16.ckpt"), size: 300_000)
    try writeSQLite(models.appending(path: "clip_vit_l14_f16.ckpt"), size: 200_000)
    try writeSQLite(models.appending(path: "pixel_art_xl_f16.ckpt"), size: 100_000)
    try writeFile(models.appending(path: "custom.json"), bytes: Array(#"""
        [{"name": "Juggernaut XL v9", "file": "juggernaut_xl_v9_q6p_q8p.ckpt", "version": "sdxlBase",
          "autoencoder": "sdxl_vae_v1.0_f16.ckpt", "text_encoder": "clip_vit_l14_f16.ckpt"}]
        """#.utf8))
    try writeFile(models.appending(path: "custom_lora.json"), bytes: Array(#"[{"name": "Pixel Art XL", "file": "pixel_art_xl_f16.ckpt"}]"#.utf8))
    // Draw Things keeps other SQLite files in its container; one without tensors is no model.
    try writeSQLite(models.appending(path: "history.sqlite3"), table: "thumbnails", size: 400_000)

    let result = ModelSearch.run(home: home, environment: [:])
    let drawThings = result.models.filter { $0.program == .drawThings }

    #expect(listed(result, .drawThings) == ["Juggernaut XL v9 (Bild)", "Pixel Art XL – LoRA (Zusatz)",
                                            "clip_vit_l14_f16 – Text-Encoder (Zusatz)", "sd_v1.5_f16 (Bild)",
                                            "sdxl_vae_v1.0_f16 (Zusatz)"])
    #expect(drawThings.allSatisfy { $0.format == .drawThings && $0.format?.title == "Draw Things" })
    let sd = drawThings.first { $0.name == "sd_v1.5_f16" }
    #expect(sd?.size == 2_000_000, "the tensordata file next to it belongs to it")
    #expect(sd?.quantization == "F16")
    #expect(drawThings.first { $0.name == "Juggernaut XL v9" }?.quantization == "6 Bit")
}

@Test("S-011 Ohne Festplattenvollzugriff betritt die Suche den Container von Draw Things nicht")
func protectedContainersWaitForTheAccess() throws {
    let home = try makeTempFolder("drawthings-access")
    defer { try? FileManager.default.removeItem(at: home) }
    try writeSQLite(home.appending(path: "Library/Containers/com.liuliu.draw-things/Data/Documents/Models/sd_v1.5_f16.ckpt"),
                    size: 100_000)
    try writeSafetensors(home.appending(path: "ComfyUI-Shared/models/checkpoints/sd.safetensors"), tensors: sdxlCheckpoint)

    #expect(ModelSearch.run(home: home, environment: [:], searchProtected: false).programs == [.comfyUI])
    #expect(ModelSearch.run(home: home, environment: [:], searchProtected: true).programs == [.drawThings, .comfyUI])
    #expect(DiskAccess.isProtected(home.appending(path: "Library/Containers/x/Data"), home: home))
    #expect(DiskAccess.isProtected(home.appending(path: "Library/Group Containers/group.x"), home: home))
    #expect(!DiskAccess.isProtected(home.appending(path: "Library/Application Support/Comfy Desktop"), home: home))
}

@Test("S-011 Jedes Bild-Programm liefert seine Suchordner; ComfyUI auch den base_path aus extra_models_config.yaml")
func imageProgramsHaveTheirFolders() throws {
    let home = try makeTempFolder("image-folders")
    defer { try? FileManager.default.removeItem(at: home) }
    let legacy = home.appending(path: "Dokumente/ComfyUI")
    try writeFile(home.appending(path: "Library/Application Support/ComfyUI/extra_models_config.yaml"), bytes: Array("""
        # ComfyUI extra_model_paths.yaml for macOS
        comfyui_desktop:
          base_path: '\(legacy.path)'
          is_default: true
          checkpoints: models/checkpoints/
        """.utf8))
    // Sogni Studio's container: KIFinder knows only that its name says Sogni (docs/research).
    try FileManager.default.createDirectory(at: home.appending(path: "Library/Containers/ai.sogni.studio/Data"),
                                            withIntermediateDirectories: true)

    #expect(folders(of: .drawThings, home: home) == ["~/Library/Containers/com.liuliu.draw-things/Data/Documents/Models"])
    #expect(folders(of: .comfyUI, home: home) == ["~/ComfyUI-Shared", "~/ComfyUI/models", "~/Dokumente/ComfyUI/models"])
    #expect(folders(of: .automatic1111, home: home) == ["~/stable-diffusion-webui/models"])
    #expect(folders(of: .forge, home: home) == ["~/stable-diffusion-webui-forge/models"])
    #expect(folders(of: .diffusionBee, home: home) == ["~/.diffusionbee"])
    #expect(folders(of: .invokeAI, home: home) == ["~/invokeai/models"])
    #expect(folders(of: .invokeAI, home: home, ["INVOKEAI_ROOT": "/tmp/invoke"]) == ["/tmp/invoke/models"])
    #expect(folders(of: .mochiDiffusion, home: home) == ["~/MochiDiffusion/models"])
    #expect(folders(of: .sogni, home: home) == ["~/Library/Containers/ai.sogni.studio/Data/Library/Application Support"])
    let fromConfig = ModelSearch.searchFolders(home: home, environment: [:]).first { $0.url.path.hasSuffix("Dokumente/ComfyUI/models") }
    #expect(fromConfig?.note(home: home) == "Aus extra_models_config.yaml")
}

@Test("S-011 Verknüpfte Modellordner werden einmal gezählt")
func linkedModelFoldersCountOnce() throws {
    let home = try makeTempFolder("image-links")
    defer { try? FileManager.default.removeItem(at: home) }
    let shared = home.appending(path: "ComfyUI-Shared/models")
    try writeSafetensors(shared.appending(path: "checkpoints/sd_xl_base_1.0.safetensors"), tensors: sdxlCheckpoint)
    try writeSafetensors(shared.appending(path: "loras/pixel-art-xl.safetensors"), tensors: loraTensors)
    // The old ComfyUI install links its checkpoints to the shared folder; A1111 links its LoRAs there.
    let legacy = home.appending(path: "Dokumente/ComfyUI")
    try writeFile(home.appending(path: "Library/Application Support/ComfyUI/extra_models_config.yaml"),
                  bytes: Array("comfyui_desktop:\n  base_path: \(legacy.path)\n".utf8))
    try FileManager.default.createDirectory(at: legacy.appending(path: "models"), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: legacy.appending(path: "models/checkpoints"),
                                               withDestinationURL: shared.appending(path: "checkpoints"))
    let webui = home.appending(path: "stable-diffusion-webui/models")
    try FileManager.default.createDirectory(at: webui, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: webui.appending(path: "Lora"), withDestinationURL: shared.appending(path: "loras"))

    let result = ModelSearch.run(home: home, environment: [:])

    #expect(listed(result, .comfyUI) == ["pixel-art-xl – LoRA (Zusatz)", "sd_xl_base_1.0 (Bild)"])
    // Under both programs (docs/DECISIONS.md S-003), but its space counts once.
    #expect(listed(result, .automatic1111) == ["pixel-art-xl – LoRA (Zusatz)"])
    let bytes = try [shared.appending(path: "checkpoints/sd_xl_base_1.0.safetensors"), shared.appending(path: "loras/pixel-art-xl.safetensors")]
        .map { try #require(FileManager.default.attributesOfItem(atPath: $0.path)[.size] as? Int64) }
    #expect(result.occupiedBytes == bytes.reduce(0, +))
}

@Test("S-011 Mochi Diffusion und Sogni: ein Ordner mit Core-ML-Paketen ist ein Bild-Modell")
func coreMLFoldersAreOneImageModel() throws {
    let home = try makeTempFolder("mochi")
    defer { try? FileManager.default.removeItem(at: home) }
    let model = home.appending(path: "MochiDiffusion/models/stable-diffusion-2-1_split-einsum_compiled")
    for (part, size) in [("TextEncoder", 3_000), ("Unet", 17_000), ("VAEDecoder", 1_000)] {
        try writeFile(model.appending(path: "\(part).mlmodelc/weights/weight.bin"), bytes: [0], size: size)
        try writeFile(model.appending(path: "\(part).mlmodelc/coremldata.bin"), bytes: [1], size: 100)
    }
    try writeFile(model.appending(path: "vocab.json"), bytes: Array("{}".utf8), size: 200)
    let sogni = home.appending(path: "Library/Containers/ai.sogni.studio/Data/Library/Application Support/Sogni/sd-models/Sogni Artist")
    try writeFile(sogni.appending(path: "Unet.mlmodelc/weights/weight.bin"), bytes: [0], size: 5_000)

    let result = ModelSearch.run(home: home, environment: [:])

    let mochi = result.models.filter { $0.program == .mochiDiffusion }
    #expect(mochi.map(\.name) == ["stable-diffusion-2-1_split-einsum_compiled"])
    #expect(mochi.first?.kind == .image && mochi.first?.format == .coreML)
    #expect(mochi.first?.size == 21_500)
    #expect(listed(result, .sogni) == ["Sogni Artist (Bild)"])
}

@Test("S-011 Ganzen Mac durchsuchen erkennt Draw-Things-Dateien am Kopf, andere SQLite-Dateien nicht")
func wholeMacFindsDrawThingsFiles() throws {
    let root = try makeTempFolder("wholemac-drawthings")
    defer { try? FileManager.default.removeItem(at: root) }
    try writeSQLite(root.appending(path: "Externe Platte/Draw Things/flux_1_schnell_q5p.ckpt"), size: 2_000_000)
    try writeSQLite(root.appending(path: "Projekte/fotos.sqlite"), table: "photos", size: 2_000_000)

    let finds = WholeMacSearch.walk(roots: [root]).finds.map(\.lastPathComponent)

    #expect(finds == ["flux_1_schnell_q5p.ckpt"])
}

@Test("S-011 Ein Modell aus custom.json ist Art Bild, auch wenn sein Dateiname „vae“ enthält")
func drawThingsListedModelsAreImages() throws {
    let home = try makeTempFolder("drawthings-baked-vae")
    defer { try? FileManager.default.removeItem(at: home) }
    let models = home.appending(path: "Library/Containers/com.liuliu.draw-things/Data/Documents/Models")
    try writeSQLite(models.appending(path: "realisticvisionv60b1_v51vae_f16.ckpt"), size: 100_000)
    try writeSQLite(models.appending(path: "dreamshaper_8_vae_f16.ckpt"), size: 100_000)
    try writeFile(models.appending(path: "custom.json"), bytes: Array(#"[{"name": "Dreamshaper 8", "file": "dreamshaper_8_vae_f16.ckpt"}]"#.utf8))

    let result = ModelSearch.run(home: home, environment: [:])

    #expect(listed(result, .drawThings) == ["Dreamshaper 8 (Bild)", "realisticvisionv60b1_v51vae_f16 (Bild)"])
}

@Test("S-011 Im Testlauf zählt ein base_path aus extra_models_config.yaml nur in /tmp")
func configuredFoldersStayInTmpInATestRun() throws {
    let home = try makeTempFolder("comfy-config-tmp")
    defer { try? FileManager.default.removeItem(at: home) }
    try writeFile(home.appending(path: "Library/Application Support/ComfyUI/extra_models_config.yaml"),
                  bytes: Array("a:\n  base_path: /Users/person/ComfyUI\nb:\n  base_path: /tmp/elsewhere/ComfyUI\n".utf8))
    #expect(folders(of: .comfyUI, home: home) == ["~/ComfyUI-Shared", "~/ComfyUI/models", "/tmp/elsewhere/ComfyUI/models"])
}

@Test("S-011 Ohne Zugriff betritt auch ein eigener Ordner über den Containern sie nicht")
func ownFoldersSkipContainersWithoutAccess() throws {
    let home = try makeTempFolder("own-library")
    defer { try? FileManager.default.removeItem(at: home) }
    try writeFile(home.appending(path: "Library/Containers/com.example.app/Data/model.gguf"),
                  bytes: ggufBytes(pairs: textModelPairs(arch: "llama", name: "Im Container", sizeLabel: "1B", fileType: 15)), size: 3_000)
    try writeFile(home.appending(path: "Library/Modelle/frei.gguf"),
                  bytes: ggufBytes(pairs: textModelPairs(arch: "llama", name: "Frei", sizeLabel: "1B", fileType: 15)), size: 3_000)
    var settings = FolderSettings()
    settings.added = [AddedFolder(path: home.appending(path: "Library").path, origin: .person)]

    let without = ModelSearch.run(home: home, environment: [:], settings: settings, searchProtected: false)
    let with = ModelSearch.run(home: home, environment: [:], settings: settings, searchProtected: true)

    #expect(without.models.map(\.name) == ["Frei"])
    #expect(Set(with.models.map(\.name)) == ["Frei", "Im Container"])
}

@Test("S-011 Der Inspektor nennt die Rolle eines Zusatzes, auch wenn der Name sie schon trägt")
func detailsNameTheRole() throws {
    let home = try makeTempFolder("image-role-row")
    defer { try? FileManager.default.removeItem(at: home) }
    try writeSafetensors(home.appending(path: "ComfyUI-Shared/models/vae/sdxl_vae.safetensors"), tensors: vaeTensors)
    let result = ModelSearch.run(home: home, environment: [:])
    let vae = try #require(result.models.first)
    #expect(vae.name == "sdxl_vae")
    #expect(ModelDetails(model: vae, in: result).value("Rolle") == "VAE")
}
