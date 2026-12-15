import Foundation

/// The key held down to dictate.
public struct HoldKey: Codable, Equatable, Hashable, Sendable {
    public var keyCode: UInt16
    public var label: String

    public init(keyCode: UInt16, label: String) {
        self.keyCode = keyCode
        self.label = label
    }

    /// Left of `1` on UK/ISO Mac keyboards.
    public static let section = HoldKey(keyCode: 10, label: "§")
    /// Caps Lock never reports being released, so it is remapped to F18 while the app runs.
    public static let capsLock = HoldKey(keyCode: 79, label: "Caps Lock")

    public static func standard(isISOKeyboard: Bool) -> HoldKey {
        isISOKeyboard ? .section : .capsLock
    }

    public var isCapsLock: Bool { self == .capsLock }

    /// Letters, numbers and punctuation: keys that cannot be typed normally once they are the hold key.
    public var isTypingKey: Bool {
        self != .section && label.count == 1
    }
}
