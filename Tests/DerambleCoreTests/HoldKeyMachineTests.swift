import Testing

@testable import DerambleCore

@Suite struct HoldKeyMachineTests {
    @Test func holdThenReleaseRecords() {
        var machine = HoldKeyMachine()
        #expect(machine.keyDown(at: 0, isRepeat: false, hasModifiers: false) == .init(swallow: true, effects: [.pressed(press: 1)]))
        #expect(machine.thresholdElapsed(press: 1) == [.recordingStarted])
        #expect(machine.keyDown(at: 0.5, isRepeat: true, hasModifiers: false) == .init(swallow: true, effects: []))
        #expect(machine.keyUp(at: 2) == .init(swallow: true, effects: [.recordingFinished]))
    }

    @Test func quickTapIsDiscardedAndTypesNothingByDefault() {
        var machine = HoldKeyMachine()
        _ = machine.keyDown(at: 0, isRepeat: false, hasModifiers: false)
        #expect(machine.keyUp(at: 0.08) == .init(swallow: true, effects: [.discarded]))
        #expect(machine.thresholdElapsed(press: 1) == [])
    }

    @Test func quickTapRetypesTheKeyWithPassthroughOn() {
        var machine = HoldKeyMachine(tapPassthrough: true)
        _ = machine.keyDown(at: 0, isRepeat: false, hasModifiers: false)
        #expect(machine.keyUp(at: 0.08).effects == [.discarded, .retypeKey])
    }

    @Test func recordingUnderTheMinimumIsDiscardedWithoutRetyping() {
        var machine = HoldKeyMachine(tapPassthrough: true)
        _ = machine.keyDown(at: 0, isRepeat: false, hasModifiers: false)
        _ = machine.thresholdElapsed(press: 1)
        #expect(machine.keyUp(at: 0.25).effects == [.discarded])
    }

    @Test func staleThresholdDoesNotStartTheNextPressEarly() {
        var machine = HoldKeyMachine()
        _ = machine.keyDown(at: 0, isRepeat: false, hasModifiers: false)
        _ = machine.keyUp(at: 0.05)
        _ = machine.keyDown(at: 0.1, isRepeat: false, hasModifiers: false)
        #expect(machine.thresholdElapsed(press: 1) == [])
        #expect(machine.thresholdElapsed(press: 2) == [.recordingStarted])
    }

    @Test func modifiedPressReachesTheApp() {
        var machine = HoldKeyMachine()
        #expect(machine.keyDown(at: 0, isRepeat: false, hasModifiers: true) == .init(swallow: false, effects: []))
        #expect(machine.keyDown(at: 0.4, isRepeat: true, hasModifiers: true) == .init(swallow: false, effects: []))
        #expect(machine.keyUp(at: 1) == .init(swallow: false, effects: []))
    }

    @Test func missedReleaseFinishesTheOldRecordingFirst() {
        var machine = HoldKeyMachine()
        _ = machine.keyDown(at: 0, isRepeat: false, hasModifiers: false)
        _ = machine.thresholdElapsed(press: 1)
        #expect(machine.keyDown(at: 5, isRepeat: false, hasModifiers: false).effects == [.recordingFinished, .pressed(press: 2)])
    }

    @Test func keyStillHeldAfterTheLimitStaysQuiet() {
        var machine = HoldKeyMachine()
        _ = machine.keyDown(at: 0, isRepeat: false, hasModifiers: false)
        _ = machine.thresholdElapsed(press: 1)
        #expect(machine.forceFinish(at: 300) == [.recordingFinished])
        #expect(machine.keyDown(at: 300.1, isRepeat: true, hasModifiers: false) == .init(swallow: true, effects: []))
        #expect(machine.keyUp(at: 301) == .init(swallow: true, effects: []))
    }
}
