# LinkedIn Follow-Up Drafts

Closes the loop on the Dec 7 post:
> *"creative hack of the day! trackpad drum solo up next on my mbp!"*
> (reposting Sanyam Verma's clip of Cody Collier's `os6/nospeaker`)

Attach the single-take video (speakers muted on screen, terminal showing `SPEAKERS MUTED`, USB-C Magic Trackpad bare on wood, hands off the glass). Replace `[LINK: ...]` and `[INSERT: ...]` before posting.

---

## Option A — Casual & Direct

Following up on yesterday's `nospeaker` repost: I spent an evening turning a muted USB-C Magic Trackpad on bare wood into a Blue Man Group PVC-pipe and holiday glass-bell kit. Force Touch glass barely moves air below 150 Hz, so fake rock kicks fall flat, while `3×` PVC overtones and a zero-bend tubular bell sit right in its loudest 440–1,500 Hz range (*Carol of the Bells* and *Jingle Bells* click in two seconds). Sending 250 Hz packets down a 125 Hz USB-C HID pipe turned 152 BPM *Wipe Out* into slow motion until I added wall-clock playback, adaptive slice pacing, and a 5-second thermal cap inspired by `nospeaker` Issue #15. For new patterns, an offline WAV twin lets `agy` + Gemini 4 Neon compose (`gemini-4-neon-high`) and listen to its own render (`gemini-4-neon-medium`) before touching hardware — [INSERT: live Gemini 4 Neon run timing, thermal peak, and critic score from `./examples/run-via-agy.sh`]. Code and notes: [LINK: https://github.com/n0012/trackpad-drum-solo] · [LINK: https://nicklosier.com/trackpad-drum-solo] · [LINK: https://youtube.com/shorts/...]

Credit to Cody Collier (`os6/nospeaker`) and Sanyam Verma. Views are my own and do not represent any employer.

---

## Option B — Slightly More Technical

Promise kept: here is a muted USB-C Magic Trackpad playing *Carol of the Bells* and *Jingle Bells* (plus Blue Man Group PVC percussion) with zero speaker audio and hands off the glass. Because Force Touch peaks near 1 kHz and drops off below 150 Hz, a 19-voice kit built around 6 PVC tubes and a crystalline tubular bell fit the hardware much better than mimicking a rock kit. Live USB-C testing also caught a real transport bug: 250 Hz packets saturated the trackpad's 125 Hz HID pipe 2×, dragging 152 BPM *Wipe Out* until I added wall-clock locking, EWMA adaptive HID pacing (`--slice-ms`), and a 5-second rolling thermal cap. An offline `--render-wav` twin lets Gemini 4 Neon (`gemini-4-neon-high` to write, `gemini-4-neon-medium` to review the WAV) iterate on grooves without wearing out the actuator — [INSERT: live Gemini 4 Neon run timing, thermal peak, and critic score from `./examples/run-via-agy.sh`]. Repo and notes: [LINK: https://github.com/n0012/trackpad-drum-solo] · [LINK: https://nicklosier.com/trackpad-drum-solo] · [LINK: https://youtu.be/...]

Built on Cody Collier's `os6/nospeaker` (MIT) and sparked by Sanyam Verma's post. Views are my own and do not represent any employer.
