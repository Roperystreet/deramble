/// Finishes off short dictations that don't need a model.
public enum QuickTidy {
    public static func apply(to text: String) -> String {
        guard let first = text.first, let last = text.last else { return text }
        let capitalised = first.uppercased() + text.dropFirst()
        return last.isLetter || last.isNumber ? capitalised + "." : capitalised
    }
}
