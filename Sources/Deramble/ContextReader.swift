import AppKit
import DerambleCore

/// Reads what surrounds the cursor, so cleanup can match it. Best effort: many apps reveal nothing.
enum ContextReader {
    private static let limit = 500

    /// Can take a few tenths of a second in slow apps, so call it off the main thread.
    static func read(appName: String, bundleID: String, processID: pid_t) -> DictationContext {
        let field = FocusedField.current()
        return DictationContext(
            appName: appName, bundleID: bundleID,
            windowTitle: windowTitle(of: processID),
            textBefore: field.map { String($0.textBefore.suffix(limit)) },
            selectedText: field.map { String($0.selectedText.prefix(limit)) })
    }

    private static func windowTitle(of processID: pid_t) -> String? {
        let app = AXUIElementCreateApplication(processID)
        AXUIElementSetMessagingTimeout(app, 0.1)
        guard let window = FocusedField.copy(kAXFocusedWindowAttribute, of: app),
            CFGetTypeID(window) == AXUIElementGetTypeID()
        else { return nil }
        return FocusedField.copy(kAXTitleAttribute, of: window as! AXUIElement) as? String
    }
}
