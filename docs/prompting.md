# Prompting

The single highest-leverage thing in this whole toolkit. Generation takes under
a second, so the prompt is the only real variable.

---

## The core rule

**Describe physical sources, spaces, and materials. Not mood.**

The model was trained on recordings of real things. It has no idea what
"ominous" sounds like. It knows exactly what a stone hall does to a voice, what
rain does on canvas versus on leaves, what a crowd in an enclosed wooden room
sounds like.

Every time a prompt disappoints, the fix is almost always "say what is physically
making the sound."

| Weak | Strong | Why |
|---|---|---|
| `crowd noise` | `busy medieval tavern, crowd talking and laughing, mugs clinking, crackling fireplace, wooden room` | names sources *and* the space |
| `scary dungeon` | `dark stone dungeon corridor, distant chains rattling, faint dripping, oppressive low drone` | "scary" is not a sound; chains and drips are |
| `storm` | `heavy thunderstorm, torrential rain, close cracking thunder, howling wind` | separates the three layers a storm actually has |
| `magic spell` | `a crackling beam of energy firing, low hum, forceful impact` | "magic" has no acoustics; crackle and hum do |
| `epic battle` | `medieval battle, clashing swords and shields, men shouting, chaos` | names the collisions |

---

## The three slots

Most good prompts fill three slots. You don't need all three every time, but
reaching for them is a reliable way to fix a flat result.

1. **Sources** — what is vibrating? `rain`, `thunder`, `voices`, `mugs`,
   `chains`, `footsteps`, `crackling flames`, `creaking timbers`
2. **Space** — where is it? `stone hall`, `wooden room`, `deep cave`,
   `open field`, `vast cathedral interior`, `narrow corridor`
3. **Character** — how is it happening? `distant`, `close`, `torrential`,
   `gentle`, `echoing`, `muffled`, `howling`, `oppressive`

```
heavy thunderstorm, torrential rain, close cracking thunder, howling wind
└─ character ─┘  └── sources ──────────────────────────┘
```

```
deep cave ambience, water dripping into still pools, low echoing rumble, distant wind
└─ space ────────┘  └─ source ─────────────────┘  └─ character + source ─────────┘
```

---

## Ambience vs one-shots

They want different prompt shapes.

**Ambience** (120 s beds) wants a *steady state* — a scene that could plausibly
continue forever. Name several simultaneous layers. Avoid words implying a
single event.

```
busy medieval market square, many voices haggling, footsteps on cobblestone, distant animals
night forest ambience, crickets chirping, owls hooting, gentle wind in leaves
wooden sailing ship at sea, creaking timbers, waves against hull, wind in rigging, gulls
```

**One-shots** (6 s) want an *event with an arc* — attack, body, decay. Describe
the sequence.

```
a huge explosion, roaring fireball igniting, deep booming blast and crackling flames
   └ attack ──┘  └ body ───────────────┘  └ decay ──────────────────────────┘

three quick darts of energy firing in sequence, whooshing bolts, soft bright impacts
a violent burst of shattering glass, ringing concussive crack, falling shards
```

The word **"a"** helps a lot for one-shots — `a single loud thunderclap` reads as
one event; `thunder` reads as weather.

---

## Steering flags

```bash
sa3 --prompt "..." --dit sm-sfx --decoder same-s \
    --seconds 120 \
    --cfg 4.0 \
    --negative-prompt "music, speech, drums" \
    --seed 12345 \
    --out "$PWD/output/thing.wav" --play
```

| Flag | Does | When to reach for it |
|---|---|---|
| `--cfg` | how hard to push toward the prompt (default ~3, try 3–6) | result ignores part of the prompt |
| `--negative-prompt` | push *away* from things | ambience keeps growing a soundtrack → `"music, melody, drums"` |
| `--seed` | reproduce exactly (printed on every run) | you got a good one and want variations near it |
| `--seconds` | up to 120 for `sm-sfx` | — |
| `--play` | audition immediately via `afplay` | iterating on a prompt |

**`--negative-prompt "music"` is the most useful one here.** The model was trained
on a lot of music and will happily score your rainstorm if you let it.

---

## Iterating

Generation is ~1 second. Treat prompts as disposable.

```bash
SA3=stable-audio-3/optimized/mlx/sa3
for cfg in 2 4 6; do
  $SA3 --prompt "deep cave, water dripping, low rumble" --cfg $cfg \
       --dit sm-sfx --decoder same-s --seconds 15 \
       --out "$PWD/output/try_cfg$cfg.wav"
done
```

Every run prints its seed. When you like one, note the seed — then use
`--init-audio` + `--init-noise-level` to make near-variants of it:

```bash
sa3 --prompt "tavern, brawl breaking out" \
    --init-audio "$PWD/output/ready/tavern_busy.wav" \
    --init-noise-level 0.6 --seconds 60 \
    --dit sm-sfx --decoder same-s --out "$PWD/output/tavern_brawl.wav"
```

`--init-noise-level` 0.4–0.8 is the useful band. Higher = further from the
original.

**Inpainting** — regenerate part of a clip, keep the rest. Good for dropping a
thunderclap into an established rain bed. `--inpaint-range` must fit inside
`--seconds`, which defaults to **30** regardless of how long `--init-audio` is:

```bash
sa3 --prompt "a single loud thunderclap" \
    --init-audio "$PWD/output/storm_heavy.wav" \
    --inpaint-range "40,45" --seconds 120 \
    --dit sm-sfx --decoder same-s --out "$PWD/output/storm_clap.wav"
```

---

## Gotchas

**`--out` is relative to the script, not your shell.** `sa3` resolves relative
paths against its own directory, so `--out output/x.wav` silently lands in
`stable-audio-3/optimized/mlx/output/`. Always use an absolute path (`"$PWD/..."`).

**Quiet results are often correct.** A "quiet tavern" measured −55 dB mean with
−15.8 dB peaks — that's real, sparse content, not a failure. Run it through
`normalize.sh` rather than re-rolling the prompt.

**The model is band-limited.** Don't chase high-frequency detail with bitrate;
measured energy above 15 kHz sits around −45 dB in the source itself.

**Chinese and English both work** for MOSS. Stable Audio 3 is English-only.
