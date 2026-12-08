# Field Recording Runbook (MacBook Pro)

A practical checklist for building, calibrating, performing, and filming a single-take Force Touch trackpad drum solo — with airtight visual proof that the speakers are muted and zero risk of cooking the actuator.

---

## 1. Build & dry-run (zero motor wear)

Run on your Force Touch MacBook (Swift 5.7+ / Xcode Command Line Tools):

```bash
./build.sh
./trackpad-drum-solo voices
./trackpad-drum-solo demo --preview
```

`--preview` plays the exact 4 ms / 6-sine acoustic twin through your speakers or headphones without touching the Taptic Engine. Use it (or `--render-wav renders/preview.wav`) whenever you're dialing in a score.

Optional: if you want to verify your custom AGY-generated score before live hardware playback, run the validator + WAV twin first:

```bash
python3 tools/verify_score.py presets/blue-man-glass.json
```

---

## 2. Desk & room acoustics

Force Touch glass radiates roughly +16 to +34 dB above a quiet room floor. Small setup changes make a massive difference:

- **Bare wooden desk — no desk mat.** Remove neoprene/leather desk pads and never film on your lap. Direct contact between the MacBook's feet and a hard, hollow wooden desk turns the tabletop into a soundboard and noticeably boosts low-mid body.
- **Quiet room.** Turn off desk fans, space heaters, and nearby monitors with audible hum. Close the door.
- **Hands completely off the laptop.** Resting even one wrist on the palm rest damps the glass immediately. Once you press Enter, take both hands off the chassis before the countdown ends.
- **Prototyping safety tip:** If you own a Magic Trackpad 2+, prototype new scores with `--external` first before doing hot takes on a laptop's built-in trackpad.

---

## 3. Calibrate your trackpad glass (10 seconds)

Every MacBook pane of glass has its own resonant peaks and dead spots. Map yours once on the bare desk in a quiet room:

```bash
./trackpad-drum-solo calibrate --out glass_profile.json
```

What it does:
- Plays a gentle, low-amplitude (`0.35`) stepped sine sweep across 32 frequencies (`120–3,600 Hz`, `140 ms` on / `120 ms` cool gap).
- Captures the acoustic response via `AVAudioEngine` on the built-in mic and runs Goertzel DFT per frequency.
- Writes `glass_profile.json` with `peaks_hz`, `dead_spots_hz`, `recommended_pvc_hz` (6 musical notes in `260–1,450 Hz` aligned to your glass's loudest resonances), and the full `response_db` curve.

Take a quick look at `glass_profile.json` and jot down your top peaks and dead spots (handy if you're filling in the calibration section of `docs/blog-draft.md`).

> Using an external Magic Trackpad 2+? Pass `--external`:
> ```bash
> ./trackpad-drum-solo calibrate --external --out glass_profile.json --amp 0.35
> ```

---

## 4. Mic placement & single-take camera framing

Anyone watching a video of a muted laptop playing drums will reasonably assume you dubbed the audio. Solve that in camera:

### Microphone placement
- Place a close external mic (cardioid condenser, dynamic, or a phone recorder on a mini tripod) **2–4 inches above the trackpad, angled down toward the glass**.
- Keep the mic decoupled from the tabletop (boom arm, shock mount, or folded towel under a mini stand) if direct desk thump muddies the transients; compare a quick 5-second test take to check balance.
- Set input gain generously with ~12 dB of headroom so the `--sync-clap` rimshot doesn't clip.

### Single-take camera shot
Shoot **one continuous uncut take** (4K 16:9 landscape with a little breathing room around the laptop so you can also crop a clean 9:16 vertical Short):

1. **Maximize your Terminal window** on the MacBook display and bump font size so the 24-bit ANSI drum pads, 6 glowing PVC tubes, live thermal bar, and green **`SPEAKERS MUTED`** badge are readable on a phone screen.
2. **Keep the trackpad and keyboard in frame** so viewers can see both hands stay completely off the laptop throughout the solo.
3. **Show the mute proof on camera:** at the start of the recording, tap the MacBook's Mute key (or open the menu bar volume slider) so macOS displays the muted speaker icon right before the countdown hits zero.

---

## 5. Roll the live take

1. Mute macOS speakers (press the Mute key, or run `osascript -e 'set volume with output muted'`).
2. Start camera + external audio recorder.
3. Kick off the hero solo with the 5-second camera slate, acoustic sync clap, and CoreAudio mute gate:

```bash
./trackpad-drum-solo play presets/blue-man-glass.json \
  --glass glass_profile.json \
  --max-amp 0.75 \
  --slate 5 \
  --sync-clap \
  --require-muted
```

*(Shortcut for the hero preset: `./trackpad-drum-solo demo --glass glass_profile.json --slate 5 --sync-clap --require-muted`. Add `--no-voice` if you want to skip the 2-second deadpan trackpad-voice cold open.)*

4. Pull both hands completely away from the laptop during the 5-second countdown.
5. At `t = 0`, `--sync-clap` fires a single sharp rimshot + full-screen visual flash (your alignment spike for `ffmpeg`), followed by the cold open and the 4-act solo.
6. Let the final crash choke ring clean for 2 seconds before reaching for the camera.

### Thermal etiquette between takes
- **Wait 60–90 seconds between full live takes** so the Taptic Engine coil cools completely.
- **Do not loop live haptic runs back-to-back** (see `os6/nospeaker` Issue #15). The built-in 5-second rolling thermal governor protects against intra-solo spikes, and a short cooldown between takes protects against cumulative heat.
- Watch the live thermal bar in the TUI: healthy presets stay green/low-yellow (`< 0.45`) with zero hard clamping.

---

## 6. Post-production (`scripts/mux_recording.sh`)

Once you have your raw camera clip (and optional close-mic WAV), use `scripts/mux_recording.sh` to align audio on the `--sync-clap` spike, apply gentle high-pass + compression + loudness normalization tuned for quiet Force Touch glass, and export all three deliverables:

- **`<name>-16x9.mp4`** (1920×1080 landscape) — YouTube & `nicklosier.com/trackpad-drum-solo` embed
- **`<name>-9x16.mp4`** (1080×1920 vertical) — LinkedIn & YouTube Shorts
- **`<name>-readme.gif`** (palette-optimized loop) — copy to `assets/demo.gif` for `README.md`

```bash
# Camera video + external close-mic WAV, auto-aligned on the --sync-clap spike
./scripts/mux_recording.sh --video take1.mov --audio mic.wav --detect-clap --out-dir renders/

# Camera audio only, or inspect all flags (manual --audio-offset, --trim-start, --dry-run, etc.)
./scripts/mux_recording.sh take1.mov
./scripts/mux_recording.sh --help
```

*(Quick verification before publishing: watch the exported 16:9 and 9:16 MP4s with headphones to confirm lip/flash sync on the `--sync-clap` hit, zero clipping, and legible `SPEAKERS MUTED` text on mobile.)*

---

## 7. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `calibrate` records silence or fails with mic permission error | macOS blocked Terminal microphone access | **System Settings → Privacy & Security → Microphone** → toggle ON for your terminal app (Terminal / iTerm2 / Ghostty), fully quit and reopen the terminal, then re-run `calibrate`. |
| Gatekeeper or managed-Mac endpoint security blocks `./trackpad-drum-solo` | `./build.sh` ad-hoc signs locally (`codesign -s - -f`), and the binary dynamically loads private `MultitouchSupport.framework`. Corporate MDM / binary allowlisting on a work Mac may block unsigned/ad-hoc binaries. | **Do not try to bypass endpoint security.** Run live haptic builds on a personal MacBook (or a personal Mac paired with an external Magic Trackpad 2+ via `--external`). |
| `--require-muted` exits non-zero even though laptop speakers sound quiet | CoreAudio checks the *default* output device — a connected Bluetooth headset, monitor audio, or USB DAC may still be unmuted. | Switch macOS output to **MacBook Pro Speakers** and mute it (or mute the active default output), then re-run. |
| Trackpad sounds faint or thin | Desk mat damping, palm resting on chassis, or noisy calibration room. | Put the MacBook bare on a hard wooden desk, keep hands off, and re-run `calibrate` in a quiet room. Confirm `--external` wasn't passed by mistake. |
| Timing feels sluggish or choppy after a macOS beta update | `MultitouchSupport.framework` is a private Apple API and occasional OS developer betas change HID actuator timing. | Run `--render-wav renders/check.wav` to confirm the score/synth is clean; if only live haptic mode lags, the macOS beta driver changed. |
| Terminal cursor/colors look weird after an abnormal kill | Normal Ctrl-C (`SIGINT`) restores the terminal and calls `MTActuatorClose`, but `kill -9` skips teardown. | Run `tput cnorm && reset`. |

---

*Views are my own and do not represent any employer.*
