import Foundation

public enum AppPaths {
    /// `~/Library/Application Support/Deramble`. Personal files live here, never in the repo.
    public static let support = URL.applicationSupportDirectory.appending(path: "Deramble", directoryHint: .isDirectory)
    public static let models = support.appending(path: "models", directoryHint: .isDirectory)
}
