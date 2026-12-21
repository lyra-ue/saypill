import AVFoundation

enum RecorderError: LocalizedError {
    case noMicrophone
    var errorDescription: String? { "No microphone found" }
}

/// Records the default microphone as 16 kHz mono, in memory only. One instance per dictation.
/// State is only touched on `queue`, apart from `samples`, which `lock` protects.
final class AudioRecorder: @unchecked Sendable {
    var onLevel: ((Float) -> Void)?
    /// The microphone was unplugged or switched.
    var onInterrupted: (() -> Void)?

    private let queue = DispatchQueue(label: "audio", qos: .userInteractive)
    private let lock = NSLock()
    private var samples: [Float] = []
    private var engine: AVAudioEngine?
    private var converter: AVAudioConverter?
    private var scale = LevelScale()
    private var observer: NSObjectProtocol?
    private static let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

    func start() async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            queue.async { done.resume(with: Result { try self.startNow() }) }
        }
    }

    func stop() async {
        await withCheckedContinuation { done in queue.async { self.stopNow(); done.resume() } }
    }

    /// Removes and returns audio up to the cut the closure picks (nil leaves everything in place).
    func take(_ cut: ([Float]) -> Int?) -> [Float]? {
        lock.withLock {
            guard let n = cut(samples) else { return nil }
            let head = Array(samples.prefix(n))
            samples.removeFirst(head.count)
            return head
        }
    }

    private func startNow() throws {
        let engine = AVAudioEngine()
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw RecorderError.noMicrophone }
        engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in self?.receive(buffer) }
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            self?.queue.async { self?.recover() }
        }
        engine.prepare()
        do { try engine.start() } catch { engine.inputNode.removeTap(onBus: 0); throw error }
        self.engine = engine
    }

    /// macOS also reports harmless changes. Only a stopped engine needs a new start; what was said so far is kept.
    private func recover() {
        guard let engine, !engine.isRunning else { return }
        stopNow()
        do { try startNow() } catch { onInterrupted?() }
    }

    private func stopNow() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        if let converter { append(convert(nil, with: converter)) }  // last few samples held by the resampler
        converter = nil
    }

    private func receive(_ buffer: AVAudioPCMBuffer) {
        guard let mono = Self.mono(buffer) else { return }  // a copy: the system reuses its buffer
        queue.async { self.process(mono) }
    }

    private func process(_ mono: AVAudioPCMBuffer) {
        guard engine != nil else { return }
        if converter?.inputFormat != mono.format { converter = AVAudioConverter(from: mono.format, to: Self.target) }
        guard let converter else { return }
        let new = convert(mono, with: converter)
        guard !new.isEmpty else { return }
        append(new)
        onLevel?(scale.level(new))
    }

    private func append(_ new: [Float]) { lock.withLock { samples.append(contentsOf: new) } }

    /// Averages all channels: microphone arrays can report three or more.
    static func mono(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let frames = Int(buffer.frameLength), channels = Int(buffer.format.channelCount)
        guard frames > 0, let input = buffer.floatChannelData,
              let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: buffer.format.sampleRate, channels: 1, interleaved: false),
              let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength) else { return nil }
        out.frameLength = buffer.frameLength
        let target = out.floatChannelData![0], interleaved = buffer.format.isInterleaved
        for i in 0..<frames {
            var sum: Float = 0
            for c in 0..<channels { sum += interleaved ? input[0][i * channels + c] : input[c][i] }
            target[i] = sum / Float(channels)
        }
        return out
    }

    private func convert(_ input: AVAudioPCMBuffer?, with converter: AVAudioConverter) -> [Float] {
        let ratio = 16_000 / converter.inputFormat.sampleRate
        let capacity = AVAudioFrameCount(Double(input?.frameLength ?? 4096) * ratio) + 1024
        guard let out = AVAudioPCMBuffer(pcmFormat: Self.target, frameCapacity: capacity) else { return [] }
        var pending = input
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if let next = pending { pending = nil; status.pointee = .haveData; return next }
            status.pointee = input == nil ? .endOfStream : .noDataNow
            return nil
        }
        guard error == nil, let data = out.floatChannelData else { return [] }
        return Array(UnsafeBufferPointer(start: data[0], count: Int(out.frameLength)))
    }
}

/// Turns loudness into 0...1 for the waveform. It learns the background noise, so a quiet moment looks quiet in any room.
struct LevelScale {
    private(set) var noise: Float = -50
    /// Voice has to rise this far above the noise to show, and fills the bar `range` dB above that.
    static let margin: Float = 6, range: Float = 24

    mutating func level(_ samples: [Float]) -> Float {
        let rms = sqrt(samples.reduce(0) { $0 + $1 * $1 } / Float(max(samples.count, 1)))
        return level(decibels: 20 * log10(max(rms, 1e-6)))
    }

    mutating func level(decibels: Float) -> Float {
        guard decibels > -90 else { return 0 }  // the microphone is still starting
        // Pauses pull the estimate down quickly; talking only lifts it slowly.
        noise = decibels < noise ? noise + (decibels - noise) * 0.7 : min(noise + 0.02, decibels)
        noise = min(max(noise, -65), -38)
        return pow(max(0, min(1, (decibels - noise - Self.margin) / Self.range)), 1.2)
    }
}
