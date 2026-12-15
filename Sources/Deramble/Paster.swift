import AppKit
import Carbon.HIToolbox
import DerambleCore

/// Puts text at the cursor by pasting, then gives the user their clipboard back.
@MainActor
enum Paster {
    enum Failure: LocalizedError {
        case secureField
        var errorDescription: String? { "Can't type into a password field" }
    }

    /// Returns once the paste has been sent. The returned task finishes when the clipboard is restored,
    /// and must be awaited before pasting again.
    static func insert(_ unspaced: String) throws -> Task<Void, Never> {
        guard !IsSecureEventInputEnabled() else { throw Failure.secureField }

        let pasteboard = NSPasteboard.general
        let saved = contents(of: pasteboard)
        let before = FocusedField.current()
        let text =
            Spacing.separator(before: before?.textBefore, followsLastPaste: cursorFollowsLastPaste, text: unspaced)
            + unspaced

        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Asks clipboard managers not to keep this temporary copy.
        item.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        pasteboard.writeObjects([item])
        let ourChange = pasteboard.changeCount
        pressCommand(kVK_ANSI_V)
        lastPaste = (NSWorkspace.shared.frontmostApplication?.processIdentifier, ProcessInfo.processInfo.systemUptime)

        return Task {
            try? await Task.sleep(for: .milliseconds(500))
            if pasteboard.changeCount == ourChange {
                pasteboard.clearContents()
                pasteboard.writeObjects(saved)
            }
            // Only type when the field certainly ignored the paste. Pasting twice is worse than a miss.
            if let before, let after = before.reread(), after.isUnchanged(from: before), before.text != text {
                type(text)
            }
        }
    }

    // MARK: - Last paste

    private static var lastPaste: (app: pid_t?, time: TimeInterval)?

    /// True when nothing has been typed or clicked since the last paste, in the same app.
    static var cursorFollowsLastPaste: Bool {
        guard let lastPaste, lastPaste.app == NSWorkspace.shared.frontmostApplication?.processIdentifier else {
            return false
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - lastPaste.time
        let sinceClick = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown)
        return HotkeyTap.lastTyping.withLock { $0 } < lastPaste.time && sinceClick > elapsed
    }

    /// Takes back the last paste with Cmd+Z. Only safe while `cursorFollowsLastPaste` is true.
    static func undoLastPaste() {
        pressCommand(kVK_ANSI_Z)
        lastPaste = nil
    }

    private static func contents(of pasteboard: NSPasteboard) -> [NSPasteboardItem] {
        (pasteboard.pasteboardItems ?? []).map { original in
            let copy = NSPasteboardItem()
            for type in original.types {
                if let data = original.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
    }

    private static func pressCommand(_ key: Int) {
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: isDown)
            event?.flags = .maskCommand
            post(event)
        }
    }

    private static func type(_ text: String) {
        for chunk in TypingChunks.split(text) {
            for isDown in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: isDown)
                event?.flags = []
                event?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                post(event)
            }
        }
    }

    private static func post(_ event: CGEvent?) {
        event?.setIntegerValueField(.eventSourceUserData, value: HotkeyTap.syntheticMarker)
        event?.post(tap: .cgSessionEventTap)
    }
}
