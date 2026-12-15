import AppKit
import DerambleCore
import os

/// Watches the hold key system-wide and hides it from other apps.
///
/// Runs on its own thread: macOS waits for this code before delivering every keystroke,
/// so it must never be held up by work on the main thread. All mutable state belongs to that thread.
final class HotkeyTap: @unchecked Sendable {
    /// Marks key events this app creates, so they are never mistaken for the user's.
    static let syntheticMarker: Int64 = 0x484F_4C44
    /// A recording this long is almost certainly a missed key release.
    private static let maximumRecording: CFTimeInterval = 300

    /// When a key other than the hold key was last pressed, in system uptime. Which key it was is not kept.
    static let lastTyping = OSAllocatedUnfairLock<TimeInterval>(initialState: 0)

    private let onEffect: @Sendable (HoldKeyMachine.Effect) -> Void
    private let onStopped: @Sendable () -> Void

    private var machine = HoldKeyMachine()
    private var keyCode: UInt16
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?
    private var limitTimer: CFRunLoopTimer?

    init(
        key: HoldKey, tapPassthrough: Bool,
        onEffect: @escaping @Sendable (HoldKeyMachine.Effect) -> Void,
        onStopped: @escaping @Sendable () -> Void
    ) {
        self.keyCode = key.keyCode
        self.machine.tapPassthrough = tapPassthrough
        self.onEffect = onEffect
        self.onStopped = onStopped
    }

    /// Returns false when macOS refuses the tap, which means Accessibility access is missing.
    func start() -> Bool {
        let started = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var succeeded = false
        let thread = Thread { [self] in
            succeeded = install()
            started.signal()
            guard succeeded else { return }
            CFRunLoopRun()
        }
        thread.name = "Hold key"
        thread.qualityOfService = .userInteractive
        thread.start()
        started.wait()
        return succeeded
    }

    func stop() {
        perform { $0.tearDown() }
    }

    func update(key: HoldKey, tapPassthrough: Bool) {
        perform {
            if $0.keyCode != key.keyCode { $0.apply($0.machine.forceFinish(at: $0.now)) }
            $0.keyCode = key.keyCode
            $0.machine.tapPassthrough = tapPassthrough
        }
    }

    // MARK: - Tap thread

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func perform(_ work: @escaping @Sendable (HotkeyTap) -> Void) {
        guard let runLoop else { return }
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) { [self] in work(self) }
        CFRunLoopWakeUp(runLoop)
    }

    private func install() -> Bool {
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, context in
            let this = Unmanaged<HotkeyTap>.fromOpaque(context!).takeUnretainedValue()
            return this.handle(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(mask), callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        self.tap = tap
        runLoop = CFRunLoopGetCurrent()
        CFRunLoopAddSource(runLoop, CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func tearDown() {
        apply(machine.forceFinish(at: now))
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        tap = nil
        CFRunLoopStop(CFRunLoopGetCurrent())
    }

    /// Returns true when the event should be hidden from the focused app.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            recover()
            return false
        case .keyDown, .keyUp:
            break
        default:
            return false
        }
        guard event.getIntegerValueField(.eventSourceUserData) != Self.syntheticMarker else { return false }
        guard UInt16(event.getIntegerValueField(.keyboardEventKeycode)) == keyCode else {
            if type == .keyDown {
                let now = now
                Self.lastTyping.withLock { $0 = now }
            }
            return false
        }

        let outcome: HoldKeyMachine.Outcome
        if type == .keyDown {
            let modifiers: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]
            outcome = machine.keyDown(
                at: now,
                isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                hasModifiers: !event.flags.isDisjoint(with: modifiers))
        } else {
            outcome = machine.keyUp(at: now)
        }
        apply(outcome.effects)
        return outcome.swallow
    }

    private func apply(_ effects: [HoldKeyMachine.Effect]) {
        for effect in effects {
            switch effect {
            case .pressed(let press):
                schedule(after: HoldKeyMachine.holdThreshold) { this in
                    this.apply(this.machine.thresholdElapsed(press: press))
                }
            case .recordingStarted:
                limitTimer = schedule(after: Self.maximumRecording) { this in
                    this.apply(this.machine.forceFinish(at: this.now))
                }
            case .recordingFinished, .discarded:
                if let limitTimer { CFRunLoopTimerInvalidate(limitTimer) }
                limitTimer = nil
            case .retypeKey:
                retypeKey()
            }
            onEffect(effect)
        }
    }

    @discardableResult
    private func schedule(after delay: CFTimeInterval, _ work: @escaping (HotkeyTap) -> Void) -> CFRunLoopTimer? {
        let timer = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + delay, 0, 0, 0) { [weak self] _ in
            if let self { work(self) }
        }
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, .commonModes)
        return timer
    }

    private func retypeKey() {
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: isDown)
            event?.setIntegerValueField(.eventSourceUserData, value: Self.syntheticMarker)
            event?.post(tap: .cgSessionEventTap)
        }
    }

    /// macOS switches a tap off if it responds slowly or loses permission. Without permission,
    /// turning it back on can block the keyboard, so stop instead.
    private func recover() {
        if AXIsProcessTrusted(), let tap {
            apply(machine.forceFinish(at: now))
            CGEvent.tapEnable(tap: tap, enable: true)
        } else {
            tearDown()
            onStopped()
        }
    }
}
