import Foundation
import Testing

@testable import DerambleCore

@Suite struct PersonalDictionaryTests {
    private let dictionary = PersonalDictionary(replacements: [
        "git hub": "GitHub", "Git Hub actions": "GitHub Actions", "acme": "ACME", "c++": "C++", "pay": "$1 \\0",
    ])

    @Test(arguments: [
        ("I pushed it to git hub.", "I pushed it to GitHub."),
        ("Git Hub is down", "GitHub is down"),
        ("git  hub's fine", "GitHub's fine"),
        ("run git hub actions", "run GitHub Actions"),
        ("the acmeist (acme)", "the acmeist (ACME)"),
        ("written in C++, mostly", "written in C++, mostly"),
        ("pay", "$1 \\0"),
        ("nothing to change", "nothing to change"),
        ("", ""),
    ])
    func replacesWholePhrasesOnly(heard: String, expected: String) {
        #expect(dictionary.apply(to: heard) == expected)
    }

    @Test func replacementsDoNotFeedEachOther() {
        let swap = PersonalDictionary(replacements: ["cat": "dog", "dog": "cat"])
        #expect(swap.apply(to: "cat and dog") == "dog and cat")
    }

    @Test func blankEntriesAreIgnored() {
        #expect(PersonalDictionary(replacements: ["": "x", "  ": "y"]).apply(to: "a b") == "a b")
    }
}

@Suite struct TextProcessorTests {
    private let snippets = Snippets(["insert address": "1 Example Street\nLondon"])

    @Test(arguments: ["insert address", "Insert address.", "Insert, address!"])
    func triggerPastesTheExpansion(heard: String) {
        #expect(TextProcessor.process(heard, dictionary: .init(), snippets: snippets) == .snippet("1 Example Street\nLondon"))
    }

    @Test func triggerInsideASentenceIsLeftAlone() {
        let heard = "Please insert address here."
        #expect(TextProcessor.process(heard, dictionary: .init(), snippets: snippets) == .speech(heard))
    }

    @Test func dictionaryCanRepairATrigger() {
        let dictionary = PersonalDictionary(replacements: ["a dress": "address"])
        #expect(TextProcessor.process("Insert a dress.", dictionary: dictionary, snippets: snippets) == .snippet("1 Example Street\nLondon"))
    }

    @Test func expansionsAreNotRewrittenByTheDictionary() {
        let dictionary = PersonalDictionary(replacements: ["london": "Paris"])
        #expect(TextProcessor.process("insert address", dictionary: dictionary, snippets: snippets) == .snippet("1 Example Street\nLondon"))
    }

    @Test func punctuationAloneIsNotATrigger() {
        #expect(Snippets(["...": "x"]).expansion(for: "?") == nil)
    }
}

@Suite struct PersonalFilesTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "deramble-\(UUID())")
    private let examples = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources").standardized

    @Test func startsFromTheExamplesAndPicksUpEdits() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var files = PersonalFiles(folder: folder)
        files.reload()
        #expect(files.dictionary == PersonalDictionary() && files.unreadable.isEmpty)

        files.createMissing(from: examples)
        files.reload()
        #expect(files.dictionary.replacements["git hub"] == "GitHub")
        #expect(files.snippets.expansions["insert email"] == "me@example.com")

        let file = folder.appending(path: "dictionary.json")
        try Data(#"{"replacements": {"foo": "Bar"}}"#.utf8).write(to: file)
        files.createMissing(from: examples)
        files.reload()
        #expect(files.dictionary == PersonalDictionary(replacements: ["foo": "Bar"]))
    }

    @Test func aMistakeKeepsTheLastWorkingVersion() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var files = PersonalFiles(folder: folder)
        files.createMissing(from: examples)
        files.reload()
        try Data(#"{"replacements": {"foo": "Bar" "#.utf8).write(to: folder.appending(path: "dictionary.json"))
        files.reload()
        #expect(files.unreadable == ["dictionary.json"])
        #expect(files.dictionary.replacements["git hub"] == "GitHub")
    }
}

@Suite struct HistoryTests {
    private let file = FileManager.default.temporaryDirectory.appending(path: "deramble-\(UUID()).sqlite")

    private func entry(_ text: String, daysAgo: Double = 0, raw: String? = nil) -> HistoryEntry {
        HistoryEntry(
            date: Date(timeIntervalSince1970: 1_700_000_000 - daysAgo * 86_400), raw: raw ?? text, text: text,
            appName: "Notes", bundleID: "com.apple.Notes", timings: .init(audio: 2, speech: 0.1, total: 0.3))
    }

    @Test func savesAndSearches() async throws {
        defer { try? FileManager.default.removeItem(at: file) }
        let history = History(file: file)
        try await history.add(entry("It's older 👋", daysAgo: 1))
        try await history.add(entry("newer, 100% GitHub", raw: "newer git hub"))
        #expect(try await history.entries().map(\.text) == ["newer, 100% GitHub", "It's older 👋"])
        #expect(try await history.entries(limit: 1).count == 1)
        #expect(try await history.entries(matching: "GIT HUB").map(\.text) == ["newer, 100% GitHub"])
        #expect(try await history.entries(matching: "%").count == 1)
        #expect(try await history.entries().first?.timings == .init(audio: 2, speech: 0.1, total: 0.3))
    }

    @Test func survivesReopeningAndIsPrivate() async throws {
        defer { try? FileManager.default.removeItem(at: file) }
        try await History(file: file).add(entry("kept"))
        #expect(try await History(file: file).entries().map(\.text) == ["kept"])
        let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
    }

    @Test func deletesByAgeAndCompletely() async throws {
        defer { try? FileManager.default.removeItem(at: file) }
        let history = History(file: file)
        try await history.add(entry("findmeold", daysAgo: 15))
        try await history.add(entry("findmenew", daysAgo: 13))
        let cutoff = try #require(HistoryRetention.fortnight.cutoff(from: Date(timeIntervalSince1970: 1_700_000_000)))
        try await history.deleteEntries(before: cutoff)
        #expect(try await history.entries().map(\.text) == ["findmenew"])
        try await history.deleteAll()
        #expect(try await history.entries().isEmpty)
        #expect(try Data(contentsOf: file).range(of: Data("findme".utf8)) == nil)
    }

    @Test func retentionCutoffs() {
        #expect(HistoryRetention.forever.cutoff() == nil)
        #expect(HistoryRetention.none.cutoff() == .distantFuture)
    }
}
