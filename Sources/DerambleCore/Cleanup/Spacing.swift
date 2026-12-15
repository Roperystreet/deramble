/// Decides whether a space is needed between what is already there and what is about to be pasted.
public enum Spacing {
    /// - Parameters:
    ///   - before: The text before the cursor, if the app reveals it.
    ///   - followsLastPaste: Nothing has been typed or clicked since this app's last paste,
    ///     so the cursor is right after it even if the app reveals nothing.
    public static func separator(before: String?, followsLastPaste: Bool, text: String) -> String {
        guard let first = text.first, !first.isWhitespace, !".,;:!?)]}…%".contains(first) else { return "" }
        if let last = before?.last {
            return last.isWhitespace || "([{/\\@#“‘\"'-_$£€".contains(last) ? "" : " "
        }
        return followsLastPaste ? " " : ""
    }
}
