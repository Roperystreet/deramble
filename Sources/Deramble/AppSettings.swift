import Carbon.HIToolbox
import DerambleCore
import DerambleLocalModel
import ServiceManagement
import SwiftUI

enum CleanupEngine: String, CaseIterable {
    /// Saved under its old name, from when there was only one model.
    case full = "onDevice"
    case light, claude

    /// The model on this Mac that it uses. Nil for Claude.
    var model: CleanupModel? {
        switch self {
        case .full: .full
        case .light: .light
        case .claude: nil
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    @Published var holdKey: HoldKey { didSet { save(); onKeyChange?() } }
    @Published var tapPassthrough: Bool { didSet { save(); onKeyChange?() } }
    @Published var sounds: Bool { didSet { save() } }
    /// Nil means choose automatically.
    @Published var microphoneID: String? { didSet { save() } }
    @Published var cleanup: Bool { didSet { save() } }
    @Published var engine: CleanupEngine { didSet { save() } }
    /// Read from the keychain at launch and kept in memory.
    @Published private(set) var apiKey: String?
    @Published var retention: HistoryRetention { didSet { save(); onRetentionChange?() } }
    @Published private(set) var launchAtLoginError: String?

    var onKeyChange: (() -> Void)?
    var onRetentionChange: (() -> Void)?

    static let hasSectionKey = KBGetLayoutType(Int16(LMGetKbdType())) == UInt32(kKeyboardISO)

    private let defaults = UserDefaults.standard

    init() {
        let saved = defaults.data(forKey: "holdKey").flatMap { try? JSONDecoder().decode(HoldKey.self, from: $0) }
        holdKey = saved ?? .standard(isISOKeyboard: Self.hasSectionKey)
        tapPassthrough = defaults.bool(forKey: "tapPassthrough")
        sounds = defaults.object(forKey: "sounds") as? Bool ?? true
        microphoneID = defaults.string(forKey: "microphoneID")
        cleanup = defaults.object(forKey: "cleanup") as? Bool ?? true
        engine = defaults.string(forKey: "cleanupEngine").flatMap(CleanupEngine.init) ?? .full
        retention = (defaults.object(forKey: "historyDays") as? Int).flatMap(HistoryRetention.init) ?? .fortnight
    }

    /// macOS owns this setting, so read it fresh: the user can also change it in System Settings.
    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                launchAtLoginError = nil
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                launchAtLoginError = error.localizedDescription
            }
        }
    }

    func loadAPIKey() async {
        // macOS may stop to ask the user for permission, so keep that off the main thread.
        apiKey = await Task.detached { APIKeyStore.load() }.value
    }

    /// Pass nil to remove the key.
    func setAPIKey(_ key: String?) throws {
        try APIKeyStore.save(key)
        apiKey = key
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(holdKey), forKey: "holdKey")
        defaults.set(tapPassthrough, forKey: "tapPassthrough")
        defaults.set(sounds, forKey: "sounds")
        defaults.set(microphoneID, forKey: "microphoneID")
        defaults.set(cleanup, forKey: "cleanup")
        defaults.set(engine.rawValue, forKey: "cleanupEngine")
        defaults.set(retention.rawValue, forKey: "historyDays")
    }
}
