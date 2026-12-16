/// Applies the user's dictionary and snippets to what the speech model heard.
public enum TextProcessor {
    public enum Result: Equatable, Sendable {
        /// Paste exactly this.
        case snippet(String)
        /// Ordinary speech, ready for cleanup.
        case speech(String)
    }

    public static func process(_ heard: String, dictionary: PersonalDictionary, snippets: Snippets) -> Result {
        if let expansion = snippets.expansion(for: heard) { return .snippet(expansion) }
        let corrected = SpokenSymbols.apply(to: dictionary.apply(to: heard))
        // A trigger can contain a word the dictionary had to fix first.
        if let expansion = snippets.expansion(for: corrected) { return .snippet(expansion) }
        return .speech(corrected)
    }
}
