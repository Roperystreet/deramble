import DerambleCore
import DerambleLocalModel
import Foundation

/// `--check-cleanup cases.json` runs the cleanup cases and prints a score. Uses the full on-device model,
/// the light one with `--light`, or Claude and the saved API key with `--claude`.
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

    static func run(_ file: URL, engine: CleanupEngine) async throws {
        let clean: (CleanupRequest) async throws -> String
        let cleaner = LocalCleaner()
        if let model = engine.model {
            let loading = try await ContinuousClock().measure { try await cleaner.prepare(model) }
            print("Model loaded in \(loading)")
            clean = { try await cleaner.clean($0, with: model) }
        } else {
            guard let key = APIKeyStore.load() else { throw MissingKey() }
            clean = ClaudeCleaner(key: key).clean
        }
        let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: file))
        var passed = 0
        var times: [Duration] = []
        for test in cases {
            let request = CleanupRequest(
                transcript: SpokenCorrections.apply(to: SpokenSymbols.apply(to: test.heard)), mode: test.mode ?? .prompt,
                context: DictationContext(appName: "Notes", bundleID: "", textBefore: test.before),
                vocabulary: test.vocabulary ?? [])
            let start = ContinuousClock.now
            let outcome: String
            do {
                outcome = request.transcript.isEmpty ? "" : try await clean(request)
            } catch is Guardrails.Rejection {
                outcome = request.transcript  // What the app pastes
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
        await cleaner.unload()
    }
}
