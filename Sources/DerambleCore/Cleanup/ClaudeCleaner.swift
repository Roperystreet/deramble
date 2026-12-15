import Foundation

/// Tidies dictation with Claude Haiku through the Anthropic API.
public struct ClaudeCleaner: Sendable {
    public enum Failure: LocalizedError, Equatable {
        case timedOut, offline, invalidKey, outOfCredits, refused, unexpected(String)

        public var errorDescription: String? {
            switch self {
            case .timedOut: "Claude took too long to answer"
            case .offline: "Can't reach Claude"
            case .invalidKey: "The API key isn't accepted"
            case .outOfCredits: "API credits or the spending limit have run out"
            case .refused: "Claude declined to tidy this text"
            case .unexpected(let reason): reason
            }
        }
    }

    public static let model = "claude-haiku-5-5"
    private static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    /// Keeps the connection open between dictations. Nothing is written to disk.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    private let key: String

    public init(key: String) {
        self.key = key
    }

    /// Opens the connection while the user is still speaking, which saves time once they stop.
    public static func warmUp() {
        var request = URLRequest(url: endpoint, timeoutInterval: 5)
        request.httpMethod = "HEAD"
        session.dataTask(with: request).resume()
    }

    public func clean(_ request: CleanupRequest) async throws -> String {
        let words = request.transcript.split(whereSeparator: \.isWhitespace).count
        // 2.5 seconds covers normal dictation. Long ones take longer to write out.
        let limit = 2.5 + Double(max(0, words - 100)) * 0.015
        let reply = try await send(
            system: CleanupPrompt.system, message: CleanupPrompt.message(for: request),
            maxTokens: 512 + words * 4, limit: limit)
        return try Guardrails.accept(reply, for: request.transcript)
    }

    /// Throws if the key doesn't work.
    public func check() async throws {
        _ = try await send(system: "Reply with OK.", message: "OK?", maxTokens: 16, limit: 10)
    }

    private func send(system: String, message: String, maxTokens: Int, limit: TimeInterval) async throws -> String {
        var request = URLRequest(url: Self.endpoint, timeoutInterval: limit)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": Self.model, "max_tokens": maxTokens,
            // Thinking is on by default and would add a noticeable wait.
            "thinking": ["type": "disabled"], "output_config": ["effort": "low"],
            "system": system, "messages": [["role": "user", "content": message]],
        ] as [String: Any])

        let (data, response) = try await load(request, limit: limit)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Self.failure(status: status, body: data) }
        return try Self.text(in: data)
    }

    /// `timeoutInterval` restarts whenever data arrives, so the whole exchange is timed separately.
    private func load(_ request: URLRequest, limit: TimeInterval) async throws -> (Data, URLResponse) {
        try await withThrowingTaskGroup(of: (Data, URLResponse).self) { group in
            group.addTask {
                do {
                    return try await Self.session.data(for: request)
                } catch let error as URLError {
                    throw error.code == .timedOut ? Failure.timedOut : Failure.offline
                }
            }
            group.addTask {
                try await Task.sleep(for: .seconds(limit))
                throw Failure.timedOut
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }

    private struct Reply: Decodable {
        struct Block: Decodable {
            var type: String
            var text: String?
        }
        var content: [Block]
        var stop_reason: String?
    }

    static func text(in data: Data) throws -> String {
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else {
            throw Failure.unexpected("Claude sent a reply Deramble can't read")
        }
        switch reply.stop_reason {
        case "refusal": throw Failure.refused
        case "max_tokens": throw Failure.unexpected("Claude's reply was cut short")
        default: return reply.content.filter { $0.type == "text" }.compactMap(\.text).joined()
        }
    }

    private struct ErrorBody: Decodable {
        struct Detail: Decodable {
            var type: String
            var message: String
        }
        var error: Detail
    }

    static func failure(status: Int, body: Data) -> Failure {
        let detail = (try? JSONDecoder().decode(ErrorBody.self, from: body))?.error
        let message = detail?.message.lowercased() ?? ""
        if status == 402 || message.contains("credit balance") || message.contains("spend") || message.contains("usage limit") {
            return .outOfCredits
        }
        switch status {
        case 401, 403: return .invalidKey
        case 429: return .unexpected("Claude is receiving too many requests")
        case 500...: return .unexpected("Claude is having problems (error \(status))")
        default: return .unexpected(detail?.message ?? "Claude returned error \(status)")
        }
    }
}
