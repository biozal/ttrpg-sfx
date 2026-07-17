# Architecture

How the pieces fit, and why they're arranged this way.

---

## The shape of it

```
text prompt
    │
    ▼
┌─────────────────────────────────────┐
│  Stable Audio 3 Small SFX (MLX)     │   433M params, 44.1 kHz stereo
│  pure Apple Metal, no PyTorch       │   ~80× realtime on an M-series GPU
└─────────────────────────────────────┘
    │  120s bed                    │  6s one-shot
    ▼                              ▼
┌──────────────────┐        ┌──────────────────┐
│ make-loop.sh     │        │ trim silence     │
│ crossfade tail   │        │ peak normalize   │
│ over head        │        │ bake edge fades  │
└──────────────────┘        └──────────────────┘
    │                              │
    ▼                              │
┌──────────────────┐               │
│ normalize.sh     │               │
│ EBU R128 −20 LUFS│               │
└──────────────────┘               │
    │                              │
    └──────────┬───────────────────┘
               ▼
     ┌──────────────────┐
     │ web-encode.sh    │   Opus 96k → .ogg
     │ 20 MB → 883 KB   │
     └──────────────────┘
               │
               ▼
     ┌──────────────────┐
     │ web/index.html   │   Web Audio API
     │ soundboard       │   decode once, loop on the graph
     └──────────────────┘
```

Two pipelines, one engine. They diverge because a 2-minute rainstorm and a
half-second fireball want opposite treatment at every stage.

---

## Why Stable Audio 3 Small SFX

Chosen over the alternatives for one decisive reason: **Stability ships a
pure-MLX backend**. No PyTorch, no CUDA shims, no MPS fallbacks. The entire
dependency list is:

```
mlx  numpy  sentencepiece  huggingface_hub
```

That's the whole thing. It talks to Metal directly.

| | Stable Audio 3 Small SFX | MOSS-SoundEffect v2 | AudioGen (Meta) |
|---|---|---|---|
| Params | 433M | 1.3B | 1.5B |
| Output | 44.1 kHz **stereo** | 48 kHz **mono** | 32 kHz mono |
| Max length | **120 s** | 30 s | ~10 s |
| Speed (measured) | **60 s audio in 0.75 s** | 10 s audio in 55 s | slow |
| Apple Silicon | **native MLX** | CUDA-only + our patches | CPU/MPS, awkward |
| License | Stability Community | Apache 2.0 | MIT |

The speed gap is not a rounding error. Stable Audio 3 is roughly **300× faster
per second of output** than MOSS on this hardware, and it's stereo. MOSS is kept
around only because it's Apache 2.0 and useful as a second opinion when a prompt
lands badly — see [moss-apple-silicon.md](moss-apple-silicon.md).

**Licensing:** Stability AI Community License. You own your outputs and can use
them freely; commercial terms only bite above $1M annual revenue. Fine for a
home game, fine for a small publisher, worth reading if you're bigger.

---

## Why the processing stages exist

Raw generations are not table-ready. Each stage fixes a specific, measured problem.

### Looping (ambience only)

Generated ambience starts and stops at arbitrary points in time. Repeat it and
you get an audible click at the seam. `make-loop.sh` crossfades the last 3
seconds back over the first 3 seconds, so the end flows into the start. The clip
gets 3 s shorter (120 → 117) and loops forever unnoticed.

### Normalizing (ambience: LUFS)

Raw beds measured anywhere from **−13.5 dB** (battle) to **−55 dB** (quiet
tavern) — a 41 dB spread. Those scenes genuinely *are* different loudnesses, but
live it means grabbing the volume knob at every scene change. `normalize.sh`
targets −20 LUFS (EBU R128), which tightened the spread to ~6 dB while keeping
natural dynamics.

### Normalizing (spells: peak)

Spells deliberately use **peak** normalization to −1 dBFS instead. Loudness-
normalizing a 6-second explosion squashes the transient that makes it land —
the whole point of a fireball is the hit. Peak normalization keeps the punch and
only lines the clips up so one spell isn't twice as loud as the next. It matters:
raw spell peaks ranged −0.0 dB (fireball) to −26.1 dB (cure wounds).

### Encoding

Opus at 96k, in `.ogg`. Half the size of mp3 at equal quality, and no encoder
padding. See [formats.md](formats.md) for the measurements behind that.

---

## Why the soundboard uses Web Audio

The `<audio>` element's `loop` attribute gaps audibly between repeats in most
browsers. Using it would throw away the crossfade work at the last step.

Instead the page fetches each file once, decodes it to an `AudioBuffer`, and
lets the audio graph loop it — sample-accurate, no gap. That choice also buys:

- **Layering** — many buffers into one graph. Rain under a tavern under a crowd.
- **Per-track gain ramps** — fades are `linearRampToValueAtTime` on a `GainNode`,
  so they physically cannot click.
- **Retriggering** — fire a new `BufferSource` on every click for one-shots.

The cost is that it needs a real HTTP server (`serve.sh`): browsers block
`fetch`/`decodeAudioData` over `file://`. See [soundboard.md](soundboard.md).

---

## Repo layout

```
ttrpg-sfx/
├── setup.sh                  rebuild the toolchain from scratch
├── generate-library.sh       ambience beds   (edit SCENES here)
├── generate-spells.sh        spell one-shots (edit SPELLS here)
├── make-loop.sh              one clip → seamless loop
├── normalize.sh              folder → matched loudness (LUFS)
├── web-encode.sh             folder → opus/mp3/m4a
├── serve.sh                  local HTTP server for the soundboard
├── moss-sfx                  MOSS on MPS (optional engine)
├── patches/                  MOSS Apple Silicon fixes + pinned commit
├── docs/                     you are here
├── .claude/skills/           skills for generating new sounds
└── web/index.html            the soundboard
```

Not in git (see `.gitignore`) — all of it rebuilt by `setup.sh` or regenerated
in ~80 seconds:

```
models/            10 GB    MOSS weights
stable-audio-3/    473 MB   upstream clone
MOSS-TTS/          1.4 GB   upstream clone (patched at setup)
output/            911 MB   generated WAV
web/audio-opus/    14 MB    encoded audio
```

The working tree is ~13 GB. The repo is a few hundred KB. That asymmetry is the
whole reason `setup.sh` exists.

---

## Python, and why you won't see it

Every tool gets its own `uv`-managed interpreter and venv:

| Tool | Python | Why |
|---|---|---|
| Stable Audio 3 | 3.11 | what its `install.sh` pins |
| MOSS | 3.12 | its `pyproject.toml` requires ≥3.12 |

This isn't fussiness. The system Python on the machine this was built on is
**3.14**, which most ML stacks don't support yet. `uv` sidesteps the whole
problem by fetching the right interpreter per project. Nothing here installs
into, or depends on, system Python.
