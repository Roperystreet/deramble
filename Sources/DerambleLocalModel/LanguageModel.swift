import Foundation
import llama

/// A thin wrapper around llama.cpp for one conversation that always starts the same way.
/// Not thread-safe: `LocalCleaner` uses it from a single queue.
final class LanguageModel {
    enum Failure: LocalizedError {
        case couldNotLoad, tooLong, failed
        var errorDescription: String? {
            switch self {
            case .couldNotLoad: "The cleanup model couldn't be loaded"
            case .tooLong: "This dictation is too long to clean up on this Mac"
            case .failed: "The cleanup model stopped unexpectedly"
            }
        }
    }

    private static let batchSize = 512

    private let model: OpaquePointer
    private let context: OpaquePointer
    private let vocabulary: OpaquePointer
    private let sampler: UnsafeMutablePointer<llama_sampler>
    private let contextSize: Int
    private var openingCount = 0

    /// Loads the model and reads `opening`, the instructions and examples shared by every request.
    /// `contextSize` is the most it can hold, in tokens, counting the reply. Memory use grows with it.
    init(file: URL, opening: String, contextSize: Int) throws {
        llama_log_set({ _, _, _ in }, nil)
        llama_backend_init()

        var modelOptions = llama_model_default_params()
        modelOptions.n_gpu_layers = -1
        guard let model = llama_model_load_from_file(file.path, modelOptions) else { throw Failure.couldNotLoad }

        var options = llama_context_default_params()
        options.n_ctx = UInt32(contextSize)
        options.n_batch = UInt32(Self.batchSize)
        options.n_seq_max = 1
        // Gemma's sliding window would otherwise forget the opening, and it would be read again every time.
        options.swa_full = true
        guard let context = llama_init_from_model(model, options) else {
            llama_model_free(model)
            throw Failure.couldNotLoad
        }
        self.contextSize = contextSize
        self.model = model
        self.context = context
        vocabulary = llama_model_get_vocab(model)
        sampler = llama_sampler_chain_init(llama_sampler_chain_default_params())
        llama_sampler_chain_add(sampler, llama_sampler_init_greedy())

        var tokens = tokenize(opening, isStart: true)
        openingCount = tokens.count
        try read(&tokens)
    }

    deinit {
        llama_sampler_free(sampler)
        llama_free(context)
        llama_model_free(model)
    }

    /// Continues from the opening. Stops at the end of the reply, at `stop`, or when `shouldStop` says so.
    func reply(to message: String, stop: String, limit: Int, shouldStop: () -> Bool) throws -> String {
        guard llama_memory_seq_rm(llama_get_memory(context), 0, Int32(openingCount), -1) else { throw Failure.failed }
        var tokens = tokenize(message, isStart: false)
        guard openingCount + tokens.count + limit <= contextSize else { throw Failure.tooLong }
        try read(&tokens)

        // Characters can be split across tokens, so collect bytes and decode them together.
        var bytes: [UInt8] = []
        for _ in 0..<limit {
            if shouldStop() { throw CancellationError() }
            var token = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocabulary, token) { break }
            bytes += text(of: token)
            if bytes.suffix(stop.utf8.count + 16).contains(stop.utf8) { break }
            guard llama_decode(context, llama_batch_get_one(&token, 1)) == 0 else { throw Failure.failed }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    private func read(_ tokens: inout [llama_token]) throws {
        let count = tokens.count
        try tokens.withUnsafeMutableBufferPointer { buffer in
            for start in stride(from: 0, to: count, by: Self.batchSize) {
                let size = min(Self.batchSize, count - start)
                let batch = llama_batch_get_one(buffer.baseAddress! + start, Int32(size))
                guard llama_decode(context, batch) == 0 else { throw Failure.failed }
            }
        }
    }

    private func tokenize(_ text: String, isStart: Bool) -> [llama_token] {
        let length = Int32(text.utf8.count)
        var tokens = [llama_token](repeating: 0, count: Int(length) + 8)
        let count = llama_tokenize(vocabulary, text, length, &tokens, Int32(tokens.count), isStart, true)
        return Array(tokens.prefix(Int(max(count, 0))))
    }

    private func text(of token: llama_token) -> [UInt8] {
        var buffer = [CChar](repeating: 0, count: 128)
        let count = llama_token_to_piece(vocabulary, token, &buffer, Int32(buffer.count), 0, false)
        return buffer.prefix(Int(max(count, 0))).map { UInt8(bitPattern: $0) }
    }
}
