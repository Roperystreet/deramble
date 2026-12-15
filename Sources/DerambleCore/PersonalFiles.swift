import Foundation

/// Reads the JSON files the user edits by hand. They are read again for every dictation,
/// so a saved change works straight away.
public struct PersonalFiles: Sendable {
    public let folder: URL

    public private(set) var dictionary = PersonalDictionary()
    public private(set) var snippets = Snippets()
    /// Cleanup modes the user has set for particular apps, by bundle ID.
    public private(set) var appModes: [String: AppMode] = [:]
    /// The names of files that contain a mistake. The last version that worked stays in use.
    public private(set) var unreadable: [String] = []

    public static let dictionaryName = "dictionary.json"
    public static let snippetsName = "snippets.json"
    public static let appModesName = "app-modes.json"

    public init(folder: URL = AppPaths.support) {
        self.folder = folder
    }

    public mutating func reload() {
        unreadable = []
        dictionary = load(Self.dictionaryName, missing: PersonalDictionary(), current: dictionary)
        snippets = load(Self.snippetsName, missing: Snippets(), current: snippets)
        appModes = load(Self.appModesName, missing: [:], current: appModes)
    }

    /// Starts each missing file from its example. Never overwrites an existing one.
    public func createMissing(from examples: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in [Self.dictionaryName, Self.snippetsName, Self.appModesName] {
            let example = examples.appending(path: name.replacingOccurrences(of: ".json", with: ".example.json"))
            // copyItem fails if the destination exists, which is what we want.
            try? FileManager.default.copyItem(at: example, to: folder.appending(path: name))
        }
    }

    private mutating func load<Value: Decodable>(_ name: String, missing: Value, current: Value) -> Value {
        let file = folder.appending(path: name)
        guard FileManager.default.fileExists(atPath: file.path) else { return missing }
        do {
            return try JSONDecoder().decode(Value.self, from: Data(contentsOf: file))
        } catch {
            unreadable.append(name)
            return current
        }
    }
}
