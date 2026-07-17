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
