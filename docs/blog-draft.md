# Playing Drums and Glass Bells on a Muted Magic Trackpad

*Force Touch acoustics, a 125 Hz USB-C HID bug, thermal caps, and an offline WAV loop for composing grooves.*

---

Sunday night I saw [Sanyam Verma](https://in.linkedin.com/in/sanyam-verma)'s LinkedIn clip of Cody Collier's [`os6/nospeaker`](https://github.com/os6/nospeaker), a single Swift file that vibrates an Apple trackpad fast enough to produce audible sound with system speakers muted. I reposted it with a quick line: *"creative hack of the day! trackpad drum solo up next on my mbp!"*

I play a Roland TD-17 electronic kit at home (MIDI-modded for computer and PS3), so my first question was whether a Force Touch trackpad could hold a drum pocket. One evening, a slow-motion USB-C bug, and a December detour into tubular bells later, the repo is up at [`github.com/n0012/trackpad-drum-solo`](https://github.com/n0012/trackpad-drum-solo).

> **[INSERT: Embedded single-take video of the live muted trackpad performance (system volume muted on screen, terminal showing the green `SPEAKERS MUTED` badge and ANSI TUI, hands off the glass, bare wooden desk audio live).]**

One hardware caveat: all live haptic testing so far ran on an **Apple Silicon Mac with a USB-C connected external Magic Trackpad (`--external`)** sitting bare on wood. External trackpads are replaceable while testing actuator limits, and USB-C caught a HID polling bug I would have missed on internal SPI. Built-in MacBook Pro support (`4 ms` SPI) and microphone calibration compile into the same binary.

## Why PVC pipes and glass bells beat a rock kit

A Force Touch trackpad doesn't click mechanically; a linear resonant actuator under fixed glass fires micro-pulses instead. `nospeaker` loads Apple's private `MultitouchSupport.framework` via `dlopen` (no SIP changes or entitlements) and sends `CFDictionary` payloads to `MTActuationCreateFromDictionary` and `MTActuationActuate`, mixing a Gaussian `BaseWaveform` with up to 6 sine tones per slice.

`nospeaker`'s acoustic curve dictates what sounds good. Below ~150 Hz the glass barely moves air, so a 55 Hz bass drum turns into a faint buzz. Between 440 Hz and 2,000 Hz (peaking near 1 kHz), the glass radiates at +16 to +34 dB over room noise, with unit-specific peaks and dead spots. Above ~1.6 kHz on Apple Silicon, the driver quantizes frequency to `24000 / n` Hz (`nospeaker` PR #23), leaving roughly seven pitches in the top octave. That wrecks delicate high melodies, though noisy hi-hats, snare wires, and crash shimmer work fine.

I built a 19-voice synth around instruments that live between 260 Hz and 1,568 Hz. Six voices are Blue Man Group-style PVC tubes (`pvc_1`..`pvc_6`), synthesized with a fundamental, `3×` odd harmonic, `+14%` mallet pitch drop, and attack slap. Twelve voices cover linear percussion: a click-forward kick (Gaussian tap, `1,850 Hz` click, `538` to `118 Hz` dive), a `215 Hz` snare shell with randomized `1.45`–`3.75 kHz` wires, rimshot, cowbell, clap, three toms, crash, and choked hi-hats, plus flams (`-18 ms`), drags (`-36/-18 ms`), doubles (`+32 ms`), and 4-tap buzz rolls.

The 19th voice came from the calendar. Rock rolls work on glass, yet in December I wanted something recognizable in two seconds. A zero-pitch-bend tubular `bell` (`1×`, `2×`, `2.756×`, and `<10 ms` `4×` strike over `320 ms`) sits inside `440`–`1,500 Hz` with quiet decay between hits. That produced two public-domain tracks: *Carol of the Bells* (120 BPM, ~42s, 155 bell hits over descending `G4`–`D4` PVC bass and toms, `0.2747` peak 5s thermal) and *Jingle Bells* (132 BPM, ~38s, 58 bell hits across `523`–`880 Hz` over C-major PVC funk, `0.1799` peak).

To dodge per-unit dead spots, `./trackpad-drum-solo calibrate` sweeps 32 log-spaced probes (`120`–`3,600 Hz`, `0.35` amp, `140 ms` on / `120 ms` gap), captures via `AVAudioEngine`, runs Goertzel dB math, and writes `glass_profile.json` so `--glass` nudges PVC tubes onto peaks.

> **[INSERT (optional): Measured `glass_profile.json` peaks/dead spots and the live `hid latency` summary line from the recorded take.]**

## The 125 Hz USB-C bug

The CoreAudio speaker twin (`--preview`) sounded tight immediately. Then I plugged in the USB-C Magic Trackpad and ran `wipe-out` at 152 BPM, and it played in slow motion.

My initial loop stepped fixed `0..<totalSlices` indices, firing synchronous `MTActuationActuate` (`IOHIDDeviceSetReport`) calls every `4.0 ms` (250 Hz). Built-in MacBook trackpads sit on fast internal SPI and swallow 250 Hz easily. An external USB-C Magic Trackpad polls HID at 125 Hz (`8 ms`), and Bluetooth sits around 66–90 Hz (`11`–`15 ms`). Pushing 250 packets/sec down a 125 Hz USB-C pipe saturated it 2× and dragged fast tempos behind real time.

The fix touched `swift/HapticEngine.swift`, `swift/DrumSynth.swift`, and `swift/main.swift`. Live playback now locks to real wall-clock time via `mach_absolute_time()`, firing every hit due by `t` even after a slow packet. `HapticMotor` times each actuation with EWMA tracking: built-in trackpads keep `4.0 ms`, while `--external` defaults to `16.0 ms` (overridable via `--slice-ms 4..40`) and widens to `1.20 × ewmaActuateMs`. Wakeups snap to `min(t + effectiveSlice, nextHitTime)` for tight transients, while sustained PVC and `bell` tails stretch packet duration up to `26 ms` so notes ring smoothly. Variable slices quantize back into `4 ms` thermal ring slots, and each run prints `hid latency: avg X.X ms (max Y.Y ms) · slice Z.Z ms · actual A.As / score B.Bs`.

## Thermal caps (and why linear drumming hits louder)

Earlier this year I built [`reachy-beat-robots`](https://huggingface.co/spaces/n0012/reachy-beat-robots) so a Reachy Mini could dance bar-locked to Kraftwerk and Daft Punk. On an early test, a double-time outro compounded head pitch and body yaw until the robot walked off my desk. Every pattern since then has lived inside hard per-axis caps.

Force Touch trackpads have a nastier failure mode. [`os6/nospeaker` Issue #15](https://github.com/os6/nospeaker/issues/15) documented an M1 Air run at full amplitude four times back-to-back until the kernel logged 6,303 `0xE00002BC` (`kIOReturnError`) faults, leaving haptics dead across reboots. Short decaying drum hits run much cooler than continuous sweeps, provided hard limits sit in front of the actuator:

| Guardrail | Limit | Purpose |
|---|---|---|
| Polyphony & sum | Max `6` tones/slice, `sum(amp_i) <= 1.0` | Sums over `1.0` stall `MTActuationActuate` |
| Master amplitude | Default `0.75`, hard clamp `<= 0.85` | Coil heat scales as `amp^2`; `0.75` nearly halves load vs. `1.0` |
| Rolling 5.0 s load | `mean(slice_level^2)` over 1,250 4 ms slots: warn `>= 0.35`, linear duck `0.45..0.55`, hard clamp `> 0.55` until `< 0.50` | Keeps dense fills from heating the coil |
| Buzz throttle | Trims 4-tap buzz tails above `0.42` load | Caps duty-cycle spikes on rolls |
| Structure limits | `<= 60 s` hard musical cap (`75 s` schema ceiling with voice intro), single `energy: 5` climax, mandatory `breakdown` (`energy <= 2`) if `>= 16` bars | Enforces cooling gaps in the arrangement |
| Signal cleanup | `SIGINT` / `SIGTERM` calls `MTActuatorClose` and restores terminal | Avoids leaving HID open on Ctrl-C |

There is a practical drumming upside to `sum(amp_i) <= 1.0`: stacking kick, snare, crash, and three pipes on one 16th-note forces normalization to pull every voice down. Linear drumming (one or two voices per 16th-note, ghost notes at `0.22`–`0.35`, open breakdowns) sounds cleaner and hits louder on glass.

## Using Gemini 4 Neon as a composer (keeping physics deterministic)

On `reachy-beat-robots`, an LLM once guessed *Robot Rock* at 104 BPM when `librosa` measured 112.35, and fabricated a flat 120.00 BPM grid for Kraftwerk that drifted out of sync in twenty seconds. Deterministic code has to own timing, frequencies, and safety limits.

I kept that boundary here. Hand-authoring 24 bars of JSON drum grids gets tedious, so `tools/agy_director.py` (wrapped in `./examples/run-via-agy.sh`) treats Antigravity (`agy`) and **Gemini 4 Neon** like another CLI tool alongside `ffmpeg`:

```
  glass_profile.json
         │
         ▼
  ┌── agy -p (gemini-4-neon-high + prompts/drum_director.md) ──┐
  │                        │                                   │
  │                        ▼  score JSON                       │ revision notes
  │           tools/verify_score.py (schema + 5s thermal)      │
  │                        │                                   │
  │                        ▼  tools/render_wav.py (44.1 kHz)   │
  │                        │                                   │
  └── agy -p (gemini-4-neon-medium + prompts/audio_critic.md) ─┘
                           │  PASS
                           ▼
  ./trackpad-drum-solo play solo.json --external --require-muted
```

Because `swift/DrumSynth.swift` and `tools/render_wav.py` share identical 19-voice synthesis and glass-EQ math, the offline WAV matches what the trackpad plays. `gemini-4-neon-high` (`HIGH` thinking) writes the 4-act score, `tools/verify_score.py` enforces schema and thermal math, `tools/render_wav.py` renders the WAV, and a separate `gemini-4-neon-medium` (`MEDIUM` thinking) call listens to that WAV to catch muddy or repetitive grooves before touching hardware.

> **[INSERT: live Gemini 4 Neon run timing, thermal peak, and critic score from `./examples/run-via-agy.sh`]**

## Field notes

Pushing `--max-amp` toward `1.0` barely sounded louder while spiking coil heat; `0.75` on bare wood beat `1.0` on a desk mat every time. Neoprene pads kill volume and body, and even one finger on the glass damps it immediately. For single-take video proof, `--require-muted` checks CoreAudio before actuating, the terminal prints a green `SPEAKERS MUTED` badge, `--slate 5` gives five seconds to pull hands away, and `--sync-clap` fires one rimshot plus a white screen flash at `t = 0` for close-mic sync in `scripts/mux_recording.sh`.

> **[INSERT: Short reaction note from filming the live desk take.]**

## Try it

Needs macOS with Xcode Command Line Tools (Swift 5.7+) and either a Force Touch MacBook (2015+) or an external Magic Trackpad 2+ (`--external`). Zero third-party Swift dependencies:

```bash
git clone https://github.com/n0012/trackpad-drum-solo.git
cd trackpad-drum-solo
./build.sh

# Browse presets and preview over speakers first (zero motor wear)
./trackpad-drum-solo list
./trackpad-drum-solo play carol-of-the-bells --preview

# Mute speakers, put USB-C Magic Trackpad bare on wood, hands off:
./trackpad-drum-solo play carol-of-the-bells --external --slate 5 --require-muted
./trackpad-drum-solo play jingle-bells --external --slate 5 --require-muted
./trackpad-drum-solo play wipe-out --external --slate 5 --require-muted

# Optional: compose + critique a new solo via agy + Gemini 4 Neon
./examples/run-via-agy.sh "45s Blue Man Group PVC call-and-response with a crisp breakdown"
```

## Credits

Built on Cody Collier's [`os6/nospeaker`](https://github.com/os6/nospeaker) (MIT) for the `MultitouchSupport` bindings, CoreAudio mute check, formant speech trick, and Issue #15 safety notes; sparked by [Sanyam Verma](https://in.linkedin.com/in/sanyam-verma)'s LinkedIn clip; and reusing the deterministic-DSP-plus-LLM split from [`reachy-beat-robots`](https://huggingface.co/spaces/n0012/reachy-beat-robots) / [Pollen Robotics](https://github.com/pollen-robotics/reachy_mini).

---

*MIT Licensed · [github.com/n0012/trackpad-drum-solo](https://github.com/n0012/trackpad-drum-solo) · Views are my own and do not represent any employer.*
