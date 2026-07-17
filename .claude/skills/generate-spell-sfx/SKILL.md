---
name: generate-spell-sfx
description: Generate short one-shot sound effects for a tabletop RPG using the local Stable Audio 3 model — spells (fireball, lightning bolt, counterspell, healing), weapon hits, impacts, doors, traps, monster roars, and any other single sound event under ~8 seconds. Use this whenever the user wants a spell sound, a sound effect for a specific action or moment, a "one-shot", or names any D&D/Pathfinder spell or attack and wants to hear it — including when they just say "make me a fireball noise" or "I need a sound for when the trap goes off". For continuous looping background like crowd noise, weather, or room tone, use generate-ambience instead.
---

# Generate Spell / One-Shot SFX

Short, punchy single events. Runs locally on Apple Silicon; ~0.5 s to generate,
so iterate freely.

## Prerequisite

Run from the `ttrpg-sfx` repo root, with `./setup.sh` already done. If
`stable-audio-3/optimized/mlx/sa3` doesn't exist, stop and tell the user to run
`./setup.sh` first.

## The command

```bash
./new-sound.sh --type spell --name <snake_case> --prompt "<prompt>"
```

It runs the one-shot pipeline: generate 6 s → trim trailing silence → **peak**
normalize to −1 dBFS → bake in 5 ms/120 ms edge fades → encode to Opus. It prints
the exact line to paste into the soundboard.

`--seconds N` to change length (default 6; keep under 8 — these are events, not
beds). Also `--cfg`, `--negative`, `--seed`.

**Don't hand-roll this with `sa3` directly.** The one-shot pipeline differs from
ambience at every stage — peak instead of LUFS, no crossfade loop, baked edge
fades — and getting it wrong produces spells that click or sit 20 dB below the
others. The script encodes all of it.

## Writing the prompt — this is the whole job

**Describe physical sources and materials. Never mood, never the spell's name
alone.** The model has never read a rulebook. "Eldritch" and "arcane" have no
acoustics. Crackle, hum, boom, and shatter do.

A one-shot wants an **event with an arc** — attack, body, decay. Describe the
sequence:

```
a huge explosion, roaring fireball igniting, deep booming blast and crackling flames
└ attack ────┘  └ body ─────────────────┘  └ decay ─────────────────────────────┘
```

The word **"a"** helps a lot — `a single loud thunderclap` reads as one event;
`thunder` reads as weather.

| Weak | Strong |
|---|---|
| `fireball` | `a huge explosion, roaring fireball igniting, deep booming blast and crackling flames` |
| `magic missile` | `three quick darts of energy firing in sequence, whooshing bolts, soft bright impacts` |
| `counterspell` | `a sharp magical negation, energy collapsing inward and dissipating with a snap` |
| `healing` | `a warm gentle magical chime, soft shimmering bells, glowing and fading` |

Translating a spell into physics — ask what would actually be in the room:

| Spell idea | Physical vocabulary to reach for |
|---|---|
| fire | `roaring`, `igniting`, `crackling`, `whoosh`, `deep boom` |
| lightning | `sharp electric crack`, `arcing`, `crackling sparks`, `rolling thunder` |
| ice/cold | `freezing wind`, `ice crystals forming`, `crystalline crackle`, `frigid whoosh` |
| holy/radiant | `bright ringing tone`, `warm swell`, `resonant chime`, `choral hum` |
| force/shield | `snapping into place`, `shimmering force`, `resonant ring` |
| teleport | `air rushing to fill empty space`, `soft whoosh`, `light shimmer` |
| necrotic/dark | `low descending groan`, `dry rasping`, `hollow drone` |
| negation | `collapsing inward`, `dissipating`, `unravelling`, `soft snap` |

Worked examples:

```bash
./new-sound.sh --type spell --name wall_of_fire \
  --prompt "a wall of flame erupting from the ground, sustained roaring fire, deep whoosh"

./new-sound.sh --type spell --name power_word_kill \
  --prompt "a single devastating percussive impact, deep sub bass hit, sudden silence"

./new-sound.sh --type spell --name trap_dart \
  --prompt "a stone mechanism clicking, then darts firing rapidly and striking wood"
```

This works for anything that is one event, not just spells — weapon hits, doors,
traps, monster roars, chests opening.

## Putting it on the board

`new-sound.sh` prints the line. Add it to the `Spells` section in
`web/index.html`:

```js
{
  title: "Spells",
  defaults: { loop: false, fade: 0 },
  items: [
    ["wall_of_fire", "Wall of Fire"],   // ← add here
  ],
}
```

Label = the spell's real name, title-cased (`Wall of Fire`, `Cone of Cold`).

Spell pads default to `1×` one-shot with **0 s fade** — the edge fades are already
in the file, so they fire with an instant attack and no click. Clicking a playing
spell retriggers it.

Then, if the user is happy, add the prompt to `SPELLS` in `generate-spells.sh` so
it survives a full rebuild:

```bash
"wall_of_fire|a wall of flame erupting from the ground, sustained roaring fire, deep whoosh"
```

Skipping this is the usual way a sound gets silently lost — a later
`./generate-spells.sh` only rebuilds what's in `SPELLS`.

## Judging the result

You can't hear it. Don't claim it sounds good. Offer it with `afplay <path>` or
send the file, and let the user judge. If they don't like it, change the
**prompt** — reach for more specific physical vocabulary from the table above.

Facts you *can* report: duration, and that the peak is at −1.0 dB (every clip is,
by construction — that's the point of peak normalization).

## More

- `docs/prompting.md` — fuller prompting guide
- `docs/pipeline.md` — why spells use peak rather than LUFS normalization, and
  why the edge fades are baked in
- `docs/soundboard.md` — one-shot vs loop behavior in the player
