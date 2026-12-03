import Foundation
import KIFinderKit
import SQLite3

/// S-011: the Bild-Programme for test runs, laid out as each program leaves its models
/// (docs/research/anbieter-und-speicherorte.md, 1c; tensor names from docs/research/dateiformate.md).
/// Large files are sparse. ComfyUI's old install links its checkpoints to the shared folder, and
/// Automatic1111 links its LoRAs there: those models appear once per program and count once.
extension ModellFixture {
    /// What the self-test expects per program, written by hand: „Name (Art)“, sorted.
    static let imageModels: [(program: Program, models: [String])] = [
        (.drawThings, ["Juggernaut XL v9 (Bild)", "Pixel Art XL – LoRA (Zusatz)", "clip_vit_l14_f16 – Text-Encoder (Zusatz)",
                       "flux_1_schnell_q5p (Bild)", "open_clip_vit_bigg14_f16 – Text-Encoder (Zusatz)",
                       "sdxl_vae_v1.0_f16 (Zusatz)", "t5_xxl_encoder_q6p – Text-Encoder (Zusatz)"]),
        (.comfyUI, ["4x-UltraSharp – Hochskalierer (Zusatz)", "ae – VAE (Zusatz)", "clip_l – Text-Encoder (Zusatz)",
                    "controlnet-canny-sdxl-1.0 (Zusatz)", "flux1-dev-fp8 (Bild)", "pixel-art-xl – LoRA (Zusatz)",
                    "sd_xl_base_1.0 (Bild)", "t5xxl_fp8_e4m3fn – Text-Encoder (Zusatz)"]),
        (.automatic1111, ["pixel-art-xl – LoRA (Zusatz)", "realisticVisionV60B1_v51VAE (Bild)", "vae-ft-mse-840000-ema-pruned (Zusatz)"]),
        (.forge, ["ponyDiffusionV6XL (Bild)"]),
        (.diffusionBee, ["dreamshaper_8 (Bild)"]),
        (.invokeAI, ["add-detail-xl – LoRA (Zusatz)", "sdxl/main/juggernaut-xl-v9 (Bild)"]),
        (.mochiDiffusion, ["stable-diffusion-2-1_split-einsum_compiled (Bild)"]),
        (.sogni, ["Sogni Artist v1 (Bild)"]),
    ]
    /// Bytes the image models add to „Belegt“, each file once (the linked folders bring nothing new).
    /// Written by hand from the sizes below, heads included.
    static let imageBytes: Int64 = 68_638_383_199   // "68,6 GB"
    /// The Draw Things container in the test home; it stands for the App Store app.
    static let drawThingsModels = "Library/Containers/com.liuliu.draw-things/Data/Documents/Models"
    /// Sogni's bundle ID is not known (docs/research): any container whose name says Sogni counts.
    static let sogniModels = "Library/Containers/ai.sogni.studio/Data/Library/Application Support/Sogni/sd-models"

    static func seedImagePrograms(home: URL) {
        guard ModelleTestModus.isOn, SearchHome.isInTmp(home) else { return }
        seedDrawThings(home.appending(path: drawThingsModels))

        let shared = home.appending(path: "ComfyUI-Shared/models")
        tensors(shared, "checkpoints/flux1-dev-fp8.safetensors", "double_blocks.0.img_attn.qkv.weight", 8_623_000_000)
        tensors(shared, "checkpoints/sd_xl_base_1.0.safetensors", "model.diffusion_model.input_blocks.0.0.weight", 3_470_000_000)
        tensors(shared, "loras/pixel-art-xl.safetensors", "lora_unet_down_blocks_0_attentions_0_proj_in.lora_down.weight", 85_000_000)
        tensors(shared, "vae/ae.safetensors", "decoder.up.0.block.0.conv1.weight", 41_900_000, also: "encoder.down.0.block.0.conv1.weight")
        tensors(shared, "text_encoders/t5xxl_fp8_e4m3fn.safetensors", "encoder.block.0.layer.0.SelfAttention.k.weight", 2_445_000_000)
        tensors(shared, "clip/clip_l.safetensors", "text_model.encoder.layers.0.mlp.fc1.weight", 123_000_000)
        tensors(shared, "controlnet/controlnet-canny-sdxl-1.0.safetensors", "control_model.input_hint_block.0.weight", 1_250_000_000)
        tensors(shared, "upscale_models/4x-UltraSharp.safetensors", "model.0.weight", 33_500_000)
        // The old Comfy Desktop install names its folder in extra_models_config.yaml and links its checkpoints.
        let legacy = home.appending(path: "Documents/ComfyUI")
        save(home.appending(path: "Library/Application Support/ComfyUI/extra_models_config.yaml"), Data("""
            # ComfyUI extra_model_paths.yaml for macOS
            comfyui_desktop:
              base_path: \(legacy.path)
              is_default: true
              checkpoints: models/checkpoints/
            """.utf8), size: nil)
        link(legacy.appending(path: "models/checkpoints"), to: shared.appending(path: "checkpoints"))

        let webui = home.appending(path: "stable-diffusion-webui/models")
        tensors(webui, "Stable-diffusion/realisticVisionV60B1_v51VAE.safetensors", "model.diffusion_model.input_blocks.0.0.weight", 1_065_000_000)
        tensors(webui, "VAE/vae-ft-mse-840000-ema-pruned.safetensors", "decoder.up.0.block.0.conv1.weight", 41_850_000,
                also: "encoder.down.0.block.0.conv1.weight")
        link(webui.appending(path: "Lora"), to: shared.appending(path: "loras"))
        tensors(home.appending(path: "stable-diffusion-webui-forge/models"), "Stable-diffusion/ponyDiffusionV6XL.safetensors",
                "model.diffusion_model.input_blocks.0.0.weight", 3_470_000_000)
        tensors(home.appending(path: ".diffusionbee"), "downloads/dreamshaper_8.safetensors", "model.diffusion_model.input_blocks.0.0.weight", 1_065_000_000)

        let invoke = home.appending(path: "invokeai/models/sdxl")
        let pipeline = invoke.appending(path: "main/juggernaut-xl-v9")
        save(pipeline.appending(path: "model_index.json"), jsonData(["_class_name": "StableDiffusionXLPipeline"]), size: nil)
        save(pipeline.appending(path: "unet/config.json"), jsonData(["_class_name": "UNet2DConditionModel"]), size: nil)
        tensors(pipeline, "unet/diffusion_pytorch_model.fp16.safetensors", "conv_in.weight", 2_567_000_000)
        tensors(pipeline, "vae/diffusion_pytorch_model.fp16.safetensors", "encoder.conv_in.weight", 83_650_000)
        tensors(pipeline, "text_encoder/model.fp16.safetensors", "text_model.embeddings.token_embedding.weight", 123_000_000)
        tensors(invoke, "lora/add-detail-xl.safetensors", "lora_unet_down_blocks_0_attentions_0_proj_in.lora_down.weight", 57_000_000)

        // Core ML packages: one folder per model (Mochi Diffusion, Sogni).
        let mochi = home.appending(path: "MochiDiffusion/models/stable-diffusion-2-1_split-einsum_compiled")
        for (part, size) in [("TextEncoder", 681_000_000), ("Unet", 1_730_000_000), ("VAEDecoder", 99_000_000), ("VAEEncoder", 68_000_000)] {
            coreML(mochi.appending(path: "\(part).mlmodelc"), size)
        }
        save(mochi.appending(path: "vocab.json"), Data("{}".utf8), size: 1_060_000)
        coreML(home.appending(path: "\(sogniModels)/Sogni Artist v1/Unet.mlmodelc"), 1_720_000_000)
    }

    /// Draw Things: its own SQLite `.ckpt` files, the lists that name imported models and LoRAs, and a
    /// FLUX model whose data lies in a `-tensordata` file next to it.
    private static func seedDrawThings(_ folder: URL) {
        for (name, size) in [("juggernaut_xl_v9_q6p_q8p.ckpt", 2_640_000_000), ("flux_1_schnell_q5p.ckpt", 50_000_000),
                             ("sdxl_vae_v1.0_f16.ckpt", 167_000_000), ("clip_vit_l14_f16.ckpt", 246_000_000),
                             ("open_clip_vit_bigg14_f16.ckpt", 1_390_000_000), ("t5_xxl_encoder_q6p.ckpt", 3_690_000_000),
                             ("pixel_art_xl_f16.ckpt", 171_000_000)] {
            sqlite(folder.appending(path: name), size)
        }
        save(folder.appending(path: "flux_1_schnell_q5p.ckpt-tensordata"), Data([1]), size: 6_730_000_000)
        save(folder.appending(path: "custom.json"), Data(#"""
            [{"name": "Juggernaut XL v9", "file": "juggernaut_xl_v9_q6p_q8p.ckpt", "version": "sdxlBase",
              "autoencoder": "sdxl_vae_v1.0_f16.ckpt", "text_encoder": "open_clip_vit_bigg14_f16.ckpt"}]
            """#.utf8), size: nil)
        save(folder.appending(path: "custom_lora.json"), Data(#"[{"name": "Pixel Art XL", "file": "pixel_art_xl_f16.ckpt"}]"#.utf8), size: nil)
    }

    /// A safetensors file with one tensor of `count` F16 values (two such tensors with `also`).
    private static func tensors(_ folder: URL, _ path: String, _ name: String, _ count: Int, also second: String? = nil) {
        var list = [(name, "F16", [count])]
        if let second { list.append((second, "F16", [count])) }
        let file = weights(path, list)
        save(folder.appending(path: file.path), file.head, size: file.size)
    }

    /// A compiled Core ML package: its description and its weights.
    static func coreML(_ package: URL, _ size: Int) {
        save(package.appending(path: "coremldata.bin"), Data([0x08, 0x07]), size: 4_096)
        save(package.appending(path: "model.mil"), Data("program(1.0)".utf8), size: nil)
        save(package.appending(path: "weights/weight.bin"), Data([0]), size: size)
    }

    /// A SQLite database with the tensor table of s4nnc (Draw Things), made by SQLite itself, then
    /// padded to `size`, sparse.
    private static func sqlite(_ url: URL, _ size: Int) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: url)
        var db: OpaquePointer?
        guard sqlite3_open(url.path, &db) == SQLITE_OK else { return }
        sqlite3_exec(db, "CREATE TABLE IF NOT EXISTS tensors (name TEXT, type INTEGER, format INTEGER, datatype INTEGER, "
                     + "dim BLOB, data BLOB, PRIMARY KEY (name))", nil, nil, nil)
        sqlite3_close(db)
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        try? handle.truncate(atOffset: UInt64(size))
        try? handle.close()
    }

    static func link(_ url: URL, to target: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.createSymbolicLink(at: url, withDestinationURL: target)
    }
}
