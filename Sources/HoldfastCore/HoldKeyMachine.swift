import Foundation

/// Decides what a press of the hold key means: a quick tap, or a hold that records speech.
///
/// It holds no timers and touches no system APIs. The caller feeds it key events and a
/// "threshold elapsed" callback, and acts on the effects it returns.
public struct HoldKeyMachine: Sendable {
    public enum Effect: Equatable, Sendable {
        /// Key went down. Warm up the microphone and start the threshold timer for `press`.
        case pressed(press: Int)
        /// Held past the threshold: this is a dictation.
        case recordingStarted
        /// Released after a long enough hold: transcribe it.
        case recordingFinished
        /// Too short to be speech: throw the audio away.
        case discarded
        /// A quick tap with passthrough on: type the original character.
        case retypeKey
    }

    public struct Outcome: Equatable, Sendable {
        /// True when the focused app must not see this key event.
        public var swallow: Bool
        public var effects: [Effect]
    }

    /// Shortest recording worth transcribing, in seconds. Audio is kept from key-down.
    public static let minimumRecording: TimeInterval = 0.3
    /// How long the key must be held before it counts as dictation, in seconds.
    public static let holdThreshold: TimeInterval = 0.15

    public var tapPassthrough: Bool

    private enum State: Equatable {
        case idle
        case pending(since: TimeInterval)
        case recording(since: TimeInterval)
        /// Pressed with a modifier (such as Shift for ±), so it is a normal keystroke.
        case ignoring
    }

    private var state = State.idle
    private var press = 0

    public init(tapPassthrough: Bool = false) {
        self.tapPassthrough = tapPassthrough
    }

    public mutating func keyDown(at time: TimeInterval, isRepeat: Bool, hasModifiers: Bool) -> Outcome {
        switch state {
        case .ignoring where isRepeat:
            return Outcome(swallow: false, effects: [])
        case .idle where isRepeat:
            // The tail of a press we already ended, for example at the recording limit.
            return Outcome(swallow: true, effects: [])
        case .pending where isRepeat, .recording where isRepeat:
            return Outcome(swallow: true, effects: [])
        case .idle, .ignoring:
            return begin(at: time, hasModifiers: hasModifiers, after: [])
        case .pending, .recording:
            // A second key-down without a key-up means macOS hid the release from us
            // (a password field took focus, say). Close the old press first.
            return begin(at: time, hasModifiers: hasModifiers, after: finish(at: time, isTap: false))
        }
    }

    public mutating func keyUp(at time: TimeInterval) -> Outcome {
        switch state {
        case .ignoring:
            state = .idle
            return Outcome(swallow: false, effects: [])
        case .idle:
            return Outcome(swallow: true, effects: [])
        case .pending, .recording:
            return Outcome(swallow: true, effects: finish(at: time, isTap: true))
        }
    }

    /// Call when the hold threshold has passed for the given press. Stale presses are ignored.
    public mutating func thresholdElapsed(press elapsed: Int) -> [Effect] {
        guard elapsed == press, case .pending(let since) = state else { return [] }
        state = .recording(since: since)
        return [.recordingStarted]
    }

    /// Ends whatever is in progress, for example at the recording limit or when the tap stops.
    public mutating func forceFinish(at time: TimeInterval) -> [Effect] {
        finish(at: time, isTap: false)
    }

    private mutating func begin(at time: TimeInterval, hasModifiers: Bool, after effects: [Effect]) -> Outcome {
        guard !hasModifiers else {
            state = .ignoring
            return Outcome(swallow: false, effects: effects)
        }
        press += 1
        state = .pending(since: time)
        return Outcome(swallow: true, effects: effects + [.pressed(press: press)])
    }

    private mutating func finish(at time: TimeInterval, isTap: Bool) -> [Effect] {
        defer { state = .idle }
        switch state {
        case .idle, .ignoring:
            return []
        case .pending:
            return isTap && tapPassthrough ? [.discarded, .retypeKey] : [.discarded]
        case .recording(let since):
            return time - since >= Self.minimumRecording ? [.recordingFinished] : [.discarded]
        }
    }
}
