import AVFoundation
import os

/// Plays the original app's samples. Voices are mixed here rather than with one player node each,
/// so ninety can ring at once. Enhanced sound groups them into 27 places around the listener
/// (9 across, 3 high); Apple's environment node does the 3D part.
final class Synth {
    private struct Sample { var data: UnsafeMutablePointer<Float>; var count: Int; var start: Int; var gain: Float }
    private struct Voice {
        var on = false, dying = false
        var spot = 0
        var data: UnsafeMutablePointer<Float>! = nil
        var count = 0
        var pos = 0.0, step = 1.0
        var top: Float = 0, env: Float = 1, fall: Float = 1
        var hold = 0, wait = 0
        var left: Float = 1, right: Float = 1
        var b0: Float = 0, b1: Float = 0, a1: Float = 0, a2: Float = 0, z1: Float = 0, z2: Float = 0
        var born = 0.0
    }

    private static let low = [1: 71, 2: 59, 3: 71]      // MIDI note of each set's first sample
    private static let flat = 27                        // the plain stereo bus, after the 27 places
    private let slots = 140                             // more than can ring, so stolen notes can fade out
    private let voices: UnsafeMutablePointer<Voice>
    private let lock: UnsafeMutablePointer<os_unfair_lock>
    private var sets: [Int: [Sample?]] = [:]            // main thread only
    private let engine = AVAudioEngine()
    private let comp = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_DynamicsProcessor,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
    private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
    private var rate = 48000.0
    private var wanted = false
    private var enhanced = true

    init() {
        voices = .allocate(capacity: slots); voices.initialize(repeating: Voice(), count: slots)
        lock = .allocate(capacity: 1); lock.initialize(to: os_unfair_lock())
    }

    // MARK: Setup

    func start(enhanced: Bool, first: Int) {
        wanted = true
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setPreferredIOBufferDuration(0.006)
        try? AVAudioSession.sharedInstance().setActive(true)
        build()
        setMix(enhanced: enhanced)
        load([first] + [1, 2, 3].filter { $0 != first })
        let nc = NotificationCenter.default
        nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in self?.run() }
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] _ in self?.run() }
        run()
    }

    private func build() {
        let hw = engine.outputNode.outputFormat(forBus: 0).sampleRate
        rate = hw > 0 ? hw : 48000
        let mono = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let stereo = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        let space = AVAudioEnvironmentNode(), dry = AVAudioMixerNode(), send = AVAudioMixerNode(), bus = AVAudioMixerNode()
        let reverb = AVAudioUnitReverb()
        reverb.loadFactoryPreset(.largeHall2); reverb.wetDryMix = 100
        for n in [space, dry, send, bus, reverb, comp, limiter] as [AVAudioNode] { engine.attach(n) }

        for i in 0..<27 {
            let az = (Double(i % 9) / 4 - 1) * 1.3, up = Double(1 - i / 9) * 0.7   // up to 75 degrees to each side
            let src = source(i, mono)
            engine.attach(src)
            engine.connect(src, to: space, fromBus: 0, toBus: i, format: mono)
            src.renderingAlgorithm = .auto                 // headphones get HRTF, speakers get panning
            src.position = AVAudio3DPoint(x: Float(sin(az) * cos(up)), y: Float(sin(up)), z: Float(-cos(az) * cos(up)))
        }
        let plain = source(Synth.flat, stereo)
        engine.attach(plain)
        engine.connect(space, to: dry, fromBus: 0, toBus: 0, format: stereo)
        engine.connect(plain, to: dry, fromBus: 0, toBus: 1, format: stereo)
        engine.connect(dry, to: [AVAudioConnectionPoint(node: bus, bus: 0), AVAudioConnectionPoint(node: send, bus: 0)], fromBus: 0, format: stereo)
        engine.connect(send, to: reverb, format: stereo)
        engine.connect(reverb, to: bus, fromBus: 0, toBus: 1, format: stereo)
        engine.connect(bus, to: comp, format: stereo)
        engine.connect(comp, to: limiter, format: stereo)
        engine.connect(limiter, to: engine.mainMixerNode, format: stereo)
        dry.outputVolume = 0.5; send.outputVolume = 0.5
    }

    private func run() {
        guard wanted, !engine.isRunning else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        engine.prepare()
        do { try engine.start() } catch { NSLog("audio: \(error)") }
    }
    func pause() { wanted = false; engine.pause() }
    func resume() { wanted = true; run() }

    /// Enhanced sound squeezes less, so quiet hits stay quiet and big ones stay big.
    func setMix(enhanced on: Bool) {
        enhanced = on
        func set(_ p: AudioUnitParameterID, _ v: Float) { AudioUnitSetParameter(comp.audioUnit, p, kAudioUnitScope_Global, 0, v, 0) }
        set(kDynamicsProcessorParam_Threshold, on ? -9 : -16)
        set(kDynamicsProcessorParam_HeadRoom, on ? 6 : 4)
        set(kDynamicsProcessorParam_AttackTime, 0.004)
        set(kDynamicsProcessorParam_ReleaseTime, 0.25)
        set(kDynamicsProcessorParam_OverallGain, on ? 2.5 : 5)
    }

    private func load(_ order: [Int]) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            for v in order {
                let set = (0..<27).map { i -> Sample? in
                    guard let url = Bundle.main.url(forResource: "\(v)-\(i)", withExtension: "m4a", subdirectory: "sounds"),
                          let f = try? AVAudioFile(forReading: url),
                          let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)),
                          (try? f.read(into: b)) != nil, let ch = b.floatChannelData?[0] else { NSLog("sound missing: \(v)-\(i)"); return nil }
                    let n = Int(b.frameLength)
                    var peak: Float = 0, on = 0
                    for k in 0..<n { peak = max(peak, abs(ch[k])) }
                    while on < n && abs(ch[on]) < peak * 0.04 { on += 1 }      // skip silence so hits are tight
                    let copy = UnsafeMutablePointer<Float>.allocate(capacity: n + 1)   // kept for the life of the app
                    copy.initialize(from: ch, count: n); (copy + n).initialize(to: 0)
                    return Sample(data: copy, count: n, start: max(0, on - 88), gain: 0.5 / (peak > 0 ? peak : 1))
                }
                DispatchQueue.main.async { self?.sets[v] = set }
            }
        }
    }

    // MARK: Playing

    /// x and y run 0...1 from the top left of the screen.
    @discardableResult
    func play(note: Int, voice: Int, force: Double, x: Double, y: Double) -> Bool {
        guard engine.isRunning, let low = Synth.low[voice], let set = sets[voice] else { return false }
        var i = note - low, shift = 0.0
        while i < 0 { i += 12; shift -= 1 }
        while i > 26 { i -= 12; shift += 1 }
        guard let s = set[i] else { return false }
        let light = enhanced && force < 0.15, now = CACurrentMediaTime()
        let x = min(1, max(0, x)), y = min(1, max(0, y))

        var v = Voice()
        v.on = true; v.born = now
        v.data = s.data; v.count = s.count; v.pos = Double(s.start); v.step = 44100 / rate * pow(2, shift)
        v.top = s.gain * Float(enhanced ? 0.02 + 0.75 * pow(force, 1.5) : 0.06 + 0.5 * pow(force, 1.3))
        if enhanced {
            v.spot = Int((x * 8).rounded()) + 9 * Int((y * 2).rounded())
            if light { v.hold = Int(0.02 * rate); v.fall = Float(pow(0.01, 1 / (0.88 * rate))) }
        } else {
            v.spot = Synth.flat
            let a = ((x * 2 - 1) * 0.7 + 1) * .pi / 4
            v.left = Float(cos(a)); v.right = Float(sin(a)); v.wait = Int(Double.random(in: 0..<0.012) * rate)
        }
        // Soft hits are darker; in enhanced sound, higher up is a little brighter
        let hz = enhanced ? (700 + 11000 * force) * (1.25 - 0.5 * y) : 900 + 9000 * force
        let w = 2 * Double.pi * min(hz, rate * 0.45) / rate, alpha = sin(w) / (2 * 1.122), a0 = 1 + alpha
        v.b0 = Float((1 - cos(w)) / 2 / a0); v.b1 = v.b0 * 2
        v.a1 = Float(-2 * cos(w) / a0); v.a2 = Float((1 - alpha) / a0)

        os_unfair_lock_lock(lock); defer { os_unfair_lock_unlock(lock) }
        var free = -1, ringing = 0, faint = -1, least = Float.infinity
        for k in 0..<slots {
            if !voices[k].on { free = k; continue }
            if voices[k].dying { continue }
            ringing += 1
            let l = voices[k].top * Float(exp((voices[k].born - now) / 0.45))
            if l < least { least = l; faint = k }
        }
        if ringing >= (enhanced ? 90 : 60) {               // full: the most faded note gives up its place
            if least > v.top { return false }
            voices[faint].dying = true; voices[faint].hold = 0; voices[faint].fall = Float(exp(-1 / (0.012 * rate)))
        }
        guard free >= 0 else { return false }
        voices[free] = v
        return true
    }

    private func source(_ spot: Int, _ format: AVAudioFormat) -> AVAudioSourceNode {
        let voices = voices, lock = lock, slots = slots, wide = format.channelCount == 2
        return AVAudioSourceNode(format: format) { silent, _, frames, list in
            let out = UnsafeMutableAudioBufferListPointer(list), n = Int(frames)
            for b in out { memset(b.mData, 0, Int(b.mDataByteSize)) }
            let L = out[0].mData!.assumingMemoryBound(to: Float.self)
            let R = wide ? out[1].mData!.assumingMemoryBound(to: Float.self) : L
            var any = false
            os_unfair_lock_lock(lock)
            for k in 0..<slots where voices[k].on && voices[k].spot == spot {
                any = true
                var v = voices[k]
                for i in 0..<n {
                    if v.wait > 0 { v.wait -= 1; continue }
                    let p = Int(v.pos)
                    if p >= v.count - 1 || v.env < 0.0101 && v.fall < 1 { v.on = false; break }
                    let f = Float(v.pos - Double(p)), s = v.data[p] + (v.data[p + 1] - v.data[p]) * f
                    v.pos += v.step
                    let y = v.b0 * s + v.z1                 // lowpass
                    v.z1 = v.b1 * s - v.a1 * y + v.z2
                    v.z2 = v.b0 * s - v.a2 * y
                    if v.hold > 0 { v.hold -= 1 } else { v.env *= v.fall }
                    let o = y * v.top * v.env
                    if wide { L[i] += o * v.left; R[i] += o * v.right } else { L[i] += o }
                }
                voices[k] = v
            }
            os_unfair_lock_unlock(lock)
            if !any { silent.pointee = true }
            return noErr
        }
    }

    // MARK: Checks

    var ringing: Int {
        os_unfair_lock_lock(lock); defer { os_unfair_lock_unlock(lock) }
        return (0..<slots).reduce(0) { $0 + (voices[$1].on && !voices[$1].dying ? 1 : 0) }
    }
    var loaded: Int { sets.values.reduce(0) { $0 + $1.compactMap { $0 }.count } }
    #if DEBUG
    /// Loudness of the final mix, reported about ten times a second: left, right, peak.
    func meter(_ report: @escaping (Float, Float, Float) -> Void) {
        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 4800, format: nil) { b, _ in
            guard let c = b.floatChannelData, b.format.channelCount > 1 else { return }
            var l: Float = 0, r: Float = 0, pk: Float = 0
            for i in 0..<Int(b.frameLength) { l += c[0][i] * c[0][i]; r += c[1][i] * c[1][i]; pk = max(pk, abs(c[0][i]), abs(c[1][i])) }
            let n = Float(max(1, b.frameLength))
            report((l / n).squareRoot(), (r / n).squareRoot(), pk)
        }
    }
    #endif
}
