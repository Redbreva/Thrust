import AVFoundation
import Foundation
import os

/// Real-time chip synthesiser: square and LFSR-noise voices in the style of an 8-bit
/// home micro's sound chip, cleaned up with band-limited edges, filtering and reverb.
final class AudioEngine {
    enum Wave: UInt8 { case square, noise, periodic }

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
            NSLog("Tether: audio unavailable: \(error)")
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
        play(Voice(active: true, wave: .square, dur: 0.11, f0: 1900, f1: 520, vol: 0.16, curve: 1.2, duty: 0.25, pan: 0, lpCoef: 0.5))
    }

    func turretFire(pan: Double) {
        play(Voice(active: true, wave: .square, dur: 0.16, f0: 700, f1: 180, vol: 0.13, curve: 1.4, duty: 0.5, pan: pan, lpCoef: 0.35))
    }

    func hitRock(pan: Double) {
        play(Voice(active: true, wave: .noise, dur: 0.07, f0: 9000, f1: 3000, vol: 0.09, curve: 2, pan: pan, lpCoef: 0.5))
    }

    func shieldBlock() {
        play(Voice(active: true, wave: .square, dur: 0.12, f0: 2400, f1: 3200, vol: 0.1, curve: 1, duty: 0.125, lpCoef: 0.5))
        play(Voice(active: true, wave: .noise, dur: 0.1, f0: 14000, f1: 8000, vol: 0.07, curve: 2, lpCoef: 0.6))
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
        for (i, f) in [523.25, 659.25, 783.99, 1046.5].enumerated() {
            play(Voice(active: true, wave: .square, delay: Double(i) * 0.055, dur: 0.12, f0: f, f1: f, vol: 0.11, curve: 1, duty: 0.25,
                       lpCoef: 0.45))
        }
    }

    func fuelDone() {
        for (i, f) in [880.0, 1174.66, 1760.0].enumerated() {
            play(Voice(active: true, wave: .square, delay: Double(i) * 0.06, dur: 0.1, f0: f, f1: f, vol: 0.1, duty: 0.125, lpCoef: 0.5))
        }
    }

    func reactorHit() {
        play(Voice(active: true, wave: .square, dur: 0.18, f0: 320, f1: 120, vol: 0.16, curve: 1, duty: 0.5, lpCoef: 0.3))
        play(Voice(active: true, wave: .noise, dur: 0.15, f0: 6000, f1: 1500, vol: 0.1, curve: 2, lpCoef: 0.4))
    }

    func switchHit() {
        play(Voice(active: true, wave: .square, dur: 0.06, f0: 1500, f1: 1500, vol: 0.12, duty: 0.25, lpCoef: 0.5))
        play(Voice(active: true, wave: .square, delay: 0.07, dur: 0.12, f0: 2000, f1: 2000, vol: 0.12, duty: 0.25, lpCoef: 0.5))
    }

    func gateHum(closing: Bool) {
        play(Voice(active: true, wave: .square, dur: 0.5, f0: closing ? 600 : 200, f1: closing ? 150 : 700, vol: 0.12, curve: 0.8, duty: 0.5,
                   vib: 0.03, vibRate: 22, lpCoef: 0.25))
    }

    func tick(high: Bool) {
        play(Voice(active: true, wave: .square, dur: 0.07, f0: high ? 1760 : 1320, f1: high ? 1760 : 1320, vol: 0.12, duty: 0.5, lpCoef: 0.5))
    }

    func escapeBlocked() {
        play(Voice(active: true, wave: .square, dur: 0.14, f0: 220, f1: 220, vol: 0.13, duty: 0.5, lpCoef: 0.35))
        play(Voice(active: true, wave: .square, delay: 0.16, dur: 0.2, f0: 165, f1: 165, vol: 0.13, duty: 0.5, lpCoef: 0.35))
    }

    func extraLife() {
        for (i, f) in [659.25, 783.99, 987.77, 1318.5, 987.77, 1318.5].enumerated() {
            play(Voice(active: true, wave: .square, delay: Double(i) * 0.07, dur: 0.1, f0: f, f1: f, vol: 0.12, duty: 0.25, lpCoef: 0.5))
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

            // Shield hum: low square with fast vibrato
            humLevel += (humTarget - humLevel) * 0.002
            if humLevel > 0.001 {
                let f = 98 * (1 + 0.04 * sin(humPhase * 0.09))
                humPhase += f * dt
                let ph = humPhase - floor(humPhase)
                let s = polyBlepSquare(phase: ph, inc: f * dt, duty: 0.5) * 0.07 * humLevel
                outL += s
                outR += s
            }

            // Tractor beam: warbling rising tone
            beamLevel += (beamTarget - beamLevel) * 0.003
            if beamLevel > 0.001 {
                let f = 440 + 160 * sin(beamPhase * 0.004)
                beamPhase += f * dt
                let ph = beamPhase - floor(beamPhase)
                let s = polyBlepSquare(phase: ph, inc: f * dt, duty: 0.25) * 0.05 * beamLevel
                outL += s
                outR += s
            }

            // Fuel flow: bubbling arpeggio
            flowLevel += (flowTarget - flowLevel) * 0.003
            if flowLevel > 0.001 {
                let step = Int(alarmT * 24) % 4
                let f = [660.0, 880.0, 990.0, 1320.0][step]
                flowPhase += f * dt
                let ph = flowPhase - floor(flowPhase)
                let s = polyBlepSquare(phase: ph, inc: f * dt, duty: 0.125) * 0.035 * flowLevel
                outL += s
                outR += s
            }

            // Meltdown siren: two-tone
            alarmT += dt
            alarmLevel += (alarmTarget - alarmLevel) * 0.002
            if alarmLevel > 0.001 {
                let f = Int(alarmT * 3.2) % 2 == 0 ? 740.0 : 554.0
                alarmPhase += f * dt
                let ph = alarmPhase - floor(alarmPhase)
                let s = polyBlepSquare(phase: ph, inc: f * dt, duty: 0.5) * 0.06 * alarmLevel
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
}

struct MusicVoice {
    var gate = false
    var freq = 440.0
    var phase = 0.0
    var level = 0.0
    var t = 0.0
    var cfg = VoiceConfig(wave: .square, duty: 0.5, volume: 0, decay: 0.1, sustain: 0.5, release: 0.1, pan: 0)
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
        if cfg.wave == .square {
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
        } else {
            while phase >= 1 {
                phase -= 1
                let fb = (lfsr ^ (lfsr >> 1)) & 1
                lfsr = (lfsr >> 1) | (fb << 14)
                out = (lfsr & 1) == 1 ? 1 : -1
            }
            s = out
        }
        lp += (s - lp) * 0.55
        return lp * level * cfg.volume
    }
}

struct Song {
    var stepDuration: Double
    var tracks: [[Int]]
    var voices: [VoiceConfig]
    var length: Int { tracks.map(\.count).max() ?? 0 }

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

    // An original theme for TETHER: driving minor-key march, three square channels and noise drums.
    static let title: Song = {
        let lead = """
        D5 - F5 - A5 - - G5 F5 - E5 - D5 - - - | D5 - F5 - Bb5 - - A5 G5 - F5 - D5 - - - |
        E5 - G5 - C6 - - Bb5 A5 - G5 - E5 - C5 - | A4 - C5 - E5 - A5 - G#5 - - - E5 - - - |
        D6 - - C6 A5 - - F5 D5 - F5 - A5 - - - | C6 - - A5 F5 - - C5 A4 - C5 - F5 - - - |
        Bb5 - A5 - G5 - F5 - E5 - F5 - G5 - A5 - | A5 - - - C#6 - - - E6 - - - A5 - . .
        """
        let bass = """
        D3 . D4 . D3 . D4 . D3 . D4 . D3 . C4 . | Bb2 . Bb3 . Bb2 . Bb3 . Bb2 . Bb3 . Bb2 . A3 . |
        C3 . C4 . C3 . C4 . C3 . C4 . C3 . Bb3 . | A2 . A3 . A2 . A3 . A2 . A3 . E3 . G3 . |
        D3 . D4 . D3 . D4 . D3 . D4 . D3 . D4 . | F2 . F3 . F2 . F3 . F2 . F3 . F2 . F3 . |
        G2 . G3 . G2 . G3 . G2 . G3 . G2 . G3 . | A2 . A3 . A2 . A3 . A2 . A3 . C#3 . E3 .
        """
        let arp = """
        D4 F4 A4 D5 D4 F4 A4 D5 D4 F4 A4 D5 D4 F4 A4 D5 | D4 F4 Bb4 D5 D4 F4 Bb4 D5 D4 F4 Bb4 D5 D4 F4 Bb4 D5 |
        E4 G4 C5 E5 E4 G4 C5 E5 E4 G4 C5 E5 E4 G4 C5 E5 | E4 A4 C5 E5 E4 A4 C5 E5 E4 G#4 B4 E5 E4 G#4 B4 E5 |
        D4 F4 A4 D5 D4 F4 A4 D5 D4 F4 A4 D5 D4 F4 A4 D5 | C4 F4 A4 C5 C4 F4 A4 C5 C4 F4 A4 C5 C4 F4 A4 C5 |
        D4 G4 Bb4 D5 D4 G4 Bb4 D5 D4 G4 Bb4 D5 D4 G4 Bb4 D5 | E4 A4 C#5 E5 E4 A4 C#5 E5 E4 A4 C#5 E5 E4 A4 C#5 E5
        """
        let drumBar = "x . . . x . x . x . . . x . x x |"
        let drums = String(repeating: drumBar + " ", count: 8)
        return Song(
            stepDuration: 60.0 / 138.0 / 4.0,
            tracks: [parse(lead), parse(bass), parse(arp), parse(drums).map { $0 == 100 ? 96 : $0 }],
            voices: [
                VoiceConfig(wave: .square, duty: 0.25, volume: 0.16, decay: 0.25, sustain: 0.6, release: 0.08, pan: -0.15, vibrato: 0.006),
                VoiceConfig(wave: .square, duty: 0.5, volume: 0.14, decay: 0.12, sustain: 0.45, release: 0.04, pan: 0.1),
                VoiceConfig(wave: .square, duty: 0.125, volume: 0.05, decay: 0.05, sustain: 0.3, release: 0.03, pan: 0.35),
                VoiceConfig(wave: .noise, duty: 0.5, volume: 0.09, decay: 0.05, sustain: 0.0, release: 0.02, pan: 0)
            ])
    }()

    static let planetClear: Song = {
        let lead = "A4 C#5 E5 A5 - - E5 A5 C#6 - - - E6 - - - - - - - . . . ."
        let bass = "A2 . A3 . E3 . A3 . A2 - - - A3 - - - - - - - . . . ."
        return Song(stepDuration: 60.0 / 150.0 / 4.0, tracks: [parse(lead), parse(bass)],
                    voices: [VoiceConfig(wave: .square, duty: 0.25, volume: 0.16, decay: 0.2, sustain: 0.6, release: 0.1, pan: 0),
                             VoiceConfig(wave: .square, duty: 0.5, volume: 0.12, decay: 0.1, sustain: 0.5, release: 0.05, pan: 0)])
    }()

    static let gameOver: Song = {
        let lead = "A4 - - G4 - - F4 - - E4 - - D4 - - - - - - - C#4 - - - D4 - - - - - - - . . . ."
        let bass = "D3 - - - - - Bb2 - - - - - A2 - - - - - - - A2 - - - D2 - - - - - - - . . . ."
        return Song(stepDuration: 60.0 / 110.0 / 4.0, tracks: [parse(lead), parse(bass)],
                    voices: [VoiceConfig(wave: .square, duty: 0.5, volume: 0.15, decay: 0.3, sustain: 0.5, release: 0.2, pan: 0),
                             VoiceConfig(wave: .square, duty: 0.25, volume: 0.12, decay: 0.2, sustain: 0.5, release: 0.2, pan: 0)])
    }()
}
