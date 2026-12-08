import AVFoundation
import Foundation
import os

/// Real-time chip synthesiser: square and LFSR-noise voices in the style of an 8-bit
/// home micro's sound chip, cleaned up with band-limited edges, filtering and reverb.
final class AudioEngine {
    enum Wave: UInt8 { case square, triangle, sine, warmSaw, noise, periodic }

    struct Voice {
        var active = false
        var wave: Wave = .square
        var delay: Double = 0
        var t: Double = 0
        var dur: Double = 0.1
        var f0: Double = 440
        var f1: Double = 440
        var vol: Double = 0.2
        var attack: Double = 0.002
        var curve: Double = 1
        var duty: Double = 0.5
        var phase: Double = 0
        var lfsr: UInt16 = 0x4000
        var noiseOut: Double = 1
        var pan: Double = 0
        var vib: Double = 0
        var vibRate: Double = 0
        var lp: Double = 0
        var lpCoef: Double = 0.6
    }

    struct Note {
        var midi: Int     // 0 = rest, -1 = hold
    }

    // Continuous controls written by the game thread (benign races on doubles).
    var thrustLevel: Double = 0
    var shieldOn = false
    var tractorOn = false
    var alarmOn = false
    var fuelFlowOn = false
    var masterMuted = false
    var musicVolume: Double = 0.55

    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode!
    private let reverb = AVAudioUnitReverb()
    private let lock = OSAllocatedUnfairLock()
    private var pending: [Voice] = []
    private var voices = [Voice](repeating: Voice(), count: 32)
    private let sampleRate: Double = 48_000

    // Continuous oscillator state (audio thread only)
    private var thrustSmooth = 0.0
    private var thrustLfsr: UInt16 = 0x2B1
    private var thrustAcc = 0.0
    private var thrustBit = 1.0
    private var thrustLp = 0.0
    private var thrustLp2 = 0.0
    private var humPhase = 0.0
    private var humLevel = 0.0
    private var beamPhase = 0.0
    private var beamLevel = 0.0
    private var alarmPhase = 0.0
    private var alarmT = 0.0
    private var alarmLevel = 0.0
    private var flowPhase = 0.0
    private var flowLevel = 0.0

    // Music sequencer (audio thread only)
    private var song: Song?
    private var songStep = 0
    private var stepClock = 0.0
    private var songLoop = true
    private var pendingSong: (Song?, Bool)?
    private var musicVoices = [MusicVoice](repeating: MusicVoice(), count: 4)

    private(set) var running = false

    init() {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        source = AVAudioSourceNode(format: fmt) { [unowned self] _, _, frameCount, abl -> OSStatus in
            self.render(frames: Int(frameCount), abl: abl)
            return noErr
        }
        engine.attach(source)
        engine.attach(reverb)
        reverb.loadFactoryPreset(.mediumHall)
        reverb.wetDryMix = 16
        engine.connect(source, to: reverb, format: fmt)
        engine.connect(reverb, to: engine.mainMixerNode, format: fmt)
        engine.mainMixerNode.outputVolume = 0.9
    }

    func start() {
        guard !running else { return }
        do {
            try engine.start()
            running = true
        } catch {
            NSLog("Thrust: audio unavailable: \(error)")
        }
    }

    // MARK: Triggering

    func play(_ v: Voice) {
        guard !masterMuted else { return }
        lock.withLock {
            if pending.count < 64 { pending.append(v) }
        }
    }

    func playSong(_ s: Song?, loop: Bool) {
        lock.withLock { pendingSong = (s, loop) }
    }

    // Sound designs ------------------------------------------------------------

    func shipFire() {
        play(Voice(active: true, wave: .triangle, dur: 0.11, f0: 1200, f1: 380, vol: 0.15, curve: 1.2, pan: 0, lpCoef: 0.42))
    }

    func turretFire(pan: Double) {
        play(Voice(active: true, wave: .triangle, dur: 0.16, f0: 520, f1: 150, vol: 0.13, curve: 1.4, pan: pan, lpCoef: 0.35))
    }

    func hitRock(pan: Double) {
        play(Voice(active: true, wave: .noise, dur: 0.07, f0: 7000, f1: 2400, vol: 0.08, curve: 2, pan: pan, lpCoef: 0.4))
    }

    func shieldBlock() {
        play(Voice(active: true, wave: .triangle, dur: 0.12, f0: 1300, f1: 1800, vol: 0.09, curve: 1, lpCoef: 0.4))
        play(Voice(active: true, wave: .noise, dur: 0.09, f0: 9000, f1: 4500, vol: 0.05, curve: 2, lpCoef: 0.45))
    }

    func explosion(big: Bool, pan: Double = 0) {
        let d = big ? 2.2 : 0.9
        play(Voice(active: true, wave: .noise, dur: d, f0: big ? 2600 : 4200, f1: 180, vol: big ? 0.5 : 0.34, curve: 1.6, pan: pan, lpCoef: 0.35))
        play(Voice(active: true, wave: .periodic, dur: d * 0.8, f0: big ? 90 : 140, f1: 30, vol: big ? 0.3 : 0.18, curve: 1.3, pan: pan,
                   lpCoef: 0.2))
        if big {
            play(Voice(active: true, wave: .noise, delay: 0.25, dur: 1.4, f0: 1200, f1: 120, vol: 0.3, curve: 1.8, lpCoef: 0.25))
        }
    }

    func podAttached() {
        for (i, f) in [261.63, 329.63, 392.00, 523.25].enumerated() {
            play(Voice(active: true, wave: .triangle, delay: Double(i) * 0.055, dur: 0.12, f0: f, f1: f, vol: 0.12, curve: 1, lpCoef: 0.45))
        }
    }

    func fuelDone() {
        for (i, f) in [440.0, 587.33, 880.0].enumerated() {
            play(Voice(active: true, wave: .triangle, delay: Double(i) * 0.06, dur: 0.11, f0: f, f1: f, vol: 0.11, lpCoef: 0.45))
        }
    }

    func reactorHit() {
        play(Voice(active: true, wave: .triangle, dur: 0.18, f0: 260, f1: 110, vol: 0.16, curve: 1, lpCoef: 0.3))
        play(Voice(active: true, wave: .noise, dur: 0.15, f0: 5000, f1: 1200, vol: 0.09, curve: 2, lpCoef: 0.35))
    }

    func switchHit() {
        play(Voice(active: true, wave: .triangle, dur: 0.06, f0: 750, f1: 750, vol: 0.11, lpCoef: 0.45))
        play(Voice(active: true, wave: .triangle, delay: 0.07, dur: 0.12, f0: 1000, f1: 1000, vol: 0.11, lpCoef: 0.45))
    }

    func gateHum(closing: Bool) {
        play(Voice(active: true, wave: .triangle, dur: 0.5, f0: closing ? 420 : 160, f1: closing ? 120 : 480, vol: 0.12, curve: 0.8,
                   vib: 0.03, vibRate: 22, lpCoef: 0.25))
    }

    func tick(high: Bool) {
        play(Voice(active: true, wave: .sine, dur: 0.07, f0: high ? 880 : 660, f1: high ? 880 : 660, vol: 0.11, lpCoef: 0.5))
    }

    func escapeBlocked() {
        play(Voice(active: true, wave: .triangle, dur: 0.14, f0: 196, f1: 196, vol: 0.13, lpCoef: 0.35))
        play(Voice(active: true, wave: .triangle, delay: 0.16, dur: 0.2, f0: 147, f1: 147, vol: 0.13, lpCoef: 0.35))
    }

    func extraLife() {
        for (i, f) in [329.63, 392.00, 493.88, 659.25, 493.88, 659.25].enumerated() {
            play(Voice(active: true, wave: .triangle, delay: Double(i) * 0.07, dur: 0.11, f0: f, f1: f, vol: 0.12, lpCoef: 0.45))
        }
    }

    func menuMove() {
        play(Voice(active: true, wave: .square, dur: 0.04, f0: 1100, f1: 1100, vol: 0.08, duty: 0.25, lpCoef: 0.5))
    }

    func menuSelect() {
        play(Voice(active: true, wave: .square, dur: 0.05, f0: 880, f1: 880, vol: 0.1, duty: 0.25, lpCoef: 0.5))
        play(Voice(active: true, wave: .square, delay: 0.05, dur: 0.09, f0: 1320, f1: 1320, vol: 0.1, duty: 0.25, lpCoef: 0.5))
    }

    // MARK: Render (audio thread)

    private func render(frames: Int, abl: UnsafeMutablePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(abl)
        guard buffers.count >= 2,
              let l = buffers[0].mData?.assumingMemoryBound(to: Float.self),
              let r = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return }

        lock.withLock {
            for v in pending {
                if let i = voices.firstIndex(where: { !$0.active }) { voices[i] = v }
            }
            pending.removeAll(keepingCapacity: true)
            if let ps = pendingSong {
                song = ps.0
                songLoop = ps.1
                songStep = 0
                stepClock = 0
                for i in musicVoices.indices { musicVoices[i].gate = false }
                pendingSong = nil
            }
        }

        let dt = 1.0 / sampleRate
        let muted = masterMuted
        let thrustTarget = muted ? 0 : thrustLevel
        let humTarget = (!muted && shieldOn) ? 1.0 : 0.0
        let beamTarget = (!muted && tractorOn) ? 1.0 : 0.0
        let alarmTarget = (!muted && alarmOn) ? 1.0 : 0.0
        let flowTarget = (!muted && fuelFlowOn) ? 1.0 : 0.0
        let musicVol = muted ? 0 : musicVolume

        for n in 0..<frames {
            var outL = 0.0, outR = 0.0

            // One-shot voices
            for i in voices.indices where voices[i].active {
                var v = voices[i]
                if v.delay > 0 {
                    v.delay -= dt
                    voices[i] = v
                    continue
                }
                let x = v.t / v.dur
                if x >= 1 {
                    v.active = false
                    voices[i] = v
                    continue
                }
                var f = v.f0 * pow(v.f1 / v.f0, x)
                if v.vib > 0 { f *= 1 + v.vib * sin(v.t * v.vibRate * 2 * .pi) }
                var s: Double
                switch v.wave {
                case .square:
                    v.phase += f * dt
                    if v.phase >= 1 { v.phase -= 1 }
                    s = polyBlepSquare(phase: v.phase, inc: f * dt, duty: v.duty)
                case .triangle:
                    v.phase += f * dt
                    if v.phase >= 1 { v.phase -= 1 }
                    s = 1.0 - 4.0 * abs(v.phase - 0.5)
                case .sine:
                    v.phase += f * dt
                    if v.phase >= 1 { v.phase -= 1 }
                    s = sin(v.phase * 2.0 * .pi)
                case .warmSaw:
                    v.phase += f * dt
                    if v.phase >= 1 { v.phase -= 1 }
                    s = 2.0 * v.phase - 1.0
                case .noise, .periodic:
                    v.phase += f * dt
                    while v.phase >= 1 {
                        v.phase -= 1
                        let fb: UInt16
                        if v.wave == .noise {
                            fb = (v.lfsr ^ (v.lfsr >> 1)) & 1
                        } else {
                            fb = v.lfsr & 1
                        }
                        v.lfsr = (v.lfsr >> 1) | (fb << 14)
                        if v.wave == .periodic && v.lfsr == 0 { v.lfsr = 0x4000 }
                        v.noiseOut = (v.lfsr & 1) == 1 ? 1 : -1
                    }
                    s = v.noiseOut
                }
                v.lp += (s - v.lp) * v.lpCoef
                let env = min(1, v.t / v.attack) * pow(1 - x, v.curve)
                let amp = v.lp * env * v.vol
                outL += amp * (1 - max(0, v.pan))
                outR += amp * (1 + min(0, v.pan))
                v.t += dt
                voices[i] = v
            }

            // Engine roar: filtered LFSR noise whose clock follows the throttle
            thrustSmooth += (thrustTarget - thrustSmooth) * 0.0008
            if thrustSmooth > 0.002 {
                thrustAcc += (1800 + 5200 * thrustSmooth) * dt
                while thrustAcc >= 1 {
                    thrustAcc -= 1
                    let fb = (thrustLfsr ^ (thrustLfsr >> 1)) & 1
                    thrustLfsr = (thrustLfsr >> 1) | (fb << 14)
                    thrustBit = (thrustLfsr & 1) == 1 ? 1 : -1
                }
                thrustLp += (thrustBit - thrustLp) * 0.12
                thrustLp2 += (thrustLp - thrustLp2) * 0.2
                let s = thrustLp2 * 0.38 * thrustSmooth
                outL += s
                outR += s
            }

            // Shield hum: warm low triangle with gentle vibrato
            humLevel += (humTarget - humLevel) * 0.002
            if humLevel > 0.001 {
                let f = 98 * (1 + 0.04 * sin(humPhase * 0.09))
                humPhase += f * dt
                let ph = humPhase - floor(humPhase)
                let s = (1.0 - 4.0 * abs(ph - 0.5)) * 0.065 * humLevel
                outL += s
                outR += s
            }

            // Tractor beam: warm warbling tone
            beamLevel += (beamTarget - beamLevel) * 0.003
            if beamLevel > 0.001 {
                let f = 290 + 110 * sin(beamPhase * 0.004)
                beamPhase += f * dt
                let ph = beamPhase - floor(beamPhase)
                let s = (1.0 - 4.0 * abs(ph - 0.5)) * 0.055 * beamLevel
                outL += s
                outR += s
            }

            // Fuel flow: warm bubbling arpeggio (octave lower)
            flowLevel += (flowTarget - flowLevel) * 0.003
            if flowLevel > 0.001 {
                let step = Int(alarmT * 24) % 4
                let f = [330.0, 440.0, 495.0, 660.0][step]
                flowPhase += f * dt
                let ph = flowPhase - floor(flowPhase)
                let s = (1.0 - 4.0 * abs(ph - 0.5)) * 0.045 * flowLevel
                outL += s
                outR += s
            }

            // Meltdown siren: warm lower two-tone
            alarmT += dt
            alarmLevel += (alarmTarget - alarmLevel) * 0.002
            if alarmLevel > 0.001 {
                let f = Int(alarmT * 3.2) % 2 == 0 ? 370.0 : 277.0
                alarmPhase += f * dt
                let ph = alarmPhase - floor(alarmPhase)
                let s = (1.0 - 4.0 * abs(ph - 0.5)) * 0.06 * alarmLevel
                outL += s
                outR += s
            }

            // Music
            if let song {
                stepClock += dt
                if stepClock >= song.stepDuration {
                    stepClock -= song.stepDuration
                    advanceSong(song)
                }
                for i in musicVoices.indices {
                    let s = musicVoices[i].sample(dt: dt) * musicVol
                    outL += s * (1 - max(0, musicVoices[i].pan))
                    outR += s * (1 + min(0, musicVoices[i].pan))
                }
            }

            l[n] = Float(tanh(outL * 1.1))
            r[n] = Float(tanh(outR * 1.1))
        }
    }

    private func advanceSong(_ s: Song) {
        songStep += 1
        if songStep >= s.length {
            if songLoop {
                songStep = 0
            } else {
                song = nil
                for i in musicVoices.indices { musicVoices[i].gate = false }
                return
            }
        }
        for (ch, track) in s.tracks.enumerated() where ch < musicVoices.count {
            let note = track[songStep % track.count]
            if note > 0 {
                musicVoices[ch].trigger(midi: note, config: s.voices[ch])
            } else if note == 0 {
                musicVoices[ch].gate = false
            }
        }
    }

    func startSong(_ s: Song?, loop: Bool) { playSong(s, loop: loop) }

    @inline(__always)
    private func polyBlepSquare(phase: Double, inc: Double, duty: Double) -> Double {
        var v = phase < duty ? 1.0 : -1.0
        v += polyBlep(phase, inc)
        var p2 = phase - duty
        if p2 < 0 { p2 += 1 }
        v -= polyBlep(p2, inc)
        return v
    }

    @inline(__always)
    private func polyBlep(_ t: Double, _ dt: Double) -> Double {
        if t < dt {
            let x = t / dt
            return x + x - x * x - 1
        } else if t > 1 - dt {
            let x = (t - 1) / dt
            return x * x + x + x + 1
        }
        return 0
    }
}

// MARK: - Music

struct VoiceConfig {
    var wave: AudioEngine.Wave
    var duty: Double
    var volume: Double
    var decay: Double     // seconds to fall to the sustain level
    var sustain: Double
    var release: Double
    var pan: Double
    var vibrato: Double = 0
    var lpCoef: Double = 0.28
}

struct MusicVoice {
    var gate = false
    var freq = 440.0
    var phase = 0.0
    var level = 0.0
    var t = 0.0
    var cfg = VoiceConfig(wave: .triangle, duty: 0.5, volume: 0, decay: 0.1, sustain: 0.5, release: 0.1, pan: 0)
    var lfsr: UInt16 = 0x4000
    var out = 1.0
    var lp = 0.0
    var pan: Double { cfg.pan }

    mutating func trigger(midi: Int, config: VoiceConfig) {
        cfg = config
        freq = 440 * pow(2, Double(midi - 69) / 12)
        gate = true
        t = 0
    }

    mutating func sample(dt: Double) -> Double {
        if gate {
            let target = t < cfg.decay ? 1 - (1 - cfg.sustain) * (t / cfg.decay) : cfg.sustain
            level += (target - level) * 0.02
        } else {
            level -= level * min(1, dt / max(0.005, cfg.release) * 4)
        }
        t += dt
        if level < 0.0005 { return 0 }
        var f = freq
        if cfg.vibrato > 0 && t > 0.15 { f *= 1 + cfg.vibrato * sin(t * 2 * .pi * 5.5) }
        phase += f * dt
        var s: Double
        switch cfg.wave {
        case .square:
            if phase >= 1 { phase -= floor(phase) }
            var v = phase < cfg.duty ? 1.0 : -1.0
            let inc = f * dt
            func blep(_ t: Double) -> Double {
                if t < inc { let x = t / inc; return x + x - x * x - 1 }
                if t > 1 - inc { let x = (t - 1) / inc; return x * x + x + x + 1 }
                return 0
            }
            v += blep(phase)
            var p2 = phase - cfg.duty
            if p2 < 0 { p2 += 1 }
            v -= blep(p2)
            s = v
        case .triangle:
            if phase >= 1 { phase -= floor(phase) }
            s = 1.0 - 4.0 * abs(phase - 0.5)
        case .sine:
            if phase >= 1 { phase -= floor(phase) }
            s = sin(phase * 2.0 * .pi)
        case .warmSaw:
            if phase >= 1 { phase -= floor(phase) }
            s = 2.0 * phase - 1.0
        case .noise, .periodic:
            while phase >= 1 {
                phase -= 1
                let fb = (lfsr ^ (lfsr >> 1)) & 1
                lfsr = (lfsr >> 1) | (fb << 14)
                out = (lfsr & 1) == 1 ? 1 : -1
            }
            s = out
        }
        lp += (s - lp) * cfg.lpCoef
        return lp * level * cfg.volume
    }
}

struct Song {
    var stepDuration: Double
    var tracks: [[Int]]
    var voices: [VoiceConfig]
    var length: Int { tracks.map(\.count).max() ?? 0 }

    static func transpose(_ notes: [Int], by semitones: Int) -> [Int] {
        notes.map { $0 > 0 ? max(12, $0 + semitones) : $0 }
    }

    /// Parses a space-separated note list: "D5", "F#4", "Bb3", "-" holds, "." rests.
    static func parse(_ text: String) -> [Int] {
        text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "|" }).map { tok -> Int in
            if tok == "-" { return -1 }
            if tok == "." { return 0 }
            if tok == "x" { return 100 }   // percussion hit
            return midi(String(tok))
        }
    }

    static func midi(_ s: String) -> Int {
        let names: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        var chars = Array(s)
        guard let base = names[chars.removeFirst()] else { return 0 }
        var semis = base
        if let c = chars.first, c == "#" { semis += 1; chars.removeFirst() } else if let c = chars.first, c == "b" { semis -= 1; chars.removeFirst() }
        let octave = Int(String(chars)) ?? 4
        return (octave + 1) * 12 + semis
    }

    // Baroque C-Harmonic-Minor two-part cavern counterpoint invention at 108 BPM (plucked lute + counter voice + walking cello bass, no drums).
    static let title: Song = {
        let lute = """
        C4 - G3 - Ab3 - G3 - F3 - Eb3 D3 C3 - . . | G3 - B3 - D4 - G4 - F4 - Eb4 D4 C4 - . . |
        Eb4 - D4 C4 Bb3 - Ab3 G3 F3 - G3 Ab3 G3 - . . | Ab3 - G3 F3 G3 - D3 - B2 - D3 G3 - - . . |
        G3 - C4 D4 Eb4 - C4 - F4 - Eb4 D4 C4 - Bb3 - | Ab3 - C4 Eb4 Ab4 - G4 - F4 - Eb4 D4 C4 - B3 - |
        C4 - D4 Eb4 F4 - D4 - G4 - F4 Eb4 D4 - B3 - | C4 - G3 - Eb3 - D3 - C3 - - - . . . .
        """
        let counter = """
        . . . . . . . . C4 - G3 - Ab3 - G3 - | F3 - Eb3 D3 B2 - G2 - B2 - C3 D3 Eb3 - . . |
        G3 - F3 Eb3 D3 - C3 Bb2 Ab2 - Bb2 C3 B2 - . . | F3 - Eb3 D3 G3 - B2 - G2 - B2 D3 G3 - . . |
        Eb3 - G3 - C4 - Bb3 - Ab3 - G3 F3 Eb3 - G3 - | F3 - Ab3 - F3 - Eb3 - D3 - G3 F3 Eb3 - D3 - |
        Eb3 - Bb2 - Ab2 - F3 - B2 - G2 - G3 - F3 - | Eb3 - C3 - G2 - B2 - C3 - - - . . . .
        """
        let cello = """
        C2 - - - Bb1 - - - Ab1 - - - G1 - - - | F1 - - - G1 - - - Ab1 - - - G1 - - - |
        C2 - - - Eb2 - - - F2 - - - G2 - - - | F2 - - - G2 - - - G1 - - - D2 - G1 - |
        C2 - - - G1 - - - F1 - - - C2 - - - | Ab1 - - - Eb2 - - - F2 - - - G2 - - - |
        C2 - - - Ab1 - - - G1 - - - G2 - G1 - | C2 - - - G1 - - - C2 - - - . . . .
        """
        return Song(
            stepDuration: 60.0 / 108.0 / 4.0,
            tracks: [parse(lute), parse(counter), parse(cello)],
            voices: [
                VoiceConfig(wave: .triangle, duty: 0.5, volume: 0.20, decay: 0.18, sustain: 0.14, release: 0.08, pan: -0.25, lpCoef: 0.24),
                VoiceConfig(wave: .sine, duty: 0.5, volume: 0.17, decay: 0.24, sustain: 0.42, release: 0.10, pan: 0.25, lpCoef: 0.22),
                VoiceConfig(wave: .warmSaw, duty: 0.5, volume: 0.18, decay: 0.35, sustain: 0.55, release: 0.12, pan: 0.0, lpCoef: 0.12)
            ])
    }()

    static let planetClear: Song = {
        let lead = "G3 - C4 - D4 - E4 - C4 - G4 - E4 - - - . . . ."
        let bass = "C2 - - - F2 - - - G2 - - - C2 - - - . . . ."
        return Song(stepDuration: 60.0 / 116.0 / 4.0, tracks: [parse(lead), parse(bass)],
                    voices: [VoiceConfig(wave: .triangle, duty: 0.5, volume: 0.21, decay: 0.24, sustain: 0.45, release: 0.14, pan: -0.1, lpCoef: 0.22),
                             VoiceConfig(wave: .warmSaw, duty: 0.5, volume: 0.17, decay: 0.28, sustain: 0.55, release: 0.14, pan: 0.1, lpCoef: 0.12)])
    }()

    static let gameOver: Song = {
        let lead = "G3 - - F3 - - Eb3 - - D3 - - C3 - - - . . . ."
        let bass = "C2 - - - - - Ab1 - - - - - G1 - - - C2 - - - . . . ."
        return Song(stepDuration: 60.0 / 96.0 / 4.0, tracks: [parse(lead), parse(bass)],
                    voices: [VoiceConfig(wave: .triangle, duty: 0.5, volume: 0.20, decay: 0.32, sustain: 0.50, release: 0.22, pan: 0, lpCoef: 0.20),
                             VoiceConfig(wave: .warmSaw, duty: 0.5, volume: 0.17, decay: 0.32, sustain: 0.55, release: 0.22, pan: 0, lpCoef: 0.11)])
    }()
}
