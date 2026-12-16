import AVFoundation
import DerambleCore
import DerambleSpeech

/// `--transcribe one.wav two.wav [--vocabulary "Deramble,sync"]` runs speech recognition without the microphone.
/// Uses the vocabulary and replacements in your dictionary unless told otherwise.
enum TranscribeCommand {
    struct UnsupportedFormat: LocalizedError {
        var errorDescription: String? { "Expected a 16 kHz mono audio file" }
    }

    static func run(_ arguments: ArraySlice<String>) async throws {
        var files = PersonalFiles()
        files.reload()
        var paths = Array(arguments)
        var vocabulary = files.dictionary.vocabulary
        if let flag = paths.firstIndex(of: "--vocabulary"), paths.count > flag + 1 {
            vocabulary = paths[flag + 1].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            paths.removeSubrange(flag...flag + 1)
        }
        let transcriber = Transcriber()
        let clock = ContinuousClock()
        print("Model loaded in \(try await clock.measure { try await transcriber.prepare() })")
        for path in paths {
            let samples = try samples(in: URL(filePath: path))
            let start = clock.now
            let heard = try await transcriber.transcribe(samples, vocabulary: vocabulary)
            print("\(clock.now - start): \(heard)")
            switch TextProcessor.process(heard, dictionary: files.dictionary, snippets: files.snippets) {
            case .snippet(let text): print("Snippet: \(text)")
            case .speech(let text): print("Before cleanup: \(text)")
            }
        }
    }

    private static func samples(in url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        guard file.processingFormat.sampleRate == 16_000, file.processingFormat.channelCount == 1,
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
        else { throw UnsupportedFormat() }
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }
}
