import AppKit
import DerambleCore
import DerambleSpeech
import OSLog

/// Runs the core loop: hold, record, transcribe, paste.
@MainActor
final class DictationController {
    private let settings: AppSettings
    private let pill = PillWindow()
    let history = History()
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Deramble", category: "dictation")

    private var transcriber: Transcriber!
    private var tap: HotkeyTap?
    private var recorder: AudioRecorder?
    private var isRecording = false
    private var isWaitingForText = false
    /// Utterances are pasted in the order they were spoken, one at a time.
    private var pipeline: Task<Void, Never>?
    private var files = PersonalFiles()
    private var lastText: String?
    /// Mistakes already pointed out, so the pill doesn't nag after every dictation.
    private var reportedMistakes: [String] = []

    private(set) var modelStatus = Transcriber.Status.unloaded
    var onNeedsPermission: (() -> Void)?

    init(settings: AppSettings) {
        self.settings = settings
        transcriber = Transcriber { [weak self] status in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.modelStatusChanged(status) } }
        }
    }

    var isListening: Bool { tap != nil }

    /// Names of hand-edited files that contain a mistake.
    var unreadableFiles: [String] {
        files.reload()
        return files.unreadable
    }

    /// Gets the personal files and history ready. Call once at launch.
    func prepareStorage() {
        if let examples = Bundle.main.resourceURL { files.createMissing(from: examples) }
        applyRetention()
        Task {
            let latest = try? await history.entries(limit: 1).first?.text
            if lastText == nil { lastText = latest }
        }
    }

    var statusLine: String {
        if !Permissions.accessibility || tap == nil { return "Needs permission" }
        if isRecording { return "Recording" }
        switch modelStatus {
        case .downloading(let fraction): return "Downloading speech model, \(Int(fraction * 100))%"
        case .loading: return "Loading speech model"
        case .failed(let reason): return "Speech model failed: \(reason)"
        case .unloaded, .ready: return "Ready. Hold \(settings.holdKey.label) to dictate"
        }
    }

    // MARK: - Hold key

    func startListening() {
        guard tap == nil, Permissions.accessibility else { return }
        let tap = HotkeyTap(
            key: settings.holdKey, tapPassthrough: settings.tapPassthrough,
            onEffect: { [weak self] effect in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.handle(effect) } }
            },
            onStopped: { [weak self] in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.lostPermission() } }
            })
        guard tap.start() else { return }
        self.tap = tap
        downloadModelIfMissing()
        CapsLockRemap.set(enabled: settings.holdKey.isCapsLock)
    }

    /// Fetches the model at first launch, so the first dictation does not wait for it.
    private func downloadModelIfMissing() {
        let transcriber = transcriber!
        guard !transcriber.isDownloaded else { return }
        Task { try? await transcriber.prepare() }
    }

    func stopListening() {
        tap?.stop()
        tap = nil
        CapsLockRemap.set(enabled: false)
    }

    func keySettingsChanged() {
        guard let tap else { return }
        tap.update(key: settings.holdKey, tapPassthrough: settings.tapPassthrough)
        CapsLockRemap.set(enabled: settings.holdKey.isCapsLock)
    }

    // MARK: - Re-paste and history

    var canRepaste: Bool { lastText != nil }

    func repasteLast() {
        guard Permissions.accessibility else {
            onNeedsPermission?()
            return
        }
        enqueue { [self] in
            await GlobalShortcut.waitForRelease()
            guard let lastText else {
                showMessage("Nothing to paste yet")
                return
            }
            do { try await Paster.insert(lastText).value } catch { showMessage(error.localizedDescription) }
        }
    }

    func applyRetention() {
        guard let cutoff = settings.retention.cutoff() else { return }
        Task {
            do { try await history.deleteEntries(before: cutoff) } catch { report(error) }
            NotificationCenter.default.post(name: .historyChanged, object: nil)
        }
    }

    func deleteHistory() async throws {
        lastText = nil
        try await history.deleteAll()
        NotificationCenter.default.post(name: .historyChanged, object: nil)
    }

    private func save(_ entry: HistoryEntry) async {
        guard settings.retention != .none else { return }
        do {
            try await history.add(entry)
            if let cutoff = settings.retention.cutoff() { try await history.deleteEntries(before: cutoff) }
            NotificationCenter.default.post(name: .historyChanged, object: nil)
        } catch {
            report(error)
        }
    }

    private func report(_ error: any Error) {
        log.error("\(error.localizedDescription, privacy: .public)")
    }

    private func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let previous = pipeline
        pipeline = Task {
            await previous?.value
            await work()
        }
    }

    private func lostPermission() {
        tap = nil
        CapsLockRemap.set(enabled: false)
        onNeedsPermission?()
    }

    private func handle(_ effect: HoldKeyMachine.Effect) {
        switch effect {
        case .pressed: warmUp()
        case .recordingStarted: showRecording()
        case .recordingFinished: finishRecording()
        case .discarded: discardRecording()
        case .retypeKey: break
        }
    }

    // MARK: - Recording

    /// Opening the microphone takes a moment, so it starts on key-down. Otherwise the first word is clipped.
    private func warmUp() {
        let transcriber = transcriber!
        Task { try? await transcriber.prepare() }
        guard Permissions.microphone == .authorized else { return }
        let recorder = AudioRecorder(microphoneID: settings.microphoneID) { [weak self] level in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.pill.model.level = level } }
        }
        recorder.start()
        self.recorder = recorder
    }

    private func showRecording() {
        guard recorder != nil else {
            if Permissions.microphone == .notDetermined {
                Task { await Permissions.requestMicrophone() }
            } else {
                onNeedsPermission?()
            }
            return
        }
        isRecording = true
        pill.show(.recording)
        play("Pop")
    }

    private func discardRecording() {
        recorder?.cancel()
        recorder = nil
        if isRecording { pill.hide() }
        isRecording = false
    }

    private func finishRecording() {
        guard let recorder else { return }
        let released = ContinuousClock.now
        self.recorder = nil
        isRecording = false
        play("Bottle")
        pill.show(busyState)

        enqueue { [self] in await transcribeAndPaste(recorder, released: released) }
    }

    private func transcribeAndPaste(_ recorder: AudioRecorder, released: ContinuousClock.Instant) async {
        do {
            let recording = try await recorder.finish()
            let samples = recording.samples
            guard !samples.isEmpty else {
                log.error("No audio arrived from \(recording.microphone, privacy: .public)")
                showMessage("\(recording.microphone) didn't start in time")
                return
            }
            guard samples.contains(where: { abs($0) > 0.001 }) else {
                log.error("Only silence from \(recording.microphone, privacy: .public)")
                showMessage("No sound from \(recording.microphone)")
                return
            }
            let captured = ContinuousClock.now
            let heard = try await waitForText(samples)
            let transcribed = ContinuousClock.now
            guard !heard.isEmpty else {
                showMessage("Didn't catch that")
                return
            }
            files.reload()
            let text = TextProcessor.process(heard, dictionary: files.dictionary, snippets: files.snippets)
            let app = NSWorkspace.shared.frontmostApplication
            let restored = try Paster.insert(text)
            let finished = ContinuousClock.now
            lastText = text
            if !isRecording { pill.hide() }
            reportMistakes()
            // Timings only. What was said is never logged.
            log.info(
                """
                \(Double(samples.count) / 16_000, format: .fixed(precision: 1), privacy: .public) s of audio: \
                microphone started in \(recording.startDelay ?? 0, format: .fixed(precision: 2), privacy: .public) s, \
                capture \(captured - released, privacy: .public), \
                speech \(transcribed - captured, privacy: .public), \
                total \(finished - released, privacy: .public)
                """)
            await save(
                HistoryEntry(
                    raw: heard, text: text, appName: app?.localizedName ?? "Unknown app",
                    bundleID: app?.bundleIdentifier ?? "",
                    timings: .init(
                        audio: Double(samples.count) / 16_000, speech: (transcribed - captured) / .seconds(1),
                        total: (finished - released) / .seconds(1))))
            await restored.value
        } catch {
            log.error("Dictation failed: \(error.localizedDescription, privacy: .public)")
            showMessage(error.localizedDescription)
        }
    }

    private func reportMistakes() {
        if files.unreadable != reportedMistakes, let name = files.unreadable.first {
            showMessage("\(name) has a mistake in it, so your last changes aren't in use")
        }
        reportedMistakes = files.unreadable
    }

    private func waitForText(_ samples: [Float]) async throws -> String {
        isWaitingForText = true
        defer { isWaitingForText = false }
        return try await transcriber.transcribe(samples)
    }

    // MARK: - Feedback

    private var busyState: PillModel.State {
        switch modelStatus {
        case .downloading(let fraction): .message("Downloading speech model, \(Int(fraction * 100))%")
        case .loading: .message("Loading speech model")
        default: .transcribing
        }
    }

    private func modelStatusChanged(_ status: Transcriber.Status) {
        modelStatus = status
        // Keep the pill honest while an utterance waits for the model to download or load.
        if isWaitingForText, !isRecording { pill.show(busyState) }
    }

    private func showMessage(_ text: String) {
        guard !isRecording else { return }
        pill.show(.message(text), for: .seconds(2))
    }

    private func play(_ name: String) {
        guard settings.sounds, let sound = NSSound(named: name)?.copy() as? NSSound else { return }
        sound.volume = 0.25
        sound.play()
    }
}
