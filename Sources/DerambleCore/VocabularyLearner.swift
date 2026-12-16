import Foundation

/// Finds the names and terms in someone's writing that a speech model is likely to get wrong.
public enum VocabularyLearner {
    public struct Suggestion: Equatable, Sendable, Identifiable {
        public var word: String
        public var count: Int
        public var id: String { word }
    }

    public enum Familiarity: Sendable {
        /// An everyday word, or a mistyped one.
        case everyday
        /// A name that spell checkers know, though a speech model may not.
        case name
        case unknown
    }

    /// Common first halves of two capitalised words that aren't a name, such as "My GitHub".
    private static let notNames: Set<String> = [
        "a", "an", "the", "my", "our", "your", "his", "her", "its", "their", "this", "that", "i", "we", "you", "he", "she", "they",
        "it", "and", "but", "or", "so", "if", "in", "on", "at", "to", "for", "from", "with", "is", "are", "no", "yes", "hi", "hey",
        "dear", "thanks", "ok", "okay", "can", "what", "how", "when", "where", "why", "who", "happy", "please", "use", "ask",
    ]

    /// Everyday words that sound like a word used at work. Speech models pick the everyday one.
    private static let soundAlikes: [(wanted: String, heard: String)] = [
        ("sync", "sink"), ("cache", "cash"), ("queue", "cue"), ("site", "sight"), ("byte", "bite"), ("suite", "sweet"),
        ("repo", "reap"), ("tier", "tear"), ("seed", "cede"), ("vial", "vile"), ("mint", "meant"), ("ether", "either"),
    ]

    /// `known` words are left out.
    public static func suggestions(
        from text: String, known: Set<String> = [], limit: Int = 60, familiarity: (String) -> Familiarity
    ) -> [Suggestion] {
        let known = Set(known.map { $0.lowercased() })
        var spellings: [String: [String: Int]] = [:]
        var names: [String: Int] = [:]
        for line in plain(text).split(whereSeparator: \.isNewline) {
            var previous: String?
            for piece in line.split(whereSeparator: { $0 == " " || $0 == "\t" }) {
                let word = trimmed(String(piece))
                guard isWord(word) else { previous = nil; continue }
                spellings[word.lowercased(), default: [:]][word, default: 0] += 1
                // Two capitalised words in a row are usually a name, when at least one is unusual.
                if let previous, isCapitalised(previous), isCapitalised(word) { names["\(previous) \(word)", default: 0] += 1 }
                previous = piece.last.map { $0.isLetter || $0.isNumber } ?? false ? word : nil
            }
        }

        var found: [Suggestion] = []
        for (key, forms) in spellings where !known.contains(key) && key.count >= 3 {
            let count = forms.values.reduce(0, +)
            // The most used spelling, preferring one with capitals when it's close.
            let best = forms.max { ($0.value, hasInnerCapital($0.key) ? 1 : 0, $0.key) < ($1.value, hasInnerCapital($1.key) ? 1 : 0, $1.key) }!.key
            if let pair = soundAlikes.first(where: { $0.wanted == key }) {
                let rival = spellings[pair.heard]?.values.reduce(0, +) ?? 0
                if count >= 2, count > rival * 3 { found.append(Suggestion(word: key, count: count)) }
                continue
            }
            // Speech models already know how to spell things out.
            if best.allSatisfy({ !$0.isLetter || $0.isUppercase }) { continue }
            let isMixed = hasInnerCapital(best)
            switch familiarity(isMixed ? key : best) {
            case .everyday where !isMixed: continue
            case .name where count < 2 && !isMixed: continue
            default: break
            }
            // Seen once, a lowercase oddity is probably a typo.
            if count >= 2 || isMixed || isCapitalised(best) { found.append(Suggestion(word: best, count: count)) }
        }
        for (name, count) in names where count >= 2 && !known.contains(name.lowercased()) {
            let words = name.split(separator: " ").map(String.init)
            if words.contains(where: { notNames.contains($0.lowercased()) || $0.allSatisfy(\.isUppercase) }) { continue }
            found.append(Suggestion(word: name, count: count))
        }
        return Array(found.sorted { ($0.count, $1.word) > ($1.count, $0.word) }.prefix(limit))
    }

    /// The words you typed in Claude Code's chat files, one JSON object per line.
    public static func messages(inClaudeChat contents: String) -> String {
        struct Line: Decodable {
            struct Message: Decodable { var content: Content }
            enum Content: Decodable {
                case text(String), blocks([Block])
                struct Block: Decodable { var type: String; var text: String? }
                init(from decoder: any Decoder) throws {
                    let value = try decoder.singleValueContainer()
                    if let text = try? value.decode(String.self) { self = .text(text) } else { self = .blocks(try value.decode([Block].self)) }
                }
                var text: String {
                    switch self {
                    case .text(let text): text
                    case .blocks(let blocks): blocks.filter { $0.type == "text" }.compactMap(\.text).joined(separator: "\n")
                    }
                }
            }
            var type: String
            var isMeta: Bool?
            var isSidechain: Bool?
            var isCompactSummary: Bool?
            var message: Message?
        }
        let decoder = JSONDecoder()
        return contents.split(separator: "\n").compactMap { line -> String? in
            // Most lines are tool output, which can be huge, so skip them before decoding.
            guard line.utf8.count < 20_000, line.contains("\"user\""), !line.contains("toolUseResult"), let entry = try? decoder.decode(Line.self, from: Data(line.utf8)),
                entry.type == "user", entry.isMeta != true, entry.isSidechain != true, entry.isCompactSummary != true,
                let text = entry.message?.content.text
            else { return nil }
            // Long messages are nearly always pasted, and tags mark text the app added.
            return text.isEmpty || text.count > 3000 || text.contains("<") ? nil : text
        }.joined(separator: "\n")
    }

    // MARK: - Words

    /// Without links, addresses, code and Slack's markup.
    private static func plain(_ text: String) -> String {
        [#"```[\s\S]*?```"#, #"`[^`\n]*`"#, #"<[^>\n]*>"#, #"\S+@\S+"#, #"\S*(?:://|www\.)\S*"#, #"\S*[/\\_=]\S*"#, #":[a-z_+-]+:"#]
            .reduce(text) { $0.replacingOccurrences(of: $1, with: " . ", options: .regularExpression) }
    }

    private static func trimmed(_ piece: String) -> String {
        var word = piece.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        for ending in ["'s", "’s"] where word.hasSuffix(ending) { word.removeLast(2) }
        return word
    }

    /// Letters, perhaps with a digit or a hyphen. Leaves out codes, file names and times.
    private static func isWord(_ word: String) -> Bool {
        guard let first = word.first, first.isLetter, word.count <= 24 else { return false }
        return word.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } && word.filter(\.isNumber).count <= 1
    }

    private static func isCapitalised(_ word: String) -> Bool { word.first?.isUppercase ?? false }
    static func hasInnerCapital(_ word: String) -> Bool { word.dropFirst().contains(where: \.isUppercase) }
}
