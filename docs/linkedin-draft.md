# LinkedIn Follow-Up Drafts

Closes the loop on the Dec 7 post:
> *"creative hack of the day! trackpad drum solo up next on my mbp!"*
> (reposting Sanyam Verma's clip of Cody Collier's `os6/nospeaker`)

Attach the single-take video (speakers muted on screen, terminal showing `SPEAKERS MUTED`, USB-C Magic Trackpad bare on wood, hands off the glass). Replace `[LINK: ...]` and `[INSERT: ...]` before posting.

---

## Option A — Casual & Direct

Following up on yesterday's `nospeaker` repost: I spent an evening turning a muted USB-C Magic Trackpad on bare wood into a Christmas glass-bell and Blue Man Group PVC-pipe kit. Force Touch glass barely moves air below 150 Hz, so the rock songs I tried first sounded thin and quickly got cut, while hollow PVC overtones and a zero-bend tubular bell sit right in its loudest midrange (*Carol of the Bells*, *Jingle Bells*, and *Silver Bells* click in two seconds). I also put a 5-second rolling heat cap in front of the motor (inspired by `nospeaker` Issue #15) and wired an offline WAV preview into `agy` with Gemini 4 Neon (`gemini-4-neon-high` drafts patterns, regular Python checks safety limits, and `gemini-4-neon-medium` listens to the audio before touching the trackpad) — [INSERT: live Gemini 4 Neon run timing, thermal peak, and critic score from `./examples/run-via-agy.sh`]. Code and a 3-minute write-up are here if you want to try it on bare wood with speakers muted: [LINK: https://github.com/n0012/trackpad-drum-solo] · [LINK: https://nicklosier.com/trackpad-drum-solo] · [LINK: https://youtube.com/shorts/...]

Credit to Cody Collier (`os6/nospeaker`) and Sanyam Verma. Views are my own and do not represent any employer.

---

## Option B — Slightly More Technical

Promise kept: here is a muted USB-C Magic Trackpad playing *Carol of the Bells*, *Jingle Bells*, and *Silver Bells* (plus a Blue Man Group PVC groove) with zero speaker audio and hands off the glass. Because Force Touch peaks near 1 kHz and drops off below 150 Hz, a 19-voice kit built around 6 PVC tubes and a crystalline tubular bell fit vibrating glass way better than rock covers, all guarded by a 5-second rolling thermal cap so the actuator stays cool. For new tracks, an offline `--render-wav` twin lets Gemini 4 Neon (`gemini-4-neon-high` to draft, `gemini-4-neon-medium` to review the WAV) iterate without wearing out the glass — [INSERT: live Gemini 4 Neon run timing, thermal peak, and critic score from `./examples/run-via-agy.sh`]. Repo (4 curated tracks, zero-dep Swift + Python validator) and a 3-minute write-up here: [LINK: https://github.com/n0012/trackpad-drum-solo] · [LINK: https://nicklosier.com/trackpad-drum-solo] · [LINK: https://youtu.be/...]

Built on Cody Collier's `os6/nospeaker` (MIT) and sparked by Sanyam Verma's post. Views are my own and do not represent any employer.
