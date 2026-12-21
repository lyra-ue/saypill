import Foundation

/// Cuts long dictation at a pause, so most of it is already transcribed when you stop talking.
public enum Segmenter {
    public static let rate = 16_000
    static let limit = 28 * rate, search = 10 * rate, window = rate / 10, step = rate / 50

    /// Where to cut, or nil while there is less than 28 s waiting. Picks the quietest 0.1 s in the last 10 s of the limit.
    public static func cutPoint(in samples: [Float]) -> Int? {
        guard samples.count >= limit else { return nil }
        var best = limit, bestEnergy = Float.infinity
        for start in stride(from: limit - search, through: limit - window, by: step) {
            var energy: Float = 0
            for i in start..<(start + window) { energy += samples[i] * samples[i] }
            if energy < bestEnergy { bestEnergy = energy; best = start + window / 2 }
        }
        return best
    }

    /// Nothing louder than -60 dBFS: skip the model, which could otherwise invent words.
    public static func isSilent(_ samples: [Float]) -> Bool { !samples.contains { abs($0) > 0.001 } }
}
