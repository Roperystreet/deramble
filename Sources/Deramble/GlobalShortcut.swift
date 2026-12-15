import AppKit
import Carbon.HIToolbox

/// Ctrl+Option+V anywhere on the Mac: paste the last dictation again.
@MainActor
final class GlobalShortcut {
    private let action: () -> Void
    private var hotKey: EventHotKeyRef?

    init(action: @escaping () -> Void) {
        self.action = action
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, context in
                let this = Unmanaged<GlobalShortcut>.fromOpaque(context!).takeUnretainedValue()
                MainActor.assumeIsolated { this.action() }
                return noErr
            },
            1, &pressed, Unmanaged.passUnretained(self).toOpaque(), nil)
        RegisterEventHotKey(
            UInt32(kVK_ANSI_V), UInt32(controlKey | optionKey),
            EventHotKeyID(signature: 0x4452_4D42, id: 1),  // "DRMB"
            GetApplicationEventTarget(), 0, &hotKey)
    }

    /// Waits for Ctrl and Option to be let go, so they don't combine with the paste. Gives up after a second.
    static func waitForRelease() async {
        for _ in 0..<50 {
            let held = CGEventSource.flagsState(.combinedSessionState)
            if held.isDisjoint(with: [.maskControl, .maskAlternate]) { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }
}
