import AVFoundation
import HoldfastSpeech

enum TranscribeCommand {
    struct UnsupportedFormat: LocalizedError {
        var errorDescription: String? { "Expected a 16 kHz mono audio file" }
    }

    static func run(_ url: URL) async throws {
        let file = try AVAudioFile(forReading: url)
        guard file.processingFormat.sampleRate == 16_000, file.processingFormat.channelCount == 1,
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
        else { throw UnsupportedFormat() }
        try file.read(into: buffer)
        let samples = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))

        let transcriber = Transcriber()
        let clock = ContinuousClock()
        let load = try await clock.measure { try await transcriber.prepare() }
        print("Model loaded in \(load)")
        for _ in 1...2 {
            let start = clock.now
            let text = try await transcriber.transcribe(samples)
            print("\(clock.now - start): \(text)")
        }
    }
}
