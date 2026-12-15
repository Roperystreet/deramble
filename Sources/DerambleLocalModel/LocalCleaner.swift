import DerambleCore
import Foundation

/// Tidies dictation with Gemma on this Mac. Loads on first use and unloads after a spell of inactivity.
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
    private var model: LanguageModel?
    private var unloadTimer: Task<Void, Never>?

    public init(idleLimit: Duration = .seconds(600)) {
        self.idleLimit = idleLimit
    }

    /// Loads the model if needed. Takes a few seconds the first time, so call it while the user is speaking.
    public func prepare() throws { _ = try loaded() }

    public func clean(_ request: CleanupRequest) throws -> String {
        let model = try loaded()
        let words = request.transcript.split(whereSeparator: \.isWhitespace).count
        let deadline = ContinuousClock.now + .seconds(4 + Double(words) * 0.04)
        let reply: String
        do {
            reply = try model.reply(
                to: Self.turn("user", LocalPrompt.message(for: request)) + "<|turn>model\n",
                stop: "</text>", limit: 64 + words * 3,
                shouldStop: { ContinuousClock.now > deadline })
        } catch is CancellationError {
            throw Failure.timedOut
        }
        let fresh = LocalPolish.withoutRepeatedContext(reply, before: request.context.textBefore)
        return LocalPolish.finish(try Guardrails.accept(fresh, for: request.transcript), for: request)
    }

    public func unload() {
        unloadTimer?.cancel()
        model = nil
    }

    private func loaded() throws -> LanguageModel {
        unloadTimer?.cancel()
        unloadTimer = Task { [idleLimit, weak self] in
            guard (try? await Task.sleep(for: idleLimit)) != nil else { return }
            await self?.unload()
        }
        if let model { return model }
        guard GemmaModel.isDownloaded else { throw Failure.notDownloaded }
        let opening = Self.turn("system", LocalPrompt.system)
            + LocalPrompt.examples.map { Self.turn("user", $0.message) + Self.turn("model", $0.reply) }.joined()
        let model = try LanguageModel(file: GemmaModel.file, opening: opening)
        // The first reply after loading is slow, so get it out of the way.
        _ = try model.reply(
            to: Self.turn("user", "<dictation>Hello.</dictation>") + "<|turn>model\n", stop: "</text>", limit: 8,
            shouldStop: { false })
        self.model = model
        return model
    }

    /// Gemma 4's chat format. Its markers are removed from the content, so text on screen can't fake a turn.
    private static func turn(_ role: String, _ content: String) -> String {
        let safe = content.replacingOccurrences(of: "<|turn>", with: "").replacingOccurrences(of: "<turn|>", with: "")
        return "<|turn>\(role)\n\(safe)<turn|>\n"
    }
}
