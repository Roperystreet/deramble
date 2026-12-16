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

    @Test func rejectsRepliesThatDropACommand() throws {
        let heard = "You could run /review before you merge it."
        #expect(throws: Guardrails.Rejection.lostSymbol) { try Guardrails.accept("<text>You could review before you merge it.</text>", for: heard) }
        #expect(try Guardrails.accept("<text>Meet at 9am.</text>", for: "Meet at 9 a.m.") == "Meet at 9am.")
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

@Suite struct QuestionMarkTests {
    @Test func putsBackLostQuestionMarks() {
        #expect(
            LocalPolish.withQuestionMarks("Is it okay if we go on Thursday. Thanks.", spoken: "Is it okay if we go on Friday? No, Thursday. Thanks.")
                == "Is it okay if we go on Thursday? Thanks.")
        #expect(LocalPolish.withQuestionMarks("It is fine. Is it at 9.30.", spoken: "It is fine. Is it at 9.30?") == "It is fine. Is it at 9.30?")
    }

    @Test func leavesStatementsAlone() {
        #expect(LocalPolish.withQuestionMarks("It is late. Go home.", spoken: "Is it late? It is late. Go home.") == "It is late. Go home.")
        #expect(LocalPolish.withQuestionMarks("", spoken: "Really?") == "")
    }
}

@Suite struct LocalPolishTests {
    private func finish(_ text: String, spoken: String, before: String? = nil) -> String {
        LocalPolish.finish(
            text, for: CleanupRequest(
                transcript: spoken, mode: .chat, context: DictationContext(appName: "", bundleID: "", textBefore: before), vocabulary: []))
    }

    @Test func dropsPunctuationThatEndsTheSentenceBefore() {
        #expect(finish("? My view is simple.", spoken: "My view is simple.", before: "What do you think") == "My view is simple.")
        #expect(finish(", and then we left.", spoken: ", and then we left.", before: "We ate") == ", and then we left.")
        #expect(finish("", spoken: "Um.") == "")
    }
}

@Suite struct SymbolRepairTests {
    @Test func putsBackWhatWasSaid() {
        #expect(LocalPolish.withOriginalSymbols("It's in src/Button.tsx, look.", spoken: "it's in source/button.tsx look") == "It's in source/button.tsx, look.")
        #expect(LocalPolish.withOriginalSymbols("Run /Review and/or wait.", spoken: "run /review and/or wait") == "Run /review and/or wait.")
    }

    @Test func leavesEverythingElseAlone() {
        for text in ["Meet at 9.30, not 24/7.", "It's fine. Really.", "Use a/b here.", ""] {
            #expect(LocalPolish.withOriginalSymbols(text, spoken: "meet at half nine") == text)
        }
    }
}

@Suite struct SpokenCorrectionsTests {
    @Test(arguments: [
        ("It doesn't seem to be no scrap that, I want to.", "I want to."),
        ("Let's play. Okay, this is me and I want to say okay scrap that.", "Let's play."),
        ("Send the report. And copy in finance. Okay, scrap the last bit.", "Send the report."),
        ("It's at two. Invite everyone. Actually I didn't mean that. Keep it small.", "It's at two. Keep it small."),
        ("Use blue. No, scrap that. use green.", "Use green."),
        ("The launch is late. Scrap all of that.", ""),
        ("So we need, no, start again. We need two.", "We need two."),
        ("Order pizza. Scrap that. Order sushi. Actually, scrap that. Go out.", "Go out."),
        ("Scrap that, let's use green.", "Let's use green."),
        ("One is here. Two is here. Three is, no scrap that, four.", "One is here. Two is here. Four."),
        ("One is here. Two is here. Three is here. Scrap that.", "One is here. Two is here."),
        ("Move it to Friday? Sorry, no, scrap that. I meant Thursday.", "Move it to Friday, no, I meant Thursday?"),
        ("All set. Lunch is at two. No, scrap that, I meant one. Bye.", "All set. Lunch is at two, no, I meant one. Bye."),
        ("Book for six. Actually, scrap that. Make it eight", "Book for six, no, make it eight."),
        ("Cancel it. No, scrap that. Make it clear that we're still going.", "Make it clear that we're still going."),
        ("The launch is late. Scrap all of that. I meant Thursday.", "I meant Thursday."),
        ("Scrap that. I meant Thursday.", "I meant Thursday."),
        ("Move it to Friday? So I scrap that and then Thursday.", "Move it to Friday, no, I meant Thursday?"),
        ("Move it to Friday, sorry scrapbound and then Thursday", "Move it to Friday, no, I meant Thursday"),
        ("Send it to Sam? No scrap that I meant Alex.", "Send it to Sam, no, I meant Alex?"),
        ("Start at ten. Sorry, scrap that, and then eleven.", "Start at ten, no, I meant eleven."),
    ])
    func carriesOutClearCommands(heard: String, expected: String) {
        #expect(SpokenCorrections.apply(to: heard) == expected)
    }

    @Test(arguments: [
        "I think we should scrap that.", "We should scrap that idea.", "Can you delete that file?",
        "Never mind the cost.", "I always forget that the shop is shut.", "We had to start again from the top.",
        "If it fails, I scrap that and then start again.", "It's bad. So I scrap that and then write another.",
        "Ignore that email, it's spam.", "Forget that, we're going anyway.", "He said no and left.", "",
    ])
    func leavesOrdinarySpeechAlone(heard: String) {
        #expect(SpokenCorrections.apply(to: heard) == heard)
    }
}
