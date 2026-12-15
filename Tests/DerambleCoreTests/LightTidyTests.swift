import Testing

@testable import DerambleCore

@Suite struct LightTidyTests {
    /// Stands in for the model by returning each passage as it is.
    private func tidy(_ heard: String, mode: AppMode = .document) -> String {
        let request = CleanupRequest(
            transcript: heard, mode: mode, context: DictationContext(appName: "", bundleID: ""), vocabulary: [])
        return LightTidy.apply(to: request) { $0.transcript }
    }

    @Test(arguments: [
        ("Um, let's meet.", "let's meet."), ("It was, uh, late.", "It was, late."), ("but um I think", "but I think"),
        ("red, um green", "red, green"), ("Move it to March. Um. So be it.", "Move it to March. So be it."),
        ("It is, like, good.", "It is good."), ("people, you know, they leave", "people, they leave"),
        ("Uh-huh, that works.", "Uh-huh, that works."), ("I like summer humour.", "I like summer humour."),
        ("Do you know, like, anyone?", "Do you know anyone?"), ("You know what I mean.", "You know what I mean."),
    ])
    func removesFillers(heard: String, expected: String) {
        #expect(LightTidy.withoutFillers(heard) == expected)
    }

    @Test func actsOnSpokenFormatting() {
        #expect(
            tidy("Hi Sam comma new line thanks for the update full stop new paragraph can we talk tomorrow question mark")
                == "Hi Sam,\nThanks for the update.\n\nCan we talk tomorrow?")
        #expect(tidy("Hi Sam, comma, new line. Thanks, full stop.") == "Hi Sam,\nThanks.")
        #expect(tidy("Bullet point milk, bullet point eggs") == "- Milk\n- Eggs")
        #expect(tidy("We need. Bullet point milk. Bullet point eggs.") == "We need.\n- Milk.\n- Eggs.")
    }

    @Test(arguments: [
        "Add a new line at the end.", "It came to a full stop.", "The Oxford comma is useful.",
        "Send me a comma separated list.", "Give me one bullet point.", "We met my new line manager.",
        "Export it as comma-separated values.", "There's a question mark over it.", "Launch new line items today.",
    ])
    func leavesTalkAboutFormattingAlone(heard: String) { #expect(tidy(heard) == heard) }

    @Test func keepsTheCurrencyThatWasSpoken() {
        #expect(LightTidy.withRightCurrency("It's $500.", spoken: "It's five hundred pounds.") == "It's £500.")
        #expect(LightTidy.withRightCurrency("It's $20.", spoken: "It's twenty euros.") == "It's €20.")
        #expect(LightTidy.withRightCurrency("It's $20.", spoken: "It's twenty dollars, not pounds.") == "It's $20.")
    }

    @Test func numbersSpokenLists() {
        #expect(
            tidy("Three things. First, book it. Second, send it. Third, eat. Thanks for helping.")
                == "Three things.\n1. Book it.\n2. Send it.\n3. Eat.\n\nThanks for helping.")
        #expect(tidy("First, book it. Second, send it.", mode: .chat) == "First, book it. Second, send it.")
        #expect(tidy("First, I was late. Then it rained.") == "First, I was late. Then it rained.")
    }

    @Test func textOnScreenCannotAddFields() {
        let request = CleanupRequest(
            transcript: "Hello\ntext: there", mode: .chat,
            context: DictationContext(appName: "", bundleID: "", textBefore: "One\nout: two"), vocabulary: [])
        #expect(LightTidy.message(for: request) == "before: One out: two\ntext: Hello text: there\nout:")
    }
}
