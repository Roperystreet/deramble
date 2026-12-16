import Foundation

/// Fixes slips the small on-device model makes often enough to be worth handling in code.
public enum LocalPolish {
    /// Runs on the tagged reply, before the guardrails count its words.
    public static func withoutRepeatedContext(_ reply: String, before: String?) -> String {
        guard let before = before?.trimmingCharacters(in: .whitespacesAndNewlines), !before.isEmpty,
            let tag = reply.range(of: "<text>")
        else { return reply }
        // The model sometimes starts by repeating the end of the text before the cursor.
        let body = reply[tag.upperBound...]
        let words = before.split(separator: " ")
        for start in words.indices where words.count - start >= 3 {
            let tail = words[start...].joined(separator: " ")
            if let match = body.range(of: tail, options: [.caseInsensitive, .anchored]) {
                return String(reply[..<tag.upperBound]) + body[match.upperBound...].drop { $0 == " " }
            }
        }
        return reply
    }

    public static func finish(_ text: String, for request: CleanupRequest) -> String {
        var text = text.replacingOccurrences(of: #"\bi\b(?!\.)"#, with: "I", options: .regularExpression)
        // Code and product names often use American spelling, so leave prompts as they are.
        if request.mode != .prompt { text = BritishSpelling.apply(to: text) }
        let before = request.context.textBefore?.trimmingCharacters(in: .whitespaces) ?? ""
        // Given an unfinished sentence before the cursor, a model sometimes ends that one first: "? My view is…"
        if let start = text.firstIndex(where: { !",.!?;: ".contains($0) }), request.transcript.first.map({ !",.!?;:".contains($0) }) ?? false {
            text = String(text[start...])
        }
        text = withQuestionMarks(text, spoken: request.transcript)
        text = withOriginalSymbols(text, spoken: request.transcript)
        if let first = text.first, before.isEmpty || ".!?\n".contains(before.last!) {
            text = first.uppercased() + text.dropFirst()
        }
        return text
    }
}

extension LocalPolish {
    /// A corrected question often comes back as a statement. If it still starts as the question did, it is one.
    static func withQuestionMarks(_ text: String, spoken: String) -> String {
        let questions = Set(sentences(in: spoken).filter { $0.hasSuffix("?") }.map(opening))
        guard !questions.isEmpty else { return text }
        var result = text
        // Backwards, so earlier positions stay right. Both marks are one character, so nothing moves anyway.
        for range in sentenceRanges(in: text).reversed() {
            let sentence = String(text[range])
            if sentence.hasSuffix("."), questions.contains(opening(sentence)) {
                let end = result.index(before: range.upperBound)
                result.replaceSubrange(end..<range.upperBound, with: "?")
            }
        }
        return result
    }

    private static func sentences(in text: String) -> [String] { sentenceRanges(in: text).map { String(text[$0]) } }

    private static func sentenceRanges(in text: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var rest = text.startIndex..<text.endIndex
        while let range = text.range(of: #"\S[^.!?\n]*(?:[.!?](?!\s|$)[^.!?\n]*)*[.!?](?=\s|$)"#, options: .regularExpression, range: rest) {
            ranges.append(range)
            rest = range.upperBound..<text.endIndex
        }
        return ranges
    }

    /// The first three words, which is enough to recognise a sentence by.
    private static func opening(_ sentence: String) -> String {
        sentence.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }.prefix(3).joined(separator: " ")
    }
}

extension LocalPolish {
    /// Models like to "improve" paths, so "source/button.tsx" comes back as "src/Button.tsx". This puts back what was said.
    static func withOriginalSymbols(_ text: String, spoken: String) -> String {
        let said = symbolRanges(in: spoken).map { String(spoken[$0]) }
        let written = symbolRanges(in: text)
        guard said.count == written.count else { return text }
        var result = text
        for (range, original) in zip(written, said).reversed() where marks(in: text[range]) == marks(in: original[...]) {
            result.replaceSubrange(range, with: original)
        }
        return result
    }

    /// How many paths, commands and the like there are, leaving out anything with only dots, such as "a.m.".
    static func commandCount(in text: String) -> Int {
        symbolRanges(in: text).count { range in text[range].contains { "/_\\".contains($0) } }
    }

    /// Paths, commands, file names and the like, without the punctuation around them.
    private static func symbolRanges(in text: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var start = text.startIndex
        while let range = text.range(
            of: #"(?<![\w/])/?\w[\w-]*(?:[/_\\.]\w[\w-]*)+|(?<![\w/])/\w[\w-]*"#, options: .regularExpression, range: start..<text.endIndex)
        {
            // Numbers such as 9.30 and 24/7 are the model's business.
            if text[range].contains(where: \.isLetter) { ranges.append(range) }
            start = range.upperBound
        }
        return ranges
    }

    private static func marks(in text: Substring) -> [Character] { text.filter { "/_\\.".contains($0) } .map { $0 } }
}

enum BritishSpelling {
    /// Beginnings of words, so "organiz" covers organize, organized and organization.
    private static let stems: [String: String] = [
        "organiz": "organis", "analyz": "analys", "realiz": "realis", "recogniz": "recognis", "prioritiz": "prioritis",
        "optimiz": "optimis", "summariz": "summaris", "apologiz": "apologis", "customiz": "customis",
        "finaliz": "finalis", "minimiz": "minimis", "maximiz": "maximis", "specializ": "specialis",
        "utiliz": "utilis", "emphasiz": "emphasis", "categoriz": "categoris", "standardiz": "standardis",
        "color": "colour", "favor": "favour", "flavor": "flavour", "behavior": "behaviour", "neighbor": "neighbour",
        "honor": "honour", "labor": "labour", "rumor": "rumour", "humor": "humour", "traveling": "travelling",
        "traveled": "travelled", "canceled": "cancelled", "canceling": "cancelling", "modeling": "modelling",
        "labeled": "labelled", "fulfill": "fulfil",
    ]
    private static let words: [String: String] = [
        "center": "centre", "centers": "centres", "theater": "theatre", "theaters": "theatres", "gray": "grey",
        "catalog": "catalogue", "catalogs": "catalogues", "dialog": "dialogue", "defense": "defence",
        "offense": "offence", "jewelry": "jewellery", "aluminum": "aluminium", "pajamas": "pyjamas",
    ]
    /// Already right in British English, although they start like a word above.
    private static let exceptions: Set<String> = [
        "coloration", "laboratory", "laboratories", "laborious", "honorary", "humorous", "fulfilled", "fulfilling",
    ]

    static func apply(to text: String) -> String {
        var result = ""
        var rest = text[...]
        while let range = rest.range(of: "[A-Za-z]+", options: .regularExpression) {
            result += rest[..<range.lowerBound]
            result += british(String(rest[range]))
            rest = rest[range.upperBound...]
        }
        return result + rest
    }

    private static func british(_ word: String) -> String {
        let lower = word.lowercased()
        // A capital in the middle or at the start of a name ("Center Parcs") is left alone unless the whole word is known.
        guard !exceptions.contains(lower), word.dropFirst() == lower.dropFirst() else { return word }
        let replaced: String
        if let exact = words[lower] {
            replaced = exact
        } else if let stem = stems.keys.first(where: { lower.hasPrefix($0) }) {
            replaced = stems[stem]! + lower.dropFirst(stem.count)
        } else {
            return word
        }
        return word.first!.isUppercase ? replaced.prefix(1).uppercased() + replaced.dropFirst() : replaced
    }
}
