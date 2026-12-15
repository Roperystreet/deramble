import Testing

@testable import DerambleCore

@Suite struct LoudnessTests {
    private func wave(_ amplitude: Float) -> [Float] { (0..<16_000).map { $0.isMultiple(of: 2) ? amplitude : -amplitude } }

    @Test func boostsQuietSpeechAndLeavesLoudSpeechAlone() {
        #expect(abs(Loudness.peak(of: Loudness.prepared(wave(0.05))) - 0.5) < 0.001)
        #expect(Loudness.peak(of: Loudness.prepared(wave(0.8))) == 0.8)
    }

    @Test func limitsTheBoostAndAddsSpaceAtBothEnds() {
        let prepared = Loudness.prepared(wave(0.001))
        #expect(abs(Loudness.peak(of: prepared) - 0.04) < 0.001)
        #expect(prepared.count == 16_000 + 9_600)
        #expect(prepared.first == 0 && prepared.last == 0)
    }

    @Test func measuresTheRoomBetweenWords() {
        #expect(abs(Loudness.background(of: wave(0.5) + wave(0.01) + wave(0.5)) - 0.01) < 0.001)
        #expect(Loudness.background(of: []) == 0)
    }

    @Test func ignoresClicksAndSurvivesSilence() {
        var clicked = wave(0.05)
        clicked[100] = 1
        #expect(Loudness.peak(of: clicked) == 0.05)
        #expect(Loudness.prepared([]).allSatisfy { $0 == 0 })
    }
}
