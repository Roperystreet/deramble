import Foundation

/// Types symbols that are said by name: "and slash or", "slash loop", "user underscore id", "readme dot md".
///
/// Runs on every dictation, even where cleanup is off, so it leaves anything that could be ordinary speech alone.
public enum SpokenSymbols {
    /// Before a symbol's name, these mean it is being talked about: "a slash", "the backslash key".
    private static let mention: Set<String> = [
        "a", "an", "the", "this", "that", "each", "every", "another", "any", "one", "no", "trailing", "leading", "word",
    ]
    /// After "slash", these make it a verb: "slash prices", "slash the budget".
    private static let slashed: Set<String> = [
        "a", "an", "the", "our", "your", "my", "their", "his", "her", "its", "this", "that", "these", "those",
        "price", "prices", "cost", "costs", "budget", "budgets", "spending", "rates", "jobs", "taxes", "funding", "fees",
        "through", "and", "at", "it", "them", "key", "command", "commands",
    ]
    /// After these, "slash loop" is a command, as in "run /loop", and not the second half of a path.
    private static let beforeCommand: Set<String> = [
        "run", "type", "use", "try", "do", "enter", "say", "send", "called", "command", "with", "to", "then", "and",
        "is", "just", "please", "using", "ran", "typed", "used", "tried", "i", "or", "so", "in", "want", "from", "on",
    ]
    private static let extensions =
        "com|org|net|io|co|uk|dev|app|ai|xyz|me|md|txt|json|js|ts|tsx|py|swift|html|css|csv|pdf|png|jpg|yml|yaml|sh|env|zip"

    public static func apply(to text: String) -> String {
        guard text.range(of: #"slash|underscore|hash\s?tag|\bdot\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        else { return text }
        var text = text
        text = replace(#"\band[\s,]+slash[\s,]+(?:or|oar|ore|our|all)\b"#, in: text, with: "and/or")
        text = replace(#"([\w-]+)\s+dot\s+(\#(extensions))\b"#, in: text) { "\($0[1]).\($0[2].lowercased())" }
        text = replace(#"(\w+)\s+underscore\s+(\w+)"#, in: text) {
            mention.contains($0[1].lowercased()) ? nil : "\($0[1])_\($0[2])"
        }
        text = replace(#"(?:(\w+)\s+)?\bhash\s?tag\s+(\w+)"#, in: text) {
            if mention.contains($0[1].lowercased()) { return nil }
            return ($0[1].isEmpty ? "" : $0[1] + " ") + "#" + $0[2]
        }
        // One at a time, so "app slash api slash users" joins up from the left.
        while let next = firstSlash(in: text) { text.replaceSubrange(next.range, with: next.text) }
        return text
    }

    private static let slash = regex(
        #"(?:([^\s,.!?]+(?:\.[^\s,.!?]+)*)([,.!?]?)\s+)?\b(forward slash|back\s?slash|slash)\b,?\s+([^\s,.!?]+)"#)

    private static func firstSlash(in text: String) -> (range: Range<String.Index>, text: String)? {
        var start = text.startIndex
        while let match = slash.firstMatch(in: text, range: NSRange(start..., in: text)), let range = Range(match.range, in: text) {
            let parts = groups(of: match, in: text)
            let (before, pause, name, after) = (parts[1], parts[2], parts[3].lowercased(), parts[4])
            let word = before.lowercased()
            let isVerb = name == "slash" && slashed.contains(after.lowercased())
            if !mention.contains(word), !isVerb {
                let symbol = name.hasPrefix("back") ? "\\" : "/"
                if before.isEmpty { return (range, symbol + lowercasedFirst(after)) }
                if !pause.isEmpty || beforeCommand.contains(word) {
                    return (range, "\(before)\(pause) \(symbol)\(lowercasedFirst(after))")
                }
                return (range, before + symbol + after)
            }
            // Not this one, so look beyond it.
            guard let symbol = Range(match.range(at: 3), in: text) else { return nil }
            start = symbol.upperBound
        }
        return nil
    }

    private static func lowercasedFirst(_ word: String) -> String { word.prefix(1).lowercased() + word.dropFirst() }

    // MARK: - Patterns

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // The patterns are fixed, so a failure is a programming error the tests catch.
        try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
    }

    private static func groups(of match: NSTextCheckingResult, in text: String) -> [String] {
        (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }

    private static func replace(_ pattern: String, in text: String, with replacement: String) -> String {
        replace(pattern, in: text) { _ in replacement }
    }

    /// `change` gets the matched groups, and returns nil to leave the match as it is.
    private static func replace(_ pattern: String, in text: String, change: ([String]) -> String?) -> String {
        var text = text
        for match in regex(pattern).matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            if let range = Range(match.range, in: text), let new = change(groups(of: match, in: text)) {
                text.replaceSubrange(range, with: new)
            }
        }
        return text
    }
}
