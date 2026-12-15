import AVFoundation
import AppKit

@MainActor
enum Permissions {
    static var microphone: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }
    static var accessibility: Bool { AXIsProcessTrusted() }
    static var allGranted: Bool { microphone == .authorized && accessibility }

    static func requestMicrophone() async {
        if microphone == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        } else {
            openSettings("Privacy_Microphone")
        }
    }

    /// Adds the app to the Accessibility list, then opens the pane where the user switches it on.
    static func requestAccessibility() {
        let prompt = "AXTrustedCheckOptionPrompt" as CFString
        _ = AXIsProcessTrustedWithOptions([prompt: false] as CFDictionary)
        openSettings("Privacy_Accessibility")
    }

    private static func openSettings(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}
