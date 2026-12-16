import Foundation

/// Checks a model's reply before it is allowed anywhere near the user's document.
public enum Guardrails {
    public enum Rejection: Error, Equatable {
        case noTextTag, tooLong, tooShort, tooManyNewWords, lostSymbol
    }

    public static func accept(_ reply: String, for transcript: String) throws(Rejection) -> String {
        guard let start = reply.range(of: "<text>"),
            let end = reply.range(of: "</text>", options: .backwards), start.upperBound <= end.lowerBound
        else { throw .noTextTag }
        let text = withoutEmDashes(String(reply[start.upperBound..<end.lowerBound]))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let spoken = words(transcript)
        let written = words(text)
        // A couple of words either way says nothing when the dictation is short.
        if Double(written.count) > max(Double(spoken.count) * 1.4, Double(spoken.count) + 2) { throw .tooLong }
        if Double(written.count) < Double(spoken.count) * 0.5, !SpokenCues.mayRetract(transcript) { throw .tooShort }

        // A model can take "run /review" as a slip and drop the command.
        if !SpokenCues.mayRetract(transcript), LocalPolish.commandCount(in: text) < LocalPolish.commandCount(in: transcript) {
            throw .lostSymbol
        }

        // Tidying reuses the speaker's words. A reply full of new ones is an answer, not a tidy-up.
        let known = Set(spoken)
        let new = written.filter { !known.contains($0) && !$0.contains(where: \.isNumber) }
        if new.count > 3, Double(new.count) > Double(written.count) * 0.4 { throw .tooManyNewWords }
        return text
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "’" }.map(String.init)
    }

    private static func withoutEmDashes(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s*—\s*"#, with: ", ", options: .regularExpression)
    }
}
