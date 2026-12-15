import AVFoundation
import DerambleCore
import DerambleSpeech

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
        var heard = ""
        for _ in 1...2 {
            let start = clock.now
            let text = try await transcriber.transcribe(samples)
            print("\(clock.now - start): \(text)")
            heard = text
        }
        var files = PersonalFiles()
        files.reload()
        switch TextProcessor.process(heard, dictionary: files.dictionary, snippets: files.snippets) {
        case .snippet(let text): print("Snippet: \(text)")
        case .speech(let text): print("Before cleanup: \(text)")
        }
    }
}
