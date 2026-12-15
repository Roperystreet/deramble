import Foundation

/// Everything around the light model. It is good at punctuation and corrections, but it can't follow
/// instructions, so fillers, spoken formatting, numbered lists and currency are handled here in code.
public enum LightTidy {
    /// The model was trained on these exact lines. "Formal" only means it keeps the final full stop.
    public static let opening = "tone: formal\n"

    public static func message(for request: CleanupRequest) -> String {
        var message = ""
        if let before = request.context.textBefore, !before.isEmpty {
            message += "before: \(oneLine(String(before.suffix(200))))\n"
        }
        return message + "text: \(oneLine(request.transcript))\nout:"
    }

    /// Splits the dictation at spoken line breaks, has `tidy` work on each passage, and puts them back together.
    public static func apply(to request: CleanupRequest, tidy: (CleanupRequest) throws -> String) rethrows -> String {
        let passages = passages(in: withSpokenPunctuation(withoutFillers(request.transcript)))
        var result = ""
        for (index, passage) in passages.enumerated() {
            var part = request
            part.transcript = passage.text
            if index > 0 { part.context.textBefore = nil }
            result += passage.lead
            if passage.text.isEmpty { continue }
            // A greeting or a sign-off on its own line doesn't want a full stop added.
            let isPlain = passages.count > 1 && !SpokenCues.needsModel(passage.text)
            result += isPlain ? LocalPolish.finish(passage.text, for: part) : try tidy(part)
        }
        result = withRightCurrency(result, spoken: request.transcript)
        return request.mode == .document || request.mode == .prompt ? withNumberedList(result) : result
    }

    // MARK: - Before the model

    static func withoutFillers(_ text: String) -> String {
        let filler = #"(?<![\w'’-])(?:[Uu]+m+|[Uu]+h+|[Ee]rm+|[Hh]m+)(?![\w'’-])"#
        var text = text
        // One that stands alone, or starts a sentence, takes its own punctuation with it.
        text = replace(#"(^|[.!?])\s*\#(filler)[.,!?…]*"#, in: text, with: "$1")
        text = replace(#"\s*\#(filler),?"#, in: text, with: "")
        text = replace(#",\s*you know,"#, in: text, with: ",")
        text = replace(#",\s*like,"#, in: text, with: "")
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// Words that mean the next one is being talked about, as in "a new line" or "the last full stop".
    private static let mentioned =
        #"(?<!\b(?:a|an|the|this|that|each|every|another|any|no|one|your|my|our|his|her|their|its|first|second|third|last|next|final|single|extra|missing|oxford|serial|of|with|word)\s)"#

    static func withSpokenPunctuation(_ text: String) -> String {
        var text = text
        for (spoken, mark) in [("comma", ","), ("full stop", "."), ("question mark", "?"), ("exclamation mark", "!")] {
            text = replace(
                #"(?<=\w)[\s,.;?!]+\#(mentioned)\b\#(spoken)\b(?![\s-]+(?:separated|delimited))[,.;?!]*"#,
                in: text, with: mark, ignoringCase: true)
        }
        return text
    }

    struct Passage: Equatable {
        /// What goes in front: a line break, a blank line, or a bullet.
        var lead: String
        var text: String
    }

    static func passages(in text: String) -> [Passage] {
        let pattern = regex(
            #"\s*\#(mentioned)\b(new line|new paragraph|bullet point)\b(?!\s+(?:of|manager|managers|item|items)\b)[\s,.;:]*"#,
            ignoringCase: true)
        var passages: [Passage] = []
        var lead = ""
        var start = text.startIndex
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text), let command = Range(match.range(at: 1), in: text) else { continue }
            var passage = String(text[start..<range.lowerBound])
            // "Thanks, new line" wants its comma. "Milk, bullet point" doesn't.
            if text[command].lowercased() == "bullet point", passage.last == "," { passage.removeLast() }
            passages.append(Passage(lead: lead, text: passage))
            switch text[command].lowercased() {
            case "new paragraph": lead = "\n\n"
            case "bullet point": lead = "\n- "
            default: lead = "\n"
            }
            start = range.upperBound
        }
        passages.append(Passage(lead: lead, text: String(text[start...])))
        // Starting with a command leaves an empty passage in front. A bullet needs no line break there.
        if passages.count > 1, passages[0].text.isEmpty, passages[1].lead == "\n- " {
            passages.removeFirst()
            passages[0].lead = "- "
        }
        return passages
    }

    // MARK: - After the model

    /// The model turns every amount into dollars.
    static func withRightCurrency(_ text: String, spoken: String) -> String {
        guard text.contains("$"), !matches(spoken, #"\$|\b(?:dollars?|bucks?|usd)\b"#) else { return text }
        if matches(spoken, #"£|\b(?:pounds?|quid|gbp)\b"#) { return text.replacingOccurrences(of: "$", with: "£") }
        if matches(spoken, #"€|\b(?:euros?|eur)\b"#) { return text.replacingOccurrences(of: "$", with: "€") }
        return text
    }

    private static let ordinals = ["First", "Second", "Third", "Fourth", "Fifth", "Sixth", "Seventh", "Eighth", "Ninth", "Tenth"]

    /// Turns sentences that start "First," "Second," and so on into a numbered list.
    static func withNumberedList(_ text: String) -> String {
        var markers: [Range<String.Index>] = []
        for ordinal in ordinals {
            let start = markers.last?.upperBound ?? text.startIndex
            let pattern = regex(#"(?:^|(?<=[.!?:]\s))(?:And\s+)?\#(ordinal)(?:ly)?,\s*"#, ignoringCase: true)
            guard let match = pattern.firstMatch(in: text, range: NSRange(start..., in: text)),
                let range = Range(match.range, in: text)
            else { break }
            markers.append(range)
        }
        guard markers.count >= 2 else { return text }

        var lines: [String] = []
        let intro = text[..<markers[0].lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        if !intro.isEmpty { lines.append(intro) }
        var rest = ""
        for (index, marker) in markers.enumerated() {
            var item = String(text[marker.upperBound..<(index + 1 < markers.count ? markers[index + 1].lowerBound : text.endIndex)])
            // Nothing says where the last item stops, so take one sentence.
            if index == markers.count - 1, let end = item.range(of: #"[.!?](?=\s)"#, options: .regularExpression) {
                rest = item[end.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                item = String(item[..<end.upperBound])
            }
            item = item.trimmingCharacters(in: .whitespacesAndNewlines)
            lines.append("\(index + 1). \(item.prefix(1).uppercased())\(item.dropFirst())")
        }
        return lines.joined(separator: "\n") + (rest.isEmpty ? "" : "\n\n\(rest)")
    }

    // MARK: - Helpers

    /// A line break would look like the start of another field.
    private static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func replace(
        _ pattern: String, in text: String, with template: String, ignoringCase: Bool = false
    ) -> String {
        regex(pattern, ignoringCase: ignoringCase)
            .stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    private static func regex(_ pattern: String, ignoringCase: Bool) -> NSRegularExpression {
        // The patterns are fixed, so a failure is a programming error the tests catch.
        try! NSRegularExpression(pattern: pattern, options: ignoringCase ? .caseInsensitive : [])
    }
}
