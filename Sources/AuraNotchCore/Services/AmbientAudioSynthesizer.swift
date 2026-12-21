import Foundation
import AVFoundation
import os.lock

/// Zero-allocation real-time audio energy meter shared safely between the AVAudioSourceNode render thread and MainActor.
/// Uses `os_unfair_lock_trylock` on the audio render thread so real-time audio never blocks.
final class AudioSpectrumMeter: @unchecked Sendable {
    private struct Bars8 {
        var b0: Double = 0.18
        var b1: Double = 0.24
        var b2: Double = 0.16
        var b3: Double = 0.28
        var b4: Double = 0.20
        var b5: Double = 0.22
        var b6: Double = 0.15
        var b7: Double = 0.19

        func asArray() -> [Double] {
            [b0, b1, b2, b3, b4, b5, b6, b7]
        }
    }

    private var lock = os_unfair_lock_s()
    private var bars = Bars8()

    func update(rmsLeft: Float, rmsRight: Float, lfo: Float, highFreqEnergy: Float) {
        let baseL = min(Double(rmsLeft) * 14.0, 0.85)
        let baseR = min(Double(rmsRight) * 14.0, 0.85)
        let hi = min(Double(highFreqEnergy) * 18.0, 0.90)
        let mod = Double(lfo)

        let next = Bars8(
            b0: min(max(0.16 + baseL * 0.95, 0.16), 0.96),
            b1: min(max(0.18 + baseL * 0.80 + mod * 0.24, 0.16), 0.96),
            b2: min(max(0.16 + (baseL + baseR) * 0.52 + hi * 0.22, 0.16), 0.96),
            b3: min(max(0.20 + hi * 0.78 + mod * 0.18, 0.16), 0.96),
            b4: min(max(0.18 + baseR * 0.85 + hi * 0.20, 0.16), 0.96),
            b5: min(max(0.16 + baseL * 0.65 + (1.0 - mod) * 0.26, 0.16), 0.96),
            b6: min(max(0.16 + hi * 0.68 + baseR * 0.25, 0.16), 0.96),
            b7: min(max(0.16 + baseR * 0.92, 0.16), 0.96)
        )

        // Never block the CoreAudio real-time thread; skip sample if contended
        if os_unfair_lock_trylock(&lock) {
            bars = next
            os_unfair_lock_unlock(&lock)
        }
    }

    func snapshot() -> [Double] {
        os_unfair_lock_lock(&lock)
        let copy = bars
        os_unfair_lock_unlock(&lock)
        return copy.asArray()
    }

    func reset() {
        os_unfair_lock_lock(&lock)
        bars = Bars8()
        os_unfair_lock_unlock(&lock)
    }
}

@MainActor
public final class AmbientAudioSynthesizer {
    nonisolated(unsafe) private var engine: AVAudioEngine?
    nonisolated(unsafe) private var sourceNode: AVAudioSourceNode?
    private let meter = AudioSpectrumMeter()
    public private(set) var isRunning: Bool = false
    public var volume: Float = 0.25 {
        didSet {
            engine?.mainMixerNode.outputVolume = isRunning ? volume : 0.0
        }
    }

    private var currentPreset: AmbientSoundscapePreset = .midnightRain

    public init() {}

    deinit {
        engine?.stop()
        if let node = sourceNode {
            engine?.detach(node)
        }
    }

    /// Returns the latest 8-band real-time audio energy bars measured from synthesized PCM frames.
    public func sampleSpectrumBars() -> [Double]? {
        guard isRunning else { return nil }
        return meter.snapshot()
    }

    public func start(preset: AmbientSoundscapePreset) {
        stop()
        currentPreset = preset

        let audioEngine = AVAudioEngine()
        let mainMixer = audioEngine.mainMixerNode
        let outputFormat = mainMixer.outputFormat(forBus: 0)
        let sampleRate = Float(outputFormat.sampleRate > 0 ? outputFormat.sampleRate : 44100)

        guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(sampleRate), channels: 2) else {
            return
        }

        var phase1: Float = 0
        var phase2: Float = 0
        var lfoPhase: Float = 0
        var pinkB0: Float = 0
        var pinkB1: Float = 0
        var pinkB2: Float = 0
        var prevSample: Float = 0
        // Lock-free xorshift32 PRNG for real-time audio safety (avoids locking SystemRandomNumberGenerator 48k+/sec)
        var rngState: UInt32 = 0xA341_316C
        let selectedPreset = preset
        let meterRef = meter

        let node = AVAudioSourceNode { _, _, frameCount, audioBufferList -> OSStatus in
            let ablPointer = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let twoPi: Float = 2.0 * .pi
            var sumSqL: Float = 0
            var sumSqR: Float = 0
            var highDiffSum: Float = 0
            var lastLfo: Float = 0

            @inline(__always)
            func nextUnitRandom() -> Float {
                rngState ^= rngState << 13
                rngState ^= rngState >> 17
                rngState ^= rngState << 5
                return Float(rngState & 0x00FF_FFFF) / Float(0x0100_0000)
            }

            for frame in 0..<Int(frameCount) {
                let white = nextUnitRandom() * 2.0 - 1.0
                pinkB0 = 0.99765 * pinkB0 + white * 0.0990460
                pinkB1 = 0.96300 * pinkB1 + white * 0.2965164
                pinkB2 = 0.57000 * pinkB2 + white * 0.5526913
                let pink = (pinkB0 + pinkB1 + pinkB2 + white * 0.1848) * 0.04

                lfoPhase += twoPi * 0.18 / sampleRate
                if lfoPhase > twoPi { lfoPhase -= twoPi }
                let lfo = (sin(lfoPhase) + 1.0) * 0.5
                lastLfo = lfo

                var sampleL: Float = 0
                var sampleR: Float = 0

                switch selectedPreset {
                case .midnightRain:
                    let rain = pink * (0.65 + 0.35 * lfo)
                    phase1 += twoPi * 220.0 / sampleRate
                    if phase1 > twoPi { phase1 -= twoPi }
                    let pad = sin(phase1) * 0.015 * lfo
                    sampleL = rain + pad
                    sampleR = rain * 0.95 + pad
                case .cyberLoFi:
                    phase1 += twoPi * 216.0 / sampleRate
                    phase2 += twoPi * 220.0 / sampleRate
                    if phase1 > twoPi { phase1 -= twoPi }
                    if phase2 > twoPi { phase2 -= twoPi }
                    let droneL = sin(phase1) * 0.06 * (0.7 + 0.3 * lfo)
                    let droneR = sin(phase2) * 0.06 * (0.7 + 0.3 * lfo)
                    sampleL = droneL + pink * 0.18
                    sampleR = droneR + pink * 0.18
                case .deepOcean:
                    let waveEnvelope = pow(lfo, 1.8)
                    let surf = pink * (0.15 + 1.15 * waveEnvelope)
                    sampleL = surf
                    sampleR = surf * (0.8 + 0.2 * lfo)
                case .libraryCafe:
                    phase1 += twoPi * 174.61 / sampleRate
                    if phase1 > twoPi { phase1 -= twoPi }
                    let crackle: Float = nextUnitRandom() > 0.9985 ? (nextUnitRandom() * 0.16 - 0.08) : 0
                    let warmHum = sin(phase1) * 0.03
                    sampleL = pink * 0.35 + warmHum + crackle
                    sampleR = pink * 0.33 + warmHum - crackle
                }

                sumSqL += sampleL * sampleL
                sumSqR += sampleR * sampleR
                highDiffSum += abs(sampleL - prevSample)
                prevSample = sampleL

                for (channelIndex, buffer) in ablPointer.enumerated() {
                    let buf: UnsafeMutableBufferPointer<Float> = UnsafeMutableBufferPointer(buffer)
                    if frame < buf.count {
                        buf[frame] = (channelIndex == 1) ? sampleR : sampleL
                    }
                }
            }

            let n = max(Float(frameCount), 1)
            meterRef.update(
                rmsLeft: sqrt(sumSqL / n),
                rmsRight: sqrt(sumSqR / n),
                lfo: lastLfo,
                highFreqEnergy: highDiffSum / n
            )
            return noErr
        }

        audioEngine.attach(node)
        audioEngine.connect(node, to: mainMixer, format: format)
        mainMixer.outputVolume = volume

        do {
            try audioEngine.start()
            self.engine = audioEngine
            self.sourceNode = node
            self.isRunning = true
        } catch {
            audioEngine.detach(node)
            self.isRunning = false
        }
    }

    public func stop() {
        engine?.stop()
        if let node = sourceNode {
            engine?.detach(node)
        }
        sourceNode = nil
        engine = nil
        isRunning = false
        meter.reset()
    }
}
