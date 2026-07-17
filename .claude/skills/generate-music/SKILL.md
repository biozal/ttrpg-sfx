---
name: generate-music
description: Generate short instrumental music for a tabletop RPG using the local Stable Audio 3 sm-music model — bard tunes, tavern/inn dances, lute and lyre and harp pieces, piano ballads, fiddle reels, folk jigs, and any small-ensemble instrumental for a scene. Use this whenever the user wants background music, a bard's song, tavern/inn music, a dance tune, a ballad, "something the minstrel is playing", combat or travel music, or names an instrument and mood they want to hear — including vague asks like "I need music for the festival scene". Everything is instrumental (no singing). For sound effects like spells or impacts use generate-spell-sfx; for looping non-musical background like crowd noise or weather use generate-ambience.
---

# Generate Music

Short instrumental pieces — tavern dances, ballads, bard tunes. Uses the
**sm-music** model (a different `--dit` from the sfx one). Runs locally on Apple
Silicon; ~0.7 s per 45-second stereo piece, so iterate freely.

## Prerequisite

Run from the `ttrpg-sfx` repo root, with `./setup.sh` already done. The sm-music
bundle ships with setup. If `stable-audio-3/optimized/mlx/sa3` doesn't exist, tell
the user to run `./setup.sh`.

## Two ways in

**Adding to the curated set (the usual case).** Music lives as a batch in
`generate-music.sh` — a `SONGS` array of `name|tempo|prompt`, and the script
produces every song in two forms (seamless loop + clean ending) and encodes both.
To add songs, append to `SONGS`, run `./generate-music.sh`, then add the names to
the `Music` section in `web/index.html`.

**Auditioning a one-off quickly.** To hear a single idea before committing it to
the set, call the model directly (loop/clean-end processing not applied — this is
just for listening):

```bash
stable-audio-3/optimized/mlx/sa3 \
  --prompt "fast lively solo lute jig, brisk 140 BPM, foot-stomping tavern dance, energetic" \
  --dit sm-music --decoder same-s --seconds 30 --cfg 5 \
  --negative-prompt "vocals, singing, voice, choir, lyrics, slow, ballad" \
  --out "$PWD/output/audition.wav" --play
```

Once the user likes it, add it to `SONGS` and regenerate so it gets both forms.

## Writing the prompt — this is the whole job

**Name the instruments (1–3), the dance form, and — critically — the tempo.**
sm-music drifts slow and mellow if you let it, so up-tempo pieces need active
pushing.

### Tempo is the thing people get wrong

For anything lively, put a **BPM number** and **foot-stomping/driving** language in
the prompt, *and* negate slowness. Without this, "lively jig" still comes out as a
gentle amble.

| Too slow (what you get) | Fast (what an inn wants) |
|---|---|
| `lively lute jig` | `fast lively solo lute jig, brisk 140 BPM, driving plucked rhythm, foot-stomping tavern dance, energetic` |
| `folk fiddle tune` | `blazing fast solo fiddle reel, 160 BPM, frenetic bowing, foot-stomping barn dance, wild and raucous` |

Fast dances and their rough tempos: **jig** ~130–150, **reel** ~150–165,
**hornpipe** ~130 (bouncy dotted), **polka** ~150, **tarantella** ~160 (whirling),
**hoedown** ~165, **saltarello/galliard** ~140 (leaping court dances). Percussion
words help the "stomping" feel: `bodhran drum`, `tabor`, `hand-clapping`,
`foot-stomping`.

Ballads are the easy direction — the model goes there naturally. Just name the
instrument and mood: `slow mournful solo lute, sad medieval ballad, wistful`.

### Two negative prompts

- **Fast pieces:** `vocals, singing, voice, choir, lyrics, slow, ballad, mournful, ambient` — with `--cfg 5` to push hard on the tempo.
- **Ballads:** `vocals, singing, voice, choir, lyrics, fast, frantic` — `--cfg 4`.

`vocals, singing, voice, choir, lyrics` is non-negotiable in both — it's what keeps
the pieces instrumental.

### Keep the ensemble small

Name 1–3 specific instruments. Vague prompts inflate into full orchestras. The
requested palette: plucked (lute, lyre, harp, mandolin, gittern), keys (piano,
harpsichord), bowed/wind (fiddle, cello, recorder, flute, viol), folksy
(hurdy-gurdy, accordion, tin whistle, bagpipes, concertina, dulcimer, bodhran).

## Putting it on the board

Add each name to the `Music` section in `web/index.html`. It's a **variant**
section — each track has two files (`name.ogg` loop, `name_once.ogg` clean end)
and the ∞/1× toggle picks between them, so you only add one line:

```js
{
  title: "Music",
  defaults: { loop: true, fade: 1.0 },
  variants: true,
  items: [
    ["lute_jig", "Lute — Jig"],   // ← one line, both files
  ],
}
```

Label convention: `Instrument — Form` (`Fiddle — Reel`, `Piano — Ballad`) or
`A & B` / `A · B · C` for ensembles. Order fast dances first, ballads last.

## Judging the result

You can't hear it. Offer it with `afplay <path>` or send the file. The two things
the user will react to: **tempo** (if too slow, raise BPM in the prompt and confirm
`slow`/`ballad` are in the negative and cfg is 5) and **singing** (if any voice
leaks, strengthen the vocal negatives). Both are prompt fixes, not pipeline fixes.

## More

- `docs/prompting.md` — fuller prompting guide
- `docs/pipeline.md` — the two-form (loop + clean-end) music pipeline
- `docs/soundboard.md#music-variants` — how the ∞/1× file-swap works
