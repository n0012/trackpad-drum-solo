import AVFoundation
import Darwin
import Foundation

// MARK: - Deterministic Fast PRNG (SplitMix64)

struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64 = 0x5EED_B10E_D204_1234) {
        self.state = seed
    }

    mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    mutating func nextUnit() -> Double {
        Double(nextUInt64() >> 11) / Double(UInt64(1) << 53)
    }
}

// MARK: - 19-Voice Catalog & Specs (12 Percussion + 6 PVC Tubes + 1 Crystalline Bell)

struct VoiceSpec {
    let id: VoiceID
    let category: String
    let defaultDurationMs: Double
    let pitchSummary: String
    let description: String
}

func defaultDurationMs(for voice: VoiceID) -> Double {
    switch voice {
    case .kick:      return 140.0
    case .subKick:   return 220.0
    case .snare:     return 160.0
    case .rimshot:   return 65.0
    case .hatClosed: return 48.0
    case .hatOpen:   return 240.0
    case .crash:     return 480.0
    case .clap:      return 145.0
    case .tomHigh:   return 175.0
    case .tomMid:    return 200.0
    case .tomFloor:  return 235.0
    case .cowbell:   return 145.0
    case .pvc1, .pvc2, .pvc3, .pvc4, .pvc5, .pvc6:
        return 190.0
    case .bell:
        return 320.0
    }
}

func voiceCatalog(pvcHz: [Double] = PvcTuningConfig.defaultTubesHz) -> [VoiceSpec] {
    var specs: [VoiceSpec] = [
        VoiceSpec(id: .kick, category: "percussion", defaultDurationMs: 140, pitchSummary: "118->538 Hz + 1850 Hz click", description: "Punchy acoustic kick w/ 2nd harmonic, beater click & Gaussian base pulse"),
        VoiceSpec(id: .subKick, category: "percussion", defaultDurationMs: 220, pitchSummary: "102->282 Hz", description: "Deep sustained 808-style sub thump w/ harmonic body & Gaussian pulse"),
        VoiceSpec(id: .snare, category: "percussion", defaultDurationMs: 160, pitchSummary: "215 Hz shell + 1450–3750 Hz wires", description: "Crisp snare shell drop + dual randomized snare-wire noise bands"),
        VoiceSpec(id: .rimshot, category: "percussion", defaultDurationMs: 65, pitchSummary: "940 Hz + 1720 Hz", description: "Sharp cross-stick/rim crack right in the glass 1 kHz sweet spot + Gaussian transient"),
        VoiceSpec(id: .hatClosed, category: "percussion", defaultDurationMs: 48, pitchSummary: "3100–3950 Hz", description: "Tight chick hi-hat; immediately chokes any ringing hat_open"),
        VoiceSpec(id: .hatOpen, category: "percussion", defaultDurationMs: 240, pitchSummary: "2180–3950 Hz", description: "Sizzling 3-band open hi-hat (choked cleanly by hat_closed)"),
        VoiceSpec(id: .crash, category: "percussion", defaultDurationMs: 480, pitchSummary: "1180–3950 Hz", description: "Shimmering 3-band cymbal wash w/ initial bell transient"),
        VoiceSpec(id: .clap, category: "percussion", defaultDurationMs: 145, pitchSummary: "1050–2850 Hz", description: "3-microburst staggered handclap attack + decaying room tail"),
        VoiceSpec(id: .tomHigh, category: "percussion", defaultDurationMs: 175, pitchSummary: "310->435 Hz (+1.59x)", description: "High rack tom pitch-drop w/ circular membrane overtone"),
        VoiceSpec(id: .tomMid, category: "percussion", defaultDurationMs: 200, pitchSummary: "230->325 Hz (+1.59x)", description: "Mid tom pitch-drop w/ 1.59x membrane overtone"),
        VoiceSpec(id: .tomFloor, category: "percussion", defaultDurationMs: 235, pitchSummary: "162->232 Hz (+1.59x)", description: "Floor tom resonant dive w/ warm overtone body"),
        VoiceSpec(id: .cowbell, category: "percussion", defaultDurationMs: 145, pitchSummary: "562 Hz + 845 Hz", description: "808-style inharmonic metallic dyad right in trackpad sweet spot"),
    ]
    for (idx, v) in VoiceID.pvcVoices.enumerated() {
        let hz = idx < pvcHz.count ? pvcHz[idx] : PvcTuningConfig.defaultTubesHz[idx]
        specs.append(VoiceSpec(
            id: v,
            category: "pvc_tube",
            defaultDurationMs: 190,
            pitchSummary: String(format: "%.1f Hz (+3x hollow pipe)", hz),
            description: "Blue Man Group pitched PVC tube #\(idx + 1) w/ odd-harmonic 3x overtone & mallet pop"
        ))
    }
    specs.append(VoiceSpec(
        id: .bell,
        category: "bell",
        defaultDurationMs: 320,
        pitchSummary: "260–1568 Hz (+2x, 2.76x)",
        description: "Crystalline tubular bell / carillon chime (zero pitch-bend)"
    ))
    return specs
}

// MARK: - Schedule Compilation (Swing, Count-in, Energy, Rudiments, Hat Choke)

struct ScheduledHit {
    let time: Double
    var endTime: Double
    let voice: VoiceID
    let vel: Double
    let hzOverride: Double?
    let isBuzzTail: Bool
}

struct CompiledSchedule {
    let hits: [ScheduledHit]
    let pvcHz: [Double]
    let countInDuration: Double
    let musicDuration: Double
    let totalDuration: Double
}

func applySwing(step: Double, swing: Double) -> Double {
    let pair = floor(step / 2.0)
    let rem = step - 2.0 * pair
    let swungRem = rem <= 1.0
        ? rem * (1.0 + swing)
        : (1.0 + swing) + (rem - 1.0) * (1.0 - swing)
    return 2.0 * pair + swungRem
}

func sectionForBar(_ bar: Int, in score: Score) -> StructureSection? {
    score.structure.first { bar >= $0.barStart && bar < $0.barEnd } ?? score.structure.last
}

func compileSchedule(score: Score, glassProfile: GlassProfile, applyGlassRetune: Bool) -> CompiledSchedule {
    let s16 = score.timing.sixteenthSeconds
    let barSec = score.timing.barSeconds
    let swing = score.timing.swing
    let countInBars = max(0, min(2, score.timing.countInBars))
    let countInDuration = Double(countInBars) * barSec

    let tunedPvc = applyGlassRetune
        ? glassProfile.tunedPvcFrequencies(from: score.pvcTuning)
        : score.pvcTuning.tubesHz

    var rawHits: [ScheduledHit] = []

    // Count-in bars: 4 quarter-note rimshots per bar at steps 0, 4, 8, 12 (energy = 3)
    let countInScale = 0.72 + 0.07 * 3.0
    for cBar in 0..<countInBars {
        let barStart = Double(cBar) * barSec
        for q in 0..<4 {
            let step = Double(q * 4)
            let baseVel = q == 0 ? 0.78 : 0.62
            let v = min(1.0, baseVel * countInScale)
            let t = barStart + step * s16
            let dur = defaultDurationMs(for: .rimshot) / 1000.0
            rawHits.append(ScheduledHit(time: t, endTime: t + dur, voice: .rimshot, vel: v, hzOverride: nil, isBuzzTail: false))
        }
    }

    // Arrangement bars
    for entry in score.arrangement {
        guard let pattern = score.patterns[entry.pattern] else { continue }
        let entryOrigin = countInDuration + Double(entry.bar - 1) * barSec

        for h in pattern.hits {
            let relBar = Int(floor(h.step / 16.0))
            let absBar = entry.bar + relBar
            let section = sectionForBar(absBar, in: score)
            let energy = entry.energyOverride ?? section?.energy ?? 3
            let eScale = 0.72 + 0.07 * Double(energy)
            let baseVel = min(1.0, h.vel * eScale)

            let swungStep = applySwing(step: h.step, swing: swing)
            let hitTime = entryOrigin + swungStep * s16
            let durSec = max(0.012, (h.durMs ?? defaultDurationMs(for: h.voice)) / 1000.0)

            let taps: [(offsetMs: Double, scale: Double, buzzTail: Bool)]
            switch h.rudiment {
            case .single:
                taps = [(0.0, 1.0, false)]
            case .flam:
                taps = [(-18.0, 0.45, false), (0.0, 1.0, false)]
            case .drag:
                taps = [(-36.0, 0.35, false), (-18.0, 0.45, false), (0.0, 1.0, false)]
            case .double:
                taps = [(0.0, 1.0, false), (32.0, 0.72, false)]
            case .buzz:
                taps = [(0.0, 1.0, false), (20.0, 0.75, false), (40.0, 0.55, true), (60.0, 0.38, true)]
            }

            for tap in taps {
                let t = max(0.0, hitTime + tap.offsetMs / 1000.0)
                let v = min(1.0, baseVel * tap.scale)
                rawHits.append(ScheduledHit(
                    time: t,
                    endTime: t + durSec,
                    voice: h.voice,
                    vel: v,
                    hzOverride: h.hz,
                    isBuzzTail: tap.buzzTail
                ))
            }
        }
    }

    rawHits.sort { $0.time < $1.time }

    // Enforce choke rule: hat_closed immediately truncates any active hat_open
    let closeTimes = rawHits.filter { $0.voice == .hatClosed }.map(\.time)
    if !closeTimes.isEmpty {
        for i in rawHits.indices where rawHits[i].voice == .hatOpen {
            let start = rawHits[i].time
            if let chokeAt = closeTimes.first(where: { $0 > start + 0.001 && $0 < rawHits[i].endTime }) {
                rawHits[i].endTime = chokeAt
            }
        }
    }

    let musicDuration = Double(score.timing.totalBars) * barSec
    let maxAllowed = min(score.safety.maxDurationSeconds, 75.0)
    let nominalTotal = min(countInDuration + musicDuration, maxAllowed)
    let ringTail = rawHits.map(\.endTime).max() ?? nominalTotal
    let totalDuration = min(maxAllowed + 0.5, max(nominalTotal, min(ringTail, nominalTotal + 0.5)))

    return CompiledSchedule(
        hits: rawHits,
        pvcHz: tunedPvc,
        countInDuration: countInDuration,
        musicDuration: musicDuration,
        totalDuration: totalDuration
    )
}

// MARK: - 19-Voice Per-Slice Synthesis (1-to-1 with tools/render_wav.py)

struct SliceMixResult {
    let tones: [ToneComponent]      // Normalized weights sum to 1.0, count <= 6
    let baseGaussianAmp: Double
    let safeLevel: Double           // Post-ThermalGovernor level (0...ampCeiling)
    let dominantHz: Double
    let isAccent: Bool
}

func evaluateVoice(
    hit: ScheduledHit,
    age: Double,
    pvcHz: [Double],
    rng: inout SplitMix64,
    outTones: inout [ToneComponent],
    outGauss: inout Double
) {
    let v = hit.vel
    let r1 = rng.nextUnit()
    let r2 = rng.nextUnit()
    let r3 = rng.nextUnit()

    switch hit.voice {
    case .kick:
        let f0 = hit.hzOverride ?? 118.0
        let fb = f0 + 420.0 * exp(-age / 0.014)
        outTones.append(ToneComponent(hz: fb, amp: v * 0.92 * exp(-age / 0.042)))
        outTones.append(ToneComponent(hz: 2.0 * fb, amp: v * 0.30 * exp(-age / 0.028)))
        if age < 0.012 {
            outTones.append(ToneComponent(hz: 1850.0, amp: v * 0.58 * exp(-age / 0.004)))
        }
        if age < 0.008 {
            outGauss = max(outGauss, 0.65 * v)
        }

    case .subKick:
        let f0 = hit.hzOverride ?? 102.0
        let fb = f0 + 180.0 * exp(-age / 0.026)
        outTones.append(ToneComponent(hz: fb, amp: v * 0.90 * exp(-age / 0.075)))
        outTones.append(ToneComponent(hz: 2.0 * fb, amp: v * 0.28 * exp(-age / 0.055)))
        if age < 0.008 {
            outGauss = max(outGauss, 0.45 * v)
        }

    case .snare:
        let f0 = hit.hzOverride ?? 215.0
        if age < 0.095 {
            outTones.append(ToneComponent(hz: f0 + 120.0 * exp(-age / 0.010), amp: v * 0.68 * exp(-age / 0.028)))
        }
        outTones.append(ToneComponent(hz: 1450.0 + 1150.0 * r1, amp: v * 0.52 * exp(-age / 0.045)))
        outTones.append(ToneComponent(hz: 2400.0 + 1350.0 * r2, amp: v * 0.44 * exp(-age / 0.040)))
        if age < 0.008 {
            outGauss = max(outGauss, 0.35 * v)
        }

    case .rimshot:
        let f0 = hit.hzOverride ?? 940.0
        outTones.append(ToneComponent(hz: f0, amp: v * 0.82 * exp(-age / 0.016)))
        outTones.append(ToneComponent(hz: 1.83 * f0, amp: v * 0.58 * exp(-age / 0.012)))
        if age < 0.006 {
            outGauss = max(outGauss, 0.55 * v)
        }

    case .hatClosed:
        outTones.append(ToneComponent(hz: 3100.0 + 780.0 * r1, amp: v * 0.52 * exp(-age / 0.011)))
        outTones.append(ToneComponent(hz: 3620.0 + 330.0 * r2, amp: v * 0.44 * exp(-age / 0.009)))

    case .hatOpen:
        outTones.append(ToneComponent(hz: 2850.0 + 900.0 * r1, amp: v * 0.46 * exp(-age / 0.085)))
        outTones.append(ToneComponent(hz: 3450.0 + 500.0 * r2, amp: v * 0.40 * exp(-age / 0.075)))
        outTones.append(ToneComponent(hz: 2180.0 + 180.0 * r3, amp: v * 0.22 * exp(-age / 0.060)))

    case .crash:
        outTones.append(ToneComponent(hz: 1950.0 + 950.0 * r1, amp: v * 0.42 * exp(-age / 0.165)))
        outTones.append(ToneComponent(hz: 2750.0 + 1100.0 * r2, amp: v * 0.40 * exp(-age / 0.150)))
        outTones.append(ToneComponent(hz: 3350.0 + 600.0 * r3, amp: v * 0.34 * exp(-age / 0.130)))
        if age < 0.016 {
            outTones.append(ToneComponent(hz: 1180.0, amp: v * 0.45 * exp(-age / 0.008)))
        }

    case .clap:
        let env: Double
        if age < 0.028 {
            let b1 = exp(-abs(age) / 0.004)
            let b2 = 0.90 * exp(-abs(age - 0.010) / 0.004)
            let b3 = 0.85 * exp(-abs(age - 0.021) / 0.004)
            env = max(b1, max(b2, b3))
        } else {
            env = 0.78 * exp(-(age - 0.021) / 0.036)
        }
        outTones.append(ToneComponent(hz: 1050.0 + 650.0 * r1, amp: v * 0.58 * env))
        outTones.append(ToneComponent(hz: 1750.0 + 1100.0 * r2, amp: v * 0.48 * env))

    case .tomHigh:
        let f0 = hit.hzOverride ?? 310.0
        let fb = f0 + 125.0 * exp(-age / 0.018)
        outTones.append(ToneComponent(hz: fb, amp: v * 0.82 * exp(-age / 0.052)))
        outTones.append(ToneComponent(hz: 1.59 * fb, amp: v * 0.34 * exp(-age / 0.030)))

    case .tomMid:
        let f0 = hit.hzOverride ?? 230.0
        let fb = f0 + 95.0 * exp(-age / 0.020)
        outTones.append(ToneComponent(hz: fb, amp: v * 0.84 * exp(-age / 0.060)))
        outTones.append(ToneComponent(hz: 1.59 * fb, amp: v * 0.34 * exp(-age / 0.034)))

    case .tomFloor:
        let f0 = hit.hzOverride ?? 162.0
        let fb = f0 + 70.0 * exp(-age / 0.024)
        outTones.append(ToneComponent(hz: fb, amp: v * 0.86 * exp(-age / 0.072)))
        outTones.append(ToneComponent(hz: 1.59 * fb, amp: v * 0.38 * exp(-age / 0.042)))

    case .cowbell:
        let f0 = hit.hzOverride ?? 562.0
        outTones.append(ToneComponent(hz: f0, amp: v * 0.72 * exp(-age / 0.042)))
        outTones.append(ToneComponent(hz: 1.5036 * f0, amp: v * 0.64 * exp(-age / 0.036)))
        if age < 0.010 {
            outTones.append(ToneComponent(hz: min(3950.0, 3.12 * f0), amp: v * 0.35 * exp(-age / 0.004)))
        }

    case .pvc1, .pvc2, .pvc3, .pvc4, .pvc5, .pvc6:
        let idx = hit.voice.pvcIndex ?? 0
        let defaultHz = idx < pvcHz.count ? pvcHz[idx] : PvcTuningConfig.defaultTubesHz[idx]
        let f0 = hit.hzOverride ?? defaultHz
        let fp = f0 * (1.0 + 0.14 * exp(-age / 0.009))
        outTones.append(ToneComponent(hz: fp, amp: v * 0.88 * exp(-age / 0.062)))
        outTones.append(ToneComponent(hz: min(3950.0, 3.0 * fp), amp: v * 0.42 * exp(-age / 0.026)))
        if age < 0.014 {
            outTones.append(ToneComponent(hz: min(3950.0, 2.15 * f0 + 480.0), amp: v * 0.45 * exp(-age / 0.005)))
        }
        if age < 0.006 {
            outGauss = max(outGauss, 0.30 * v)
        }

    case .bell:
        let f0 = hit.hzOverride ?? 880.0
        outTones.append(ToneComponent(hz: f0, amp: v * 0.90 * exp(-age / 0.135)))
        outTones.append(ToneComponent(hz: min(3950.0, 2.0 * f0), amp: v * 0.38 * exp(-age / 0.065)))
        outTones.append(ToneComponent(hz: min(3950.0, 2.756 * f0), amp: v * 0.24 * exp(-age / 0.032)))
        if age < 0.010 {
            outTones.append(ToneComponent(hz: min(3950.0, 4.0 * f0), amp: v * 0.32 * exp(-age / 0.004)))
        }
        if age < 0.004 {
            outGauss = max(outGauss, 0.18 * v)
        }
    }
}

func mixSlice(
    at t: Double,
    activeHits: [ScheduledHit],
    pvcHz: [Double],
    governor: ThermalGovernor,
    rng: inout SplitMix64,
    durationSeconds: Double = ThermalGovernor.sliceMs / 1000.0,
    onsetTimes: [Double] = []
) -> SliceMixResult {
    var rawTones: [ToneComponent] = []
    rawTones.reserveCapacity(16)
    var maxGauss = 0.0
    var isAccent = false
    let throttleBuzz = governor.shouldThrottleBuzz

    for hit in activeHits {
        if hit.isBuzzTail && throttleBuzz { continue }
        var age = t - hit.time
        if age < 0.0 || t >= hit.endTime { continue }
        // If HID jitter delayed arrival by up to 18 ms on a hit's very first onset tick,
        // preserve its crisp transient click & Gaussian thump without shifting hit.endTime.
        if !onsetTimes.isEmpty && age < 0.018 && onsetTimes.contains(hit.time) {
            age = min(age, 0.002)
        }
        if age < 0.008 && hit.vel >= 0.85 { isAccent = true }
        evaluateVoice(hit: hit, age: age, pvcHz: pvcHz, rng: &rng, outTones: &rawTones, outGauss: &maxGauss)
    }

    if rawTones.isEmpty && maxGauss <= 0.001 {
        _ = governor.processSlice(requestedLevel: 0.0, isAccent: false, durationSeconds: durationSeconds)
        return SliceMixResult(tones: [], baseGaussianAmp: 0.0, safeLevel: 0.0, dominantHz: 0.0, isAccent: false)
    }

    rawTones.sort { $0.amp > $1.amp }
    let top = Array(rawTones.prefix(ThermalGovernor.maxTonesPerSlice))
    let rawSum = top.reduce(0.0) { $0 + $1.amp }
    let baseLevel = top.isEmpty ? min(1.0, maxGauss) : min(1.0, rawSum)
    let requested = baseLevel * governor.ampCeiling
    let safeLevel = governor.processSlice(requestedLevel: requested, isAccent: isAccent, durationSeconds: durationSeconds)

    let normalizedTones: [ToneComponent]
    if rawSum > 1e-6 {
        normalizedTones = top.map { ToneComponent(hz: $0.hz, amp: $0.amp / rawSum) }
    } else {
        normalizedTones = []
    }
    let domHz = top.first?.hz ?? 0.0
    return SliceMixResult(
        tones: normalizedTones,
        baseGaussianAmp: maxGauss,
        safeLevel: safeLevel,
        dominantHz: domHz,
        isAccent: isAccent
    )
}

// MARK: - Formant-Synth Trackpad Voice Cold Open (derived from os6/nospeaker)

struct FormantFrame {
    var formants: [Double] = [500, 1500, 2500]
    var amps: [Double] = [1.0, 0.5, 0.25]
    var level: Float = 0.0
    var voiced: Bool = false
    var f0: Double = 115.0
}

private struct ComplexNum {
    var re: Double
    var im: Double
    static func + (l: ComplexNum, r: ComplexNum) -> ComplexNum { ComplexNum(re: l.re + r.re, im: l.im + r.im) }
    static func - (l: ComplexNum, r: ComplexNum) -> ComplexNum { ComplexNum(re: l.re - r.re, im: l.im - r.im) }
    static func * (l: ComplexNum, r: ComplexNum) -> ComplexNum {
        ComplexNum(re: l.re * r.re - l.im * r.im, im: l.re * r.im + l.im * r.re)
    }
    static func / (l: ComplexNum, r: ComplexNum) -> ComplexNum {
        let d = max(1e-18, r.re * r.re + r.im * r.im)
        return ComplexNum(re: (l.re * r.re + l.im * r.im) / d, im: (l.im * r.re - l.re * r.im) / d)
    }
}

final class FormantVoiceSynth {
    static let hopSec = 0.010
    static let sampleRate = 16000.0
    static let maxIntroDurationSec = 2.6

    static func renderFrames(text: String, voice: String) -> [FormantFrame] {
        let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        guard !trimmed.isEmpty else { return [] }

        let wavURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("trackpad-drum-voice-\(getpid())-\(Int.random(in: 1000...9999)).wav")
        defer { try? FileManager.default.removeItem(at: wavURL) }

        func runSay(withVoice v: String?) -> Bool {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/say")
            var args = ["-o", wavURL.path, "--file-format=WAVE", "--data-format=LEF32@16000"]
            if let v, !v.isEmpty { args += ["-v", v] }
            args.append(trimmed)
            p.arguments = args
            p.standardError = FileHandle.nullDevice
            p.standardOutput = FileHandle.nullDevice
            do {
                try p.run()
                p.waitUntilExit()
                return p.terminationStatus == 0
            } catch {
                return false
            }
        }

        // Try requested voice first; gracefully fall back to macOS default voice if uninstalled.
        if !runSay(withVoice: voice) {
            guard runSay(withVoice: nil) else { return [] }
        }

        guard let file = try? AVAudioFile(forReading: wavURL),
              let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buf)) != nil,
              let ch = buf.floatChannelData?[0] else {
            return []
        }

        let samples = Array(UnsafeBufferPointer(start: ch, count: Int(buf.frameLength)))
        var frames = analyse(samples)
        while let first = frames.first, first.level == 0 { frames.removeFirst() }
        while let last = frames.last, last.level == 0 { frames.removeLast() }
        let maxFrames = Int(maxIntroDurationSec / hopSec)
        if frames.count > maxFrames { frames = Array(frames.prefix(maxFrames)) }
        return frames
    }

    private static func lpc(_ x: [Double], order p: Int) -> ([Double], Double) {
        var r = [Double](repeating: 0.0, count: p + 1)
        for k in 0...p {
            var s = 0.0
            for i in k..<x.count { s += x[i] * x[i - k] }
            r[k] = s
        }
        var a = [Double](repeating: 0.0, count: p + 1)
        a[0] = 1.0
        guard r[0] > 1e-12 else { return (a, 0.0) }
        r[0] *= 1.0001
        var e = r[0]
        for i in 1...p {
            var acc = r[i]
            for j in 1..<i { acc += a[j] * r[i - j] }
            let k = -acc / e
            var na = a
            for j in 1..<i { na[j] = a[j] + k * a[i - j] }
            na[i] = k
            a = na
            e *= 1.0 - k * k
        }
        return (a, e)
    }

    private static func polyRoots(_ a: [Double]) -> [ComplexNum] {
        let p = a.count - 1
        var z = (0..<p).map { k -> ComplexNum in
            let ang = 2.0 * Double.pi * Double(k) / Double(p) + 0.4
            return ComplexNum(re: 0.9 * cos(ang), im: 0.9 * sin(ang))
        }
        func evalPoly(_ x: ComplexNum) -> ComplexNum {
            var s = ComplexNum(re: 1.0, im: 0.0)
            for k in 1...p { s = s * x + ComplexNum(re: a[k], im: 0.0) }
            return s
        }
        for _ in 0..<240 {
            var moved = 0.0
            for i in 0..<p {
                var d = ComplexNum(re: 1.0, im: 0.0)
                for j in 0..<p where j != i { d = d * (z[i] - z[j]) }
                if d.re == 0 && d.im == 0 { d = ComplexNum(re: 1e-12, im: 0.0) }
                let step = evalPoly(z[i]) / d
                z[i] = z[i] - step
                moved = max(moved, abs(step.re) + abs(step.im))
            }
            if moved < 1e-9 { break }
        }
        return z
    }

    private static func analyse(_ x: [Float]) -> [FormantFrame] {
        let win = Int(0.025 * sampleRate)
        let hopN = Int(hopSec * sampleRate)
        let order = 18
        let hamming = (0..<win).map { 0.54 - 0.46 * cos(2.0 * Double.pi * Double($0) / Double(win - 1)) }
        var frames: [FormantFrame] = []
        var rmsList: [Double] = []
        var prev = FormantFrame()
        var idx = 0

        while idx + win <= x.count {
            let seg = (0..<win).map { Double(x[idx + $0]) }
            rmsList.append(sqrt(seg.reduce(0.0) { $0 + $1 * $1 } / Double(win)))
            var f = prev
            var zc = 0
            for k in 1..<win where (seg[k] >= 0) != (seg[k - 1] >= 0) { zc += 1 }
            var bestLag = 0
            var bestR = 0.0
            for lag in Int(sampleRate / 300.0)...Int(sampleRate / 70.0) where lag < win - 40 {
                var s = 0.0, ea = 0.0, eb = 0.0
                for k in 0..<(win - lag) {
                    s += seg[k] * seg[k + lag]
                    ea += seg[k] * seg[k]
                    eb += seg[k + lag] * seg[k + lag]
                }
                let r = s / max(sqrt(ea * eb), 1e-12)
                if r > bestR { bestR = r; bestLag = lag }
            }
            f.voiced = bestR > 0.35 && Double(zc) / Double(win) < 0.22
            if f.voiced && bestLag > 0 { f.f0 = sampleRate / Double(bestLag) }

            var pe = [Double](repeating: 0.0, count: win)
            for k in 0..<win {
                pe[k] = (seg[k] - 0.97 * (k > 0 ? seg[k - 1] : 0.0)) * hamming[k]
            }
            let (a, err) = lpc(pe, order: order)
            var cands: [Double] = []
            if err > 0 {
                for z in polyRoots(a) where z.im > 0 {
                    let hz = atan2(z.im, z.re) * sampleRate / (2.0 * Double.pi)
                    let bw = -log(max(1e-9, sqrt(z.re * z.re + z.im * z.im))) * sampleRate / Double.pi
                    if hz > 150 && hz < 4200 && bw < 500 { cands.append(hz) }
                }
            }
            func pick(_ lo: Double, _ hi: Double, near: Double) -> Double? {
                cands.filter { $0 >= lo && $0 <= hi }.min { abs($0 - near) < abs($1 - near) }
            }
            if let f1 = pick(200, 1000, near: prev.formants[0]) { f.formants[0] = f1 }
            if let f2 = pick(max(f.formants[0] + 200, 650), 2700, near: prev.formants[1]) { f.formants[1] = f2 }
            if let f3 = pick(max(f.formants[1] + 300, 1700), 3900, near: prev.formants[2]) { f.formants[2] = f3 }
            if err > 0 {
                f.amps = f.formants.map { hz in
                    let w = 2.0 * Double.pi * hz / sampleRate
                    var re = 0.0, im = 0.0
                    for k in 0...order {
                        re += a[k] * cos(w * Double(k))
                        im -= a[k] * sin(w * Double(k))
                    }
                    return 1.0 / max(sqrt(re * re + im * im), 1e-6)
                }
            }
            frames.append(f)
            prev = f
            idx += hopN
        }

        let peak = rmsList.max() ?? 1.0
        for k in frames.indices {
            let rel = rmsList[k] / max(peak, 1e-9)
            frames[k].level = rel < 0.02 ? 0.0 : Float(min(1.0, pow(rel, 0.45)))
            if frames[k].level == 0 { frames[k].voiced = false }
        }
        func median(_ vals: [Double]) -> Double { vals.sorted()[vals.count / 2] }
        let raw = frames
        for k in frames.indices {
            let lo = max(0, k - 2), hi = min(frames.count - 1, k + 2)
            for j in 0..<3 { frames[k].formants[j] = median((lo...hi).map { raw[$0].formants[j] }) }
            frames[k].f0 = min(250.0, max(70.0, median((lo...hi).map { raw[$0].f0 })))
        }
        return frames
    }

    static func twoFormantTones(_ f: FormantFrame) -> [ToneComponent] {
        let w0 = f.amps[0]
        let w1 = f.amps[1] * 1.8
        let sum = max(w0 + w1, 1e-9)
        return [
            ToneComponent(hz: f.formants[0], amp: w0 / sum),
            ToneComponent(hz: f.formants[1], amp: w1 / sum),
        ]
    }

    /// Plays the deadpan trackpad-voice cold open live on the haptic motor within safe amp & thermal limits.
    /// Locks strictly to wall clock and adapts slice pacing for external Bluetooth/USB HID trackpads.
    static func playLive(
        frames: [FormantFrame],
        text: String,
        safeAmpCap: Double,
        motor: HapticMotor,
        governor: ThermalGovernor,
        clock: HighResClock,
        store: LiveStateStore?,
        baseSliceMs: Double
    ) {
        guard !frames.isEmpty else { return }
        let total = Double(frames.count) * hopSec
        store?.update {
            $0.voiceActive = true
            $0.voiceCaption = text
            $0.sectionLabel = "COLD OPEN · TRACKPAD VOICE"
            $0.sectionType = "intro"
        }
        let startTicks = mach_absolute_time()
        var lastThermalTime = 0.0
        var rng = SplitMix64(seed: 0xC01D_09E4)
        let cap = min(0.70, min(safeAmpCap, governor.ampCeiling))
        let baseStepSec = max(0.004, baseSliceMs / 1000.0)

        while !gStopRequested {
            let t = clock.elapsedSeconds(since: startTicks)
            if t >= total { break }

            let idleGap = t - lastThermalTime
            if idleGap >= 0.004 {
                governor.advanceSilence(durationSeconds: idleGap)
                lastThermalTime = t
            }

            let adaptiveFloorSec = max(baseStepSec, min(0.032, (motor.ewmaActuateMs * 1.20) / 1000.0))
            let f = frames[min(frames.count - 1, Int(t / hopSec))]
            var step = max(0.005, adaptiveFloorSec)

            if f.level > 0 {
                let req = Double(f.level) * cap
                if f.voiced {
                    let pitchPeriod = 1.0 / max(70.0, min(250.0, f.f0))
                    if motor.isBuiltIn && adaptiveFloorSec <= pitchPeriod {
                        step = pitchPeriod
                    } else {
                        let cycles = max(1.0, ceil(adaptiveFloorSec / pitchPeriod))
                        step = min(0.030, max(adaptiveFloorSec, cycles * pitchPeriod))
                    }
                    let safe = governor.processSlice(requestedLevel: req, isAccent: false, durationSeconds: step)
                    lastThermalTime = t + step
                    let tones = twoFormantTones(f)
                    motor.actuate(tones: tones, baseGaussianAmp: 0.0, ms: step * 1000.0, level: safe)
                    let nowSec = clock.nowSeconds()
                    store?.update {
                        $0.activeHz = tones[0].hz
                        $0.activeLevel = safe
                        $0.lastActuationAt = nowSec
                        $0.actuations = motor.actuationCount
                        $0.rollingThermal = governor.rollingLoad
                        $0.thermalStatus = governor.status
                    }
                } else {
                    step = max(0.004, adaptiveFloorSec)
                    let safe = governor.processSlice(requestedLevel: req * 0.70, isAccent: false, durationSeconds: step)
                    lastThermalTime = t + step
                    let hiss = (0..<3).map { _ in ToneComponent(hz: 2700.0 + 1500.0 * rng.nextUnit(), amp: 1.0) }
                    motor.actuate(tones: hiss, baseGaussianAmp: 0.0, ms: step * 1000.0, level: safe)
                }
            } else {
                governor.advanceSilence(durationSeconds: step)
                lastThermalTime = t + step
            }
            clock.waitUntil(startTicks + clock.ticks(forSeconds: min(total, t + step)))
        }

        // Brief 250 ms breath before count-in / Bar 1
        governor.advanceSilence(durationSeconds: 0.25)
        clock.sleepInterruptible(0.25)
        store?.update { $0.voiceActive = false }
    }

    /// Renders the exact same formant-buzz voice into 44.1 kHz Float32 samples for `--preview` & `--render-wav`.
    static func renderAudioSamples(
        frames: [FormantFrame],
        safeAmpCap: Double,
        glassProfile: GlassProfile,
        sampleRate sr: Double = 44100.0
    ) -> [Float] {
        guard !frames.isEmpty else { return [] }
        let total = Double(frames.count) * hopSec
        let outCount = Int((total + 0.25) * sr)
        var samples = [Float](repeating: 0.0, count: outCount)
        var t = 0.0
        var rng = SplitMix64(seed: 0xC01D_09E4)
        let cap = min(0.70, safeAmpCap)

        while t < total {
            let f = frames[min(frames.count - 1, Int(t / hopSec))]
            var step = 0.005
            if f.level > 0 {
                let lvl = Double(f.level) * cap
                let tones: [ToneComponent]
                if f.voiced {
                    step = 1.0 / max(70.0, min(250.0, f.f0))
                    tones = twoFormantTones(f)
                } else {
                    step = 0.004
                    tones = (0..<3).map { _ in ToneComponent(hz: 2700.0 + 1500.0 * rng.nextUnit(), amp: 1.0 / 3.0) }
                }
                let s0 = Int((t * sr).rounded())
                let s1 = min(outCount, Int(((t + step) * sr).rounded()))
                for i in s0..<s1 {
                    let localT = Double(i - s0) / sr
                    // Pitch-retriggered decay envelope gives the distinctive robotic trackpad buzz
                    let env = exp(-localT / max(0.003, step * 0.75)) * min(1.0, Double(i - s0) / 14.0)
                    var v = 0.0
                    for tone in tones {
                        let gain = glassProfile.responseGain(at: tone.hz)
                        v += tone.amp * gain * sin(2.0 * Double.pi * tone.hz * localT)
                    }
                    samples[i] += Float(v * lvl * env * 0.55)
                }
            }
            t += step
        }
        return samples
    }
}

// MARK: - Offline Acoustic Twin Renderer (44.1 kHz 16-bit WAV) & CoreAudio Preview

struct OfflineRenderResult {
    let samples: [Float]
    let schedule: CompiledSchedule
    let telemetry: ThermalTelemetry
    let syncClapLeadSec: Double
    let voiceLeadSec: Double
}

final class AcousticTwinRenderer {
    static let sampleRate: Double = 44100.0

    /// Renders a single crisp sync-clap rimshot spike (for `--sync-clap` in preview/WAV).
    static func renderSyncClapSamples(amp: Double, glassProfile: GlassProfile) -> [Float] {
        let totalSec = 0.45
        let n = Int(totalSec * sampleRate)
        var out = [Float](repeating: 0.0, count: n)
        let f1 = 940.0, f2 = 1.83 * 940.0
        let g1 = glassProfile.responseGain(at: f1)
        let g2 = glassProfile.responseGain(at: f2)
        for i in 0..<min(n, Int(0.075 * sampleRate)) {
            let t = Double(i) / sampleRate
            let sig = 0.82 * g1 * exp(-t / 0.016) * sin(2.0 * Double.pi * f1 * t)
                + 0.58 * g2 * exp(-t / 0.012) * sin(2.0 * Double.pi * f2 * t)
                + (t < 0.006 ? 0.55 * exp(-pow((t - 0.002) / 0.0014, 2)) * sin(2.0 * Double.pi * 165.0 * t) : 0.0)
            out[i] = Float(tanh(sig * amp * 1.15))
        }
        return out
    }

    static func render(
        score: Score,
        glassProfile: GlassProfile,
        applyGlassRetune: Bool,
        cliMaxAmp: Double,
        includeVoice: Bool,
        includeSyncClap: Bool
    ) -> OfflineRenderResult {
        let schedule = compileSchedule(score: score, glassProfile: glassProfile, applyGlassRetune: applyGlassRetune)
        let governor = ThermalGovernor(safety: score.safety, cliMaxAmp: cliMaxAmp)

        var leadSamples: [Float] = []
        var syncLeadSec = 0.0
        var voiceLeadSec = 0.0

        if includeSyncClap {
            let clap = renderSyncClapSamples(amp: min(0.75, governor.ampCeiling), glassProfile: glassProfile)
            leadSamples.append(contentsOf: clap)
            syncLeadSec = Double(clap.count) / sampleRate
        }

        if includeVoice && score.voiceIntro.enabled && !score.voiceIntro.text.isEmpty {
            let frames = FormantVoiceSynth.renderFrames(text: score.voiceIntro.text, voice: score.voiceIntro.voice)
            let vSamples = FormantVoiceSynth.renderAudioSamples(
                frames: frames,
                safeAmpCap: min(score.voiceIntro.amp, governor.ampCeiling),
                glassProfile: glassProfile,
                sampleRate: sampleRate
            )
            leadSamples.append(contentsOf: vSamples)
            voiceLeadSec = Double(vSamples.count) / sampleRate
        }

        let sliceSec = ThermalGovernor.sliceMs / 1000.0
        let totalSlices = Int(ceil(schedule.totalDuration / sliceSec))
        let totalMusicSamples = Int((Double(totalSlices) * sliceSec * sampleRate).rounded())
        var musicSamples = [Float](repeating: 0.0, count: totalMusicSamples)

        var rng = SplitMix64(seed: 0x5EED_B10E_D204_1234)
        var nextHitIdx = 0
        var activeHits: [ScheduledHit] = []
        var phaseTable: [Int: Double] = [:] // Coarse frequency-bucket phase continuity

        for sliceIdx in 0..<totalSlices {
            let t = Double(sliceIdx) * sliceSec
            while nextHitIdx < schedule.hits.count && schedule.hits[nextHitIdx].time <= t + 0.0002 {
                activeHits.append(schedule.hits[nextHitIdx])
                nextHitIdx += 1
            }
            activeHits.removeAll { t >= $0.endTime }

            let mix = mixSlice(at: t, activeHits: activeHits, pvcHz: schedule.pvcHz, governor: governor, rng: &rng)
            guard mix.safeLevel > 0.002 else { continue }

            let s0 = Int((Double(sliceIdx) * sliceSec * sampleRate).rounded())
            let s1 = min(totalMusicSamples, Int((Double(sliceIdx + 1) * sliceSec * sampleRate).rounded()))
            let segLen = max(1, s1 - s0)
            let ramp = min(14, segLen / 4)

            // Precompute per-tone phase start & glass gain
            let toneParams: [(hz: Double, weight: Double, phase0: Double)] = mix.tones.map { tone in
                let bucket = Int((tone.hz / 12.0).rounded())
                let p0 = phaseTable[bucket] ?? 0.0
                let gain = glassProfile.responseGain(at: tone.hz)
                return (tone.hz, tone.amp * gain, p0)
            }

            let gaussAmp = min(0.65, mix.baseGaussianAmp)
            let toneScale = max(0.0, 1.0 - gaussAmp)

            for i in s0..<s1 {
                let localIdx = i - s0
                let localT = Double(localIdx) / sampleRate
                var env = 1.0
                if localIdx < ramp { env = Double(localIdx) / Double(max(1, ramp)) }
                else if localIdx >= segLen - ramp { env = Double(segLen - 1 - localIdx) / Double(max(1, ramp)) }

                var acc = 0.0
                for tp in toneParams {
                    acc += tp.weight * sin(tp.phase0 + 2.0 * Double.pi * tp.hz * localT)
                }
                acc *= toneScale

                if gaussAmp > 0.001 {
                    // Acoustic equivalent of the Force Touch Gaussian base impulse (~140 Hz mechanical thump)
                    let center = 0.0016
                    let gEnv = exp(-pow((localT - center) / 0.0012, 2))
                    acc += gaussAmp * 0.85 * gEnv * sin(2.0 * Double.pi * 145.0 * localT)
                }

                let shaped = tanh(acc * mix.safeLevel * 1.45) * 0.92
                musicSamples[i] = Float(shaped * env)
            }

            // Advance phase table for smooth tone continuity across 4 ms boundaries
            let segDur = Double(segLen) / sampleRate
            for tp in toneParams {
                let bucket = Int((tp.hz / 12.0).rounded())
                let nextPhase = (tp.phase0 + 2.0 * Double.pi * tp.hz * segDur)
                    .truncatingRemainder(dividingBy: 2.0 * Double.pi)
                phaseTable[bucket] = nextPhase
            }
        }

        let allSamples = leadSamples + musicSamples
        return OfflineRenderResult(
            samples: allSamples,
            schedule: schedule,
            telemetry: governor.telemetry(),
            syncClapLeadSec: syncLeadSec,
            voiceLeadSec: voiceLeadSec
        )
    }

    /// Writes standard 44.1 kHz 16-bit signed PCM mono RIFF/WAVE without external dependencies.
    static func writeMonoWav16(samples: [Float], sampleRate: UInt32 = 44100, to path: String) throws {
        let numSamples = samples.count
        let dataBytes = UInt32(numSamples * 2)
        let riffSize = UInt32(36) + dataBytes
        let byteRate = sampleRate * 2

        var data = Data(capacity: 44 + Int(dataBytes))
        func appendASCII(_ s: String) { data.append(contentsOf: s.utf8) }
        func appendLE32(_ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        func appendLE16(_ v: UInt16) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }

        appendASCII("RIFF")
        appendLE32(riffSize)
        appendASCII("WAVE")
        appendASCII("fmt ")
        appendLE32(16)          // PCM chunk size
        appendLE16(1)           // PCM format
        appendLE16(1)           // Mono
        appendLE32(sampleRate)
        appendLE32(byteRate)
        appendLE16(2)           // Block align
        appendLE16(16)          // Bits per sample
        appendASCII("data")
        appendLE32(dataBytes)

        for sample in samples {
            let clamped = max(-1.0, min(1.0, sample))
            let i16 = Int16((clamped * 32767.0).rounded())
            var le = i16.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }

        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    /// Plays the rendered acoustic twin live through CoreAudio (`AVAudioEngine`) while animating
    /// the TUI or console on the exact same `HighResClock` timeline (zero haptic actuation!).
    static func playPreview(
        score: Score,
        glassProfile: GlassProfile,
        applyGlassRetune: Bool,
        cliMaxAmp: Double,
        includeVoice: Bool,
        slateSeconds: Int,
        syncClap: Bool,
        useTui: Bool
    ) throws -> ThermalTelemetry {
        let rendered = render(
            score: score,
            glassProfile: glassProfile,
            applyGlassRetune: applyGlassRetune,
            cliMaxAmp: cliMaxAmp,
            includeVoice: includeVoice,
            includeSyncClap: syncClap
        )

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rendered.samples.count)) else {
            throw ScoreLoadError.invalid("Failed to allocate AVAudioPCMBuffer for preview playback.")
        }
        pcm.frameLength = AVAudioFrameCount(rendered.samples.count)
        if let ch = pcm.floatChannelData?[0] {
            for idx in 0..<rendered.samples.count {
                ch[idx] = rendered.samples[idx]
            }
        }

        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.prepare()
        try engine.start()
        defer {
            player.stop()
            engine.stop()
        }

        let clock = HighResClock()
        let store = LiveStateStore()
        store.update {
            $0.mode = .preview
            $0.title = score.meta.title
            $0.style = score.meta.style
            $0.bpm = score.timing.bpm
            $0.totalBars = score.timing.totalBars
            $0.pvcHz = rendered.schedule.pvcHz
            $0.thermalHardCap = min(max(score.safety.maxRollingDuty5s, 0.10), 0.60)
            $0.totalDuration = rendered.schedule.totalDuration
        }

        let tui: DrumTUI? = (useTui && DrumTUI.isInteractiveTerminal) ? DrumTUI(store: store, clock: clock) : nil
        tui?.start()
        defer { tui?.stop() }

        // Optional camera slate countdown before playback
        runSlateCountdown(seconds: slateSeconds, clock: clock, store: store, plain: tui == nil)
        if gStopRequested { return rendered.telemetry }

        player.scheduleBuffer(pcm, at: nil, options: [], completionHandler: nil)
        player.play()

        let startTicks = mach_absolute_time()
        let musicOffset = rendered.syncClapLeadSec + rendered.voiceLeadSec

        if syncClap {
            let nowSec = clock.nowSeconds()
            store.update { $0.syncClapFlashUntil = nowSec + 0.14 }
            if tui == nil { print("  [SYNC CLAP] t=0.000s") }
            clock.waitUntil(startTicks + clock.ticks(forSeconds: rendered.syncClapLeadSec))
        }

        if rendered.voiceLeadSec > 0.01 && !gStopRequested {
            store.update {
                $0.voiceActive = true
                $0.voiceCaption = score.voiceIntro.text
                $0.sectionLabel = "COLD OPEN · TRACKPAD VOICE"
            }
            if tui == nil { print("  [VOICE] \"\(score.voiceIntro.text)\"") }
            clock.waitUntil(startTicks + clock.ticks(forSeconds: musicOffset))
            store.update { $0.voiceActive = false }
        }

        // Walk the music timeline in sync with audio playback so TUI pads & thermal bar stay accurate
        let governorMirror = ThermalGovernor(safety: score.safety, cliMaxAmp: cliMaxAmp)
        let sliceSec = ThermalGovernor.sliceMs / 1000.0
        let totalSlices = Int(ceil(rendered.schedule.totalDuration / sliceSec))
        var rng = SplitMix64(seed: 0x5EED_B10E_D204_1234)
        var nextHitIdx = 0
        var activeHits: [ScheduledHit] = []
        var lastPrintedSection = ""
        let musicStartTicks = startTicks + clock.ticks(forSeconds: musicOffset)

        for sliceIdx in 0..<totalSlices {
            if gStopRequested { break }
            let t = Double(sliceIdx) * sliceSec
            let nowWall = clock.nowSeconds()
            var triggered: [ScheduledHit] = []
            while nextHitIdx < rendered.schedule.hits.count && rendered.schedule.hits[nextHitIdx].time <= t + 0.0002 {
                let hit = rendered.schedule.hits[nextHitIdx]
                activeHits.append(hit)
                triggered.append(hit)
                nextHitIdx += 1
            }
            activeHits.removeAll { t >= $0.endTime }

            let mix = mixSlice(at: t, activeHits: activeHits, pvcHz: rendered.schedule.pvcHz, governor: governorMirror, rng: &rng)
            updatePerformanceUI(
                t: t,
                nowWall: nowWall,
                score: score,
                schedule: rendered.schedule,
                mix: mix,
                triggered: triggered,
                governor: governorMirror,
                actuations: governorMirror.activeSlices,
                store: store,
                plain: tui == nil,
                lastPrintedSection: &lastPrintedSection
            )

            clock.waitUntil(musicStartTicks + clock.ticks(forSeconds: t + sliceSec))
        }

        if !gStopRequested {
            clock.sleepInterruptible(0.12)
        }

        return rendered.telemetry
    }
}

// MARK: - Live Haptic Performance Runner

func runSlateCountdown(seconds: Int, clock: HighResClock, store: LiveStateStore, plain: Bool) {
    guard seconds > 0 else { return }
    for rem in stride(from: seconds, through: 1, by: -1) {
        if gStopRequested { break }
        store.update { $0.slateRemaining = rem }
        if plain { print("  [SLATE] \(rem)...") }
        clock.sleepInterruptible(1.0)
    }
    store.update { $0.slateRemaining = 0 }
}

func updatePerformanceUI(
    t: Double,
    nowWall: Double,
    score: Score,
    schedule: CompiledSchedule,
    mix: SliceMixResult,
    triggered: [ScheduledHit],
    governor: ThermalGovernor,
    actuations: Int,
    store: LiveStateStore,
    plain: Bool,
    lastPrintedSection: inout String
) {
    let barSec = score.timing.barSeconds
    let s16 = score.timing.sixteenthSeconds
    let isCountIn = t < schedule.countInDuration
    let musicT = max(0.0, t - schedule.countInDuration)
    let currentBar = isCountIn ? 0 : min(score.timing.totalBars, Int(floor(musicT / barSec)) + 1)
    let barFrac = isCountIn ? t.truncatingRemainder(dividingBy: barSec) : musicT.truncatingRemainder(dividingBy: barSec)
    let sixteenth = min(15, max(0, Int(floor(barFrac / s16))))
    let beat = (sixteenth / 4) + 1

    let sec = isCountIn ? nil : sectionForBar(max(1, currentBar), in: score)
    let secLabel = isCountIn ? "COUNT-IN" : (sec?.label ?? score.meta.title)
    let secType = isCountIn ? "intro" : (sec?.type ?? "groove")
    let secFeel = isCountIn ? "count_in" : (sec?.drumFeel ?? "")
    let secEnergy = isCountIn ? 3 : (sec?.energy ?? 3)
    let notes = isCountIn ? "Four rimshot clicks — hands off the trackpad." : (sec?.directorNotes ?? score.meta.directorNotes)

    if plain && secLabel != lastPrintedSection {
        lastPrintedSection = secLabel
        let paddedLabel = secLabel.padding(toLength: 26, withPad: " ", startingAt: 0)
        print(
            String(format: "  [BAR %02d] ", currentBar)
            + paddedLabel
            + String(format: " (energy %d · thermal %.2f)  ", secEnergy, governor.rollingLoad)
            + notes
        )
    }

    store.update { s in
        s.currentBar = max(1, currentBar)
        s.currentBeat = beat
        s.currentSixteenth = sixteenth
        s.sectionLabel = secLabel
        s.sectionType = secType
        s.sectionFeel = secFeel
        s.sectionEnergy = secEnergy
        s.directorNotes = notes
        s.elapsed = t
        s.rollingThermal = governor.rollingLoad
        s.thermalStatus = governor.status
        s.actuations = actuations
        if mix.safeLevel > 0.002 {
            s.activeHz = mix.dominantHz
            s.activeLevel = mix.safeLevel
            s.lastActuationAt = nowWall
        }
        for hit in triggered {
            s.lastHitTime[hit.voice] = nowWall
            s.lastHitVel[hit.voice] = hit.vel
            if hit.voice == .bell {
                s.lastBellHz = hit.hzOverride ?? 880.0
            }
        }
    }
}

struct LiveRunResult {
    let telemetry: ThermalTelemetry
    let actuations: Int
    let isBuiltIn: Bool
    let avgActuateMs: Double
    let maxActuateMs: Double
    let effectiveSliceMs: Double
    let actualDurationSeconds: Double
    let scoreDurationSeconds: Double
}

func runLiveHapticSolo(
    score: Score,
    glassProfile: GlassProfile,
    applyGlassRetune: Bool,
    preferExternal: Bool,
    cliMaxAmp: Double,
    cliSliceMs: Double?,
    includeVoice: Bool,
    slateSeconds: Int,
    syncClap: Bool,
    requireMuted: Bool,
    useTui: Bool
) throws -> LiveRunResult {
    if requireMuted {
        if speakersMuted() != true {
            throw ScoreLoadError.invalid(
                "--require-muted was set, but macOS speakers are NOT muted. Mute system volume and retry."
            )
        }
    }

    let schedule = compileSchedule(score: score, glassProfile: glassProfile, applyGlassRetune: applyGlassRetune)
    let governor = ThermalGovernor(safety: score.safety, cliMaxAmp: cliMaxAmp)

    // Pre-render voice intro BEFORE opening the TUI / motor so timing starts crisp!
    var voiceFrames: [FormantFrame] = []
    if includeVoice && score.voiceIntro.enabled && !score.voiceIntro.text.isEmpty {
        voiceFrames = FormantVoiceSynth.renderFrames(text: score.voiceIntro.text, voice: score.voiceIntro.voice)
    }

    let motor = try HapticMotor(preferExternal: preferExternal)
    defer { motor.close() }

    // Default pacing: 4 ms for built-in SPI Force Touch trackpad, 16 ms for external Bluetooth/USB Magic Trackpad.
    let baseSliceMs: Double = cliSliceMs ?? (motor.isBuiltIn ? 4.0 : 16.0)
    let baseSliceSec = baseSliceMs / 1000.0

    let clock = HighResClock()
    let store = LiveStateStore()
    store.update {
        $0.mode = .haptic
        $0.title = score.meta.title
        $0.style = score.meta.style
        $0.bpm = score.timing.bpm
        $0.totalBars = score.timing.totalBars
        $0.pvcHz = schedule.pvcHz
        $0.externalTrackpad = !motor.isBuiltIn
        $0.speakersMuted = speakersMuted()
        $0.thermalHardCap = governor.hardCap
        $0.totalDuration = schedule.totalDuration
    }

    let tui: DrumTUI? = (useTui && DrumTUI.isInteractiveTerminal) ? DrumTUI(store: store, clock: clock) : nil
    tui?.start()
    defer { tui?.stop() }

    pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0)

    func makeResult(actualDuration: Double, sliceMs: Double) -> LiveRunResult {
        LiveRunResult(
            telemetry: governor.telemetry(),
            actuations: motor.actuationCount,
            isBuiltIn: motor.isBuiltIn,
            avgActuateMs: motor.avgActuateMs,
            maxActuateMs: motor.maxActuateMs,
            effectiveSliceMs: sliceMs,
            actualDurationSeconds: actualDuration,
            scoreDurationSeconds: schedule.totalDuration
        )
    }

    // 1. Optional camera slate countdown
    runSlateCountdown(seconds: slateSeconds, clock: clock, store: store, plain: tui == nil)
    if gStopRequested { return makeResult(actualDuration: 0.0, sliceMs: baseSliceMs) }

    // 2. Optional sync clap (single crisp rimshot spike + white TUI flash at t=0)
    if syncClap {
        let nowWall = clock.nowSeconds()
        store.update { $0.syncClapFlashUntil = nowWall + 0.14 }
        if tui == nil { print("  [SYNC CLAP] t=0.000s") }
        let clapLevel = min(0.75, governor.ampCeiling)
        let clapTones = [
            ToneComponent(hz: 940.0, amp: 0.82),
            ToneComponent(hz: 940.0 * 1.83, amp: 0.58),
        ]
        motor.actuate(tones: clapTones, baseGaussianAmp: 0.50, ms: 24.0, level: clapLevel)
        clock.sleepInterruptible(0.45)
    }
    if gStopRequested { return makeResult(actualDuration: 0.0, sliceMs: baseSliceMs) }

    // 3. Optional 2-second deadpan trackpad voice cold open
    if !voiceFrames.isEmpty {
        if tui == nil { print("  [VOICE] \"\(score.voiceIntro.text)\"") }
        FormantVoiceSynth.playLive(
            frames: voiceFrames,
            text: score.voiceIntro.text,
            safeAmpCap: score.voiceIntro.amp,
            motor: motor,
            governor: governor,
            clock: clock,
            store: store,
            baseSliceMs: baseSliceMs
        )
    }
    if gStopRequested { return makeResult(actualDuration: 0.0, sliceMs: baseSliceMs) }

    // 4. Main wall-clock-locked adaptive haptic drum & PVC-pipe solo loop
    var rng = SplitMix64(seed: 0x5EED_B10E_D204_1234)
    var nextHitIdx = 0
    var activeHits: [ScheduledHit] = []
    var lastPrintedSection = ""
    let startTicks = mach_absolute_time()
    var lastThermalTime = 0.0
    var lastEffectiveSliceMs = baseSliceMs

    while !gStopRequested {
        let t = clock.elapsedSeconds(since: startTicks)
        if t >= schedule.totalDuration { break }
        let nowWall = clock.nowSeconds()

        // Keep 5.0 s thermal window synchronized across any rest gap or Bluetooth HID stall
        let idleGap = t - lastThermalTime
        if idleGap >= 0.004 {
            governor.advanceSilence(durationSeconds: idleGap)
            lastThermalTime = t
        }

        // Adapt slice period dynamically to measured synchronous HID actuation latency
        let adaptiveSliceSec = max(baseSliceSec, min(0.032, (motor.ewmaActuateMs * 1.20) / 1000.0))
        let effectiveSliceMs = adaptiveSliceSec * 1000.0
        lastEffectiveSliceMs = effectiveSliceMs

        var triggered: [ScheduledHit] = []
        while nextHitIdx < schedule.hits.count && schedule.hits[nextHitIdx].time <= t + 0.0005 {
            let hit = schedule.hits[nextHitIdx]
            activeHits.append(hit)
            triggered.append(hit)
            nextHitIdx += 1
        }
        activeHits.removeAll { t >= $0.endTime }

        let nextHitTime = nextHitIdx < schedule.hits.count ? schedule.hits[nextHitIdx].time : schedule.totalDuration

        // Smooth sustained PVC/cymbal phrasing at wider external HID slices while keeping sharp transients crisp
        let hasFreshTransient = activeHits.contains { hit in
            let age = t - hit.time
            if age < 0.024 {
                switch hit.voice {
                case .kick, .subKick, .snare, .rimshot, .tomHigh, .tomMid, .tomFloor, .clap:
                    return true
                default:
                    return false
                }
            }
            return false
        }
        let rawHwMs: Double
        if !hasFreshTransient && nextHitTime > t + adaptiveSliceSec {
            let spanToNextMs = (nextHitTime - t) * 1000.0
            rawHwMs = min(26.0, min(effectiveSliceMs * 1.15, max(effectiveSliceMs, spanToNextMs)))
        } else {
            rawHwMs = effectiveSliceMs
        }
        let hwDurationMs = max(4.0, min(26.0, rawHwMs))
        let minGapSec = max(0.0035, min(adaptiveSliceSec * 0.75, (motor.ewmaActuateMs * 1.05) / 1000.0))
        let targetTime: Double
        if activeHits.isEmpty {
            targetTime = min(schedule.totalDuration, min(nextHitTime, t + 0.030))
        } else {
            let stepTarget = t + adaptiveSliceSec
            if nextHitTime > t + minGapSec && nextHitTime < stepTarget {
                targetTime = nextHitTime
            } else {
                targetTime = min(schedule.totalDuration, stepTarget)
            }
        }
        let sliceThermalSec = max(0.004, targetTime - t)
        let onsetTimes = triggered.map(\.time)

        let mix = mixSlice(
            at: t,
            activeHits: activeHits,
            pvcHz: schedule.pvcHz,
            governor: governor,
            rng: &rng,
            durationSeconds: sliceThermalSec,
            onsetTimes: onsetTimes
        )
        lastThermalTime = t + sliceThermalSec

        if mix.safeLevel > 0.002 {
            motor.actuate(
                tones: mix.tones,
                baseGaussianAmp: mix.baseGaussianAmp,
                ms: hwDurationMs,
                level: mix.safeLevel
            )
        }

        updatePerformanceUI(
            t: t,
            nowWall: nowWall,
            score: score,
            schedule: schedule,
            mix: mix,
            triggered: triggered,
            governor: governor,
            actuations: motor.actuationCount,
            store: store,
            plain: tui == nil,
            lastPrintedSection: &lastPrintedSection
        )

        clock.waitUntil(startTicks + clock.ticks(forSeconds: targetTime))
    }

    let actualDuration = clock.elapsedSeconds(since: startTicks)
    return makeResult(actualDuration: actualDuration, sliceMs: lastEffectiveSliceMs)
}
