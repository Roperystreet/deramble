import Foundation
import Testing

@testable import DerambleCore

@Suite struct SpokenSymbolsTests {
    @Test(arguments: [
        ("Bring a coat and slash or an umbrella.", "Bring a coat and/or an umbrella."),
        ("Slash loop every five minutes.", "/loop every five minutes."), ("Run slash Review now.", "Run /review now."),
        ("Look in docs slash api slash users.", "Look in docs/api/users."), ("We're open 24 slash 7.", "We're open 24/7."),
        ("It's a yes slash no question.", "It's a yes/no question."), ("Okay, slash compact.", "Okay, /compact."),
        ("Open readme dot MD and example dot com.", "Open readme.md and example.com."),
        ("Call it user underscore id.", "Call it user_id."), ("Post it with hashtag launch.", "Post it with #launch."),
        ("Use a path like C backslash temp.", "Use a path like C\\temp."),
        ("Open src slash index dot html.", "Open src/index.html."),
    ])
    func typesSymbols(heard: String, expected: String) { #expect(SpokenSymbols.apply(to: heard) == expected) }

    @Test(arguments: [
        "They want to slash prices.", "We had to slash the budget.", "Add a slash at the end.", "Press the slash key.",
        "It ends with a slash.", "Someone slashed the tyres.", "Put a dot on the map.", "The hashtag isn't working.",
        "Type an underscore between them.", "Join the dot and com parts.", "",
    ])
    func leavesOrdinarySpeechAlone(heard: String) { #expect(SpokenSymbols.apply(to: heard) == heard) }
}

@Suite struct VocabularyLearnerTests {
    private let everyday: Set<String> = [
        "the", "call", "with", "about", "new", "and", "is", "was", "moved", "sync", "sink", "we", "to", "a", "on", "send",
        "teh", "works", "kitchen", "spoke", "field", "guide", "please", "read",
    ]
    private func learn(_ text: String, known: Set<String> = []) -> [String] {
        VocabularyLearner.suggestions(from: text, known: known) {
            everyday.contains($0.lowercased()) ? .everyday : $0 == "Priya" ? .name : .unknown
        }.map(\.word)
    }

    @Test func findsNamesAndTerms() {
        #expect(learn("Send Zorblat the call. Zorblat's call was about GitHub.") == ["Zorblat", "GitHub"])
        #expect(learn("we moved onchain and onchain works") == ["onchain"])
        #expect(learn("Send ZapGo the new FAQ. Spoke to Priya.") == ["ZapGo"])
        #expect(learn("Call Priya. Send Priya the new guide. My Zorblat and My Zorblat.") == ["Priya", "Zorblat"])
        #expect(learn("Call Acme Zorblat. Spoke to Acme Zorblat.").contains("Acme Zorblat"))
    }

    @Test func skipsEverydayWordsTyposLinksAndCodes() {
        #expect(learn("the kitchn is new. Read https://zorblat.com/Foo, foo@Bar.com, `Zap`, b9e45, <@U0ABC|Zed> src/Main :smiley:") == [])
        #expect(learn("Zorblat works", known: ["zorblat"]) == [])
    }

    @Test func prefersTheWordYouUseOverItsSoundAlike() {
        #expect(learn("sync the call. sync with the new guide.") == ["sync"])
        #expect(learn("sync the call. sync it. the kitchen sink.") == [])
    }

    @Test func readsOnlyWhatYouTypedInClaudeChats() {
        let chat = """
            {"type":"user","message":{"role":"user","content":"Ask Zorblat"}}
            {"type":"user","message":{"role":"user","content":[{"type":"text","text":"And Quibble"},{"type":"tool_result","content":"Nope"}]}}
            {"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"user Hidden"}]}}
            {"type":"user","isMeta":true,"message":{"role":"user","content":"Meta"}}
            {"type":"user","message":{"role":"user","content":"<system>Tagged</system>"}}
            not json "user"
            """
        #expect(VocabularyLearner.messages(inClaudeChat: chat) == "Ask Zorblat\nAnd Quibble")
    }
}

@Suite struct AddingVocabularyTests {
    @Test func keepsTheRestOfTheFile() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "deramble-test-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: PersonalFiles.dictionaryName)
        try Data(#"{"note":"mine","replacements":{"git hub":"GitHub"},"vocabulary":["GitHub"]}"#.utf8).write(to: file)
        var files = PersonalFiles(folder: folder)
        try files.addVocabulary(["Zorblat", "github", "sync"])
        #expect(files.dictionary.vocabulary == ["GitHub", "Zorblat", "sync"])
        #expect(files.dictionary.replacements == ["git hub": "GitHub"])
        #expect(try String(contentsOf: file, encoding: .utf8).contains("\"note\" : \"mine\""))

        try Data("{ broken".utf8).write(to: file)
        #expect(throws: (any Error).self) { try files.addVocabulary(["More"]) }
        #expect(try String(contentsOf: file, encoding: .utf8) == "{ broken")
    }

    @Test func restoresCapitals() {
        let dictionary = PersonalDictionary(replacements: ["sequel": "SQL"], vocabulary: ["GitHub", "Notion", "onchain"])
        #expect(dictionary.apply(to: "github and gitHub, but no notion of Onchain sequel") == "GitHub and GitHub, but no notion of Onchain SQL")
    }
}
