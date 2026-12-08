import AVFoundation
import Darwin
import Foundation

// MARK: - Glass Resonance Calibrator (`calibrate` subcommand)

final class GlassCalibrator {
    /// 32 logarithmically-spaced probe frequencies across 120 Hz – 3600 Hz.
    static func probeFrequencies() -> [Double] {
        let count = 32
        let fMin = 120.0
        let fMax = 3600.0
        return (0..<count).map { i in
            let frac = Double(i) / Double(count - 1)
            return (fMin * pow(fMax / fMin, frac) * 10.0).rounded() / 10.0
        }
    }

    /// Single-bin Goertzel magnitude normalized by sample count.
    static func goertzelMagnitude(samples: [Float], targetHz: Double, sampleRate: Double) -> Double {
        let n = samples.count
        guard n > 0, sampleRate > 0 else { return 0.0 }
        let omega = 2.0 * Double.pi * targetHz / sampleRate
        let coeff = 2.0 * cos(omega)
        var q0 = 0.0, q1 = 0.0, q2 = 0.0
        // Apply Hann window to suppress spectral leakage across adjacent bands.
        let denom = Double(max(1, n - 1))
        for i in 0..<n {
            let win = 0.5 * (1.0 - cos(2.0 * Double.pi * Double(i) / denom))
            q0 = coeff * q1 - q2 + Double(samples[i]) * win
            q2 = q1
            q1 = q0
        }
        let magSq = q1 * q1 + q2 * q2 - q1 * q2 * coeff
        return sqrt(max(0.0, magSq)) / Double(n)
    }

    /// Evaluates Goertzel across targetHz and ±1.8% offsets to tolerate >1.6 kHz actuator
    /// frequency quantization (~24000/n Hz steps discovered by nospeaker's glassmap).
    static func peakGoertzelMagnitude(samples: [Float], targetHz: Double, sampleRate: Double) -> Double {
        let offsets = [0.982, 0.991, 1.0, 1.009, 1.018]
        var best = 0.0
        for mult in offsets {
            let m = goertzelMagnitude(samples: samples, targetHz: targetHz * mult, sampleRate: sampleRate)
            if m > best { best = m }
        }
        return best
    }

    /// Runs the 10-second gentle stepped calibration sweep and writes `glass_profile.json`.
    static func run(outPath: String, preferExternal: Bool, rawAmp: Double) throws -> GlassProfile {
        let amp = min(0.55, max(0.15, rawAmp))
        let freqs = probeFrequencies()

        print("")
        print("  TRACKPAD GLASS CALIBRATION  (gentle sweep, 120 – 3600 Hz)")
        print("  ---------------------------------------------------------")
        print(String(format: "  probes: %d steps · 140 ms on / 120 ms cool gap · amp %.2f", freqs.count, amp))
        print("  tip: place MacBook on a hard desk, keep hands OFF the glass, quiet room.")
        print("")

        let motor = try HapticMotor(preferExternal: preferExternal)
        defer { motor.close() }

        let audioEngine = AVAudioEngine()
        let inputNode = audioEngine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0 && inputFormat.channelCount > 0 else {
            throw ScoreLoadError.unreadable(
                "Built-in microphone input unavailable (sampleRate=0). Grant Microphone access to your Terminal app in System Settings > Privacy & Security > Microphone."
            )
        }
        let sampleRate = inputFormat.sampleRate

        let captureLock = NSLock()
        var capturing = false
        var captured: [Float] = []

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { buffer, _ in
            captureLock.lock()
            let active = capturing
            captureLock.unlock()
            guard active, let ch = buffer.floatChannelData?[0] else { return }
            let count = Int(buffer.frameLength)
            let chunk = Array(UnsafeBufferPointer(start: ch, count: count))
            captureLock.lock()
            captured.append(contentsOf: chunk)
            captureLock.unlock()
        }

        audioEngine.prepare()
        try audioEngine.start()
        defer {
            inputNode.removeTap(onBus: 0)
            audioEngine.stop()
        }

        let clock = HighResClock()
        pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0)

        // 1. Measure 0.5 s ambient noise floor
        print("  measuring room noise floor (0.5 s)...")
        captureLock.lock()
        captured.removeAll(keepingCapacity: true)
        capturing = true
        captureLock.unlock()
        clock.sleepInterruptible(0.50)
        captureLock.lock()
        capturing = false
        let floorSamples = captured
        captureLock.unlock()

        let floorRMS: Double = {
            guard !floorSamples.isEmpty else { return 0.0 }
            let s = floorSamples.reduce(0.0) { $0 + Double($1) * Double($1) }
            return sqrt(s / Double(floorSamples.count))
        }()

        if floorSamples.isEmpty || floorRMS < 1e-8 {
            FileHandle.standardError.write(
                Data("  warning: microphone returned silence — check System Settings > Privacy & Security > Microphone for your terminal app.\n".utf8)
            )
        }

        // Compute per-frequency ambient bin floor for cleaner SNR dB
        var responses: [FrequencyResponsePoint] = []
        let toneDurationSec = 0.140
        let coolGapSec = 0.120

        for (idx, hz) in freqs.enumerated() {
            if gStopRequested { break }

            let binFloor = max(
                peakGoertzelMagnitude(samples: floorSamples, targetHz: hz, sampleRate: sampleRate),
                max(floorRMS * 0.08, 1e-7)
            )

            captureLock.lock()
            captured.removeAll(keepingCapacity: true)
            capturing = true
            captureLock.unlock()

            // Drive gentle whole-cycle ~20 ms segments for 140 ms total
            let segStart = mach_absolute_time()
            var t = 0.0
            while t < toneDurationSec && !gStopRequested {
                let seg = max(0.012, min(0.024, max(1.0, (0.020 * hz).rounded()) / hz))
                let dur = min(seg, toneDurationSec - t)
                motor.actuate(tones: [ToneComponent(hz: hz, amp: 1.0)], baseGaussianAmp: 0.0, ms: dur * 1000.0, level: amp)
                t += dur
                clock.waitUntil(segStart + clock.ticks(forSeconds: t))
            }

            // Capture a tiny post-ring tail then stop capture
            clock.sleepInterruptible(0.015)
            captureLock.lock()
            capturing = false
            let samples = captured
            captureLock.unlock()

            // Trim initial 20 ms attack/latency transient if enough samples exist
            let trimSamples = min(samples.count / 4, Int(0.020 * sampleRate))
            let trimmed = trimSamples < samples.count ? Array(samples[trimSamples...]) : samples

            let mag = peakGoertzelMagnitude(samples: trimmed, targetHz: hz, sampleRate: sampleRate)
            let snrDb = max(-6.0, min(48.0, 20.0 * log10(max(mag, 1e-9) / binFloor)))
            let roundedDb = (snrDb * 10.0).rounded() / 10.0
            responses.append(FrequencyResponsePoint(hz: hz, db: roundedDb))

            let barLen = max(0, min(28, Int((roundedDb + 2.0) / 40.0 * 28.0)))
            let bar = String(repeating: "#", count: barLen) + String(repeating: ".", count: 28 - barLen)
            print(String(format: "  [%02d/%02d] %6.1f Hz  %+5.1f dB SNR  ", idx + 1, freqs.count, hz, roundedDb) + "|\(bar)|")

            // Mandatory 120 ms cool gap between steps
            clock.sleepInterruptible(coolGapSec)
        }

        if responses.count < 8 {
            throw ScoreLoadError.invalid("Calibration interrupted before completing sweep.")
        }

        // Normalize response_db relative to the measured peak (peak = 0.0 dB), matching presets/default_glass_profile.json.
        let peakSnr = responses.map(\.db).max() ?? 0.0
        let normalizedResponses = responses.map { pt in
            let rel = max(-24.0, pt.db - peakSnr)
            return FrequencyResponsePoint(hz: pt.hz, db: (rel * 10.0).rounded() / 10.0)
        }

        let (peaks, deadSpots) = detectPeaksAndDeadSpots(normalizedResponses)
        let recommendedPvc = pickRecommendedPvcPitches(responses: normalizedResponses, peaks: peaks, deadSpots: deadSpots)

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        let profile = GlassProfile(
            schemaVersion: "1.0",
            deviceModel: macModelIdentifier(),
            measuredAt: iso.string(from: Date()),
            sweepAmp: amp,
            peaksHz: peaks,
            deadSpotsHz: deadSpots,
            recommendedPvcHz: recommendedPvc,
            responseDb: normalizedResponses
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(profile)
        let outURL = URL(fileURLWithPath: outPath)
        try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: outURL)

        print("")
        print("  calibration saved -> \(outPath)")
        print("  peaks (Hz):       \(peaks.map { String(format: "%.0f", $0) }.joined(separator: ", "))")
        print("  dead spots (Hz):  \(deadSpots.isEmpty ? "none detected" : deadSpots.map { String(format: "%.0f", $0) }.joined(separator: ", "))")
        print("  PVC 6-tube rack:  \(recommendedPvc.map { String(format: "%.1f", $0) }.joined(separator: ", ")) Hz")
        print("")
        return profile
    }

    static func detectPeaksAndDeadSpots(_ points: [FrequencyResponsePoint]) -> (peaks: [Double], deadSpots: [Double]) {
        let dbs = points.map(\.db).sorted()
        let median = dbs[dbs.count / 2]

        var peaks: [Double] = []
        var deadSpots: [Double] = []

        for i in 0..<points.count {
            let p = points[i]
            let prevDb = i > 0 ? points[i - 1].db : p.db - 1.0
            let nextDb = i < points.count - 1 ? points[i + 1].db : p.db - 1.0

            if p.db >= prevDb && p.db >= nextDb && p.db >= median + 2.0 {
                peaks.append(p.hz)
            }
            if p.db <= prevDb && p.db <= nextDb && p.db <= median - 3.5 {
                deadSpots.append(p.hz)
            }
        }

        // Ensure at least the top 4 strongest points appear as peaks if curve is flat
        if peaks.count < 4 {
            let top = points.sorted { $0.db > $1.db }.prefix(6).map(\.hz).sorted()
            peaks = Array(Set(peaks + top)).sorted()
        }
        return (peaks, deadSpots)
    }

    /// Picks 6 ascending musical PVC tube frequencies in 260...1450 Hz by scoring candidate
    /// minor-pentatonic scales against the measured glass response and nudging toward resonant peaks.
    static func pickRecommendedPvcPitches(
        responses: [FrequencyResponsePoint],
        peaks: [Double],
        deadSpots: [Double]
    ) -> [Double] {
        // Minor pentatonic ratios: 1, b3, 4, 5, b7, 8 (octave) -> classic Blue Man Group PVC hook interval set
        let pentatonicSemis: [Double] = [0, 3, 5, 7, 10, 12]
        // Candidate roots spanning C4 (261.63 Hz) through A4 (440 Hz) — octave stays within 260...880 Hz (sweet spot!)
        // plus higher bright roots up to D5 (587.33 -> 1174.66 Hz)
        let candidateRoots: [Double] = [
            261.63, 277.18, 293.66, 311.13, 329.63, 349.23, 369.99, 392.00, 415.30, 440.00, 493.88, 523.25, 587.33
        ]

        func interpDb(_ hz: Double) -> Double {
            guard let first = responses.first, let last = responses.last else { return 20.0 }
            if hz <= first.hz { return first.db }
            if hz >= last.hz { return last.db }
            for i in 0..<(responses.count - 1) {
                let a = responses[i], b = responses[i + 1]
                if hz >= a.hz && hz <= b.hz {
                    let u = (hz - a.hz) / max(1e-6, b.hz - a.hz)
                    return a.db + (b.db - a.db) * u
                }
            }
            return last.db
        }

        var bestScale = PvcTuningConfig.defaultTubesHz
        var bestScore = -1e9

        for root in candidateRoots {
            let notes = pentatonicSemis.map { semi in
                root * pow(2.0, semi / 12.0)
            }
            guard let lowNote = notes.first, let highNote = notes.last,
                  lowNote >= 260.0 && highNote <= 1450.0 else { continue }

            var score = 0.0
            for f in notes {
                score += interpDb(f)
                if let nearDead = deadSpots.min(by: { abs($0 - f) < abs($1 - f) }),
                   abs(nearDead - f) / f < 0.05 {
                    score -= 8.0
                }
                if let nearPeak = peaks.min(by: { abs($0 - f) < abs($1 - f) }),
                   abs(nearPeak - f) / f < 0.05 {
                    score += 3.5
                }
            }
            if score > bestScore {
                bestScore = score
                bestScale = notes
            }
        }

        // Lightly nudge individual tubes up to ±2.5% toward a nearby resonant peak
        return bestScale.map { f in
            var tuned = f
            if let nearPeak = peaks.min(by: { abs($0 - f) < abs($1 - f) }),
               abs(nearPeak - f) / f <= 0.04 {
                tuned = f * 0.65 + nearPeak * 0.35
            }
            return (min(1450.0, max(260.0, tuned)) * 100.0).rounded() / 100.0
        }
    }
}
