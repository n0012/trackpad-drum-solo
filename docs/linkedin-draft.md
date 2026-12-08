# LinkedIn Follow-Up Drafts

Closes the loop on the Dec 7 post:
> *"creative hack of the day! trackpad drum solo up next on my mbp!"*
> (reposting Sanyam Verma's clip of Cody Collier's `os6/nospeaker`)

Attach the single-take video (speakers muted on screen, terminal showing `SPEAKERS MUTED`, USB-C Magic Trackpad bare on wood, hands off the glass). Replace `[LINK: ...]` and `[INSERT: ...]` before posting.

---

## Option A — Casual & Direct

Following up on yesterday's `nospeaker` repost: I spent an evening turning a muted USB-C Magic Trackpad on bare wood into a Blue Man Group PVC-pipe and holiday glass-bell kit. Force Touch glass barely moves air below 150 Hz, so fake rock kicks fall flat, while hollow `3×` PVC overtones and a zero-bend tubular bell sit right in its loudest 440–1,500 Hz range (*Carol of the Bells* and *Jingle Bells* click in two seconds). I also put a 5-second rolling thermal cap in front of the actuator (inspired by `nospeaker` Issue #15) and wired an offline WAV twin into `agy` with Gemini 4 Neon (`gemini-4-neon-high` composes, deterministic Python verifies thermal load, and `gemini-4-neon-medium` listens to the WAV before touching hardware) — [INSERT: live Gemini 4 Neon run timing, thermal peak, and critic score from `./examples/run-via-agy.sh`]. Code and notes are open source if you want to try it on bare wood with speakers muted: [LINK: https://github.com/n0012/trackpad-drum-solo] · [LINK: https://nicklosier.com/trackpad-drum-solo] · [LINK: https://youtube.com/shorts/...]

Credit to Cody Collier (`os6/nospeaker`) and Sanyam Verma. Views are my own and do not represent any employer.

---

## Option B — Slightly More Technical

Promise kept: here is a muted USB-C Magic Trackpad playing *Carol of the Bells* and *Jingle Bells* (plus Blue Man Group PVC percussion) with zero speaker audio and hands off the glass. Because Force Touch peaks near 1 kHz and drops off below 150 Hz, a 19-voice kit built around 6 PVC tubes and a crystalline tubular bell fit the hardware much better than mimicking a rock kit, all guarded by a 5-second rolling thermal limiter so the coil stays cool. For new grooves, an offline `--render-wav` twin lets Gemini 4 Neon (`gemini-4-neon-high` to write, `gemini-4-neon-medium` to review the WAV) iterate without wearing out the actuator — [INSERT: live Gemini 4 Neon run timing, thermal peak, and critic score from `./examples/run-via-agy.sh`]. Repo (9 presets, zero-dep Swift + Python validator) and write-up here: [LINK: https://github.com/n0012/trackpad-drum-solo] · [LINK: https://nicklosier.com/trackpad-drum-solo] · [LINK: https://youtu.be/...]

Built on Cody Collier's `os6/nospeaker` (MIT) and sparked by Sanyam Verma's post. Views are my own and do not represent any employer.
