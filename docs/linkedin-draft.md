# LinkedIn Follow-Up Drafts

Closes the loop on the Dec 7 post:
> *"creative hack of the day! trackpad drum solo up next on my mbp!"*
> (reposting Sanyam Verma's video of Cody Collier's `os6/nospeaker`)

Attach the **9:16 vertical** or **16:9 single-take video** (system volume muted on screen, terminal showing `SPEAKERS MUTED`, hands off the laptop, desk audio live). Replace `[LINK: ...]` placeholders before posting. No hashtag walls.

---

## Option A — Short & Punchy (Best with Auto-Play Video)

Yesterday I saw Cody Collier's `nospeaker` turn a MacBook trackpad into a speaker and promised a trackpad drum solo. Here it is — speakers muted, hands off the laptop, all sound coming off the Force Touch glass.

Turns out a MacBook's Taptic Engine is a terrible subwoofer. Below 150 Hz it barely whispers; between 200 Hz and 2 kHz it sings, with sharp resonant peaks unique to every pane of glass. As a drummer who plays a MIDI-modded Roland TD-17 at home, fighting the physics to fake a stadium kick felt backwards. Lean into the mid-range resonances instead, and what do you get?

A Blue Man Group PVC-pipe percussion kit.

So I built `trackpad-drum-solo` on top of `nospeaker`'s `MultitouchSupport` bindings:
- A 10-second mic sweep (`calibrate`) that maps my glass's resonant peaks and tunes 6 pitched PVC tubes to hit them
- A 12-voice percussion + 6-pipe Swift synth with flams, drags, buzz rolls, hi-hat chokes, and a 5-second rolling thermal governor (because `nospeaker` Issue #15 proved you can cook an actuator if you drive it at 1.0 continuously)
- A closed-loop Antigravity (`agy`) + Gemini composer that writes the solo, renders a `--render-wav` acoustic twin, listens to its own render, and revises the groove before the motor ever fires

Watch with sound up — and yes, the speakers really are off.

Code: [LINK: https://github.com/n0012/trackpad-drum-solo]
Full write-up (the physics, the thermal cap, and what didn't work): [LINK: https://nicklosier.com/trackpad-drum-solo]
YouTube: [LINK: https://youtube.com/shorts/...]

Huge credit to Cody Collier (`os6/nospeaker`) for cracking the private haptic API wide open, and Sanyam Verma for putting it in my feed.

*Views are my own and do not represent any employer.*

---

## Option B — The "Three Constraints" Engineering Cut

Promise kept: a MacBook Pro playing a 50-second Blue Man Group-inspired drum solo with the speakers muted — straight off the Force Touch trackpad.

Three real constraints shaped the entire build, and none of them were what I expected going in:

1. **The glass picks the instrument.** Force Touch actuators peak between 500 Hz and 2 kHz and have model-specific dead spots. Faking a 50 Hz kick drum on glass sounds like a mosquito. Leaning into hollow cylindrical overtones (pvc_1 through pvc_6) tuned to my own trackpad's measured resonance peaks turned a hardware limitation into the whole sound.
2. **Physical hardware needs guardrails before the first note.** When I built `reachy-beat-robots` earlier this year, an over-aggressive outro literally walked my Reachy Mini off the table. On a MacBook, `nospeaker` Issue #15 showed sustained `level=1.0` sweeps can permanently latch an actuator fault. So the engine enforces a hard 0.75 default amp ceiling, `sum(weights) <= 1.0`, mandatory breakdown cooldowns, and a 5-second rolling thermal governor that ducks gain before the coil heats up.
3. **DSP measures, Gemini interprets.** Same rule as Reachy: deterministic math handles timing, glass calibration, and thermal budgets; Antigravity (`agy`) + Gemini composes the 4-act groove, listens to an offline `--render-wav` acoustic twin, and critiques its own pocket before anything touches real hardware.

[INSERT: 1 crisp sentence after recording on the real MBP — e.g. "Loudest peak on my glass landed at XXX Hz, and taking the laptop off the desk mat doubled the volume."]

Repo (Swift CLI + Python twin + AGY loop): [LINK: https://github.com/n0012/trackpad-drum-solo]
Deep dive: [LINK: https://nicklosier.com/trackpad-drum-solo]
Video: [LINK: https://youtu.be/...]

Built on the shoulders of Cody Collier's `os6/nospeaker` (MIT) and sparked by Sanyam Verma's post yesterday.

*Views are my own and do not represent any employer.*
