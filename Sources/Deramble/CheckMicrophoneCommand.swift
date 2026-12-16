import AVFoundation

/// `--check-microphone` records for two seconds and reports what arrived. Nothing is saved.
enum CheckMicrophoneCommand {
    static func run() async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            print("Microphone access is off")
            return
        }
        if CommandLine.arguments.contains("--warm") {
            AudioRecorder.warmUp(microphoneID: nil)
            try await Task.sleep(for: .seconds(2))
        }
        for attempt in 1...3 {
            let recorder = AudioRecorder(microphoneID: nil) { _ in }
            recorder.start()
            try await Task.sleep(for: .seconds(2))
            let recording = try await recorder.finish()
            let peak = recording.samples.map(abs).max() ?? 0
            let delay = recording.startDelay.map { String(format: "%.3f s", $0) } ?? "never"
            print("\(attempt): \(recording.microphone), first audio after \(delay), \(recording.samples.count) samples, peak \(peak)")
        }
    }
}
