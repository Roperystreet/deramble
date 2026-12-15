import Foundation

/// Works out the `hidutil` key mapping that turns Caps Lock into F18, keeping any other mappings the user has.
public enum CapsLockMapping {
    static let source = "HIDKeyboardModifierMappingSrc"
    static let destination = "HIDKeyboardModifierMappingDst"
    static let capsLock: UInt64 = 0x7_0000_0039
    static let f18: UInt64 = 0x7_0000_006D

    public typealias Entry = [String: UInt64]

    /// Parses the property list printed by `hidutil property --get UserKeyMapping`.
    /// Returns nil when the output is not understood, so callers never overwrite mappings they cannot read.
    public static func parse(_ output: String) -> [Entry]? {
        let text = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty || text == "(null)" { return [] }
        guard let list = try? PropertyListSerialization.propertyList(from: Data(text.utf8), format: nil) as? [[String: Any]]
        else { return nil }
        var entries: [Entry] = []
        for item in list {
            guard let from = number(item[source]), let to = number(item[destination]) else { return nil }
            entries.append([source: from, destination: to])
        }
        return entries
    }

    public static func adding(to entries: [Entry]) -> [Entry] {
        entries.filter { $0[source] != capsLock } + [[source: capsLock, destination: f18]]
    }

    public static func removing(from entries: [Entry]) -> [Entry] {
        entries.filter { !($0[source] == capsLock && $0[destination] == f18) }
    }

    /// The argument for `hidutil property --set`.
    public static func argument(for entries: [Entry]) -> String {
        let items = entries.map { "{\"\(source)\":\($0[source] ?? 0),\"\(destination)\":\($0[destination] ?? 0)}" }
        return "{\"UserKeyMapping\":[\(items.joined(separator: ","))]}"
    }

    private static func number(_ value: Any?) -> UInt64? {
        if let number = value as? NSNumber { return number.uint64Value }
        if let string = value as? String { return UInt64(string) }
        return nil
    }
}
