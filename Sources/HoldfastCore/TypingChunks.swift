/// Splits text for synthetic key events, which carry at most 20 UTF-16 units each,
/// without cutting an emoji or accented character in half.
public enum TypingChunks {
    public static let limit = 20

    public static func split(_ text: String) -> [[UInt16]] {
        var chunks: [[UInt16]] = []
        var current: [UInt16] = []
        for character in text {
            let units = Array(String(character).utf16)
            if !current.isEmpty, current.count + units.count > limit {
                chunks.append(current)
                current = []
            }
            current += units
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }
}
