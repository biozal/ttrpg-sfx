---
name: generate-ambience
description: Generate looping background ambience for a tabletop RPG session using the local Stable Audio 3 model — crowd noise, taverns, storms, weather, caves, dungeons, forests, marketplaces, ships, room tone, and any other continuous scene bed. Use this whenever the user wants an ambient loop, background audio, room tone, "crowd noise", weather sounds, or a scene/location soundscape for D&D, Pathfinder, or any TTRPG — including when they just describe a place ("I need something for the tavern scene", "make me a rainy moor") without saying the words "ambience" or "generate". For short one-off sound events like spells, impacts, or hits, use generate-spell-sfx instead.
---

# Generate Ambience

Long, seamlessly looping scene beds. Runs entirely locally on Apple Silicon;
generation is ~1 second for a 2-minute stereo bed, so iterate freely rather than
agonizing over the first prompt.

## Prerequisite

Run from the `ttrpg-sfx` repo root, with `./setup.sh` already done. If
`stable-audio-3/optimized/mlx/sa3` doesn't exist, stop and tell the user to run
`./setup.sh` first.

## The command

```bash
./new-sound.sh --type ambience --name <snake_case> --prompt "<prompt>" [--negative "music"]
```

It runs the whole ambience pipeline: generate 120 s → crossfade the tail over the
head for a seamless loop → normalize to −20 LUFS → encode to Opus. It prints the
exact line to paste into the soundboard.

Options worth knowing: `--seconds N` (≤120), `--cfg N` (raise to 4–6 if the model
ignores part of the prompt), `--negative "<text>"`, `--seed N` (reproduce; every
run prints its seed).

## Writing the prompt — this is the whole job

**Describe physical sources, spaces, and materials. Never mood.** The model was
trained on recordings of real things. It has no idea what "ominous" sounds like;
it knows exactly what a stone hall does to a voice.

Reach for three slots:

1. **Sources** — what is vibrating? `rain`, `voices`, `mugs clinking`, `chains`,
   `crackling flames`, `creaking timbers`, `footsteps on cobblestone`
2. **Space** — where? `wooden room`, `deep cave`, `vast cathedral interior`,
   `open field`, `narrow stone corridor`
3. **Character** — how? `distant`, `torrential`, `gentle`, `echoing`, `muffled`,
   `oppressive`

Ambience wants a **steady state** — a scene that could plausibly continue forever.
Name several simultaneous layers. Avoid words implying a single event.

| Weak | Strong |
|---|---|
| `crowd noise` | `busy medieval tavern, crowd talking and laughing, mugs clinking, crackling fireplace, wooden room` |
| `scary dungeon` | `dark stone dungeon corridor, distant chains rattling, faint dripping, oppressive low drone` |
| `storm` | `heavy thunderstorm, torrential rain, close cracking thunder, howling wind` |

Worked examples:

```bash
./new-sound.sh --type ambience --name market_dawn \
  --prompt "medieval market square at dawn, scattered voices, carts rolling on cobblestone, distant chickens, light wind"

./new-sound.sh --type ambience --name mine_deep \
  --prompt "deep mine shaft, dripping water echoing, distant pickaxe strikes on rock, low rumbling, still air"
```

**`--negative "music"` is the most useful flag here.** The model saw a lot of
music in training and will happily score your rainstorm. If a bed keeps growing a
melody, add `--negative "music, melody, drums, singing"`.

## Putting it on the board

`new-sound.sh` prints the line. Add it to the `Ambience` section in
`web/index.html`:

```js
{
  title: "Ambience",
  defaults: { loop: true, fade: 1.5 },
  items: [
    ["market_dawn", "Market — Dawn"],   // ← add here
  ],
}
```

Label convention is `Place — Variant` (em dash), e.g. `Tavern — Busy`,
`Storm — Distant`. The script suggests a plain-cased label; improve it to match.

Then, if the user is happy, add the prompt to `SCENES` in `generate-library.sh`
so it survives a full rebuild:

```bash
"market_dawn|medieval market square at dawn, scattered voices, carts rolling on cobblestone, distant chickens, light wind"
```

Skipping this step is the usual way a sound gets silently lost — a later
`./generate-library.sh --web` only rebuilds what's in `SCENES`.

## Judging the result

You can't hear it. Don't claim it sounds good. Do:

- offer it to the user with `afplay <path>`, or send the file
- report measurable facts if useful: duration, peak, mean level
- if they don't like it, change the **prompt**, not the pipeline

**A quiet result is often correct.** A "quiet tavern" measured −55 dB mean with
−15.8 dB peaks — that's real, sparse content, not a failure. The −20 LUFS
normalization already handles cross-scene consistency.

## More

- `docs/prompting.md` — fuller prompting guide, variations, inpainting
- `docs/pipeline.md` — what each stage does and why
- `docs/soundboard.md` — how the web player works
