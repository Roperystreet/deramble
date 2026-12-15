import DerambleCore
import Foundation

/// `--check-cleanup cases.json` runs the cleanup cases on Claude with the saved API key and prints a score.
enum CheckCleanupCommand {
    struct MissingKey: LocalizedError {
        var errorDescription: String? { "Save an API key in Deramble's settings first" }
    }

    private struct Case: Decodable {
        var name: String
        var heard: String
        var mode: AppMode?
        var before: String?
        var vocabulary: [String]?
        /// Any of these is right.
        var accept: [String]?
        /// Or: these must appear, and these must not.
        var include: [String]?
        var exclude: [String]?

        func passes(_ text: String) -> Bool {
            if let accept { return accept.contains(text) }
            let text = text.lowercased()
            return (include ?? []).allSatisfy { text.contains($0.lowercased()) }
                && !(exclude ?? []).contains { excluded in
                    let word = NSRegularExpression.escapedPattern(for: excluded.lowercased())
                    return text.range(of: "(?<![a-z])\(word)(?![a-z])", options: .regularExpression) != nil
                }
        }
    }

    static func run(_ file: URL) async throws {
        guard let key = APIKeyStore.load() else { throw MissingKey() }
        let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: file))
        let cleaner = ClaudeCleaner(key: key)
        var passed = 0
        var times: [Duration] = []
        for test in cases {
            let request = CleanupRequest(
                transcript: test.heard, mode: test.mode ?? .prompt,
                context: DictationContext(appName: "Notes", bundleID: "", textBefore: test.before),
                vocabulary: test.vocabulary ?? [])
            let start = ContinuousClock.now
            let outcome: String
            do {
                outcome = try await cleaner.clean(request)
            } catch {
                outcome = "[\(error)]"
            }
            times.append(ContinuousClock.now - start)
            if test.passes(outcome) {
                passed += 1
                print("✔ \(test.name)")
            } else {
                print("✘ \(test.name)\n    heard: \(test.heard)\n    got:   \(outcome)")
            }
        }
        let median = times.sorted()[times.count / 2]
        print("\n\(passed) of \(cases.count) passed. Typical time \(median)")
    }
}
