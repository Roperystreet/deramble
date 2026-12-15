import DerambleCore
import Foundation

/// Tidies dictation with a model on this Mac. Loads on first use and unloads after a spell of inactivity.
public actor LocalCleaner {
    public enum Failure: LocalizedError {
        case notDownloaded, timedOut
        public var errorDescription: String? {
            switch self {
            case .notDownloaded: "The cleanup model isn't downloaded"
            case .timedOut: "Cleanup took too long"
            }
        }
    }

    /// The model blocks while it works, so it gets a thread of its own.
    private let queue = DispatchSerialQueue(label: "Cleanup model", qos: .userInitiated)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let idleLimit: Duration
    private var loaded: (kind: CleanupModel, model: LanguageModel)?
    private var unloadTimer: Task<Void, Never>?

    public init(idleLimit: Duration = .seconds(600)) {
        self.idleLimit = idleLimit
    }

    /// Loads the model if needed. Takes a few seconds the first time, so call it while the user is speaking.
    public func prepare(_ kind: CleanupModel) throws { _ = try load(kind) }

    public func clean(_ request: CleanupRequest, with kind: CleanupModel) throws -> String {
        let model = try load(kind)
        let words = request.transcript.split(whereSeparator: \.isWhitespace).count
        let deadline = ContinuousClock.now + .seconds(4 + Double(words) * 0.04)
        do {
            switch kind {
            case .full:
                return try Self.tidy(request, with: model, format: .full, deadline: deadline)
            case .light:
                return try LightTidy.apply(to: request) { passage in
                    try Self.tidy(passage, with: model, format: .light, deadline: deadline)
                }
            }
        } catch is CancellationError {
            throw Failure.timedOut
        }
    }

    /// Frees the model's memory. Also needed before quitting: the runtime crashes if a model is still loaded.
    public func unload() {
        unloadTimer?.cancel()
        loaded = nil
    }

    private static func tidy(
        _ request: CleanupRequest, with model: LanguageModel, format: PromptFormat, deadline: ContinuousClock.Instant
    ) throws -> String {
        let words = request.transcript.split(whereSeparator: \.isWhitespace).count
        let reply = try model.reply(
            to: format.message(request), stop: format.stop, limit: 64 + words * 3,
            shouldStop: { ContinuousClock.now > deadline })
        let fresh = LocalPolish.withoutRepeatedContext(format.tagged(reply), before: request.context.textBefore)
        return LocalPolish.finish(try Guardrails.accept(fresh, for: request.transcript), for: request)
    }

    private func load(_ kind: CleanupModel) throws -> LanguageModel {
        unloadTimer?.cancel()
        unloadTimer = Task { [idleLimit, weak self] in
            guard (try? await Task.sleep(for: idleLimit)) != nil else { return }
            await self?.unload()
        }
        if let loaded, loaded.kind == kind { return loaded.model }
        // Never hold both at once.
        loaded = nil
        guard kind.isDownloaded else { throw Failure.notDownloaded }
        let format = PromptFormat.for(kind)
        let model = try LanguageModel(file: kind.file, opening: format.opening, contextSize: format.contextSize)
        // The first reply after loading is slow, so get it out of the way.
        let hello = CleanupRequest(
            transcript: "Hello.", mode: .chat, context: DictationContext(appName: "", bundleID: ""), vocabulary: [])
        _ = try model.reply(to: format.message(hello), stop: format.stop, limit: 8, shouldStop: { false })
        loaded = (kind, model)
        return model
    }
}

/// How each model expects to be asked, and how it marks the end of its reply.
private struct PromptFormat: Sendable {
    var opening: String
    var contextSize: Int
    var stop: String
    var message: @Sendable (CleanupRequest) -> String
    /// Puts the reply in the <text> tags that `Guardrails` looks for.
    var tagged: @Sendable (String) -> String

    static func `for`(_ kind: CleanupModel) -> PromptFormat {
        switch kind {
        case .full: full
        case .light: light
        }
    }

    static let full = PromptFormat(
        opening: turn("system", LocalPrompt.system)
            + LocalPrompt.examples.map { turn("user", $0.message) + turn("model", $0.reply) }.joined(),
        contextSize: 8192, stop: "</text>",
        message: { turn("user", LocalPrompt.message(for: $0)) + "<|turn>model\n" },
        tagged: { $0 })

    static let light = PromptFormat(
        opening: LightTidy.opening, contextSize: 4096, stop: "\ntext:",
        message: { LightTidy.message(for: $0) },
        tagged: { reply in
            let end = reply.range(of: "\ntext:")?.lowerBound ?? reply.endIndex
            return "<text>\(reply[..<end])</text>"
        })

    /// Gemma 4's chat format. Its markers are removed from the content, so text on screen can't fake a turn.
    private static func turn(_ role: String, _ content: String) -> String {
        let safe = content.replacingOccurrences(of: "<|turn>", with: "").replacingOccurrences(of: "<turn|>", with: "")
        return "<|turn>\(role)\n\(safe)<turn|>\n"
    }
}
