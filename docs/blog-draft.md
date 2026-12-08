# Turning a Muted Magic Trackpad Into a Blue Man Group & Holiday Glass-Bell Kit

*Private haptic APIs, a 125 Hz USB-C HID bottleneck, a 5-second thermal governor, and a closed-loop Gemini drum director that listens to its own solo before the glass ever vibrates.*

---

On Sunday evening I scrolled past a LinkedIn clip from Sanyam Verma demoing Cody Collier's [`nospeaker`](https://github.com/os6/nospeaker) — a single Swift file that bypasses macOS speakers and turns Apple's Force Touch trackpad into an audible sound source. I reposted it with a dare to myself:

> *"creative hack of the day! trackpad drum solo up next on my mbp!"*

I'm a drummer first and an engineer second. At home I have a Roland TD-17 V-drums kit MIDI-modded to talk to a computer and a PS3. So while everyone else was making trackpads hum synths or talk like a haunted laptop, my brain went straight to one question: *okay, it can vibrate — can it hold a pocket?*

Two evenings, one live hardware surprise over USB-C, and a December detour into crystalline glass bells later, the answer is yes — **if you stop trying to make a sheet of glass sound like a Ludwig rock kit and build the instrument the glass actually wants to be.**

> **[INSERT: Embedded single-take video of the live muted trackpad performance — macOS volume muted on screen, terminal showing the green `SPEAKERS MUTED` badge and 24-bit ANSI drum/PVC/bell TUI, hands completely off the trackpad, bare wooden desk audio live.]**

*Hardware honesty note:* all live haptic testing so far was run on an **Apple Silicon Mac with a USB-C connected external Magic Trackpad (`--external`)** sitting bare on a wooden desk — which actually turned out to be a gift, both because external trackpads are replaceable while testing limits and because USB-C exposed a real HID timing bug we never would have caught on built-in SPI alone. Built-in MacBook Pro Force Touch support (`4 ms` SPI) and `calibrate` compile cleanly into the same binary and are ready for any Force Touch MacBook.

The full code is open-source at [`github.com/n0012/trackpad-drum-solo`](https://github.com/n0012/trackpad-drum-solo). Here is how it works — the acoustics, the USB-C bug, the thermal guardrails, the December holiday-bells pivot, and the live closed-loop Antigravity (`agy`) run where Gemini wrote a solo, listened to it, and graded its own pocket `8.8/10`.

---

## 1. The glass picks the instrument (Blue Man Group → December glass bells)

A Force Touch trackpad does not physically click. It's a fixed pane of glass bolted over Apple's linear resonant actuator (the Taptic Engine). When you press it, force sensors fire a micro-pulse that convinces your finger a button moved.

`nospeaker` showed that Apple's private `MultitouchSupport.framework` — loaded dynamically via `dlopen` with zero SIP changes and zero special entitlements — exposes `MTActuationCreateFromDictionary` and `MTActuationActuate`. Hand it a `CFDictionary` containing a `BaseWaveform` (Gaussian transient) plus up to **6 simultaneous sine tones**, and the actuator vibrates the glass and aluminum chassis fast enough to radiate sound into the room.

When you look at what that hardware actually does acoustically, three constraints jump off the page:

1. **Almost no sub-bass.** Below ~150 Hz the glass barely moves enough air to clear a quiet room's noise floor. A 55 Hz arena kick drum on Force Touch glass sounds like a polite mosquito.
2. **A loud, resonant midrange.** Between ~440 Hz and 2,000 Hz (peaking near 1 kHz), the glass couples into the room at +16 to +34 dB over ambient noise — with sharp resonant peaks and sudden dead spots unique to each pane of glass.
3. **Quantized highs.** Community glass-mapping runs (`nospeaker` PR #23) showed that above ~1.6 kHz on Apple Silicon trackpads, the driver quantizes frequency to discrete steps around `24000 / n` Hz (~7 distinct pitches in the top octave) — rough for delicate upper melodies, totally fine for noisy hi-hats, snare wires, and crash shimmer.

As a drummer, that response curve immediately points at two real-world percussion instruments that *live* inside 260 Hz–1,568 Hz:

- **Blue Man Group's pitched PVC pipes (`pvc_1`..`pvc_6`).** A struck cylindrical tube has a hollow fundamental plus a prominent `3×` odd harmonic, a quick `+14%` mallet pitch-drop, and a crisp attack slap — mapping almost 1-to-1 onto a 6-sine additive slice with a tiny Gaussian tap. Pair six PVC tubes with click-forward linear percussion (a Gaussian punch + `1,850 Hz` beater click + `538 → 118 Hz` pitch-dive kick, `215 Hz` shell + randomized `1.45–3.75 kHz` snare wires, rimshot, cowbell, choked hi-hats, flams, drags, and buzz rolls), and every voice lands where the glass is loudest.
- **Crystalline tubular bells (`bell`, the 19th voice).** Since it's December, we asked what sounds unmistakably musical on glass within the first two seconds of a video. Rock rolls work, *but* a zero-pitch-bend tubular bell — `1×` fundamental + `2×` octave + `2.756×` bell partial + a `<10 ms` `4×` chime strike over a `320 ms` ring — sits dead-center in the trackpad's cleanest `440–1,500 Hz` sweet spot and is naturally low duty cycle. That unlocked two 100% public-domain holiday arrangements:
  - ***Carol of the Bells* (Blue Man Group × TSO, 120 BPM, ~42s, 155 crystalline bell hits):** unmistakable `Bb4–A4–Bb4–G4` ostinato over descending `G4→F4→Eb4→D4` PVC bass and a pounding tom build, peaking at just `0.2747 / 0.55` 5-second thermal load.
  - ***Jingle Bells* (Sleigh-Bell & Blue Man PVC Funk, 132 BPM, ~38s, 58 crystalline bell hits):** bright `523–880 Hz` (`C5–A5`, plus a `C6` outro) sleigh bells layered over a bouncy C-major PVC bassline and ghost-note pocket, peaking at `0.1799 / 0.55`.

To handle per-device resonances and dead spots, `./trackpad-drum-solo calibrate` runs a gentle 10-second stepped sine sweep (32 log-spaced frequencies from 120 Hz to 3,600 Hz at `0.35` amp, 140 ms on / 120 ms cool gap), listens via `AVAudioEngine`, runs Goertzel DFT per frequency, and writes `glass_profile.json` so `--glass` nudges PVC tubes onto peaks and off dead spots.

> **[INSERT (optional): Measured `glass_profile.json` peak/dead-spot readout and live `hid latency: avg X.X ms (max Y.Y ms) · slice Z.Z ms` summary captured during the final recorded take.]**

---

## 2. The USB-C 125 Hz bug we hit on real hardware

The `--preview` speaker twin sounded awesome on the very first compile. Then I plugged in an external USB-C Magic Trackpad and fired up `wipe-out` at 152 BPM.

It played in slow motion.

Not slightly behind the beat — noticeably stretched, dragging far behind the speaker preview. The bug was blindingly obvious the second we looked at the transport layer:

- Our original `runLiveHapticSolo` loop blindly stepped `for sliceIdx in 0..<totalSlices` firing a synchronous `MTActuationActuate` (`IOHIDDeviceSetReport`) every **4.0 ms (250 Hz)**.
- A built-in MacBook trackpad rides an internal SPI bus that swallows 250 Hz packets without blinking.
- A **USB-C external Magic Trackpad polls HID at 125 Hz (8 ms)** — and Bluetooth HID polls even slower (~66–90 Hz / 11–15 ms). Every synchronous packet blocked for 8–15 ms, saturating the USB-C pipe by **2×** and stretching 25 sequential 4 ms slices per 16th-note into a syrupy crawl.

The fix touched three places (`swift/HapticEngine.swift`, `swift/DrumSynth.swift`, `swift/main.swift`) and completely eliminated the drift:

1. **Wall-clock-locked playback.** Every loop tick reads real elapsed time via `mach_absolute_time()` instead of counting slice indices. If HID hiccups for 12 ms, no drum onset gets dropped or dragged — every hit scheduled up to `t` fires right on time.
2. **Adaptive HID slice pacing (`--slice-ms`).** `HapticMotor` times every `MTActuationActuate` call with `mach_absolute_time()` and tracks `ewmaActuateMs`. Built-in SPI trackpads keep `4.0 ms`; external Magic Trackpads (`--external`) default to `16.0 ms` and dynamically widen to `1.20 × ewmaActuateMs` (capped at `32 ms`) so USB-C and Bluetooth pipes never back up.
3. **Onset-snapped waking + smooth sustained bursts.** Instead of waking purely on coarse 16 ms boundaries, the scheduler sleeps to `min(t + effectiveSlice, nextHitTime)` so fast transients land cleanly, while sustained PVC and `bell` tails stretch hardware packet durations up to `26 ms` so melodic notes ring smoothly instead of chopping.
4. **Exact 4 ms thermal accounting across variable slices.** Variable-length packets and silent gaps quantize into exact 4 ms slots in the thermal ring buffer, so the 5-second thermal ceiling stays mathematically identical whether you run at 4 ms or 16 ms.

At the end of every live take, the CLI prints `hid latency: avg X.X ms (max Y.Y ms) · slice Z.Z ms · actual A.As / score B.Bs` so you can verify wall-clock lock in numbers instead of guessing by ear.

---

## 3. Physical hardware always collects its receipts

Earlier this year I built [`reachy-beat-robots`](https://huggingface.co/spaces/n0012/reachy-beat-robots), a Hugging Face Space that makes a Pollen Robotics Reachy Mini dance bar-locked to Kraftwerk, Daft Punk, and Fatboy Slim. On an early test, an over-aggressive double-time outro compounded head pitch and body yaw until Reachy literally shimmied off the edge of my desk. Every move pattern since then has lived inside hard per-axis caps (`x = 0`, rotations `<= 18°`, body yaw `<= 14°`, half-sine return-to-zero antenna pulses).

Force Touch trackpads have their own version of walking off the table. [`os6/nospeaker` Issue #15](https://github.com/os6/nospeaker/issues/15) documented an M1 MacBook Air running full-amplitude shows four times back-to-back until the kernel logged 6,303 `AppleActuatorHIDEventDriver::simpleSetReport returned 0xE00002BC` (`kIOReturnError`) errors — after which haptics stayed dead across reboots.

Short decaying percussion hits and ringing bells have a much friendlier duty cycle than continuous sine sweeps or speech synthesis, **if you engineer hard limits before playing the first note.** Both `swift/HapticEngine.swift` and `tools/verify_score.py` enforce the exact same thermal governor:

| Guardrail | Limit | Why it exists |
|---|---|---|
| Per-slice polyphony & sum | Max `6` tones/slice, `sum(amp_i) <= 1.0` | Exceeding `1.0` stalls `MTActuationActuate` |
| Master amplitude | Default `0.75`, hard clamp `<= 0.85` | Heat scales as `amp^2`; `0.75` nearly halves coil load vs. `1.0` |
| Rolling 5.0 s thermal load | `mean(slice_level^2)` over 1,250 4 ms slots: warn `>= 0.35`, linear duck `0.45..0.55`, hard cool-gap clamp `> 0.55` until `< 0.50` | Keeps dense climax fills from overheating the coil |
| Buzz-roll throttle | Trims 4-tap buzz tails if rolling load `> 0.42` | Prevents 32nd-note/buzz flurries from spiking duty cycle |
| Musical structure caps | `<= 75 s` max (`60 s` default), single `energy: 5` climax, mandatory `breakdown` (`energy <= 2`) on solos `>= 16` bars | Gives both the listener's ear and the Taptic Engine a breather |
| Signal teardown | `SIGINT` / `SIGTERM` calls `MTActuatorClose` + restores terminal | Never strands the HID actuator open on Ctrl-C |

Notice one happy collision between drumming and hardware limits: because `sum(amp_i)` normalizes to `<= 1.0` on every slice, slamming kick + snare + crash + three PVC tubes on the exact same 16th-note makes *every voice quieter*. **Linear drumming** — one or two crisp voices per 16th-note, real ghost notes at `0.22–0.35`, breathing room in breakdowns — is both funkier and acoustically louder on Force Touch glass.

---

## 4. "DSP measures, Gemini interprets" — now with ears (live AGY run: `8.8/10`)

The central rule from `reachy-beat-robots` was never to let an LLM do signal processing. On Reachy, Gemini once guessed Daft Punk's *Robot Rock* at 104 BPM when `librosa` measured 112.35, and fabricated a mathematically flat 120.00 BPM grid for Kraftwerk that drifted out of sync within twenty seconds. Once deterministic DSP handled measurement and Gemini handled musical interpretation against a strict JSON schema, the routines immediately clicked.

`trackpad-drum-solo` keeps that exact split and adds something I didn't have on a physical robot: **a bit-for-bit acoustic software twin (`--render-wav`)**.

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
        ./trackpad-drum-solo play solo.json --external --require-muted
```

Both `swift/DrumSynth.swift` and `tools/render_wav.py` implement the exact same 19-voice synthesis, rudiment expansion (`flam` `-18 ms`, `drag` `-36/-18 ms`, `double` `+32 ms`, `buzz` 4-tap decay), `hat_open` choke, glass resonance EQ, and thermal governor, rendering a 44.1 kHz 16-bit mono WAV with zero trackpad wear.

That lets `./examples/run-via-agy.sh` (`tools/agy_director.py`) run a real closed multimodal loop via Antigravity (`agy -p`):

- **Live measured run:** On a fresh brief, `gemini-3.1-pro-high` composed a **48.4-second** original Blue Man Group solo in **`112.0s`**.
- `tools/verify_score.py` validated it on **Round 1** with **`0` hard clamps** and a **`0.1315`** peak 5-second rolling thermal load (well under the `0.55` ceiling).
- `tools/render_wav.py` rendered the 44.1 kHz acoustic twin WAV, and a separate model tier — `gemini-3.7-flash-high` via `prompts/audio_critic.md` — listened directly to the WAV file and passed it at **`8.8/10`** in **`35.9s`** (**`148.7s`** end-to-end).

Separating the composer (`gemini-3.1-pro-high`) from the audio critic (`gemini-3.7-flash-high`) matters for the same reason code review works: the model that wrote the groove shouldn't grade its own pocket.

---

## 5. Things that sound like they'd help — and don't

- **Cranking `--max-amp` to `1.0`.** Minimal loudness gain, huge jump in thermal load (`amp^2`), straight toward Issue #15. Staying at `0.75` on a bare wooden desk beats `1.0` on a padded surface every time.
- **Blindly blasting 250 Hz packets over USB-C or Bluetooth.** As *Wipe Out* proved on the first live run, external Magic Trackpads poll at 66–125 Hz. Without wall-clock locking and adaptive `--slice-ms` pacing, fast grooves collapse into slow motion.
- **Writing heavy 50–80 Hz sub-bass kicks.** Below 150 Hz the glass is practically silent. The illusion of a punchy kick comes from the Gaussian tap, a `1,850 Hz` beater click, and a fast `538 → 118 Hz` pitch dive that your ear fills in psychoacoustically.
- **Leaving the trackpad on a desk mat.** A neoprene pad eats half your volume and all your body resonance. Bare glass/aluminum feet on a hard, hollow wooden desk turn the tabletop into a soundboard — and keep your hands completely off the chassis while it plays.
- **Stacking big simultaneous drum chords.** Every overlapping loud voice steals amplitude headroom from the rest of the 4 ms slice. Space, ghost notes, and clean linear phrasing hit way louder on glass.

> **[INSERT: Short live-session note after filming the final take — how *Carol of the Bells* / *Jingle Bells* sounded live off the wooden desk, and what surprised me most watching it play back.]**

---

## 6. Designing single-take proof into the CLI

Any video claiming *"a muted Apple trackpad is playing Carol of the Bells"* invites healthy internet skepticism: *you dubbed audio in post.* Rather than arguing in the comments, the proof is baked into the recording workflow (`RECORDING.md`):

1. **System audio muted on camera** — the single uncut take opens showing macOS speakers muted, then stays on the trackpad and terminal from countdown through the final crash choke.
2. **CoreAudio verification** — `--require-muted` refuses to fire the actuator unless CoreAudio confirms system output is muted, and the 24-bit ANSI TUI renders a prominent green `SPEAKERS MUTED` badge alongside the animated drum pads, 6 PVC tubes, gleaming `★ BELL` chime indicator, and live thermal bar.
3. **Hands visibly off the glass** — `--slate 5` gives five seconds to step back, and `--sync-clap` fires a single rimshot + full-screen visual flash at `t = 0` so `scripts/mux_recording.sh` aligns a close desk mic cleanly in `ffmpeg` without touching the cut.

---

## 7. Try it yourself

Requires a Force Touch MacBook (2015+) or an external Magic Trackpad 2+ (`--external`), macOS with Xcode Command Line Tools (Swift 5.7+), and zero third-party Swift packages:

```bash
git clone https://github.com/n0012/trackpad-drum-solo.git
cd trackpad-drum-solo
./build.sh

# Browse all 9 presets & preview over speakers first (zero motor wear)
./trackpad-drum-solo list
./trackpad-drum-solo play carol-of-the-bells --preview

# Mute macOS speakers, set your USB-C Magic Trackpad bare on wood, hands off, and play:
./trackpad-drum-solo play carol-of-the-bells --external --slate 5 --require-muted
./trackpad-drum-solo play jingle-bells --external --slate 5 --require-muted
./trackpad-drum-solo play wipe-out --external --slate 5 --require-muted

# On a Force Touch MacBook Pro, calibrate your glass first and drop --external:
./trackpad-drum-solo calibrate --out glass_profile.json
./trackpad-drum-solo demo --glass glass_profile.json --slate 5 --require-muted
```

To let Antigravity (`agy`) compose, validate, listen to, and refine a fresh solo:

```bash
./examples/run-via-agy.sh "45-second Blue Man Group PVC pipe call-and-response with a crisp breakdown"
```

---

## Credits

This project stands on other people's shoulders:

- **Cody Collier ([`os6/nospeaker`](https://github.com/os6/nospeaker), MIT)** — who cracked open `MultitouchSupport.framework`'s multi-tone `MTActuationCreateFromDictionary` / `MTActuationActuate` path, CoreAudio mute detection, formant speech on trackpads, and documented both the acoustic curve and Issue #15 safety boundary.
- **Sanyam Verma** — whose LinkedIn clip of `nospeaker` sparked the whole rabbit hole.
- **Pollen Robotics** & **[`reachy-beat-robots`](https://huggingface.co/spaces/n0012/reachy-beat-robots)** — where the *"DSP measures, Gemini interprets"* split and hardware-first safety caps earned their keep the hard way.

---

*MIT Licensed · [github.com/n0012/trackpad-drum-solo](https://github.com/n0012/trackpad-drum-solo) · Views are my own and do not represent any employer.*
