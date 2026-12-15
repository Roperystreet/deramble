import Carbon.HIToolbox
import DerambleCore
import ServiceManagement
import SwiftUI

@MainActor
final class AppSettings: ObservableObject {
    @Published var holdKey: HoldKey { didSet { save(); onKeyChange?() } }
    @Published var tapPassthrough: Bool { didSet { save(); onKeyChange?() } }
    @Published var sounds: Bool { didSet { save() } }
    /// Nil means choose automatically.
    @Published var microphoneID: String? { didSet { save() } }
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

    private func save() {
        defaults.set(try? JSONEncoder().encode(holdKey), forKey: "holdKey")
        defaults.set(tapPassthrough, forKey: "tapPassthrough")
        defaults.set(sounds, forKey: "sounds")
        defaults.set(microphoneID, forKey: "microphoneID")
        defaults.set(retention.rawValue, forKey: "historyDays")
    }
}
