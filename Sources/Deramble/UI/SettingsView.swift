import AppKit
import DerambleCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    let deleteHistory: () async throws -> Void

    var body: some View {
        TabView {
            GeneralSettings(settings: settings)
                .tabItem { Label("General", systemImage: "gearshape") }
            PrivacySettings(settings: settings, deleteHistory: deleteHistory)
                .tabItem { Label("Privacy", systemImage: "hand.raised") }
        }
        .frame(width: 460, height: 400)
    }
}

private struct PrivacySettings: View {
    @ObservedObject var settings: AppSettings
    let deleteHistory: () async throws -> Void

    @State private var isConfirming = false
    @State private var result: String?

    var body: some View {
        Form {
            Section {
                Picker(selection: $settings.retention) {
                    ForEach(HistoryRetention.allCases, id: \.self) { Text($0.label) }
                } label: {
                    Text("Keep history for")
                    Text("The text of your dictations, stored only on this Mac. Audio is never saved. Choosing a shorter time deletes older entries straight away.")
                }
                LabeledContent {
                    Button("Delete All History…", role: .destructive) { isConfirming = true }
                } label: {
                    if let result { Text(result).foregroundStyle(.secondary) }
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Delete all history?", isPresented: $isConfirming) {
            Button("Delete All", role: .destructive) {
                Task {
                    do {
                        try await deleteHistory()
                        result = "History deleted"
                    } catch {
                        result = error.localizedDescription
                    }
                }
            }
        } message: {
            Text("This can't be undone.")
        }
    }
}

private struct GeneralSettings: View {
    @ObservedObject var settings: AppSettings
    @State private var isChoosingKey = false
    @State private var monitor: Any?
    @State private var microphones = Microphone.all.map { (id: $0.uniqueID, name: $0.localizedName) }

    var body: some View {
        Form {
            Section {
                LabeledContent("Hold key") {
                    HStack {
                        Text(isChoosingKey ? "Press a key, or Esc to cancel" : settings.holdKey.label)
                            .foregroundStyle(isChoosingKey ? .secondary : .primary)
                        Menu("Change") {
                            Button("§ (left of 1)") { settings.holdKey = .section }
                            Button("Caps Lock") { settings.holdKey = .capsLock }
                            Button("Other key…", action: chooseKey)
                        }
                        .fixedSize()
                    }
                }
                if settings.holdKey.isTypingKey {
                    Text("\(settings.holdKey.label) can't be typed normally while it is the hold key.")
                        .font(.callout).foregroundStyle(.orange)
                }
                Toggle(isOn: $settings.tapPassthrough) {
                    Text("Type the key's character on a quick tap")
                    Text("Characters appear when you let go of the key, so fast typing can swap letters (\"tset\" for \"test\").")
                }
            }
            Section {
                Picker(selection: $settings.microphoneID) {
                    Text("Automatic").tag(String?.none)
                    ForEach(microphones, id: \.id) { Text($0.name).tag(Optional($0.id)) }
                    if let id = settings.microphoneID, !microphones.contains(where: { $0.id == id }) {
                        Text("Not connected").tag(Optional(id))
                    }
                } label: {
                    Text("Microphone")
                    Text("Automatic uses your Mac's own microphone instead of Bluetooth headphones, which start slowly and miss your first words.")
                }
            }
            Section {
                Toggle("Play sounds", isOn: $settings.sounds)
                Toggle(isOn: Binding(get: { settings.launchAtLogin }, set: { settings.launchAtLogin = $0 })) {
                    Text("Launch at login")
                    if let error = settings.launchAtLoginError { Text(error).foregroundStyle(.red) }
                }
            }
        }
        .formStyle(.grouped)
        .onDisappear(perform: stopChoosing)
    }

    private func chooseKey() {
        stopChoosing()
        isChoosingKey = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode != 53, let label = label(for: event) {  // 53 is Esc
                settings.holdKey = HoldKey(keyCode: event.keyCode, label: label)
            }
            stopChoosing()
            return nil
        }
    }

    private func stopChoosing() {
        isChoosingKey = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func label(for event: NSEvent) -> String? {
        switch event.keyCode {
        case 36, 48, 49, 51, 76: return nil  // Return, Tab, Space, Delete and Enter are too useful to lose.
        case 10: return HoldKey.section.label
        default: break
        }
        guard let scalar = event.charactersIgnoringModifiers?.unicodeScalars.first else { return nil }
        let functionKeys = NSF1FunctionKey...NSF35FunctionKey
        if functionKeys.contains(Int(scalar.value)) { return "F\(Int(scalar.value) - NSF1FunctionKey + 1)" }
        guard scalar.value > 32, !(0xF700...0xF8FF).contains(scalar.value) else { return nil }
        return String(scalar).uppercased()
    }
}
