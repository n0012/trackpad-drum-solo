import CoreAudio
import Darwin
import Foundation
import IOKit

// MARK: - Global Stop / Cleanup State (C-signal safe)

var gStopRequested: Bool = false
var gActiveMotorRef: CFTypeRef? = nil
var gActuatorCloseFn: MTActuatorCloseFn? = nil
var gTerminalRestoreFn: (() -> Void)? = nil

func cleanupHardwareAndTerminal() {
    if let restore = gTerminalRestoreFn {
        restore()
    }
    if let motor = gActiveMotorRef, let closeFn = gActuatorCloseFn {
        gActiveMotorRef = nil
        _ = closeFn(motor)
    }
}

func installGlobalSignalHandlers() {
    signal(SIGINT) { _ in
        gStopRequested = true
    }
    signal(SIGTERM) { _ in
        gStopRequested = true
    }
    atexit {
        cleanupHardwareAndTerminal()
    }
}

// MARK: - High-Resolution Mach Clock

final class HighResClock {
    let ticksPerSecond: Double
    let originTicks: UInt64

    init() {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        self.ticksPerSecond = 1e9 * Double(tb.denom) / Double(tb.numer)
        self.originTicks = mach_absolute_time()
    }

    func nowSeconds() -> Double {
        Double(mach_absolute_time() - originTicks) / ticksPerSecond
    }

    func elapsedSeconds(since startTicks: UInt64) -> Double {
        let current = mach_absolute_time()
        if current <= startTicks { return 0.0 }
        return Double(current - startTicks) / ticksPerSecond
    }

    func ticks(forSeconds seconds: Double) -> UInt64 {
        UInt64(max(0.0, seconds) * ticksPerSecond)
    }

    /// Hybrid sleep + busy-spin for the final 1.5 ms, keeping sub-millisecond timing
    /// without pinning a CPU core.
    func waitUntil(_ targetTicks: UInt64) {
        let spinMargin = UInt64(0.0015 * ticksPerSecond)
        while !gStopRequested {
            let current = mach_absolute_time()
            if current >= targetTicks { return }
            let remaining = targetTicks - current
            if remaining > spinMargin {
                let sleepUs = Double(remaining - spinMargin) / ticksPerSecond * 1e6
                if sleepUs >= 200 {
                    usleep(useconds_t(min(sleepUs, 50_000)))
                }
            }
        }
    }

    func sleepInterruptible(_ seconds: Double) {
        let end = nowSeconds() + seconds
        while nowSeconds() < end && !gStopRequested {
            usleep(5_000)
        }
    }
}

// MARK: - Hardware & CoreAudio Mute Detection

func macModelIdentifier() -> String {
    var size = 0
    sysctlbyname("hw.model", nil, &size, nil, 0)
    var buf = [CChar](repeating: 0, count: max(1, size))
    sysctlbyname("hw.model", &buf, &size, nil, 0)
    return String(cString: buf)
}

func isLaptopHardware() -> Bool {
    if macModelIdentifier().hasPrefix("MacBook") { return true }
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
    if service != 0 {
        IOObjectRelease(service)
        return true
    }
    return false
}

/// True when macOS default audio output is muted or at zero volume; nil if indeterminate.
func speakersMuted() -> Bool? {
    var device = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var addr = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    guard AudioObjectGetPropertyData(
        AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device
    ) == noErr else { return nil }

    var known = false
    var muted: UInt32 = 0
    size = 4
    addr = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioObjectPropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )
    if AudioObjectHasProperty(device, &addr),
       AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &muted) == noErr {
        known = true
        if muted != 0 { return true }
    }

    for element in [kAudioObjectPropertyElementMain, 1] {
        var volume: Float32 = 1.0
        size = 4
        addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: element
        )
        if AudioObjectHasProperty(device, &addr),
           AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &volume) == noErr {
            return volume < 0.001
        }
    }
    return known ? false : nil
}

// MARK: - Issue #15 Thermal / Duty-Cycle Safety Governor

enum ThermalStatus: String {
    case cool = "COOL"
    case warm = "WARM"
    case ducking = "DUCK"
    case clamped = "CLAMP"
}

struct ThermalTelemetry {
    let peakRollingLoad: Double
    let finalRollingLoad: Double
    let ampCeiling: Double
    let hardCap: Double
    let totalSlices: Int
    let activeSlices: Int
    let duckedSlices: Int
    let clampedSlices: Int
}

/// Enforces the locked safety contract to prevent Force Touch coil/driver faults (Issue #15):
/// - Base 4 ms slots (quantizing 4 ms built-in SPI and 16 ms+ external USB-C / Bluetooth HID
///   adaptive slices into exact 4 ms equivalents via `--slice-ms` 4.0..40.0)
/// - Max 6 simultaneous tones, normalized tone weights + Gaussian base <= 1.0
/// - Master amp hard-clamped <= min(safety.max_amp, cli_max_amp, 0.85)
/// - Rolling 5.0 s thermal load = mean(slice_level^2) over trailing 1,250 4 ms slots
///   - Yellow warn >= 0.35
///   - Linear soft gain ducking from softStartThreshold (0.45 at default cap 0.55) to hardCap
///   - Hard cool-gap clamp above hardCap: zeroes non-accent slices until load < resumeThreshold (0.50)
final class ThermalGovernor {
    static let sliceMs: Double = 4.0
    static let maxTonesPerSlice: Int = 6
    static let windowSlices: Int = 1250 // 5.0 s / 0.004 s
    static let absoluteAmpCeiling: Double = 0.85
    static let warnThreshold: Double = 0.35

    let ampCeiling: Double
    let hardCap: Double
    let softStartThreshold: Double
    let resumeThreshold: Double

    private var ring: [Double]
    private var ringIdx: Int = 0
    private var sumSq: Double = 0.0
    private(set) var isClamped: Bool = false
    private(set) var peakRollingLoad: Double = 0.0
    private(set) var totalSlices: Int = 0
    private(set) var activeSlices: Int = 0
    private(set) var duckedSlices: Int = 0
    private(set) var clampedSlices: Int = 0

    init(safety: SafetyConfig, cliMaxAmp: Double) {
        let ceiling = min(safety.maxAmp, min(cliMaxAmp, ThermalGovernor.absoluteAmpCeiling))
        let cap = min(max(safety.maxRollingDuty5s, 0.10), 0.60)
        let soft = min(cap * 0.85, max(ThermalGovernor.warnThreshold, cap - 0.10))
        let resume = min(cap * 0.92, max(ThermalGovernor.warnThreshold + 0.03, cap - 0.05))
        self.ampCeiling = ceiling
        self.hardCap = cap
        self.softStartThreshold = soft
        self.resumeThreshold = resume
        self.ring = [Double](repeating: 0.0, count: ThermalGovernor.windowSlices)
    }

    var rollingLoad: Double {
        max(0.0, sumSq / Double(ThermalGovernor.windowSlices))
    }

    var status: ThermalStatus {
        if isClamped { return .clamped }
        let load = rollingLoad
        if load >= softStartThreshold { return .ducking }
        if load >= ThermalGovernor.warnThreshold { return .warm }
        return .cool
    }

    var shouldThrottleBuzz: Bool {
        rollingLoad > 0.42
    }

    /// Processes one 4 ms slice and returns the safe actuator level (0...ampCeiling).
    /// Matches engine-py 1-to-1:
    /// - soft ducking (softStart < load <= hardCap): linear gain 1.0 -> 0.50
    /// - hard clamp (load > hardCap until load < resume): zero non-accent, keep fresh accents at 0.45 gain
    func processSlice(requestedLevel: Double, isAccent: Bool) -> Double {
        var lvl = min(ampCeiling, max(0.0, requestedLevel))
        let load = rollingLoad

        if load > hardCap {
            isClamped = true
        } else if isClamped && load < resumeThreshold {
            isClamped = false
        }

        if isClamped {
            if !isAccent {
                if lvl > 0.001 { clampedSlices += 1 }
                lvl = 0.0
            } else {
                lvl *= 0.45
                clampedSlices += 1
            }
        } else if load > softStartThreshold && lvl > 0.001 {
            let span = max(0.01, hardCap - softStartThreshold)
            let frac = min(1.0, (load - softStartThreshold) / span)
            lvl *= (1.0 - 0.50 * frac)
            duckedSlices += 1
        }

        let sq = lvl * lvl
        sumSq -= ring[ringIdx]
        ring[ringIdx] = sq
        sumSq += sq
        ringIdx = (ringIdx + 1) % ThermalGovernor.windowSlices
        if ringIdx == 0 {
            // Re-sum once every 5 seconds to eliminate cumulative floating-point drift.
            sumSq = ring.reduce(0.0, +)
        }

        totalSlices += 1
        if lvl > 0.005 { activeSlices += 1 }
        let updatedLoad = rollingLoad
        if updatedLoad > peakRollingLoad { peakRollingLoad = updatedLoad }
        return lvl
    }

    /// Advances the rolling 5.0 s thermal window across a variable-duration live slice
    /// (quantized into equivalent 4 ms slots so the 5.0 s energy cap stays exact at 4 ms, 16 ms, or 24 ms).
    func processSlice(requestedLevel: Double, isAccent: Bool, durationSeconds: Double) -> Double {
        let sliceSec = ThermalGovernor.sliceMs / 1000.0
        let slots = max(1, min(16, Int((durationSeconds / sliceSec).rounded())))
        let safeLevel = processSlice(requestedLevel: requestedLevel, isAccent: isAccent)
        if slots > 1 {
            let sq = safeLevel * safeLevel
            for _ in 1..<slots {
                sumSq -= ring[ringIdx]
                ring[ringIdx] = sq
                sumSq += sq
                ringIdx = (ringIdx + 1) % ThermalGovernor.windowSlices
                if ringIdx == 0 {
                    sumSq = ring.reduce(0.0, +)
                }
                totalSlices += 1
                if safeLevel > 0.005 { activeSlices += 1 }
                let updatedLoad = rollingLoad
                if updatedLoad > peakRollingLoad { peakRollingLoad = updatedLoad }
            }
        }
        return safeLevel
    }

    /// Advances the rolling 5.0 s thermal window across an idle/rest gap so breakdowns
    /// and Bluetooth HID stalls cool down accurately in wall-clock time.
    func advanceSilence(durationSeconds: Double) {
        let sliceSec = ThermalGovernor.sliceMs / 1000.0
        let slots = min(ThermalGovernor.windowSlices, Int((durationSeconds / sliceSec).rounded()))
        guard slots > 0 else { return }
        for _ in 0..<slots {
            sumSq -= ring[ringIdx]
            ring[ringIdx] = 0.0
            ringIdx = (ringIdx + 1) % ThermalGovernor.windowSlices
            if ringIdx == 0 {
                sumSq = ring.reduce(0.0, +)
            }
            totalSlices += 1
        }
        if isClamped && rollingLoad < resumeThreshold {
            isClamped = false
        }
    }

    func telemetry() -> ThermalTelemetry {
        ThermalTelemetry(
            peakRollingLoad: peakRollingLoad,
            finalRollingLoad: rollingLoad,
            ampCeiling: ampCeiling,
            hardCap: hardCap,
            totalSlices: totalSlices,
            activeSlices: activeSlices,
            duckedSlices: duckedSlices,
            clampedSlices: clampedSlices
        )
    }
}

// MARK: - MultitouchSupport Private Framework Binding

typealias MTCreateListFn = @convention(c) () -> Unmanaged<CFArray>?
typealias MTGetIDFn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UInt64>) -> Int32
typealias MTIsBuiltInFn = @convention(c) (UnsafeMutableRawPointer) -> Bool
typealias MTActuatorCreateFn = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
typealias MTActuatorOpenFn = @convention(c) (CFTypeRef) -> Int32
typealias MTActuatorCloseFn = @convention(c) (CFTypeRef) -> Int32
typealias MTActuationCreateFn = @convention(c) (CFDictionary, Int32) -> UnsafeMutableRawPointer?
typealias MTActuationPlayFn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UInt32, Float, Float) -> Int32

struct ToneComponent {
    let hz: Double
    let amp: Double
}

enum HapticMotorError: LocalizedError {
    case frameworkUnavailable
    case noTrackpadFound(preferExternal: Bool, isLaptop: Bool)
    case noForceTouchActuator

    var errorDescription: String? {
        switch self {
        case .frameworkUnavailable:
            return "MultitouchSupport.framework symbols are unavailable on this macOS version."
        case .noTrackpadFound(let preferExternal, let isLaptop):
            if preferExternal {
                return "--external was set, but no external Force Touch Magic Trackpad (2 or newer) was found."
            }
            if !isLaptop {
                return "No Force Touch trackpad found. Connect a Magic Trackpad 2+ or run with --preview / --render-wav."
            }
            return "No trackpad device detected. Ensure your trackpad is active or use --preview / --render-wav."
        case .noForceTouchActuator:
            return "Found a trackpad, but could not open a Force Touch actuator (needs 2015+ MacBook or Magic Trackpad 2+)."
        }
    }
}

/// Runtime `dlopen`/`dlsym` wrapper around `MultitouchSupport.framework` that measures
/// per-packet synchronous HID blocking latency (`avgActuateMs`, `maxActuateMs`, `ewmaActuateMs`)
/// so live playback adapts cleanly across built-in SPI (4 ms) and external USB-C / Bluetooth HID (16 ms+).
final class HapticMotor {
    private let dlHandle: UnsafeMutableRawPointer
    private let actuatorClose: MTActuatorCloseFn
    private let actuationCreate: MTActuationCreateFn
    private let actuationPlay: MTActuationPlayFn

    private var deviceListRef: CFArray?
    private var motorRef: CFTypeRef?
    private var motorPtr: UnsafeMutableRawPointer?

    let deviceID: UInt64
    let isBuiltIn: Bool
    private let ticksPerMs: Double
    private(set) var actuationCount: Int = 0
    private(set) var totalActuateMs: Double = 0.0
    private(set) var maxActuateMs: Double = 0.0
    private(set) var ewmaActuateMs: Double = 0.0

    var avgActuateMs: Double {
        actuationCount > 0 ? totalActuateMs / Double(actuationCount) : 0.0
    }

    init(preferExternal: Bool) throws {
        guard let handle = dlopen(
            "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",
            RTLD_NOW
        ) else {
            throw HapticMotorError.frameworkUnavailable
        }

        func resolve<T>(_ name: String, _: T.Type) -> T? {
            guard let ptr = dlsym(handle, name) else { return nil }
            return unsafeBitCast(ptr, to: T.self)
        }

        guard let createList = resolve("MTDeviceCreateList", MTCreateListFn.self),
              let getID = resolve("MTDeviceGetDeviceID", MTGetIDFn.self),
              let actuatorCreate = resolve("MTActuatorCreateFromDeviceID", MTActuatorCreateFn.self),
              let actuatorOpen = resolve("MTActuatorOpen", MTActuatorOpenFn.self),
              let actuatorClose = resolve("MTActuatorClose", MTActuatorCloseFn.self),
              let actuationCreate = resolve("MTActuationCreateFromDictionary", MTActuationCreateFn.self),
              let actuationPlay = resolve("MTActuationActuate", MTActuationPlayFn.self) else {
            throw HapticMotorError.frameworkUnavailable
        }
        let isBuiltInFn = resolve("MTDeviceIsBuiltIn", MTIsBuiltInFn.self)

        guard let list = createList()?.takeRetainedValue(), CFArrayGetCount(list) > 0 else {
            throw HapticMotorError.noTrackpadFound(preferExternal: preferExternal, isLaptop: isLaptopHardware())
        }

        var candidates: [(id: UInt64, builtIn: Bool)] = []
        for i in 0..<CFArrayGetCount(list) {
            guard let raw = CFArrayGetValueAtIndex(list, i) else { continue }
            let dev = UnsafeMutableRawPointer(mutating: raw)
            var id: UInt64 = 0
            if getID(dev, &id) == 0 {
                candidates.append((id, isBuiltInFn?(dev) ?? false))
            }
        }

        let ordered: [(id: UInt64, builtIn: Bool)]
        if preferExternal {
            ordered = candidates.filter { !$0.builtIn }
            if ordered.isEmpty {
                throw HapticMotorError.noTrackpadFound(preferExternal: true, isLaptop: isLaptopHardware())
            }
        } else {
            ordered = candidates.sorted { $0.builtIn && !$1.builtIn }
        }

        var chosen: (ref: CFTypeRef, id: UInt64, builtIn: Bool)? = nil
        for cand in ordered {
            if let ref = actuatorCreate(cand.id)?.takeRetainedValue(), actuatorOpen(ref) == 0 {
                chosen = (ref, cand.id, cand.builtIn)
                break
            }
        }
        guard let opened = chosen else {
            throw HapticMotorError.noForceTouchActuator
        }

        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        let ticksPerMillisecond = 1e6 * Double(tb.denom) / Double(tb.numer)

        self.dlHandle = handle
        self.actuatorClose = actuatorClose
        self.actuationCreate = actuationCreate
        self.actuationPlay = actuationPlay
        self.deviceListRef = list
        self.motorRef = opened.ref
        self.motorPtr = Unmanaged.passUnretained(opened.ref as AnyObject).toOpaque()
        self.deviceID = opened.id
        self.isBuiltIn = opened.builtIn
        self.ticksPerMs = ticksPerMillisecond
        gActiveMotorRef = opened.ref
        gActuatorCloseFn = actuatorClose
    }

    deinit {
        close()
    }

    func close() {
        if let ref = motorRef {
            motorRef = nil
            motorPtr = nil
            gActiveMotorRef = nil
            usleep(30_000)
            _ = actuatorClose(ref)
        }
    }

    /// Plays up to 6 simultaneous sine tones + optional Gaussian base transient for `ms` milliseconds.
    /// Strictly enforces: baseGaussianAmp + sum(toneAmp) <= 1.0 and level <= 0.85.
    func actuate(tones: [ToneComponent], baseGaussianAmp: Double = 0.0, ms: Double, level: Double) {
        guard let ptr = motorPtr else { return }
        let safeLevel = Float(min(ThermalGovernor.absoluteAmpCeiling, max(0.0, level)))
        guard safeLevel > 0.002 else { return }

        let clampedBase = min(0.65, max(0.0, baseGaussianAmp))
        let filtered = tones
            .filter { $0.amp > 0.0001 && $0.hz >= 70.0 && $0.hz <= 4300.0 }
            .sorted { $0.amp > $1.amp }
            .prefix(ThermalGovernor.maxTonesPerSlice)

        if filtered.isEmpty && clampedBase <= 0.001 { return }

        let toneBudget = max(0.0, 1.0 - clampedBase)
        let rawSum = max(filtered.reduce(0.0) { $0 + $1.amp }, 1e-6)
        let toneDicts: [[String: Any]] = filtered.map { tone in
            [
                "Type": "Sine",
                "Amplitude": (tone.amp / rawSum) * toneBudget,
                "DurationMS": ms,
                "DelayMS": 0.0,
                "FrequencykHz": tone.hz / 1000.0,
            ]
        }

        let shape: [String: Any] = [
            "BaseWaveform": [
                "Type": "Gaussian",
                "Amplitude": clampedBase,
                "DurationMS": ms,
            ],
            "Tones": toneDicts,
        ]

        let tStart = mach_absolute_time()
        guard let act = actuationCreate(shape as CFDictionary, 0) else { return }
        _ = actuationPlay(act, ptr, 0, safeLevel, 0)
        Unmanaged<AnyObject>.fromOpaque(act).release()
        let tEnd = mach_absolute_time()
        let callMs = tEnd > tStart ? Double(tEnd - tStart) / ticksPerMs : 0.0
        actuationCount += 1
        totalActuateMs += callMs
        if callMs > maxActuateMs { maxActuateMs = callMs }
        if actuationCount == 1 {
            ewmaActuateMs = callMs
        } else {
            ewmaActuateMs = 0.80 * ewmaActuateMs + 0.20 * callMs
        }
    }
}
