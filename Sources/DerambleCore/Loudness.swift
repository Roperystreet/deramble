/// Evens out how loud a recording is. The speech model mishears quiet speech, such as from a laptop's
/// microphone at arm's length.
public enum Loudness {
    private static let target: Float = 0.5
    /// Boosting further than this would mostly be boosting the room.
    private static let maximumGain: Float = 40
    /// Words right at the edges of a recording are easily lost, so give them some room.
    private static let margin = 4_800  // 0.3 s at 16 kHz

    /// How loud the speech gets, from 0 to 1. Skips the very loudest moments, which are often clicks and bumps.
    public static func peak(of samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let sorted = samples.map(abs).sorted()
        return sorted[min(Int(Float(sorted.count) * 0.999), sorted.count - 1)]
    }

    /// How loud the room is between words: the level of the quietest tenth of the recording.
    public static func background(of samples: [Float]) -> Float {
        let frame = 320  // 20 ms
        let levels = stride(from: 0, to: samples.count - frame + 1, by: frame).map { start in
            (samples[start..<start + frame].reduce(0) { $0 + $1 * $1 } / Float(frame)).squareRoot()
        }.sorted()
        return levels.isEmpty ? 0 : levels[levels.count / 10]
    }

    public static func prepared(_ samples: [Float]) -> [Float] {
        let peak = peak(of: samples)
        let gain = peak > 0 ? min(max(target / peak, 1), maximumGain) : 1
        let silence = [Float](repeating: 0, count: margin)
        return silence + samples.map { min(max($0 * gain, -1), 1) } + silence
    }
}
