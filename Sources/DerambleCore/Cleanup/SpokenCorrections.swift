import Foundation

/// Carries out clear take-backs such as "okay, scrap that" without a model.
///
/// Only acts when the phrase stands apart from the sentence around it. "We should scrap that." and
/// "scrap that idea" are ordinary speech and are left for the model, or the reader, to make sense of.
public enum SpokenCorrections {
    private enum Reach { case lastSentence, everything }

    private static let leadIn = #"(?:(?:ok|okay|no|nope|oh|actually|wait|sorry|um|uh|hmm)[,.]?\s+)"#
    private static let object = #"(?:that|it|(?:the|that) last (?:bit|part|one|sentence|thing))"#
    /// Followed by a pause or the end, not by more of the same sentence.
    private static let end = #"(?=\s*(?:[.,!;?]|$))"#

    private static let sentenceBreak = regex(#"[.!?](?=\s)"#)
    private static let everything = regex(
        #"(?:\b(?:scrap|delete|ignore|forget|strike) (?:all (?:of )?(?:that|it)|everything)|\#(leadIn)(?:let me )?start (?:again|over))"# + end)
    private static let afterLeadIn = regex(
        #"\#(leadIn)+(?:(?:scrap|delete|strike|ignore|forget|undo|take out|remove) \#(object)|i did ?n[o'’]?t mean that)"# + end)
    private static let ownSentence = regex(
        #"(?<=^|[.!?]\s|[.!?]\s\s)(?:(?:scrap|delete|strike|ignore|forget|undo) \#(object)(?=\s*(?:[.!]|$))|scrap \#(object)(?=\s*,)|i did ?n[o'’]?t mean that(?=\s*(?:[.!]|$)))"#)

    public static func apply(to text: String) -> String {
        var text = text
        // Each pass removes a command, so this always ends.
        while let (range, reach) = firstCommand(in: text) {
            var kept = reach == .everything ? "" : withoutLastSentence(String(text[..<range.lowerBound]))
            var rest = String(text[range.upperBound...].drop { ".,!;? ".contains($0) })
            if kept.isEmpty || ".!?".contains(kept.last!), let first = rest.first {
                rest = first.uppercased() + rest.dropFirst()
            }
            if !kept.isEmpty, !rest.isEmpty { kept += " " }
            text = kept + rest
        }
        return text
    }

    private static func firstCommand(in text: String) -> (Range<String.Index>, Reach)? {
        let found = [(everything, Reach.everything), (afterLeadIn, .lastSentence), (ownSentence, .lastSentence)]
            .compactMap { pattern, reach in
                pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
                    .flatMap { Range($0.range, in: text) }.map { ($0, reach) }
            }
        return found.min { $0.0.lowerBound < $1.0.lowerBound }
    }

    /// Removes the sentence being broken off, or the one just finished.
    private static func withoutLastSentence(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let finished = trimmed.last.map { ".!?".contains($0) } ?? false
        let body = finished ? String(trimmed.dropLast()) : trimmed
        // Searching backwards isn't supported for patterns, so take the last match instead.
        guard let match = sentenceBreak.matches(in: body, range: NSRange(body.startIndex..., in: body)).last,
            let cut = Range(match.range, in: body)
        else { return "" }
        return String(body[..<cut.upperBound])
    }

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // The patterns are fixed, so a failure is a programming error the tests catch.
        try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
    }
}
