import AVFoundation

/// Records one utterance as 16 kHz mono samples, held in memory only.
final class AudioRecorder: @unchecked Sendable {
    enum Failure: LocalizedError {
        case noMicrophone
        var errorDescription: String? { "No microphone found" }
    }

    /// People let go of the key on the last syllable, so keep listening briefly after release.
    private static let tail: Duration = .milliseconds(80)

    private let engine = AVAudioEngine()
    /// Starting and stopping the audio hardware blocks, so it happens here and not on the main thread.
    private let queue = DispatchQueue(label: "Audio recorder", qos: .userInteractive)
    private let lock = NSLock()
    private var samples: [Float] = []
    private var converter: AVAudioConverter?
    private var failure: (any Error)?
    private let onLevel: @Sendable (Float) -> Void

    init(onLevel: @escaping @Sendable (Float) -> Void) {
        self.onLevel = onLevel
    }

    func start() {
        queue.async { [self] in
            do { try startEngine() } catch { failure = error }
        }
    }

    func finish() async throws -> [Float] {
        try? await Task.sleep(for: Self.tail)
        return try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                stopEngine()
                if let failure {
                    continuation.resume(throwing: failure)
                } else {
                    continuation.resume(returning: lock.withLock { samples })
                }
            }
        }
    }

    func cancel() {
        queue.async { [self] in stopEngine() }
    }

    private func startEngine() throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
            let mono = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 1),
            let target = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)
        else { throw Failure.noMicrophone }
        converter = AVAudioConverter(from: mono, to: target)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.receive(buffer, mono: mono)
        }
        engine.prepare()
        try engine.start()
    }

    private func stopEngine() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        convert(nil)
        converter = nil
    }

    private func receive(_ buffer: AVAudioPCMBuffer, mono format: AVAudioFormat) {
        guard let channels = buffer.floatChannelData,
            let mono = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength),
            let output = mono.floatChannelData?[0], buffer.frameLength > 0
        else { return }
        let frames = Int(buffer.frameLength)
        let channelCount = Int(buffer.format.channelCount)
        mono.frameLength = buffer.frameLength
        var energy: Float = 0
        for frame in 0..<frames {
            var sum: Float = 0
            for channel in 0..<channelCount { sum += channels[channel][frame * buffer.stride] }
            let value = sum / Float(channelCount)
            output[frame] = value
            energy += value * value
        }
        convert(mono)
        onLevel((energy / Float(frames)).squareRoot())
    }

    /// Resamples to 16 kHz. Pass nil at the end to collect what the resampler is still holding.
    private func convert(_ input: AVAudioPCMBuffer?) {
        lock.withLock {
            guard let converter else { return }
            let ratio = converter.outputFormat.sampleRate / converter.inputFormat.sampleRate
            let capacity = AVAudioFrameCount(Double(input?.frameLength ?? 0) * ratio) + 1024
            guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity) else { return }
            nonisolated(unsafe) var pending = input
            let isLast = input == nil
            converter.convert(to: output, error: nil) { _, status in
                if let buffer = pending {
                    pending = nil
                    status.pointee = .haveData
                    return buffer
                }
                status.pointee = isLast ? .endOfStream : .noDataNow
                return nil
            }
            if let data = output.floatChannelData?[0] {
                samples.append(contentsOf: UnsafeBufferPointer(start: data, count: Int(output.frameLength)))
            }
        }
    }
}
