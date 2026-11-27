import AVFoundation

// Plays the key sounds with low delay. Sixteen voices take turns, so fast typing overlaps
// naturally instead of cutting the previous sound off.
final class Player {
    private let engine = AVAudioEngine()
    private var voices: [AVAudioPlayerNode] = []
    private var nextVoice = 0
    private let format = AVAudioFormat(standardFormatWithSampleRate: Double(sampleRate), channels: 1)!
    private var down: [Kind: [AVAudioPCMBuffer]] = [:]
    private var up: [Kind: [AVAudioPCMBuffer]] = [:]
    private var pack = Pack.creamy
    private var rng = Rng(s: UInt64(Date().timeIntervalSince1970))

    var volume: Float = 0.6
    var stereo = true

    init() {
        for _ in 0..<16 {
            let v = AVAudioPlayerNode()
            engine.attach(v)
            engine.connect(v, to: engine.mainMixerNode, format: format)
            voices.append(v)
        }
        // Headphones plugged in or out: the engine stops, so start it again.
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.start()
        }
        start()
    }

    // Voices may only be started while the engine runs; otherwise AVFoundation aborts the app.
    private func start() {
        if !engine.isRunning {
            do { try engine.start() } catch { NSLog("Thock: audio didn't start: \(error)"); return }
        }
        guard engine.isRunning else { return }
        for v in voices where !v.isPlaying { v.play() }
    }

    func load(_ bank: Bank) {
        func buffers(_ sounds: [Kind: [[Float]]]) -> [Kind: [AVAudioPCMBuffer]] {
            sounds.mapValues { $0.map(makeBuffer) }
        }
        pack = bank.pack
        down = buffers(bank.down)
        up = buffers(bank.up)
    }

    private func makeBuffer(_ s: [Float]) -> AVAudioPCMBuffer {
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(s.count))!
        b.frameLength = AVAudioFrameCount(s.count)
        s.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: s.count) }
        return b
    }

    func play(keyCode: Int, up isUp: Bool) {
        guard volume > 0 else { return }
        let k = kind(for: keyCode)
        guard let set = (isUp ? up : down)[k], !set.isEmpty else { return }
        if !engine.isRunning { start() }
        guard engine.isRunning else { return }
        // Each key keeps its own variant, like keys on a real board; only the loudness wobbles.
        let buffer = set[pack.variant(for: keyCode, count: set.count)]
        guard buffer.frameLength > 1 else { return }        // this sound is silent (Piano has no key-up sound)
        let v = voices[nextVoice]
        nextVoice = (nextVoice + 1) % voices.count
        v.volume = volume * (0.9 + 0.1 * rng.next())
        v.pan = stereo ? (keyPosition[keyCode] ?? 0) * 0.35 : 0
        v.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !v.isPlaying { v.play() }
    }
}
