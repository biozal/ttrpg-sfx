# Formats

Why Opus at 96k in an `.ogg`, with the measurements.

---

## The decision

**Opus @ 96k, `.ogg` container.** 14 MB for the whole library instead of 276 MB,
with no quality or looping cost.

All measured on a 117 s stereo bed (20 MB WAV source):

| Format | Size | Verdict |
|---|---|---|
| **opus** (.ogg) | **883 KB** | **Chosen.** Half of mp3, no encoder padding. |
| mp3 @ 128k | 1.8 MB | Fallback for old browsers. Plays anywhere. |
| m4a (AAC) @ 128k | 1.8 MB | **Avoid for loops** — +5.4 ms encoder padding. |
| WAV | 19.7 MB | What we keep on disk as the master. |

Library totals: **276 MB → 14 MB (opus)** or **25 MB (mp3)**.

---

## Bitrate: 96k is plenty, and this was measured

Rain and crowd noise are high-entropy — broadband noise is the hardest thing for
any codec, and the obvious worry is that 96k quietly lops off the top end.

It doesn't. Energy above 15 kHz on `storm_heavy`, the worst case in the library:

| | above 15 kHz |
|---|---|
| source WAV | −45.2 dB |
| opus 160k | −44.5 dB |
| opus 128k | −44.4 dB |
| **opus 96k** | **−44.4 dB** |
| opus 64k | −44.4 dB |

The band survives intact all the way down to 64k. The model's output is
naturally band-limited, so raising the bitrate buys file size and nothing else.
96k is the pick with comfortable margin; pass `opus 128k` if you want headroom
for its own sake.

---

## On MP3 and gapless looping

Encoder padding is a real concern in principle — MP3 traditionally adds silence
at the head and tail, which would put a click at a loop seam and undo the
crossfade work.

**Measured, it doesn't happen here.** In Chromium's Web Audio decoder, MP3
round-tripped to *exactly* 117.0000 s with zero padding — it honors the LAME
gapless tag. Opus was likewise exact.

So MP3 loops cleanly too. Opus's real advantage is simply being **half the size**.

AAC's padding, by contrast, is real and measurable: **+5.4 ms**, which is why m4a
is the one format to avoid for looping ambience. (For one-shot spells it wouldn't
matter, but there's no reason to reach for it.)

The `<audio loop>` element gaps regardless of codec — that's a property of the
element, not the format. See [soundboard.md](soundboard.md).

---

## Container: .ogg, not .mp4

**Opus-in-MP4 does not play in Safari's `<audio>` element.** Opus goes in `.ogg`.

If you want an MP4 for some other reason, that means AAC, which means the
padding above.

---

## Browser support

| Browser | Opus in .ogg |
|---|---|
| Chrome / Edge | since 2014 |
| Firefox | since 2012 |
| **Safari** | **18.4+ only** (2024) |

Safari is the one to think about. On a current Mac you're fine. It only matters
if you hand files to a player on an older device.

### The mp3 fallback

Regenerate in ~10 seconds:

```bash
./web-encode.sh output/ready web/audio-mp3 mp3
```

Then flip two constants at the top of the `<script>` in `web/index.html`:

```js
const AUDIO_DIR = "audio-mp3";   // was "audio-opus"
const EXT = "mp3";               // was "ogg"
```

The mp3 set is deliberately **not** kept on disk or in git. A parallel copy goes
stale the moment you add a scene, and you'd only find out when a player hit a
404. Generating it on demand is cheaper than keeping it honest.

---

## The 192 kHz trap

ffmpeg's `loudnorm` filter internally resamples to **192 kHz** and will happily
write that out. The first version of `normalize.sh` did exactly this and produced
85 MB files that sounded identical to the 19.7 MB ones.

`normalize.sh` now reads the source's rate and channel count and pins the output
back to them:

```bash
read -r SR CH < <(ffprobe -v error -select_streams a:0 \
    -show_entries stream=sample_rate,channels -of csv=p=0 "$f" | tr ',' ' ')
ffmpeg -i "$f" -af "loudnorm=..." -ar "$SR" -ac "$CH" -c:a pcm_s16le "$out"
```

Worth remembering any time `loudnorm` appears in a chain.
