import Foundation

/// Spots phrases that change how a dictation has to be handled, without calling a model.
public enum SpokenCues {
    /// The speaker may be taking words back, so a much shorter result is plausible.
    public static func mayRetract(_ text: String) -> Bool {
        matches(
            text,
            #"\b(scrap|delete|strike|ignore|forget|undo|cancel|remove|take (that|it|out|back)|never ?mind|didn'?t mean|start (again|over)|not that|no|wait|actually|sorry|i mean|rather|make (it|that))\b"#)
    }

    /// Too little to be worth a model call, unless something in it needs interpreting.
    public static func needsModel(_ text: String) -> Bool {
        if text.split(whereSeparator: \.isWhitespace).count >= 8 { return true }
        return mayRetract(text)
            || matches(
                text,
                #"\b(um+|uh+|er+m?|you know|sort of|like|new (line|paragraph)|bullet( point)?|full stop|comma|question mark|exclamation mark|colon)\b"#)
    }

    /// The whole dictation is a request to take back the one before it.
    public static func isUndo(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter && $0 != "'" && $0 != "’" }.joined(separator: " ")
            .replacingOccurrences(of: "’", with: "'")
        return matches(
            words,
            #"^((ok|okay|no|oh|actually|sorry|wait|please|can you|just) )*((scrap|delete|undo|strike|remove|take out|get rid of|ignore|forget) (that|it|the last (bit|part|one|sentence|thing)|that last (bit|part|one|sentence|thing)|all of that)|i didn't mean that|undo)( please)?$"#)
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
