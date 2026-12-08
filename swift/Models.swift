import Foundation

// MARK: - Voice & Rudiment Enums

enum VoiceID: String, Codable, CaseIterable {
    // 12 Percussion voices
    case kick
    case subKick = "sub_kick"
    case snare
    case rimshot
    case hatClosed = "hat_closed"
    case hatOpen = "hat_open"
    case crash
    case clap
    case tomHigh = "tom_high"
    case tomMid = "tom_mid"
    case tomFloor = "tom_floor"
    case cowbell

    // 6 Blue Man Group pitched PVC tubes
    case pvc1 = "pvc_1"
    case pvc2 = "pvc_2"
    case pvc3 = "pvc_3"
    case pvc4 = "pvc_4"
    case pvc5 = "pvc_5"
    case pvc6 = "pvc_6"

    // Crystalline tubular bell / carillon chime
    case bell

    var isPVC: Bool { pvcIndex != nil }
    var isBell: Bool { self == .bell }

    var pvcIndex: Int? {
        switch self {
        case .pvc1: return 0
        case .pvc2: return 1
        case .pvc3: return 2
        case .pvc4: return 3
        case .pvc5: return 4
        case .pvc6: return 5
        default: return nil
        }
    }

    var shortLabel: String {
        switch self {
        case .kick:      return "KICK"
        case .subKick:   return "SUB"
        case .snare:     return "SNR"
        case .rimshot:   return "RIM"
        case .hatClosed: return "CHH"
        case .hatOpen:   return "OHH"
        case .crash:     return "CRSH"
        case .clap:      return "CLAP"
        case .tomHigh:   return "HI-T"
        case .tomMid:    return "MD-T"
        case .tomFloor:  return "FL-T"
        case .cowbell:   return "COW"
        case .pvc1:      return "PVC1"
        case .pvc2:      return "PVC2"
        case .pvc3:      return "PVC3"
        case .pvc4:      return "PVC4"
        case .pvc5:      return "PVC5"
        case .pvc6:      return "PVC6"
        case .bell:      return "BELL"
        }
    }

    static var percussionVoices: [VoiceID] {
        [.kick, .subKick, .snare, .rimshot, .hatClosed, .hatOpen,
         .crash, .clap, .tomHigh, .tomMid, .tomFloor, .cowbell]
    }

    static var pvcVoices: [VoiceID] {
        [.pvc1, .pvc2, .pvc3, .pvc4, .pvc5, .pvc6]
    }

    static var bellVoices: [VoiceID] {
        [.bell]
    }
}

enum RudimentKind: String, Codable, CaseIterable {
    case single
    case flam
    case drag
    case buzz
    case double
}

// MARK: - Score JSON Schema (v1.0)

struct Score: Codable {
    let schemaVersion: String
    let meta: ScoreMeta
    let timing: TimingConfig
    let safety: SafetyConfig
    let voiceIntro: VoiceIntroConfig
    let pvcTuning: PvcTuningConfig
    let structure: [StructureSection]
    let hookBars: [Int]
    let patterns: [String: PatternDef]
    let arrangement: [ArrangementEntry]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case meta
        case timing
        case safety
        case voiceIntro = "voice_intro"
        case pvcTuning = "pvc_tuning"
        case structure
        case hookBars = "hook_bars"
        case patterns
        case arrangement
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(String.self, forKey: .schemaVersion) ?? "1.0"
        meta = try c.decode(ScoreMeta.self, forKey: .meta)
        timing = try c.decode(TimingConfig.self, forKey: .timing)
        safety = try c.decodeIfPresent(SafetyConfig.self, forKey: .safety) ?? SafetyConfig()
        voiceIntro = try c.decodeIfPresent(VoiceIntroConfig.self, forKey: .voiceIntro) ?? VoiceIntroConfig()
        pvcTuning = try c.decodeIfPresent(PvcTuningConfig.self, forKey: .pvcTuning) ?? PvcTuningConfig()
        structure = try c.decode([StructureSection].self, forKey: .structure)
        hookBars = try c.decodeIfPresent([Int].self, forKey: .hookBars) ?? []
        patterns = try c.decode([String: PatternDef].self, forKey: .patterns)
        arrangement = try c.decode([ArrangementEntry].self, forKey: .arrangement)
    }
}

struct ScoreMeta: Codable {
    let slug: String
    let title: String
    let style: String
    let description: String
    let directorNotes: String

    enum CodingKeys: String, CodingKey {
        case slug, title, style, description
        case directorNotes = "director_notes"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        slug = try c.decodeIfPresent(String.self, forKey: .slug) ?? "untitled"
        title = try c.decode(String.self, forKey: .title)
        style = try c.decodeIfPresent(String.self, forKey: .style) ?? ""
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        directorNotes = try c.decodeIfPresent(String.self, forKey: .directorNotes) ?? ""
    }
}

struct TimingConfig: Codable {
    let bpm: Double
    let timeSignature: String
    let swing: Double
    let countInBars: Int
    let totalBars: Int

    enum CodingKeys: String, CodingKey {
        case bpm
        case timeSignature = "time_signature"
        case swing
        case countInBars = "count_in_bars"
        case totalBars = "total_bars"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bpm = try c.decode(Double.self, forKey: .bpm)
        timeSignature = try c.decodeIfPresent(String.self, forKey: .timeSignature) ?? "4/4"
        swing = try c.decodeIfPresent(Double.self, forKey: .swing) ?? 0.0
        countInBars = try c.decodeIfPresent(Int.self, forKey: .countInBars) ?? 0
        totalBars = try c.decode(Int.self, forKey: .totalBars)
    }

    var sixteenthSeconds: Double { 15.0 / bpm }
    var barSeconds: Double { 16.0 * sixteenthSeconds }
    var totalDurationSeconds: Double { Double(countInBars + totalBars) * barSeconds }
}

struct SafetyConfig: Codable {
    let maxAmp: Double
    let maxDurationSeconds: Double
    let maxRollingDuty5s: Double

    enum CodingKeys: String, CodingKey {
        case maxAmp = "max_amp"
        case maxDurationSeconds = "max_duration_seconds"
        case maxRollingDuty5s = "max_rolling_duty_5s"
    }

    init(maxAmp: Double = 0.75, maxDurationSeconds: Double = 60.0, maxRollingDuty5s: Double = 0.55) {
        self.maxAmp = maxAmp
        self.maxDurationSeconds = maxDurationSeconds
        self.maxRollingDuty5s = maxRollingDuty5s
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        maxAmp = try c.decodeIfPresent(Double.self, forKey: .maxAmp) ?? 0.75
        maxDurationSeconds = try c.decodeIfPresent(Double.self, forKey: .maxDurationSeconds) ?? 60.0
        maxRollingDuty5s = try c.decodeIfPresent(Double.self, forKey: .maxRollingDuty5s) ?? 0.55
    }
}

struct VoiceIntroConfig: Codable {
    let enabled: Bool
    let text: String
    let voice: String
    let amp: Double

    enum CodingKeys: String, CodingKey {
        case enabled, text, voice, amp
    }

    init(enabled: Bool = false, text: String = "", voice: String = "Zarvox", amp: Double = 0.62) {
        self.enabled = enabled
        self.text = text
        self.voice = voice
        self.amp = amp
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        voice = try c.decodeIfPresent(String.self, forKey: .voice) ?? "Zarvox"
        amp = try c.decodeIfPresent(Double.self, forKey: .amp) ?? 0.62
    }
}

struct PvcTuningConfig: Codable {
    static let defaultTubesHz: [Double] = [293.66, 349.23, 392.00, 440.00, 523.25, 587.33]

    let scaleName: String
    let tubesHz: [Double]

    enum CodingKeys: String, CodingKey {
        case scaleName = "scale_name"
        case tubesHz = "tubes_hz"
    }

    init(scaleName: String = "D minor pentatonic", tubesHz: [Double] = PvcTuningConfig.defaultTubesHz) {
        self.scaleName = scaleName
        self.tubesHz = tubesHz
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        scaleName = try c.decodeIfPresent(String.self, forKey: .scaleName) ?? "D minor pentatonic"
        let raw = try c.decodeIfPresent([Double].self, forKey: .tubesHz) ?? PvcTuningConfig.defaultTubesHz
        tubesHz = raw.count == 6 ? raw : PvcTuningConfig.defaultTubesHz
    }
}

struct StructureSection: Codable {
    let barStart: Int
    let barEnd: Int
    let type: String
    let label: String
    let drumFeel: String
    let energy: Int
    let directorNotes: String

    enum CodingKeys: String, CodingKey {
        case barStart = "bar_start"
        case barEnd = "bar_end"
        case type
        case label
        case drumFeel = "drum_feel"
        case energy
        case directorNotes = "director_notes"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        barStart = try c.decode(Int.self, forKey: .barStart)
        barEnd = try c.decode(Int.self, forKey: .barEnd)
        type = try c.decode(String.self, forKey: .type)
        label = try c.decode(String.self, forKey: .label)
        drumFeel = try c.decodeIfPresent(String.self, forKey: .drumFeel) ?? "backbeat"
        energy = try c.decode(Int.self, forKey: .energy)
        directorNotes = try c.decodeIfPresent(String.self, forKey: .directorNotes) ?? ""
    }
}

struct PatternDef: Codable {
    let bars: Int
    let hits: [HitDef]
}

struct HitDef: Codable {
    let step: Double
    let voice: VoiceID
    let vel: Double
    let rudiment: RudimentKind
    let durMs: Double?
    let hz: Double?

    enum CodingKeys: String, CodingKey {
        case step, voice, vel, rudiment
        case durMs = "dur_ms"
        case hz
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        step = try c.decode(Double.self, forKey: .step)
        voice = try c.decode(VoiceID.self, forKey: .voice)
        vel = try c.decode(Double.self, forKey: .vel)
        rudiment = try c.decodeIfPresent(RudimentKind.self, forKey: .rudiment) ?? .single
        durMs = try c.decodeIfPresent(Double.self, forKey: .durMs)
        hz = try c.decodeIfPresent(Double.self, forKey: .hz)
    }
}

struct ArrangementEntry: Codable {
    let bar: Int
    let pattern: String
    let energyOverride: Int?

    enum CodingKeys: String, CodingKey {
        case bar, pattern
        case energyOverride = "energy_override"
    }
}

// MARK: - Glass Resonance Profile JSON (glass_profile.json)

struct FrequencyResponsePoint: Codable {
    let hz: Double
    let db: Double
}

struct GlassProfile: Codable {
    let schemaVersion: String
    let deviceModel: String
    let measuredAt: String
    let sweepAmp: Double
    let peaksHz: [Double]
    let deadSpotsHz: [Double]
    let recommendedPvcHz: [Double]
    let responseDb: [FrequencyResponsePoint]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case deviceModel = "device_model"
        case measuredAt = "measured_at"
        case sweepAmp = "sweep_amp"
        case peaksHz = "peaks_hz"
        case deadSpotsHz = "dead_spots_hz"
        case recommendedPvcHz = "recommended_pvc_hz"
        case responseDb = "response_db"
    }

    /// Log2-frequency interpolated glass acoustic transfer gain in [0.125, 1.0],
    /// matching tools/render_wav.py GlassResponseEQ 1-to-1.
    func responseGain(at hz: Double) -> Double {
        guard !responseDb.isEmpty, hz > 0 else { return 1.0 }
        let pts = responseDb.filter { $0.hz > 0 }.map { (x: log2($0.hz), db: $0.db) }.sorted { $0.x < $1.x }
        guard let first = pts.first, let last = pts.last else { return 1.0 }
        let refDb = pts.map(\.db).max() ?? 0.0
        let x = log2(hz)
        let db: Double
        if x <= first.x {
            db = first.db
        } else if x >= last.x {
            db = last.db
        } else {
            var interpolated = first.db
            for i in 0..<(pts.count - 1) {
                let a = pts[i], b = pts[i + 1]
                if x >= a.x && x <= b.x {
                    let u = (x - a.x) / max(1e-9, b.x - a.x)
                    interpolated = a.db + (b.db - a.db) * u
                    break
                }
            }
            db = interpolated
        }
        let relDb = max(-18.0, min(0.0, db - refDb))
        return pow(10.0, relDb / 20.0)
    }

    /// Retunes 6 PVC tubes toward measured glass peaks while preserving musical intervals,
    /// matching tools/render_wav.py resolve_pvc_tubes 1-to-1:
    /// - If scale_name is "glass_calibrated" or "auto", use recommended_pvc_hz directly.
    /// - Otherwise check dead spots (+/-4%) first -> nudge +/-3.5% away; else if near a
    ///   peak (+/-4%), pull halfway toward it capped at +/-3.5%.
    func tunedPvcFrequencies(from tuning: PvcTuningConfig) -> [Double] {
        let lowerScale = tuning.scaleName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if (lowerScale == "glass_calibrated" || lowerScale == "auto") && recommendedPvcHz.count == 6 {
            return recommendedPvcHz.map { (min(1800.0, max(180.0, $0)) * 100.0).rounded() / 100.0 }
        }
        return tuning.tubesHz.map { f in
            var tuned = f
            if let nearDead = deadSpotsHz.min(by: { abs(f - $0) / max($0, 1.0) < abs(f - $1) / max($1, 1.0) }),
               abs(f - nearDead) / max(nearDead, 1.0) <= 0.04 {
                let dir = f >= nearDead ? 1.0 : -1.0
                tuned = f * (1.0 + dir * 0.035)
            } else if let nearPeak = peaksHz.min(by: { abs(f - $0) / max($0, 1.0) < abs(f - $1) / max($1, 1.0) }) {
                let rel = (nearPeak - f) / max(f, 1.0)
                if abs(rel) <= 0.04 {
                    let shift = max(-0.035, min(0.035, rel * 0.5))
                    tuned = f * (1.0 + shift)
                }
            }
            return (min(1800.0, max(180.0, tuned)) * 100.0).rounded() / 100.0
        }
    }

    static func builtInDefault() -> GlassProfile {
        let points: [(Double, Double)] = [
            (120.0, -16.8), (138.59, -13.4), (164.81, -11.9), (196.0, -18.6),
            (220.0, -14.2), (246.94, -11.5), (293.66, -8.1), (329.63, -7.4),
            (349.23, -5.6), (392.0, -6.2), (440.0, -5.8), (493.88, -4.9),
            (523.25, -4.1), (587.33, -2.8), (659.25, -4.3), (739.99, -7.9),
            (783.99, -12.4), (880.0, -3.1), (987.77, -1.4), (1046.5, 0.0),
            (1174.66, -0.7), (1318.51, -1.1), (1479.98, -2.4), (1661.22, -3.8),
            (1864.66, -2.9), (1975.53, -1.9), (2217.46, -5.4), (2489.02, -8.8),
            (2637.02, -13.1), (2959.96, -9.2), (3135.96, -12.8), (3520.0, -6.3),
        ]
        return GlassProfile(
            schemaVersion: "1.0",
            deviceModel: "BuiltInDefault",
            measuredAt: "2026-12-08T00:00:00Z",
            sweepAmp: 0.35,
            peaksHz: [349.23, 587.33, 1046.5, 1318.51, 1975.53, 3520.0],
            deadSpotsHz: [196.0, 783.99, 2637.02, 3135.96],
            recommendedPvcHz: PvcTuningConfig.defaultTubesHz,
            responseDb: points.map { FrequencyResponsePoint(hz: $0.0, db: $0.1) }
        )
    }
}

// MARK: - Preset Library Manifest (presets/_manifest.json)

struct PresetManifestEntry: Decodable {
    let slug: String
    let file: String
    let title: String?
    let bpm: Double?
    let style: String?
    let description: String?
    let totalBars: Int?
    let approxDurationSeconds: Double?
    let featured: Bool?

    enum CodingKeys: String, CodingKey {
        case slug, file, title, bpm, style, description, featured
        case totalBars = "total_bars"
        case approxDurationSeconds = "approx_duration_seconds"
    }

    var repoRelativeFile: String {
        file.hasPrefix("presets/") ? file : "presets/\(file)"
    }
}

struct PresetManifest: Decodable {
    let schemaVersion: String?
    let defaultGlassProfile: String?
    let defaultDemoSlug: String?
    let presets: [PresetManifestEntry]

    enum CodingKeys: String, CodingKey {
        case presets
        case schemaVersion = "schema_version"
        case defaultGlassProfile = "default_glass_profile"
        case defaultDemoSlug = "default_demo_slug"
    }
}

func loadPresetManifest() -> PresetManifest? {
    let path = resolveRepoRelativePath("presets/_manifest.json")
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return nil }
    return try? JSONDecoder().decode(PresetManifest.self, from: data)
}

/// Resolves either a direct score JSON path OR a short preset slug (e.g. `carol-of-the-bells`,
/// `silver-bells`) via `presets/_manifest.json` and `presets/<slug>.json`.
func resolveScorePath(_ input: String) -> String {
    let fm = FileManager.default
    if fm.fileExists(atPath: input) { return input }

    let repoRel = resolveRepoRelativePath(input)
    if fm.fileExists(atPath: repoRel) { return repoRel }

    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    let slug = trimmed.hasSuffix(".json") ? String(trimmed.dropLast(5)) : trimmed
    let slugLower = slug.lowercased()

    if let manifest = loadPresetManifest(),
       let match = manifest.presets.first(where: { $0.slug.lowercased() == slugLower }) {
        let candidate = resolveRepoRelativePath(match.repoRelativeFile)
        if fm.fileExists(atPath: candidate) { return candidate }
    }

    let directPreset = resolveRepoRelativePath("presets/\(slug).json")
    if fm.fileExists(atPath: directPreset) { return directPreset }

    return input
}

// MARK: - Loading & Lightweight Validation

enum ScoreLoadError: LocalizedError {
    case unreadable(String)
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .unreadable(let msg): return msg
        case .invalid(let msg): return msg
        }
    }
}

func loadScore(at path: String) throws -> Score {
    let url = URL(fileURLWithPath: path)
    let data: Data
    do {
        data = try Data(contentsOf: url)
    } catch {
        throw ScoreLoadError.unreadable("Could not read score file \(path): \(error.localizedDescription)")
    }
    let score: Score
    do {
        score = try JSONDecoder().decode(Score.self, from: data)
    } catch {
        throw ScoreLoadError.invalid("Invalid score JSON in \(path): \(error)")
    }
    try validateScoreBasic(score)
    return score
}

func resolveRepoRelativePath(_ relPath: String) -> String {
    let fm = FileManager.default
    if fm.fileExists(atPath: relPath) { return relPath }
    let exeDir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
    let besideExe = exeDir.appendingPathComponent(relPath).path
    if fm.fileExists(atPath: besideExe) { return besideExe }
    return relPath
}

func loadGlassProfile(at path: String?) -> (profile: GlassProfile, sourceLabel: String) {
    let candidates: [(String, String)]
    if let path {
        candidates = [(path, path)]
    } else {
        candidates = [
            (resolveRepoRelativePath("glass_profile.json"), "glass_profile.json"),
            (resolveRepoRelativePath("presets/default_glass_profile.json"), "presets/default_glass_profile.json")
        ]
    }
    for (p, label) in candidates {
        if let data = try? Data(contentsOf: URL(fileURLWithPath: p)),
           let parsed = try? JSONDecoder().decode(GlassProfile.self, from: data) {
            return (parsed, label)
        }
    }
    if let explicit = path {
        FileHandle.standardError.write(Data("warning: could not load glass profile at \(explicit); using built-in default.\n".utf8))
    }
    return (GlassProfile.builtInDefault(), "built-in default")
}

func validateScoreBasic(_ score: Score) throws {
    guard score.timing.bpm >= 80 && score.timing.bpm <= 180 else {
        throw ScoreLoadError.invalid("timing.bpm (\(score.timing.bpm)) must be in 80...180")
    }
    guard score.timing.totalBars >= 4 && score.timing.totalBars <= 48 else {
        throw ScoreLoadError.invalid("timing.total_bars (\(score.timing.totalBars)) must be in 4...48")
    }
    guard score.timing.swing >= 0 && score.timing.swing <= 0.35 else {
        throw ScoreLoadError.invalid("timing.swing (\(score.timing.swing)) must be in 0...0.35")
    }
    guard !score.structure.isEmpty else {
        throw ScoreLoadError.invalid("structure must not be empty")
    }
    guard !score.arrangement.isEmpty else {
        throw ScoreLoadError.invalid("arrangement must not be empty")
    }
    let dur = score.timing.totalDurationSeconds
    let maxDur = min(score.safety.maxDurationSeconds, 75.0)
    if dur > maxDur + 0.5 {
        throw ScoreLoadError.invalid(String(format: "score duration %.1fs exceeds safety cap %.1fs", dur, maxDur))
    }
    for entry in score.arrangement {
        guard score.patterns[entry.pattern] != nil else {
            throw ScoreLoadError.invalid("arrangement bar \(entry.bar) references unknown pattern \"\(entry.pattern)\"")
        }
    }
}
