# MOSS on Apple Silicon

MOSS-SoundEffect v2.0 is Apache 2.0, 48 kHz, and good. Upstream supports **CUDA
only**. Getting it onto Metal took three fixes, kept in `patches/`.

**You probably don't need this.** Stable Audio 3 is ~300× faster per second of
output and stereo. MOSS is here for two reasons: its Apache 2.0 license has no
revenue threshold at all, and it's a useful second opinion when a prompt lands
badly on SA3.

```bash
./setup.sh --with-moss
./moss-sfx "rolling thunder over a stone keep" output/thunder.wav 10 100
#          └ prompt ─────────────────────────┘ └ out ──────────┘ └s┘ └steps┘
```

| | Stable Audio 3 | MOSS v2 |
|---|---|---|
| 10 s of audio | ~0.2 s | **~55 s** |
| channels | stereo | **mono** |
| rate | 44.1 kHz | 48 kHz |
| max length | 120 s | 30 s |
| license | Stability Community (>$1M threshold) | **Apache 2.0** |

---

## The three fixes

### 1. `TypeError: Cannot convert a MPS Tensor to float64`

`precompute_freqs_cis()` in `diffsynth/models/wan_audio_dit.py` builds RoPE
frequencies in float64 and feeds them to `torch.polar`, which returns
**complex128**. MPS supports neither float64 nor complex128, so the failure hits
at `pipe.to(device)` — before a single step runs.

The code's own comment claimed the result was `complex64`. It wasn't.

The fix keeps the float64 math (precision matters for RoPE) and narrows only the
stored buffer:

```python
freqs_cis = torch.polar(torch.ones_like(freqs), freqs).to(torch.complex64)
```

### 2. `InductorError: KeyError: torch.float64`

`sinusoidal_embedding_1d()` — in **both** `wan_audio_dit.py` and
`wan_video_dit.py` — does float64 math directly on the model's device.

`position` is one small tensor per timestep, so computing it on CPU costs nothing
and preserves the original numerics exactly:

```python
calc_device = torch.device("cpu") if position.device.type == "mps" else position.device
```

Even patched, torch.compile's Metal backend still can't codegen some float64 ops,
so `moss-sfx` sets `TORCHDYNAMO_DISABLE=1` to stay in eager mode.

### 3. `ImportError: TorchCodec is required for save_with_torchcodec`

Generation succeeded; only the file write failed. `uv pip install torchcodec`.

---

## What `moss-sfx` sets for you

```bash
PYTORCH_ENABLE_MPS_FALLBACK=1   # let unsupported ops fall back to CPU
TORCHDYNAMO_DISABLE=1           # inductor's Metal backend can't do float64
--device mps --torch_dtype float32
```

`float32`, not the upstream default `bfloat16` — MPS autocast is unreliable here,
and at 55 s per 10 s clip the memory saving is not the constraint.

You'll see a harmless warning from upstream's hardcoded `torch.autocast("cuda", ...)`
saying autocast is disabled. It is. It works anyway.

---

## The install departure that matters

Upstream's `pyproject.toml` pins CUDA wheels in a `torch-cu128` extra:

```toml
torch-cu128 = ["torch==2.9.0+cu128", "torchaudio==2.9.0+cu128", ...]
```

Install the **base** package and stock macOS torch instead — never that extra:

```bash
uv venv --seed --python 3.12 .venv
VIRTUAL_ENV="$PWD/.venv" uv pip install torch torchaudio   # stock macOS build
VIRTUAL_ENV="$PWD/.venv" uv pip install -e .               # base deps only
VIRTUAL_ENV="$PWD/.venv" uv pip install torchcodec
```

`setup.sh --with-moss` does this.

---

## Maintaining the patch

The patch is against a **pinned upstream commit**, recorded in
`patches/moss-upstream-commit.txt`:

```
ad99ec5f26debf1d6c1a4dc8461b2bcb787ec9af
```

`setup.sh` checks out that commit before applying. If you deliberately move
MOSS-TTS to a newer upstream and the patch stops applying, you'll need to redo it
by hand — the two functions above are the targets. Regenerate with:

```bash
cd MOSS-TTS && git diff > ../patches/moss-apple-silicon-mps.patch
```

> **The old failure mode, now fixed:** these fixes used to live as uncommitted
> edits inside the `MOSS-TTS/` clone. A `git pull` reverted them silently and MOSS
> broke with no obvious cause. Keeping them in `patches/` and treating the clone as
> disposable removes that trap — the clone is gitignored and rebuilt by `setup.sh`.
