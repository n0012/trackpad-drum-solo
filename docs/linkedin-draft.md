# LinkedIn Follow-Up Drafts

Closes the loop on the Dec 7 post:
> *"creative hack of the day! trackpad drum solo up next on my mbp!"*
> (reposting Sanyam Verma's video of Cody Collier's `os6/nospeaker`)

Attach the **9:16 vertical** or **16:9 single-take video** (macOS volume muted on screen, terminal showing the green `SPEAKERS MUTED` badge, USB-C Magic Trackpad bare on a wooden desk, hands visibly off the glass). Replace `[LINK: ...]` placeholders before posting. No hashtag walls.

---

## Option A — Holiday Glass Bells × Blue Man Group (Punchy, Best with Auto-Play Video)

Yesterday I saw Cody Collier's `nospeaker` turn an Apple trackpad into a speaker and promised a trackpad drum solo. Here it is — speakers muted, hands off the glass, running live on a USB-C Magic Trackpad sitting bare on a wooden desk.

Turns out Force Touch glass is a terrible subwoofer (barely whispers below 150 Hz) and a shockingly bright resonator between 440 Hz and 2 kHz. As a drummer who plays a MIDI-modded Roland TD-17 at home, fighting the physics to fake a stadium kick felt backwards. Lean into the glass's loudest band instead, and you get two things that pop immediately:

1. **Blue Man Group PVC pipes** (hollow `3×` odd-harmonic tubes + linear funk drums)
2. **December holiday glass bells** — a zero-pitch-bend crystalline tubular `bell` voice (`1× / 2× / 2.756× / 4×` chime harmonics) playing public-domain *Carol of the Bells* (155 bell hits over descending PVC bass + tom rock build) and *Jingle Bells* (sleigh bells + Blue Man PVC funk)

Two real engineering surprises along the way:
- **The 125 Hz USB-C bug:** Driving 4 ms (250 Hz) packets blindly saturated the USB-C Magic Trackpad's 125 Hz HID pipe by 2× and turned 152 BPM *Wipe Out* into slow motion. Switching to wall-clock-locked playback with adaptive EWMA HID pacing (`16 ms` default on `--external`, smooth sustained bursts up to `26 ms`) snapped it dead on tempo.
- **Closed-loop AI direction:** Using Antigravity (`agy`), `gemini-3.1-pro-high` composed a 48.4s original solo in 112s, passed a 5-second rolling thermal safety check (`0.1315 / 0.55`, inspired by `nospeaker` Issue #15), rendered a `--render-wav` acoustic twin, and `gemini-3.7-flash-high` listened to the WAV and graded its own groove `8.8/10` in 35.9s — zero trackpad wear while iterating.

Watch with sound up — and yes, the speakers really are muted.

Code (9 presets, 19 voices, zero-dep Swift + Python twin + AGY loop): [LINK: https://github.com/n0012/trackpad-drum-solo]
Full write-up: [LINK: https://nicklosier.com/trackpad-drum-solo]
YouTube: [LINK: https://youtube.com/shorts/...]

Huge credit to Cody Collier (`os6/nospeaker`) for cracking `MultitouchSupport` wide open and Sanyam Verma for putting it in my feed.

*Views are my own and do not represent any employer.*

---

## Option B — The "Three Real Hardware Lessons" Engineering Cut

Promise kept: a muted USB-C Magic Trackpad playing *Carol of the Bells* (Blue Man Group × TSO style) and *Jingle Bells* on a bare wooden desk — speakers off, hands off the glass, all sound straight off the Force Touch actuator.

Three real constraints shaped the build, and every one of them showed up on actual hardware:

1. **The glass picks the instrument.** Force Touch peaks between 440 Hz and 2 kHz. Fighting it for 50 Hz sub-bass fails; leaning in gave us 6 Blue Man Group PVC pipes + a 19th crystalline tubular `bell` voice that makes public-domain *Carol of the Bells* (155 bell hits) and *Jingle Bells* (58 bell hits) instantly recognizable in two seconds.
2. **USB-C HID is not SPI.** Built-in MacBook trackpads handle 250 Hz (4 ms) packets easily, but a USB-C Magic Trackpad polls HID at 125 Hz (8 ms). Our first live test of 152 BPM *Wipe Out* ran in slow motion until we locked the loop to `mach_absolute_time()` wall clock with adaptive `1.20×` EWMA slice pacing (`--slice-ms`).
3. **Thermal guardrails + an acoustic twin before the motor fires.** `nospeaker` Issue #15 proved sustained `level=1.0` runs can permanently latch an actuator fault (same physical-AI lesson as my Reachy Mini walking off a desk on an early outro). So we built a 5-second rolling thermal governor + an offline `--render-wav` twin. In a live Antigravity (`agy`) run, `gemini-3.1-pro-high` composed a 48.4s solo (peak thermal `0.1315 / 0.55`, 0 clamps) and `gemini-3.7-flash-high` listened to the rendered WAV and passed it at `8.8/10` — 148.7s total before touching hardware.

[INSERT: 1 quick sentence from your final recorded take — e.g. measured live `hid latency` or how loud *Carol of the Bells* sounded off the wooden desk.]

Repo: [LINK: https://github.com/n0012/trackpad-drum-solo]
Deep dive: [LINK: https://nicklosier.com/trackpad-drum-solo]
Video: [LINK: https://youtu.be/...]

Built on the shoulders of Cody Collier's `os6/nospeaker` (MIT) and sparked by Sanyam Verma's post yesterday.

*Views are my own and do not represent any employer.*
