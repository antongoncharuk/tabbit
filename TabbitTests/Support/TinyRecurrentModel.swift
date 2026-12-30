import Foundation

/// Writes a Mamba model with random weights (about 150 KB). It says nonsense, but llama.cpp treats its memory like
/// that of any recurrent model, which is all the tests look at, and none has to be downloaded for them.
enum TinyRecurrentModel {
    static func write(to url: URL) throws {
        let width = 32, inner = 64, stateSize = 8, kernel = 4, rank = 4, layers = 2
        var random = SplitMix(state: 1)

        let tokens = ["<unk>", "<s>", "</s>"] + (0..<256).map { String(format: "<0x%02X>", $0) } + ["\u{2581}"]
            + (97..<123).map { String(UnicodeScalar(UInt8($0))) }
        // 2 unknown, 3 control, 6 byte, 1 normal: llama.cpp's token types.
        let types: [Int32] = [2, 3, 3] + Array(repeating: 6, count: 256) + Array(repeating: 1, count: 27)

        var metadata: [Data] = []
        func add(_ key: String, type: UInt32, _ value: Data) { metadata.append(string(key) + bytes(type) + value) }
        func add(_ key: String, _ value: Int) { add(key, type: 4, bytes(UInt32(value))) }
        func add(_ key: String, _ value: String) { add(key, type: 8, string(value)) }
        func add(_ key: String, elementType: UInt32, _ elements: [Data]) {
            add(key, type: 9, bytes(elementType) + bytes(UInt64(elements.count)) + elements.reduce(Data(), +))
        }
        add("general.architecture", "mamba")
        add("general.name", "tiny")
        add("general.file_type", 0)
        add("mamba.context_length", 8192)
        add("mamba.embedding_length", width)
        add("mamba.feed_forward_length", 0)
        add("mamba.attention.head_count", 0)
        add("mamba.block_count", layers)
        add("mamba.ssm.conv_kernel", kernel)
        add("mamba.ssm.inner_size", inner)
        add("mamba.ssm.state_size", stateSize)
        add("mamba.ssm.time_step_rank", rank)
        add("mamba.attention.layer_norm_rms_epsilon", type: 6, bytes(Float(1e-5)))
        add("tokenizer.ggml.model", "llama")
        add("tokenizer.ggml.tokens", elementType: 8, tokens.map(string))
        add("tokenizer.ggml.scores", elementType: 6, tokens.map { _ in bytes(Float(0)) })
        add("tokenizer.ggml.token_type", elementType: 5, types.map(bytes))
        add("tokenizer.ggml.bos_token_id", 1)
        add("tokenizer.ggml.eos_token_id", 2)
        add("tokenizer.ggml.unknown_token_id", 0)

        var tensors: [(name: String, shape: [Int])] = [
            ("token_embd.weight", [width, tokens.count]), ("output_norm.weight", [width]), ("output.weight", [width, tokens.count]),
        ]
        for layer in 0..<layers {
            tensors += [
                ("attn_norm.weight", [width]), ("ssm_in.weight", [width, 2 * inner]), ("ssm_conv1d.weight", [kernel, inner]),
                ("ssm_conv1d.bias", [inner]), ("ssm_x.weight", [inner, rank + 2 * stateSize]), ("ssm_dt.weight", [rank, inner]),
                ("ssm_dt.bias", [inner]), ("ssm_a", [stateSize, inner]), ("ssm_d", [inner]), ("ssm_out.weight", [inner, width]),
            ].map { ("blk.\(layer).\($0.0)", $0.1) }
        }
        var directory = Data(), weights = Data()
        for (name, shape) in tensors {
            directory += string(name) + bytes(UInt32(shape.count)) + shape.reduce(Data()) { $0 + bytes(UInt64($1)) }
            directory += bytes(UInt32(0)) + bytes(UInt64(weights.count))
            for index in 0..<shape.reduce(1, *) {
                let value: Float = name.contains("norm") ? 1
                    : name.hasSuffix("ssm_a") ? -Float(index % stateSize + 1)
                    : Float.random(in: -0.35...0.35, using: &random)
                weights += bytes(value)
            }
            pad(&weights)
        }

        var file = Data("GGUF".utf8) + bytes(UInt32(3)) + bytes(UInt64(tensors.count)) + bytes(UInt64(metadata.count))
        file += metadata.reduce(Data(), +) + directory
        pad(&file)
        try (file + weights).write(to: url)
    }

    private static func bytes<T>(_ value: T) -> Data { withUnsafeBytes(of: value) { Data($0) } }
    private static func string(_ text: String) -> Data { bytes(UInt64(text.utf8.count)) + Data(text.utf8) }
    /// GGUF aligns its parts to 32 bytes.
    private static func pad(_ data: inout Data) { data += Data(count: (32 - data.count % 32) % 32) }

    /// The same weights every time.
    private struct SplitMix: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
