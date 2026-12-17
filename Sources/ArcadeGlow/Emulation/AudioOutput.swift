import AVFoundation
import os

/// Lock-protected interleaved stereo ring buffer. The emulation thread writes,
/// the CoreAudio render thread reads. Contention is tiny (a few hundred frames
/// per call), so an unfair lock is fine here.
final class AudioRing: @unchecked Sendable {
    private var lock = os_unfair_lock()
    private var buffer: [Int16]
    private var readIndex = 0
    private var count = 0 // in samples (2 per frame)
    let capacityFrames: Int

    init(capacityFrames: Int) {
        self.capacityFrames = capacityFrames
        buffer = [Int16](repeating: 0, count: capacityFrames * 2)
    }

    var fill: Double {
        os_unfair_lock_lock(&lock); defer { os_unfair_lock_unlock(&lock) }
        return Double(count / 2) / Double(capacityFrames)
    }

    func clear() {
        os_unfair_lock_lock(&lock); defer { os_unfair_lock_unlock(&lock) }
        readIndex = 0; count = 0
    }

    func write(_ src: UnsafePointer<Int16>, frames: Int) {
        os_unfair_lock_lock(&lock); defer { os_unfair_lock_unlock(&lock) }
        let cap = buffer.count
        var samples = frames * 2
        var s = src
        // Overflow: drop the oldest audio so latency stays bounded.
        if samples > cap { s = s.advanced(by: samples - cap); samples = cap }
        let overflow = count + samples - cap
        if overflow > 0 { readIndex = (readIndex + overflow) % cap; count -= overflow }
        var w = (readIndex + count) % cap
        buffer.withUnsafeMutableBufferPointer { b in
            for i in 0..<samples {
                b[w] = s[i]
                w += 1; if w == cap { w = 0 }
            }
        }
        count += samples
    }

    /// Returns the number of frames actually produced; the rest is silence.
    func read(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int) -> Int {
        os_unfair_lock_lock(&lock); defer { os_unfair_lock_unlock(&lock) }
        let cap = buffer.count
        let available = min(frames, count / 2)
        buffer.withUnsafeBufferPointer { b in
            var r = readIndex
            for i in 0..<available {
                left[i] = Float(b[r]) / 32768
                right[i] = Float(b[r + 1]) / 32768
                r += 2; if r >= cap { r = 0 }
            }
            readIndex = r
        }
        count -= available * 2
        for i in available..<frames { left[i] = 0; right[i] = 0 }
        return available
    }
}

final class AudioOutput {
    let ring: AudioRing
    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode?
    let sampleRate: Double

    init(sampleRate: Double) {
        self.sampleRate = sampleRate > 0 ? sampleRate : 44100
        // ~170 ms of headroom; the pacing loop aims to keep it about a third full.
        ring = AudioRing(capacityFrames: Int(self.sampleRate * 0.17))
    }

    func start() {
        guard let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 2, interleaved: false) else { return }
        let ring = self.ring
        let node = AVAudioSourceNode(format: fmt) { _, _, frameCount, abl -> OSStatus in
            let list = UnsafeMutableAudioBufferListPointer(abl)
            guard list.count >= 2,
                  let l = list[0].mData?.assumingMemoryBound(to: Float.self),
                  let r = list[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            _ = ring.read(left: l, right: r, frames: Int(frameCount))
            return noErr
        }
        source = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: fmt)
        do { try engine.start() } catch { NSLog("ArcadeGlow audio failed to start: \(error)") }
    }

    var volume: Float {
        get { engine.mainMixerNode.outputVolume }
        set { engine.mainMixerNode.outputVolume = newValue }
    }

    func stop() {
        engine.stop()
        if let source { engine.detach(source) }
        source = nil
    }
}
