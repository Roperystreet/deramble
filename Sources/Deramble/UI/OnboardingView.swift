import AVFoundation
import SwiftUI

struct OnboardingView: View {
    let keyLabel: String
    let onReady: () -> Void

    @State private var microphone = Permissions.microphone
    @State private var accessibility = Permissions.accessibility

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Set up Deramble").font(.title2.bold())
                Text("Hold \(keyLabel), speak, and let go. Your words appear at the cursor. Speech is turned into text on this Mac and the audio never leaves it.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            PermissionRow(
                title: "Microphone", detail: "Hears you while the key is held.",
                granted: microphone == .authorized,
                button: microphone == .notDetermined ? "Allow" : "Open Settings"
            ) { Task { await Permissions.requestMicrophone() } }
            PermissionRow(
                title: "Accessibility", detail: "Detects the hold key and pastes your text.",
                granted: accessibility, button: "Open Settings"
            ) { Permissions.requestAccessibility() }
            if !accessibility {
                Text("Already switched on? After an update, macOS can hold on to the old version. Select Deramble in the list, click −, then add it again with +.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if microphone == .authorized && accessibility {
                Text("All set. Hold \(keyLabel) in any text field to try it.").font(.callout)
            }
        }
        .padding(24)
        .frame(width: 480)
        .task {
            // macOS sends no notification when access is granted, so check while this window is open.
            while !Task.isCancelled {
                microphone = Permissions.microphone
                accessibility = Permissions.accessibility
                if accessibility { onReady() }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool
    let button: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(granted ? Color.green : Color.secondary)
                .accessibilityLabel(granted ? "Granted" : "Not granted")
            VStack(alignment: .leading, spacing: 2) {
                Text(title).bold()
                Text(detail).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if !granted { Button(button, action: action) }
        }
    }
}
