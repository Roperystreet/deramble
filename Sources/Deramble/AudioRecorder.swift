import AVFoundation

/// Records one utterance as 16 kHz mono samples, held in memory only.
final class AudioRecorder: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    struct Recording: Sendable {
        var samples: [Float]
        var microphone: String
        /// Seconds from asking for audio to the first samples arriving. Nil if none did.
        var startDelay: TimeInterval?
    }

    enum Failure: LocalizedError {
        case noMicrophone
        var errorDescription: String? { "No microphone found" }
    }

    /// People let go of the key on the last syllable, so keep listening briefly after release.
    private static let tail: Duration = .milliseconds(80)

    private let microphoneID: String?
    private let onLevel: @Sendable (Float) -> Void

    private let session = AVCaptureSession()
    /// Starting and stopping the audio hardware blocks, so it happens here and not on the main thread.
    private let control = DispatchQueue(label: "Microphone control", qos: .userInteractive)
    private var failure: (any Error)?
    private var microphoneName = ""

    /// Samples arrive here, and everything below is only touched here.
    private let delivery = DispatchQueue(label: "Microphone samples", qos: .userInteractive)
    private var samples: [Float] = []
    private var requested = ProcessInfo.processInfo.systemUptime
    private var startDelay: TimeInterval?

    init(microphoneID: String?, onLevel: @escaping @Sendable (Float) -> Void) {
        self.microphoneID = microphoneID
        self.onLevel = onLevel
    }

    /// Setting up a microphone for the first time since launch takes up to 0.7 s, enough to lose the first
    /// words. Doing it once in advance makes every later start quick. This doesn't record anything.
    static func warmUp(microphoneID: String?) {
        DispatchQueue.global(qos: .userInitiated).async {
            let recorder = AudioRecorder(microphoneID: microphoneID) { _ in }
            try? recorder.prepareSession()
        }
    }

    func start() {
        requested = ProcessInfo.processInfo.systemUptime
        control.async { [self] in
            do {
                try prepareSession()
                session.startRunning()
            } catch {
                failure = error
            }
        }
    }

    func finish() async throws -> Recording {
        try? await Task.sleep(for: Self.tail)
        return try await withCheckedThrowingContinuation { continuation in
            control.async { [self] in
                session.stopRunning()
                if let failure {
                    continuation.resume(throwing: failure)
                } else {
                    // Waits for samples that were already on their way.
                    let recording = delivery.sync {
                        Recording(samples: samples, microphone: microphoneName, startDelay: startDelay)
                    }
                    continuation.resume(returning: recording)
                }
            }
        }
    }

    func cancel() {
        control.async { [self] in session.stopRunning() }
    }

    private func prepareSession() throws {
        guard let device = Microphone.device(preferredID: microphoneID) else { throw Failure.noMicrophone }
        microphoneName = device.localizedName
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureAudioDataOutput()
        // The session converts to this format itself, and keeps doing so if the microphone changes its own.
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ]
        output.setSampleBufferDelegate(self, queue: delivery)
        guard session.canAddInput(input), session.canAddOutput(output) else { throw Failure.noMicrophone }
        session.addInput(input)
        session.addOutput(output)
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let data = buffer.dataBuffer else { return }
        let count = data.dataLength / MemoryLayout<Float>.stride
        guard count > 0 else { return }
        var new = [Float](repeating: 0, count: count)
        let status = new.withUnsafeMutableBytes {
            CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
        }
        guard status == kCMBlockBufferNoErr else { return }
        if startDelay == nil { startDelay = ProcessInfo.processInfo.systemUptime - requested }
        samples += new
        onLevel((new.reduce(0) { $0 + $1 * $1 } / Float(count)).squareRoot())
    }
}
