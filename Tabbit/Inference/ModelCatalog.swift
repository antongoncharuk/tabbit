import Foundation

/// The models offered on the Models page. GGUF files are Q4_K_M quantisations from Hugging Face: the base models from
/// mradermacher, the chat models from Unsloth. Sizes are the exact file sizes reported by the Hugging Face API.
enum ModelCatalog {
    static let appleIntelligenceID = "apple-intelligence"
    static let defaultModelID = "gemma-4-e2b-base"
    /// The chat model Rewrite uses first when the suggestions come from a base model (`RewriteModel`). It was the
    /// recommended model up to 0.6.0.
    static let rewriteModelID = "gemma-4-e2b"

    static let entries: [ModelEntry] = [
        gguf("gemma-4-e4b-base", "Gemma 4 E4B Base", .google, repo: "mradermacher/gemma-4-E4B-i1-GGUF", revision: "8d1efb45cd65f46a70ac918584e2f0244117465f", file: "gemma-4-E4B.i1-Q4_K_M.gguf", bytes: 5_335_274_240, isBase: true),
        gguf("gemma-4-e2b-base", "Gemma 4 E2B Base", .google, repo: "mradermacher/gemma-4-E2B-i1-GGUF", revision: "a9bf638e53783fc93778f357cc5c672eab5393b1", file: "gemma-4-E2B.i1-Q4_K_M.gguf", bytes: 3_427_862_240, recommended: true, isBase: true),
        gguf("gemma-4-e4b", "Gemma 4 E4B", .google, repo: "unsloth/gemma-4-E4B-it-GGUF", file: "gemma-4-E4B-it-Q4_K_M.gguf", bytes: 4_977_171_584),
        gguf("gemma-4-e2b", "Gemma 4 E2B", .google, repo: "unsloth/gemma-4-E2B-it-GGUF", file: "gemma-4-E2B-it-Q4_K_M.gguf", bytes: 3_106_738_272),
        gguf("gemma-3-4b", "Gemma 3 4B", .google, repo: "unsloth/gemma-3-4b-it-GGUF", file: "gemma-3-4b-it-Q4_K_M.gguf", bytes: 2_489_894_016),
        gguf("qwen-3-1.7b", "Qwen 3 1.7B", .qwen, repo: "unsloth/Qwen3-1.7B-GGUF", file: "Qwen3-1.7B-Q4_K_M.gguf", bytes: 1_107_409_472),
        gguf("gemma-3-1b", "Gemma 3 1B", .google, repo: "unsloth/gemma-3-1b-it-GGUF", file: "gemma-3-1b-it-Q4_K_M.gguf", bytes: 806_058_272),
        gguf("qwen-3-4b", "Qwen 3 4B", .qwen, repo: "unsloth/Qwen3-4B-GGUF", file: "Qwen3-4B-Q4_K_M.gguf", bytes: 2_497_281_312),
        gguf("llama-3.1-8b", "Llama 3.1 8B", .meta, repo: "unsloth/Llama-3.1-8B-Instruct-GGUF", file: "Llama-3.1-8B-Instruct-Q4_K_M.gguf", bytes: 4_920_739_200),
        ModelEntry(
            id: appleIntelligenceID,
            name: "Apple Intelligence",
            vendor: .apple,
            provider: .apple,
            detail: "Built into macOS 26 · no download",
            sizeBytes: 0,
            fileName: ""
        ),
    ]

    static func entry(for id: String) -> ModelEntry? {
        entries.first { $0.id == id }
    }

    /// A GGUF file the user put into the models folder that is not in the catalog.
    static func customEntry(fileName: String, sizeBytes: Int64) -> ModelEntry {
        ModelEntry(
            id: customID(fileName: fileName),
            name: (fileName as NSString).deletingPathExtension,
            vendor: .custom,
            provider: .llama,
            detail: "\(formattedSize(sizeBytes)) · your own GGUF file",
            sizeBytes: sizeBytes,
            fileName: fileName
        )
    }

    static func customID(fileName: String) -> String { "custom:" + fileName }

    /// "3.1 GB" style sizes, matching how Finder counts (1 GB = 10⁹ bytes).
    static func formattedSize(_ bytes: Int64) -> String {
        String(format: "%.1f GB", Double(bytes) / 1_000_000_000)
    }

    private static func gguf(
        _ id: String, _ name: String, _ vendor: ModelEntry.Vendor,
        repo: String, revision: String = "main", file: String, bytes: Int64, recommended: Bool = false, isBase: Bool = false
    ) -> ModelEntry {
        ModelEntry(
            id: id,
            name: name,
            vendor: vendor,
            provider: .llama,
            detail: "\(formattedSize(bytes)) · " + (isBase ? "best suggestions, runs on this Mac" : "runs on this Mac with llama.cpp"),
            sizeBytes: bytes,
            fileName: file,
            downloadURL: URL(string: "https://huggingface.co/\(repo)/resolve/\(revision)/\(file)"),
            recommended: recommended,
            isBase: isBase
        )
    }
}
