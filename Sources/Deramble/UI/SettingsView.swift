import AppKit
import DerambleCore
import DerambleLocalModel
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    let deleteHistory: () async throws -> Void

    var body: some View {
        TabView {
            GeneralSettings(settings: settings)
                .tabItem { Label("General", systemImage: "gearshape") }
            CleanupSettings(settings: settings)
                .tabItem { Label("Cleanup", systemImage: "wand.and.stars") }
            WordsSettings()
                .tabItem { Label("Words", systemImage: "text.book.closed") }
            PrivacySettings(settings: settings, deleteHistory: deleteHistory)
                .tabItem { Label("Privacy", systemImage: "hand.raised") }
        }
        .frame(width: 460, height: 400)
    }
}

private struct CleanupSettings: View {
    @ObservedObject var settings: AppSettings
    @State private var newKey = ""
    @State private var result: String?
    @State private var isTesting = false

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $settings.cleanup) {
                    Text("Clean up dictation")
                    Text("Removes fillers, fixes punctuation and follows corrections such as \"scrap that\".")
                }
            }
            if settings.cleanup {
                Section {
                    Picker("Clean up with", selection: $settings.engine) {
                        Text("Full, on this Mac").tag(CleanupEngine.full)
                        Text("Light, on this Mac").tag(CleanupEngine.light)
                        Text("Claude Haiku, online").tag(CleanupEngine.claude)
                    }
                }
                if let model = settings.engine.model {
                    // A new identity for each model, so one's download doesn't show under the other.
                    LocalModelSection(model: model).id(model)
                } else {
                    claudeSection
                }
            }
        }
        .formStyle(.grouped)
        .task(id: settings.engine) {
            if settings.engine == .claude, settings.apiKey == nil { await settings.loadAPIKey() }
        }
    }

    private var claudeSection: some View {
        Section {
            if settings.apiKey == nil {
                SecureField("Anthropic API key", text: $newKey, prompt: Text("sk-ant-…"))
                    .onSubmit(save)
                HStack {
                    if let result { Text(result).foregroundStyle(.secondary) }
                    Spacer()
                    Button("Save", action: save).disabled(trimmedKey.isEmpty)
                }
            } else {
                LabeledContent("Anthropic API key", value: "Saved in your keychain")
                HStack {
                    if let result { Text(result).foregroundStyle(.secondary) }
                    Spacer()
                    Button("Test Key", action: test).disabled(isTesting)
                    Button("Remove", role: .destructive) { change(to: nil, message: "Key removed") }
                }
            }
        } footer: {
            Text("Cleanup uses Claude Haiku and is billed to the Console account the key belongs to. For each dictation it sends Anthropic the text you spoke, your vocabulary list, the app's name and window title, any selected text, and up to 500 characters before your cursor. Audio is never sent. If Claude can't be reached, a model on this Mac is used if you have downloaded one.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var trimmedKey: String { newKey.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        guard !trimmedKey.isEmpty else { return }
        change(to: trimmedKey, message: nil)
        newKey = ""
        if settings.apiKey != nil { test() }
    }

    private func change(to key: String?, message: String?) {
        do {
            try settings.setAPIKey(key)
            result = message
        } catch {
            result = error.localizedDescription
        }
    }

    private func test() {
        guard let key = settings.apiKey else { return }
        isTesting = true
        result = "Testing…"
        Task {
            do {
                try await ClaudeCleaner(key: key).check()
                result = "The key works"
            } catch {
                result = error.localizedDescription
            }
            isTesting = false
        }
    }
}

private struct LocalModelSection: View {
    let model: CleanupModel
    @State private var isDownloaded: Bool
    @State private var isConfirming = false
    @State private var progress: Double?
    @State private var problem: String?
    @State private var download: Task<Void, Never>?

    init(model: CleanupModel) {
        self.model = model
        _isDownloaded = State(initialValue: model.isDownloaded)
    }

    var body: some View {
        Section {
            if let progress {
                ProgressView(value: progress) { Text(progress < 1 ? "Downloading, \(Int(progress * 100))%" : "Checking the download") }
                HStack {
                    Spacer()
                    Button("Cancel") { download?.cancel() }
                }
            } else {
                LabeledContent(model.name) {
                    if isDownloaded {
                        Text("Ready")
                        Button("Delete…") { isConfirming = true }
                    } else {
                        Button("Download (\(model.downloadSize))", action: start)
                    }
                }
                if let problem { Text(problem).foregroundStyle(.red) }
            }
        } footer: {
            Text("\(advice) Nothing you say leaves this Mac. The model uses about \(model.memory) of memory while you are dictating and unloads after 10 minutes.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onDisappear { download?.cancel() }
        .confirmationDialog("Delete \(model.name)?", isPresented: $isConfirming) {
            Button("Delete", role: .destructive) {
                do { try model.delete() } catch { problem = error.localizedDescription }
                isDownloaded = model.isDownloaded
            }
        } message: {
            Text("This frees \(model.downloadSize). You can download it again later.")
        }
    }

    private var advice: String {
        switch model {
        case .full: "The most accurate choice, best with 16 GB of memory or more."
        case .light: "Quicker, and easier on your Mac. It follows corrections well, but is less careful with names and rambling sentences."
        }
    }

    private func start() {
        problem = nil
        progress = 0
        download = Task {
            do {
                try await model.download { fraction in Task { @MainActor in if progress != nil { progress = fraction } } }
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
            progress = nil
            isDownloaded = model.isDownloaded
        }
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
