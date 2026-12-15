/// Turns what the speech model heard into what gets pasted.
public enum TextProcessor {
    public static func process(_ heard: String, dictionary: PersonalDictionary, snippets: Snippets) -> String {
        if let expansion = snippets.expansion(for: heard) { return expansion }
        let corrected = dictionary.apply(to: heard)
        // A trigger can contain a word the dictionary had to fix first.
        return snippets.expansion(for: corrected) ?? corrected
    }
}
