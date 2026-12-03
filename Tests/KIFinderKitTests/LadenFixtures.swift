import Foundation

/// Shortened pages of ollama.com, in the markup the site had on 2026-12-01 (docs/research/ollama-bibliothek.md):
/// classes and icons trimmed, links, titles and texts as there.
enum OllamaPages {
    static func result(_ name: String, updated: String = "1y", capabilities: [String], summary: String,
                       downloads: String, short: String, tags: Int, sizes: [String]) -> String {
        """
        <li  class="border-t-[0.5px] border-line first:border-t-0">
          <a href="/library/\(name)" class="group grid grid-cols-1 gap-x-4 px-4 py-6">
            <div class="flex min-w-0 items-baseline gap-2.5">
              <h2 class="min-w-0 truncate text-xl font-medium" title="\(name)">
                <span >\(name)</span>
              </h2>
              <span class="flex-none text-[15px] tabular-nums text-muted" title="Updated October 10, 2025">\(updated)</span>
            </div>
            <div class="order-last mt-3 flex flex-wrap items-center gap-2">\(capabilities.map { "<span  class=\"inline-flex rounded-md bg-indigo-50\">\($0)</span>" }.joined())
            </div>
            <p class="mt-1 line-clamp-2 text-[15px] leading-6 text-black sm:col-span-2">\(summary)</p>
            <div class="mt-3 flex flex-wrap items-center gap-2 text-sm text-black/60">
              <span class="inline-flex items-center gap-1.5 tabular-nums" title="\(downloads) downloads"><svg class="flex-none" width="15" height="15" aria-hidden="true"><path d="M12 3.5v12"/></svg><span >\(short)</span></span>
              <span class="inline-flex items-center gap-1.5 tabular-nums"><svg class="flex-none" width="15" height="15" aria-hidden="true"><circle cx="8.2" cy="8.2" r="1.1"/></svg><span >\(tags) tags</span></span>
              \(sizes.map { "<span  class=\"inline-flex rounded-md bg-[#ddf4ff]\">\($0)</span>" }.joined(separator: "\n      "))
            </div>
          </a>
        </li>
        """
    }

    static func searchPage(_ items: [String]) -> String {
        """
        <!doctype html><html><head><title>Ollama Search</title></head><body>
        <nav><a href="/models">Models</a><a href="/download">Download</a></nav>
        <main><h2 class="sr-only">Filters</h2>
        <ul role="list" class="overflow-hidden rounded-3xl border-[0.5px] border-line">
        \(items.joined(separator: "\n"))
        </ul></main></body></html>
        """
    }

    static let search = searchPage([
        result("qwen3", capabilities: ["tools", "thinking"],
               summary: "Qwen3 is the latest generation of large language models in Qwen series, offering a comprehensive suite of dense and mixture-of-experts (MoE) models.",
               downloads: "45,282,889", short: "45.3M", tags: 58, sizes: ["0.6b", "1.7b", "4b", "8b", "14b", "30b", "32b", "235b"]),
        result("gemma3n", updated: "5mo", capabilities: [],
               summary: "Gemma 3n models are designed for efficient execution on everyday devices such as laptops, tablets or phones.",
               downloads: "1,234,567", short: "1.2M", tags: 9, sizes: ["e2b", "e4b"]),
        result("nomic-embed-text", capabilities: ["embedding"],
               summary: "A high-performing open embedding model with a large token context window &amp; more.",
               downloads: "51,000,001", short: "51M", tags: 3, sizes: []),
    ])

    static let noResults = """
        <main><ul role="list" class="overflow-hidden rounded-3xl">
            <li class="px-6 py-16 text-center text-base text-muted">
              No models found.
            </li>
        </ul></main>
        """

    /// Results are there, but in a markup KIFinder does not know (links gone).
    static let changedSearch = """
        <main><ul role="list"><li><div data-model="qwen3"><h2>qwen3</h2><p>Qwen3 is …</p></div></li></ul></main>
        """

    static func tagRow(_ model: String, _ tag: String, digest: String, size: String, context: String, input: String = "Text") -> String {
        """
          <div class="group px-4 py-3">
            <a href="/library/\(model):\(tag)" class="md:hidden flex flex-col space-y-[6px] group">
              <div class="flex items-center font-medium"><div><span class="group-hover:underline">\(model):\(tag)</span></span></div></div>
              <div class="flex flex-col text-neutral-500 text-[13px]">
                <span>
                  <span class="font-mono">
                    \(digest)</span> • \(size) • \(context) context window  •
                  <span class="hidden sm:inline">
                    \(input) input •
                    1 year ago
                  </span>
                </span>
              </div>
            </a>
            <div class="hidden md:flex flex-col space-y-[6px]">
              <div class="grid grid-cols-12 items-center">
                <span class="flex items-center font-medium col-span-6 group text-sm">
                  <a href="/library/\(model):\(tag)" class="group-hover:underline">\(model):\(tag)</a>
                  <input class="command hidden" value="\(model):\(tag)" />
                </span>
                <p  class="col-span-2 text-neutral-500 text-[13px]">\(size)</p>
                <p class="col-span-2 text-neutral-500 text-[13px]">\(context)</p>
                <div class="col-span-2 text-neutral-500 text-[13px] ">
                  \(input)
                </div>
              </div>
              <div class="flex text-neutral-500 text-xs items-center">
                <span class="font-mono text-[11px]">\(digest)</span>&nbsp;·&nbsp;1 year ago
              </div>
            </div>
          </div>
        """
    }

    static let tags = """
        <html><body><nav><a href="/library/qwen3">qwen3</a><a href="/library/qwen3/tags">Tags</a></nav>
        \(tagRow("qwen3", "latest", digest: "500a1f067a9f", size: "5.2GB", context: "40K"))
        \(tagRow("qwen3", "0.6b", digest: "7df6b6e09427", size: "523MB", context: "40K"))
        \(tagRow("qwen3", "8b", digest: "500a1f067a9f", size: "5.2GB", context: "40K"))
        \(tagRow("qwen3", "235b", digest: "754a872f1290", size: "142GB", context: "256K"))
        \(tagRow("qwen3", "8b-q4_K_M", digest: "500a1f067a9f", size: "5.2GB", context: "40K"))
        \(tagRow("qwen3", "480b-cloud", digest: "e7a2a3b4c5d6", size: "-", context: "256K"))
        </body></html>
        """

    /// The registry manifest of qwen3:0.6b as registry.ollama.ai sends it.
    static let manifest = #"""
        {"schemaVersion":2,"mediaType":"application/vnd.docker.distribution.manifest.v2+json","config":{"mediaType":"application/vnd.docker.container.image.v1+json","digest":"sha256:b0830f4ff6a0220cfd995455206353b0ed23c0aee865218b154b7a75087b4e55","size":490},"layers":[{"mediaType":"application/vnd.ollama.image.model","digest":"sha256:7f4030143c1c477224c5434f8272c662a8b042079a0a584f0a27a1684fe2e1fa","size":522640096},{"mediaType":"application/vnd.ollama.image.template","digest":"sha256:ae370d884f108d16e7cc8fd5259ebc5773a0afa6e078b11f4ed7e39a27e0dfc4","size":1723},{"mediaType":"application/vnd.ollama.image.license","digest":"sha256:d18a5cc71b84bc4af394a31116bd3932b42241de70c77d2b76d69a314ec8aa12","size":11338},{"mediaType":"application/vnd.ollama.image.params","digest":"sha256:cff3f395ef3756ab63e58b0ad1b32bb6f802905cae1472e6a12034e4246fbbdb","size":120}]}
        """#
}
