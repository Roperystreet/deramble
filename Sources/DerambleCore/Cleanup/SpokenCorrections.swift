import Foundation

/// Carries out clear take-backs such as "okay, scrap that" without a model.
///
/// When a replacement follows ("scrap that, I meant Thursday"), only part of the sentence was wrong. The two
/// are joined into an ordinary correction for the model to work out.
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

    /// Short, so that a new thought such as "make it clear to everyone that…" isn't taken for one.
    private static let replacement = regex(#"^(?:I meant(?:\s+[^\s.!?]+){1,8}|make it(?:\s+[^\s.!?]+){1,3})(?=[.!?]|$)"#)

    /// "Scrap that, I meant Thursday" said quickly is often heard as "so I scrap that and then Thursday".
    /// What follows has to look like a name, day or number, because "I scrap that and then start again" is ordinary speech.
    private static let misheard = regex(
        #"(?<=^|[.!?,]\s)(?:so I\s+|\#(leadIn))*scrap(?:\s?bound| that| it)[,.]?\s+"#
            + #"(?:(?:I meant|and meant)\s+([^.!?]+)|and then\s+((?-i:[A-Z0-9])\S*|(?:one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)))(?=[.!?]|$)"#)

    public static func apply(to text: String) -> String {
        var text = misheard.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "No, scrap that. I meant $1$2")
        // Each pass removes a command, so this always ends.
        while let (range, reach) = firstCommand(in: text) {
            let before = String(text[..<range.lowerBound])
            var rest = String(text[range.upperBound...].drop { ".,!;? ".contains($0) })
            if reach == .lastSentence, let joined = joining(before, replacement: rest) {
                text = joined
                continue
            }
            var kept = reach == .everything ? "" : withoutLastSentence(before)
            if kept.isEmpty || ".!?".contains(kept.last!), let first = rest.first {
                rest = first.uppercased() + rest.dropFirst()
            }
            if !kept.isEmpty, !rest.isEmpty { kept += " " }
            text = kept + rest
        }
        return text
    }

    /// "Is it Friday?" and "I meant Thursday." become "Is it Friday, no, I meant Thursday?"
    private static func joining(_ before: String, replacement rest: String) -> String? {
        guard let match = replacement.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)),
            let range = Range(match.range, in: rest)
        else { return nil }
        var sentence = before.trimmingCharacters(in: .whitespacesAndNewlines)
        while sentence.last == "," { sentence.removeLast() }
        guard !sentence.isEmpty else { return nil }
        var ending = rest[range.upperBound...].first.map(String.init) ?? ""
        if let last = sentence.last, ".!?".contains(last) {
            sentence.removeLast()
            ending = String(last)
        }
        let new = rest[range]
        let joined = new.hasPrefix("I") ? String(new) : new.prefix(1).lowercased() + new.dropFirst()
        return "\(sentence), no, \(joined)\(ending)\(rest[range.upperBound...].dropFirst())"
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
