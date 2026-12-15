import Foundation

/// The user's `snippets.json`: a trigger phrase and the text it expands to.
public struct Snippets: Codable, Equatable, Sendable {
    public var expansions: [String: String]

    public init(_ expansions: [String: String] = [:]) {
        self.expansions = expansions
    }

    public init(from decoder: any Decoder) throws {
        expansions = try decoder.singleValueContainer().decode([String: String].self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(expansions)
    }

    /// The expansion, when the whole of `text` is a trigger phrase. The speech model adds its own
    /// capitals and punctuation ("Insert address."), so those are ignored.
    public func expansion(for text: String) -> String? {
        let spoken = Self.words(text)
        guard !spoken.isEmpty else { return nil }
        return expansions.first { Self.words($0.key) == spoken }?.value
    }

    private static func words(_ text: String) -> [Substring] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }
    }
}
