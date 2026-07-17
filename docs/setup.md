# Setup

```bash
git clone git@github.com:biozal/ttrpg-sfx.git
cd ttrpg-sfx
./setup.sh                  # Stable Audio 3 (~9 GB, the only thing you need)
./setup.sh --with-moss      # ...plus MOSS (~11 GB more, optional)

./generate-library.sh --web # 14 ambience beds  (~65s)
./generate-spells.sh        # 20 spell one-shots (~15s)
./serve.sh                  # → http://127.0.0.1:8777
```

About 10 minutes end to end, nearly all of it downloading weights.

---

## Requirements

| | |
|---|---|
| Hardware | **Apple Silicon.** The stack is Metal/MLX-backed; there is no x86 path. |
| macOS | Anything current. Built and verified on macOS 26.5. |
| RAM | 8 GB is plenty. Generation peaks at **2.4 GB**. |
| Disk | ~9 GB, or ~20 GB with MOSS. |
| Homebrew | required — https://brew.sh |
| HuggingFace account | **not** required. Weights download anonymously. |

Verified on a MacBook Pro M5 Max / 128 GB, but that's wild overkill. This model
is small; an M1 Air runs it comfortably.

---

## What setup.sh does

1. `brew install uv ffmpeg`
2. clones `Stability-AI/stable-audio-3`
3. runs its `install.sh`, which provisions **its own Python 3.11** in a local
   `.venv` and downloads the weight bundles (8.5 GB)
4. adds the gradio extras (for SA3's own web UI)
5. with `--with-moss`: clones `OpenMOSS/MOSS-TTS` at a pinned commit, applies
   `patches/moss-apple-silicon-mps.patch`, provisions **Python 3.12**, installs
   stock macOS torch, fetches 10 GB of weights

Idempotent — safe to re-run.

### Your system Python is not touched

Every tool gets its own `uv`-managed interpreter:

| Tool | Python |
|---|---|
| Stable Audio 3 | 3.11 |
| MOSS | 3.12 |

This matters more than it sounds. The machine this was built on has **Python
3.14** as its only system Python, which most ML stacks don't support yet.
Nothing here installs into it or depends on it.

---

## Disk

| Path | Size | In git? |
|---|---|---|
| `~/.cache/huggingface/` | 8.5 GB | no — SA3 weights |
| `models/` | 10 GB | no — MOSS weights (optional) |
| `MOSS-TTS/` | 1.4 GB | no — upstream clone |
| `stable-audio-3/` | 473 MB | no — upstream clone |
| `output/` | ~1.4 GB | no — generated WAV (ambience, spells, music × 2 forms) |
| `web/audio-opus/` | ~50 MB | no — generated opus |
| everything else | few hundred KB | **yes** |

The repo tracks the toolkit. Everything else is downloadable or regenerable in
~80 seconds, and binary churn in git is miserable. See `.gitignore`.

---

## Model bundles

`setup.sh` pulls all three (8.5 GB). Only the first is needed for sound effects:

| Bundle | Size | For |
|---|---|---|
| `sm-sfx` | 1.3 GB | **sound effects + ambience.** Everything here uses this. |
| `sm-music` | 1.3 GB | music/loops up to 120 s — tavern songs, battle themes |
| `medium` | 5.9 GB | longer structured music (~6 min) |

To skip the extras:

```bash
cd stable-audio-3/optimized/mlx
./install.sh -y --download sm-sfx
```

`sm-music` is currently unused by any script — it's there for when you want
tavern music. Same pipeline, different `--dit`.

---

## Verify it worked

```bash
stable-audio-3/optimized/mlx/sa3 \
  --prompt "heavy thunderstorm, torrential rain, close cracking thunder" \
  --dit sm-sfx --decoder same-s --seconds 10 \
  --out "$PWD/test.wav" --play
```

Expect ~1 s wall time and a line like:

```
done  0.75s wall → 60.0s audio → 80.35× realtime  peak RAM 2.15 GB  seed 442063506
```

---

## Troubleshooting

**`sa3: command not found`** — it's `stable-audio-3/optimized/mlx/sa3`, not on
PATH. The wrapper handles its own venv; no activation needed.

**Generated file isn't where you asked** — `--out` resolves relative to the `sa3`
script's directory, not your cwd. Check `stable-audio-3/optimized/mlx/output/`.
Use absolute paths (`"$PWD/..."`).

**`invalid inpaint range`** — `--inpaint-range` must fall inside `--seconds`,
which defaults to 30 regardless of how long `--init-audio` is.

**`error: port 8777 is already in use`** — `lsof -ti:8777 | xargs kill`

**Soundboard loads but nothing plays** — browsers block audio until a user
gesture; click a pad directly. Opening `index.html` as `file://` also fails —
use `./serve.sh`.

**Soundboard shows an `EncodingError`** — the browser can't decode Opus (Safari
older than 18.4). Build the mp3 fallback; see [formats.md](formats.md).

**A bed is very quiet** — some scenes genuinely are. A quiet tavern measured
−55 dB mean with −15.8 dB peaks: real, sparse content. Run `normalize.sh`.

**MOSS patch won't apply** — upstream moved. See
[moss-apple-silicon.md](moss-apple-silicon.md).

**Rate-limited downloading weights** — optional HuggingFace login:
`stable-audio-3/optimized/mlx/.venv/bin/hf auth login`
