import Testing

@testable import HoldfastCore

@Suite struct CapsLockMappingTests {
    private let caps: UInt64 = 0x7_0000_0039
    private let f18: UInt64 = 0x7_0000_006D

    @Test func readsNoMappings() {
        #expect(CapsLockMapping.parse("(null)\n") == [])
    }

    @Test func keepsTheUsersOtherMappings() throws {
        let output = """
            (
                    {
                    HIDKeyboardModifierMappingDst = 30064771113;
                    HIDKeyboardModifierMappingSrc = 30064771296;
                }
            )
            """
        let existing = try #require(CapsLockMapping.parse(output))
        #expect(existing.count == 1)
        let added = CapsLockMapping.adding(to: existing)
        #expect(added.count == 2)
        #expect(CapsLockMapping.removing(from: added) == existing)
    }

    @Test func leavesSomeoneElsesCapsLockMappingAlone() {
        let other = [[CapsLockMapping.source: caps, CapsLockMapping.destination: 0x7_0000_0029]]
        #expect(CapsLockMapping.removing(from: other) == other)
    }

    @Test func refusesOutputItCannotRead() {
        #expect(CapsLockMapping.parse("something went wrong") == nil)
    }

    @Test func buildsTheHidutilArgument() {
        #expect(
            CapsLockMapping.argument(for: CapsLockMapping.adding(to: []))
                == "{\"UserKeyMapping\":[{\"HIDKeyboardModifierMappingSrc\":\(caps),\"HIDKeyboardModifierMappingDst\":\(f18)}]}")
    }
}

@Suite struct TypingChunksTests {
    @Test(arguments: ["", "short", String(repeating: "a", count: 41), "nineteen letters aa👩‍👩‍👧 then more text to type"])
    func rejoinsToTheOriginal(text: String) {
        let chunks = TypingChunks.split(text)
        #expect(chunks.map { String(decoding: $0, as: UTF16.self) }.joined() == text)
        #expect(chunks.allSatisfy { $0.count <= TypingChunks.limit })
    }
}

@Suite struct HoldKeyTests {
    @Test func defaultDependsOnTheKeyboard() {
        #expect(HoldKey.standard(isISOKeyboard: true) == .section)
        #expect(HoldKey.standard(isISOKeyboard: false) == .capsLock)
    }

    @Test func onlyWarnsAboutTypingKeys() {
        #expect(HoldKey(keyCode: 1, label: "S").isTypingKey)
        #expect(!HoldKey.section.isTypingKey)
        #expect(!HoldKey(keyCode: 105, label: "F13").isTypingKey)
    }
}
