import Foundation

/// The user's `dictionary.json`.
public struct PersonalDictionary: Codable, Equatable, Sendable {
    /// What was heard, and what to write instead.
    public var replacements: [String: String]
    /// Names and terms the cleanup model should spell exactly like this.
    public var vocabulary: [String]

    public init(replacements: [String: String] = [:], vocabulary: [String] = []) {
        self.replacements = replacements
        self.vocabulary = vocabulary
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        replacements = try container.decodeIfPresent([String: String].self, forKey: .replacements) ?? [:]
        vocabulary = try container.decodeIfPresent([String].self, forKey: .vocabulary) ?? []
    }

    /// Replaces whole words and phrases, ignoring case.
    ///
    /// Everything is matched in one pass, longest phrase first, so the result of one
    /// replacement is never changed by another.
    public func apply(to text: String) -> String {
        // Fixes capitals in names such as "GitHub". One like "Notion" could also be an everyday word, so it's left alone.
        let spellings = vocabulary.filter { $0.dropFirst().contains(where: \.isUppercase) }.map { (Self.key($0), $0) }
        let entries = Dictionary(
            (replacements.map { (Self.key($0.key), $0.value) } + spellings).filter { !$0.0.isEmpty },
            uniquingKeysWith: { first, _ in first })
        guard !entries.isEmpty else { return text }

        let phrases = entries.keys
            .sorted { ($0.count, $0) > ($1.count, $1) }
            .map { $0.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: "\\s+") }
        let pattern = "(?<![\\p{L}\\p{N}_])(?:\(phrases.joined(separator: "|")))(?![\\p{L}\\p{N}_])"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return text }

        let source = text as NSString
        var result = ""
        var position = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            let heard = source.substring(with: match.range)
            result += source.substring(with: NSRange(location: position, length: match.range.location - position))
            result += entries[Self.key(heard)] ?? heard
            position = match.range.upperBound
        }
        return result + source.substring(from: position)
    }

    private static func key(_ phrase: String) -> String {
        phrase.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
