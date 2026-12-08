# Turning a MacBook Trackpad Into a Blue Man Group Drum Kit (With the Speakers Muted)

*Private haptic APIs, a 5-second thermal governor, and a closed-loop Gemini drum director that listens to its own solo before the glass ever vibrates.*

---

On Sunday evening I scrolled past a LinkedIn video from Sanyam Verma demoing Cody Collier's [`nospeaker`](https://github.com/os6/nospeaker) — a single Swift file that bypasses your MacBook's speakers and turns the Force Touch trackpad into an audible sound source. I reposted it with a dare to myself:

> *"creative hack of the day! trackpad drum solo up next on my mbp!"*

I'm a drummer first and an engineer second. At home I have a Roland TD-17 V-drums kit MIDI-modded to talk to a computer and a PS3. So while everyone else was making their trackpad hum melodies or talk like a haunted laptop, my brain went straight to one question: *okay, it can vibrate — can it hold a pocket?*

The short answer is yes, **if you stop trying to make a sheet of glass sound like a Ludwig rock kit and build the instrument the glass actually wants to be.**

[INSERT: Embedded single-take video of the live MacBook Pro performance — system volume visibly muted on screen, terminal showing the green `SPEAKERS MUTED` badge and animated 24-bit ANSI drum + PVC-pipe TUI, hands off the laptop, desk audio live.]

The full code is open-source at [`github.com/n0012/trackpad-drum-solo`](https://github.com/n0012/trackpad-drum-solo). Here is how it works, why Blue Man Group PVC pipes turned out to be the exact acoustic hack this hardware needed, how a burnt-out MacBook Air actuator (and a Reachy Mini robot that walked off my desk) shaped the safety architecture, and how Antigravity (`agy`) + Gemini direct and critique the solo before the motor ever spins up.

---

## 1. The glass picks the instrument

A modern MacBook trackpad does not physically click. It's a fixed piece of glass bolted over Apple's linear resonant actuator (the Taptic Engine). When you press it, force sensors fire a micro-pulse that tricks your finger into feeling a button.

`nospeaker` showed that Apple's private `MultitouchSupport.framework` — loaded dynamically via `dlopen` with no SIP changes and no special entitlements — exposes `MTActuationCreateFromDictionary` and `MTActuationActuate`. Hand it a `CFDictionary` with a `BaseWaveform` (Gaussian transient) and up to **6 simultaneous sine tones**, and the Taptic Engine vibrates the glass and aluminum unibody fast enough to radiate sound into the room.

When you look at the actual acoustic curve of that hardware, though, three constraints jump off the page:

1. **No sub-bass.** Below ~150 Hz the glass barely moves enough air to clear the noise floor. A 55 Hz arena kick drum on a Force Touch trackpad sounds like a polite mosquito.
2. **A loud, spiky midrange.** Between ~500 Hz and 2,000 Hz (peaking near 1 kHz), the glass and chassis couple into the room at +16 to +34 dB over ambient noise — with sharp resonant peaks and sudden dead spots that vary from machine to machine.
3. **Quantized highs.** Community glass-mapping tests (`nospeaker` PR #23) showed that above ~1.6 kHz on Apple Silicon trackpads, the driver quantizes frequency to discrete steps around `24000 / n` Hz. That leaves roughly seven distinct pitches in the top octave — bad news for delicate melodies, totally fine for noisy hi-hats, snare wires, and crash shimmer.

As a drummer, that response curve immediately points at a specific, real-world percussion instrument: **Blue Man Group's pitched PVC pipe rig.**

PVC drumbones live squarely in the 260 Hz–1,450 Hz band. Their signature sound is a hollow cylindrical resonance (fundamental plus the characteristic `3×` odd harmonic of a struck tube, paired with a quick `+14%` mallet pitch-drop and bright slap transient) — which maps almost 1-to-1 onto a 6-sine additive slice with a Gaussian attack tap. Better yet, if you pair six pitched PVC tubes (`pvc_1` through `pvc_6`) with crisp, click-forward linear drumming (a `BaseWaveform` Gaussian punch + `1,850 Hz` beater click + `538 → 118 Hz` pitch-dive kick, `215 Hz` shell + randomized `1.45–3.75 kHz` snare wires, rimshot, cowbell, choked hi-hats, flams, drags, and buzz rolls), every single voice lives where the trackpad is loudest.

To handle the per-machine dead spots, `./trackpad-drum-solo calibrate` runs a gentle 10-second stepped sine sweep (32 frequencies from 120 Hz to 3,600 Hz at `0.35` amplitude, 140 ms on / 120 ms cool gap), listens through `AVAudioEngine` on the built-in mic, computes per-frequency Goertzel dB response, and writes a local `glass_profile.json`. When you pass `--glass glass_profile.json`, the synth either loads `recommended_pvc_hz` directly or nudges each tube up to `±3.5%` toward nearby resonant peaks and away from dead spots without breaking the musical scale.

[INSERT: Real MacBook Pro calibration readout — exact MBP model, top 3 measured resonant peaks in Hz, deepest dead spot in Hz, final 6 `recommended_pvc_hz` frequencies, and an inline SVG/PNG plot of the measured `response_db` curve.]

---

## 2. Physical hardware always collects its receipts

Earlier this year I built [`reachy-beat-robots`](https://huggingface.co/spaces/n0012/reachy-beat-robots), a Hugging Face Space that makes a Pollen Robotics Reachy Mini dance bar-locked to Kraftwerk, Daft Punk, and Fatboy Slim. On one of the first full-song tests, an aggressive double-time outro compounded head pitch and body yaw until Reachy literally shimmied off the edge of my desk. Every dance pattern since has lived inside hard per-axis safety caps (`x = 0`, rotations `<= 18°`, body yaw `<= 14°`, half-sine return-to-zero antenna pulses).

Force Touch trackpads have their own version of walking off the table. [`os6/nospeaker` Issue #15](https://github.com/os6/nospeaker/issues/15) documented an M1 MacBook Air running full-amplitude demos four times back-to-back until the kernel logged 6,303 `AppleActuatorHIDEventDriver::simpleSetReport returned 0xE00002BC` (`kIOReturnError`) errors — after which the trackpad's haptics stayed dead across reboots.

Drumming has a built-in advantage over continuous sine sweeps or speech synthesis: real drum hits decay quickly and leave silence between strikes. Still, a dense 32nd-note climax roll at full blast can push coil duty cycle right back into danger. So before writing a single musical pattern, I locked a thermal governor into both the Swift runtime (`swift/HapticEngine.swift`) and the offline Python validator (`tools/verify_score.py`):

- **250 Hz control slices (`4.0 ms`), max `6` tones/slice**, strictly normalized so `sum(amp_i) <= 1.0` (exceeding `1.0` stalls `MTActuationActuate`).
- **Amplitude ceiling:** default `max_amp = 0.75`, hard-clamped `<= 0.85` regardless of CLI flags. Coil dissipation scales with `amp^2`, so `0.75` cuts thermal load nearly in half compared to `1.0` while costing very little perceived volume.
- **Rolling 5.0-second thermal load:** `thermal = mean(slice_level^2)` over the trailing 1,250 slices.
  - `< 0.35`: green (full headroom)
  - `0.35..0.45`: yellow meter warning in the TUI
  - `0.45..0.55`: smooth linear gain ducking
  - `> 0.55`: hard cool-gap clamp — non-accent slices zero out until the rolling window cools below `0.50`
- **Buzz-roll throttling:** 4-tap buzz rolls (`20 ms` spacing) automatically thin out if rolling thermal exceeds `0.42`.
- **Musical pacing as thermal engineering:** hard solo cap `<= 75s` (default `60s`), `energy: 5` reserved for a single climax section, and a mandatory `breakdown` cooldown (`energy <= 2`) in any solo `>= 16` bars. That rule came straight from `reachy-beat-robots`'s choreography prompt — turns out good musical tension-and-release and Taptic Engine thermal recovery want the exact same thing.
- **Clean exit:** `SIGINT` / `SIGTERM` handlers call `MTActuatorClose` and restore the terminal so the HID actuator is never left open on Ctrl-C.

Notice one more happy collision between drumming and hardware limits: because `sum(amp_i)` normalizes to `<= 1.0` on every 4 ms slice, slamming kick + snare + crash + three pipes on the same 16th-note makes *every single voice quieter*. **Linear drumming** — where only one or two crisp voices speak on any given 16th-note, punctuated by ghost notes at `0.22–0.35` — is both funkier and acoustically louder on Force Touch glass.

---

## 3. "DSP measures, Gemini interprets" — now with ears

The main architectural lesson from `reachy-beat-robots` was never to let an LLM do signal processing. On Reachy, Gemini once confidently reported Daft Punk's *Robot Rock* at 104 BPM when `librosa` measured 112.35 BPM, and fabricated a mathematically flat 120.00 BPM grid for Kraftwerk that drifted out of sync within twenty seconds. Once we split the pipeline — `librosa` measures the bar grid, structural boundaries, and percussion onsets; Gemini interprets sections, `drum_feel`, `energy`, `hook_bars`, and patterns against a strict schema — the routines immediately felt musical.

`trackpad-drum-solo` keeps that exact split and adds a second half I couldn't easily build for a physical robot: **a bit-for-bit acoustic software twin (`--render-wav`)**.

```
  [ calibrate ] ──▶ glass_profile.json (measured peaks + dead spots)
                           │
                           ▼
        ┌─── agy -p (prompts/drum_director.md) ───┐
        │                  │                      │
        │                  ▼  JSON solo           │  revision notes
        │       tools/verify_score.py             │  (schema, thermal,
        │       (schema + 5s thermal sim)         │   or musical feedback)
        │                  │                      │
        │                  ▼  verified            │
        │       tools/render_wav.py               │
        │       (4ms / 6-sine / glass-EQ WAV)     │
        │                  │                      │
        │                  ▼                      │
        └─── agy -p (prompts/audio_critic.md) ────┘
                  (Gemini listens to WAV)
                           │  PASS
                           ▼
        ./trackpad-drum-solo play solo.json --glass glass_profile.json --require-muted
```

Both `swift/DrumSynth.swift` and `tools/render_wav.py` implement the identical 18-voice, 4 ms slice mixer, rudiment expansion (`flam` at `-18 ms`, `drag` at `-36/-18 ms`, `double` at `+32 ms`, `buzz` 4-tap decay), `hat_open` choke, glass resonance EQ, and thermal governor. That lets `tools/agy_director.py` (wrapped in `./examples/run-via-agy.sh`) run a closed creative loop with zero hardware wear:

1. **Compose:** `agy -p` reads `prompts/drum_director.md` and `glass_profile.json` and generates a 4-act JSON solo conforming to `schema/solo.schema.json`.
2. **Verify:** `tools/verify_score.py` checks contiguous bar coverage, single climax, breakdown cooldown, duration, and simulates every 4 ms slice for rolling 5-second thermal load. Any violation goes straight back to `agy` as concrete fix instructions.
3. **Render:** `tools/render_wav.py` renders the 44.1 kHz acoustic twin WAV plus a thermal telemetry JSON.
4. **Critique by ear:** A second `agy -p` call passes the absolute WAV path and `prompts/audio_critic.md` to Gemini's multimodal audio input. The critic scores groove pocket, PVC melodic hook, dynamic contrast/space, glass frequency fit, and thermal headroom, returning structured `{ pass, scores, revision_instructions }`.
5. **Iterate:** If it feels flat, cluttered, or repetitive, the composer revises and re-renders for up to `--rounds N` before handing back a verified score ready for `--preview` or live Force Touch performance.

Separating the composer (`gemini-3.1-pro-high`) from the audio critic (`gemini-3.7-flash-high`) matters for the same reason code review works: the model that wrote the groove shouldn't grade its own pocket.

---

## 4. What sounded like it would help — and didn't

Every hardware hack has a short list of intuitive ideas that fail on contact with reality:

- **Cranking `--max-amp` to `1.0`.** Minimal loudness gain, huge jump in thermal load (`amp^2`), and straight toward Issue #15. Staying at `0.75` on a bare wooden desk beats `1.0` on a padded desk every time.
- **Writing heavy sub-bass kicks.** Below 150 Hz the glass is practically silent. The illusion of a punchy kick on a MacBook comes from the `BaseWaveform` Gaussian snap, a `1,850 Hz` beater transient, and a quick `538 → 118 Hz` pitch drop that your brain fills in psychoacoustically.
- **Leaving the laptop on a desk mat.** A neoprene pad or soft blotter acts like a mechanical damper and kills both volume and low-mid body. Bare aluminum feet on a hard, hollow wooden desk turn the whole table into a resonator.
- **Resting your hands anywhere on the palm rest.** Touching the chassis damps the glass immediately. Hands stay off the laptop from the end of the countdown through the final crash choke.
- **Stacking big rock chords on beat 1.** Every simultaneous loud voice steals amplitude headroom from every other voice in the 4 ms slice. Space and linear phrasing are what make the trackpad pop.

[INSERT: Live acoustic reaction from the real MacBook Pro recording session — how loud it actually felt in the room, what the bare desk vs. desk mat difference sounded like in person, and whether the 2-second deadpan trackpad-voice cold open got the laugh it was supposed to.]

---

## 5. Designing the single-take proof into the CLI

Any video claiming *"my muted MacBook trackpad is playing a drum solo"* invites instant, reasonable skepticism: *sure it is — you dubbed audio in post.*

Rather than arguing in the comments, the proof is built right into the recording workflow (`RECORDING.md`):

1. **System audio muted on camera** — the single uncut shot opens on the macOS volume HUD showing muted speakers, then stays on the laptop and terminal for the whole 50-second performance.
2. **CoreAudio verification** — passing `--require-muted` refuses to fire the actuator unless CoreAudio reports system output muted, and the 24-bit ANSI TUI renders a live green `SPEAKERS MUTED` badge alongside the animated drum pads, six glowing PVC tubes, and real-time thermal bar.
3. **Hands visibly off the chassis** — `--slate 5` gives five seconds to step back after hitting Enter, and `--sync-clap` fires one crisp rimshot + full-screen visual flash at `t=0` so `scripts/mux_recording.sh` can align a close desk mic cleanly in `ffmpeg` without touching the cut.

---

## 6. Try it on your MacBook

Requires a Force Touch MacBook (2015+) or external Magic Trackpad 2+, macOS with Xcode Command Line Tools (Swift 5.7+), and zero third-party Swift packages:

```bash
git clone https://github.com/n0012/trackpad-drum-solo.git
cd trackpad-drum-solo
./build.sh

# Preview over speakers first (zero haptic motor wear)
./trackpad-drum-solo demo --preview

# Map your own trackpad glass (10s gentle sweep, bare wooden desk)
./trackpad-drum-solo calibrate --out glass_profile.json

# Mute system speakers, take your hands off the laptop, and play
./trackpad-drum-solo demo --glass glass_profile.json --slate 5 --require-muted
```

To compose a fresh solo tuned to your glass with Antigravity (`agy`):

```bash
./examples/run-via-agy.sh "45-second Blue Man Group PVC pipe call-and-response with a crisp breakdown"
```

---

## Credits

This project stands on other people's shoulders:

- **Cody Collier ([`os6/nospeaker`](https://github.com/os6/nospeaker), MIT)** — who figured out the multi-tone `MTActuationCreateFromDictionary` / `MTActuationActuate` path in `MultitouchSupport.framework`, CoreAudio mute detection, formant speech on trackpads, and documented the acoustic limits and Issue #15 safety boundary.
- **Sanyam Verma** — whose LinkedIn clip of `nospeaker` kicked off the whole weekend rabbit hole.
- **Pollen Robotics** & **[`reachy-beat-robots`](https://huggingface.co/spaces/n0012/reachy-beat-robots)** — where the *"DSP measures, Gemini interprets"* split and hardware-first safety caps earned their keep the hard way.

---

*MIT Licensed · [github.com/n0012/trackpad-drum-solo](https://github.com/n0012/trackpad-drum-solo) · Views are my own and do not represent any employer.*
