# Pipeline

Every stage, what it does, and the measurement that justifies it.

---

## Ambience: generate → loop → normalize → encode

```bash
./generate-library.sh --web     # all four stages, ~65s for 14 scenes
```

Or a stage at a time, if you want to inspect the intermediate output:

```bash
./generate-library.sh --loop                     # generate + loop
./normalize.sh output/loops output/ready -20     # normalize
./web-encode.sh output/ready web/audio-opus      # encode
```

| Stage | In → Out | What changes |
|---|---|---|
| generate | prompt → `output/*.wav` | 120 s, 44.1 kHz stereo |
| loop | → `output/loops/*.wav` | 117 s, tail crossfaded over head |
| normalize | → `output/ready/*.wav` | −20 LUFS, matched across scenes |
| encode | → `web/audio-opus/*.ogg` | 20 MB → 883 KB |

### generate-library.sh

Edit the `SCENES` array — `name|prompt`, one per line:

```bash
SCENES=(
"tavern_busy|busy medieval tavern interior, crowd of people talking and laughing, mugs clinking, crackling fireplace"
"storm_heavy|heavy thunderstorm, torrential rain, close cracking thunder, howling wind"
)
```

Flags: `--loop` (generate + loop), `--web` (all four stages).

Adding a scene to the soundboard means adding it to `SCENES` **and** to the
`Ambience` section in `web/index.html`.

### make-loop.sh

```bash
./make-loop.sh input.wav output.wav [crossfade_seconds]   # default 3
```

Generated ambience starts and stops at arbitrary points, so a naive repeat
clicks at the seam. This feeds the same clip to `acrossfade` split at
`duration - crossfade`, blending the outgoing tail into the incoming head —
exactly the seam a loop player hits.

The output is `crossfade` seconds shorter. 120 → 117 at the default.

### normalize.sh

```bash
./normalize.sh <in_dir> <out_dir> [LUFS_target]    # default -20
```

EBU R128 loudness normalization. −23 is broadcast standard; −20 is a reasonable
background-bed level that leaves headroom to talk over.

**Measured:** raw beds spanned −13.5 dB (battle) to −55 dB (quiet tavern), a
41 dB spread. After normalizing: −19.9 to −26.1 dB, ~6 dB — and the residual
variation is natural dynamics, which you want to keep.

> **Watch out:** ffmpeg's `loudnorm` internally resamples to 192 kHz and will
> write that out — 85 MB per file. `normalize.sh` pins rate/depth back to the
> source (19.7 MB, identical audio). This bit us once already.

---

## Spells: generate → trim → peak-normalize → bake fades → encode

```bash
./generate-spells.sh          # all stages, ~15s for 20 spells
./generate-spells.sh --wav    # stop before the opus encode
```

Deliberately different from the ambience path at every stage:

| | Ambience | Spells |
|---|---|---|
| length | 120 s | 6 s → trimmed to ~3–6 s |
| looping | crossfade-looped | **not looped** |
| normalization | **LUFS** (−20) | **peak** (−1 dBFS) |
| fades | applied live by the app | **baked into the file** (5 ms in, 120 ms out) |

### Why peak, not LUFS

Loudness-normalizing a 6-second explosion squashes the transient that makes it
land. A fireball is *mostly* transient. Peak normalization keeps the punch and
only lines the clips up so one spell isn't twice as loud as the next.

It matters — measured raw spell peaks:

```
fireball        -0.0 dB      ← already at full scale
lightning_bolt  -0.0 dB
chain_lightning -4.2 dB
healing_word   -10.9 dB
cure_wounds    -19.2 dB      ← 19 dB below fireball
```

Left alone, cure wounds would be inaudible next to fireball. All 20 now sit at
exactly −1.0 dB.

### Why bake the edge fades in

A 5 ms fade-in kills the click from starting mid-waveform; a 120 ms fade-out
keeps the tail from ending on a hard edge. With both already in the file, the
soundboard can fire spells at `Fade = 0` — instant attack, no click. That's why
spell pads default to 0 s fade while ambience defaults to 1.5 s.

Trailing silence is trimmed first (`silenceremove` at −50 dB), so the pad
releases the moment the sound is done instead of sitting lit through dead air.

### A parsing trap worth knowing about

The peak is read with an anchored `sed`, not a bare number grep:

```bash
# Right:
PEAK=$(ffmpeg ... -af volumedetect -f null - 2>&1 | sed -n 's/.*max_volume: \(.*\) dB/\1/p')

# Wrong — this returns "0", from "[Parsed_volumedetect_0 @ ...]":
PEAK=$(ffmpeg ... | grep -m1 max_volume | grep -oE '[-0-9.]+' | head -1)
```

ffmpeg prefixes the line with the *filter's name*, which ends in `_0`. A loose
number grep happily returns that as the peak, silently flattening every file to
the same gain. This shipped broken once and was only caught by measuring the
output. The script now also hard-fails if the peak can't be read, rather than
carrying on with a wrong number.

---

## Music: generate → clean-end + loop → encode both

```bash
./generate-music.sh          # 30 tunes, both forms, ~1:45
./generate-music.sh --wav    # stop before opus
```

Uses the **sm-music** model, not sm-sfx. Everything is instrumental — a strong
negative prompt (`vocals, singing, voice, choir, lyrics, ...`) keeps singing out,
and each prompt names a specific 1–3 instrument ensemble so the model doesn't
inflate the arrangement.

Every song is produced in **two forms**, because tavern music has two table uses:

| Form | Path | For |
|---|---|---|
| clean end | `output/music/<name>.wav` | plays once with a graceful 2 s fade-out |
| seamless loop | `output/music-loops/<name>.wav` | tail crossfaded over head, loops forever |

Both encode to opus: `<name>.ogg` (loop) and `<name>_once.ogg` (clean end). The
soundboard's ∞/1× toggle picks between them per track — see
[soundboard.md](soundboard.md#music-variants).

Normalized to **−18 LUFS** (a touch louder than the −20 ambience beds — music is
more foreground). Same LUFS approach as ambience, not the peak approach spells
use: a tune has sustained level, not one transient to protect.

**Steps, CFG, and prompt balance matter more for music than anything else.** All
three were tuned by same-seed A/B listening; the settings are not arbitrary.

- **Steps: 25.** `sa3` defaults to 8, fine for short noisy SFX but leaving
  sustained music full of intermittent artifacts between the notes — the model
  hasn't had enough passes to resolve clean tones. 25 clears it (~1 s per 45 s).

- **CFG: 3.0 for fast tunes, 3.5 for ballads.** This is the big one. CFG above ~3
  with a prominent drum in the mix oversaturates into audible distortion — a
  "screwed-up EQ" sound. Isolated with a same-seed cfg ladder (3.0/3.5/4.0/4.5):
  3.0 was the last clean rung. So fast tunes generate at 3.0 and get their low-end
  from the **prompt** (a named deep drum), not from cranked guidance. Ballads have
  no heavy drum to distort and hold together at 3.5.

- **Drum-vs-melody balance is a prompt job, not a mix job.** A single generation
  is one mixed stream — you can't turn the drum down afterward. Ask for a "driving
  bass drum" and it buries the melody; the fast prompts instead lead with the
  melodic instrument and place the drum "soft / gently / underneath".

- **Percussion must be named as PERIOD instruments, or you get a modern kick.**
  This one cost the most iteration. Prompting "bass drum" / "deep drum" makes
  sm-music render a modern kick — rap and rock beats under a medieval tune. The
  fix is twofold: name **frame drum** or **bodhran** (both period, both capable of
  low-end; tabor tested unreliable — it often didn't render at all), and actively
  negate the modern kit (`MODERN` in the script: kick drum, bass drum, drum
  machine, rap, hip hop, rock, pop, …). Fast tunes alternate frame drum and
  bodhran so 20 pieces don't share one backing track.

- **Fast tunes are seed-pinned.** Each fast entry ends in `|<seed>`, so the
  approved roll is reproducible across rebuilds. Ballads are not pinned (they were
  never problematic and the model does them reliably) — a full run re-rolls them.
  Use `--fast` / `--slow` to regenerate only one tempo and leave the other alone.

- **No post EQ.** Boosting the low end to fake more thump only made it boomy; the
  un-EQ'd drum tone at cfg 3.0 sounded best. The −18 LUFS loudnorm (with a
  −1.5 dBTP limiter) is the only level processing, and it's also what removes the
  clipping that raw `sa3` output has at full scale.

- **Negative prompt kept minimal:** `vocals, singing, voice, choir, lyrics` plus
  `slow, ballad` (fast) or `fast, frantic` (slow). Frequency-shaping terms like
  "thin, tinny" that an earlier version carried actively coloured the sound at
  higher guidance — dropped.

## web-encode.sh

```bash
./web-encode.sh <in_dir> <out_dir> [format] [bitrate]

./web-encode.sh output/ready web/audio-opus            # opus @ 96k (default)
./web-encode.sh output/ready web/audio-mp3  mp3        # mp3 fallback
./web-encode.sh output/ready web/audio-opus opus 128k  # headroom
```

See [formats.md](formats.md) for why Opus, why 96k, and why not m4a.

---

## Timings (M5 Max, 128 GB)

| Job | Time |
|---|---|
| one 120 s ambience bed | **~0.75 s** (80× realtime) |
| 14 beds → looped → normalized → opus | **~65 s** |
| 20 spells → trimmed → normalized → opus | **~15 s** |
| whole library from scratch | **~80 s** |

Peak RAM during generation: **2.4 GB**. The 128 GB is almost entirely idle —
this model is small and fast, and the bottleneck is your prompt-writing, not the
hardware.
