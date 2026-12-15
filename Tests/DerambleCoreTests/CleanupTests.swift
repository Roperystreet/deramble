import Foundation
import Testing

@testable import DerambleCore

@Suite struct GuardrailsTests {
    private let heard = "Um, the report is nearly done and I will send it to the whole team on Friday."

    @Test func takesOnlyTheTaggedText() throws {
        let reply = "Here is the cleaned text:\n<text>The report is nearly done and I will send it to the whole team on Friday.</text>"
        #expect(try Guardrails.accept(reply, for: heard) == "The report is nearly done and I will send it to the whole team on Friday.")
    }

    @Test func rejectsRepliesThatAreNotTidying() {
        #expect(throws: Guardrails.Rejection.noTextTag) { try Guardrails.accept("The report is nearly done.", for: heard) }
        #expect(throws: Guardrails.Rejection.tooShort) { try Guardrails.accept("<text>The report.</text>", for: heard) }
        #expect(throws: Guardrails.Rejection.tooLong) {
            try Guardrails.accept("<text>\(String(repeating: "report ", count: 40))</text>", for: heard)
        }
        #expect(throws: Guardrails.Rejection.tooManyNewWords) {
            try Guardrails.accept(
                "<text>Golden leaves drift softly down, autumn whispers through the town.</text>",
                for: "Write a poem about the leaves in the park please.")
        }
    }

    @Test func allowsShortResultsOnlyWhenWordsWereTakenBack() throws {
        #expect(try Guardrails.accept("<text></text>", for: "The launch is going to be delayed again. Scrap all of that.") == "")
        #expect(try Guardrails.accept("<text>Wednesday.</text>", for: "Tuesday, no, Wednesday.") == "Wednesday.")
    }

    @Test func removesEmDashes() throws {
        #expect(try Guardrails.accept("<text>It works — mostly.</text>", for: "It works mostly.") == "It works, mostly.")
    }
}

@Suite struct SpokenCuesTests {
    @Test(arguments: [
        "Scrap that.", "Okay, scrap the last bit.", "No, scrap that", "I didn't mean that.", "I didn’t mean that",
        "Delete that last sentence, please.", "Undo that.", "Actually, forget it.",
    ])
    func recognisesAnUndo(text: String) { #expect(SpokenCues.isUndo(text)) }

    @Test(arguments: [
        "Scrap that idea.", "We should scrap that.", "Forget it, I'll do it.", "Delete that file.", "No.", "Undoing that takes time.",
    ])
    func leavesOrdinarySpeechAlone(text: String) { #expect(!SpokenCues.isUndo(text)) }

    @Test func shortPlainRepliesSkipTheModel() {
        #expect(!SpokenCues.needsModel("Yep, sounds good."))
        #expect(SpokenCues.needsModel("Tuesday, no, Wednesday."))
        #expect(SpokenCues.needsModel("Thanks new line Sam"))
        #expect(SpokenCues.needsModel("This sentence has got more than seven words in it."))
    }
}

@Suite struct SpacingTests {
    @Test(arguments: [
        ("now.", false, "Using", " "), ("now. ", false, "Using", ""), ("(", false, "Using", ""), ("", false, "Using", ""),
        ("now", false, ", and", ""), ("line\n", false, "Using", ""), ("word", false, "\nNext", ""),
    ])
    func usesTheTextBeforeTheCursor(before: String, follows: Bool, text: String, expected: String) {
        #expect(Spacing.separator(before: before, followsLastPaste: follows, text: text) == expected)
    }

    @Test func fallsBackToTheLastPaste() {
        #expect(Spacing.separator(before: nil, followsLastPaste: true, text: "Using") == " ")
        #expect(Spacing.separator(before: nil, followsLastPaste: false, text: "Using") == "")
        // Some apps claim the field is empty when it isn't.
        #expect(Spacing.separator(before: "", followsLastPaste: true, text: "Using") == " ")
    }
}

@Suite struct AppModesTests {
    @Test func picksByAppThenTitleThenDefault() {
        #expect(AppModes.mode(bundleID: "com.tinyspeck.slackmacgap", windowTitle: nil) == .chat)
        #expect(AppModes.mode(bundleID: "com.google.Chrome", windowTitle: "Inbox - Gmail") == .email)
        #expect(AppModes.mode(bundleID: "com.google.Chrome", windowTitle: "News") == .document)
        #expect(AppModes.mode(bundleID: "com.apple.TextEdit", windowTitle: "Gmail notes") == .document)
        #expect(AppModes.mode(bundleID: "com.apple.Terminal", windowTitle: nil, overrides: ["com.apple.Terminal": .prompt]) == .prompt)
    }
}

@Suite struct ClaudeCleanerTests {
    private func failure(_ status: Int, _ message: String) -> ClaudeCleaner.Failure {
        ClaudeCleaner.failure(status: status, body: Data(#"{"type":"error","error":{"type":"x","message":"\#(message)"}}"#.utf8))
    }

    @Test func explainsErrors() {
        #expect(failure(401, "invalid x-api-key") == .invalidKey)
        #expect(failure(402, "billing") == .outOfCredits)
        #expect(failure(400, "Your credit balance is too low to access the Anthropic API.") == .outOfCredits)
        #expect(failure(529, "Overloaded") == .unexpected("Claude is having problems (error 529)"))
        #expect(ClaudeCleaner.failure(status: 502, body: Data("<html>".utf8)) == .unexpected("Claude is having problems (error 502)"))
    }

    @Test func readsRepliesByBlockType() throws {
        let reply = #"{"content":[{"type":"thinking","thinking":""},{"type":"text","text":"<text>Hi</text>"}],"stop_reason":"end_turn"}"#
        #expect(try ClaudeCleaner.text(in: Data(reply.utf8)) == "<text>Hi</text>")
        #expect(throws: ClaudeCleaner.Failure.refused) {
            try ClaudeCleaner.text(in: Data(#"{"content":[],"stop_reason":"refusal"}"#.utf8))
        }
    }
}

@Suite struct QuickTidyTests {
    @Test func finishesShortReplies() {
        #expect(QuickTidy.apply(to: "yep sounds good") == "Yep sounds good.")
        #expect(QuickTidy.apply(to: "Really?") == "Really?")
        #expect(QuickTidy.apply(to: "") == "")
    }
}
