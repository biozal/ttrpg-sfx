#!/usr/bin/env bash
#
# setup.sh — rebuild the whole toolchain from a fresh clone.
#
# This repo tracks the toolkit, not the 13 GB of models and audio around it.
# Everything heavy is fetched or regenerated here.
#
# Usage:
#   ./setup.sh              # Stable Audio 3 only (what you need; ~9 GB)
#   ./setup.sh --with-moss  # ...plus MOSS-SoundEffect v2 (~11 GB more, optional)
#
# What it does:
#   1. brew install uv ffmpeg
#   2. clone Stability-AI/stable-audio-3, install its MLX stack (own Python 3.11)
#   3. download the sm-sfx / sm-music / medium weight bundles (8.5 GB)
#   4. --with-moss: clone OpenMOSS/MOSS-TTS at a pinned commit, apply the Apple
#      Silicon patch from patches/, install, fetch weights (10 GB)
#
# Nothing here touches your system Python. uv provisions a per-project
# interpreter (3.11 for SA3, 3.12 for MOSS) inside each tool's own .venv.
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WITH_MOSS=0
[[ "${1:-}" == "--with-moss" ]] && WITH_MOSS=1

MOSS_COMMIT_FILE="$HERE/patches/moss-upstream-commit.txt"
MOSS_PATCH="$HERE/patches/moss-apple-silicon-mps.patch"

step() { printf '\n\033[1;36m→ %s\033[0m\n' "$1"; }
ok()   { printf '  \033[1;32m✓\033[0m %s\n' "$1"; }
fail() { printf '\033[1;31merror\033[0m: %s\n' "$1" >&2; exit 1; }

# ── platform ─────────────────────────────────────────────────────────────
[[ "$(uname -s)" == "Darwin" && "$(uname -m)" == "arm64" ]] \
  || fail "Apple Silicon only — the whole stack is Metal/MLX-backed."
ok "platform: macOS $(sw_vers -productVersion) on $(uname -m)"

# ── prerequisites ────────────────────────────────────────────────────────
step "Prerequisites (uv, ffmpeg)"
command -v brew >/dev/null 2>&1 || fail "Homebrew not found — https://brew.sh"
for pkg in uv ffmpeg; do
    if command -v "$pkg" >/dev/null 2>&1; then
        ok "$pkg already installed"
    else
        brew install "$pkg"
        ok "$pkg installed"
    fi
done
export PATH="/opt/homebrew/bin:$HOME/.local/bin:$PATH"

# ── Stable Audio 3 ───────────────────────────────────────────────────────
step "Stable Audio 3 (MLX)"
if [[ -d "$HERE/stable-audio-3/.git" ]]; then
    ok "already cloned — pulling"
    git -C "$HERE/stable-audio-3" pull --ff-only || true
else
    git clone --depth=1 https://github.com/Stability-AI/stable-audio-3 "$HERE/stable-audio-3"
    ok "cloned"
fi

step "Stable Audio 3 deps + weights (8.5 GB — this is the slow part)"
cd "$HERE/stable-audio-3/optimized/mlx"
./install.sh -y --download medium,sm-music,sm-sfx
VIRTUAL_ENV="$PWD/.venv" uv pip install -r requirements-gradio.txt >/dev/null
ok "SA3 ready (CLI + gradio UI)"
cd "$HERE"

# ── MOSS (optional) ──────────────────────────────────────────────────────
if [[ $WITH_MOSS -eq 1 ]]; then
    step "MOSS-SoundEffect v2 (optional, ~11 GB)"

    if [[ -d "$HERE/MOSS-TTS/.git" ]]; then
        ok "already cloned"
    else
        git clone https://github.com/OpenMOSS/MOSS-TTS "$HERE/MOSS-TTS"
        # Pin to the commit the patch was written against. Upstream moves and
        # the patch targets specific lines in wan_audio_dit.py / wan_video_dit.py.
        if [[ -f "$MOSS_COMMIT_FILE" ]]; then
            git -C "$HERE/MOSS-TTS" checkout --quiet "$(cat "$MOSS_COMMIT_FILE")"
            ok "pinned to $(cut -c1-8 < "$MOSS_COMMIT_FILE")"
        fi
    fi

    step "Applying Apple Silicon patch"
    cd "$HERE/MOSS-TTS"
    if git apply --check "$MOSS_PATCH" 2>/dev/null; then
        git apply "$MOSS_PATCH"
        ok "patch applied (float64/complex128 → MPS-safe)"
    elif git apply --reverse --check "$MOSS_PATCH" 2>/dev/null; then
        ok "patch already applied"
    else
        fail "patch does not apply — upstream likely moved. See docs/moss-apple-silicon.md"
    fi

    step "MOSS deps + weights"
    cd "$HERE/MOSS-TTS/moss_soundeffect_v2"
    uv venv --seed --python 3.12 .venv
    # Stock macOS torch, NOT the pyproject's cu128 extra — that pins CUDA wheels.
    VIRTUAL_ENV="$PWD/.venv" uv pip install torch torchaudio >/dev/null
    VIRTUAL_ENV="$PWD/.venv" uv pip install -e . >/dev/null
    VIRTUAL_ENV="$PWD/.venv" uv pip install torchcodec >/dev/null
    .venv/bin/python -c "
from huggingface_hub import snapshot_download
snapshot_download('OpenMOSS-Team/MOSS-SoundEffect-v2.0', local_dir='$HERE/models/MOSS-SoundEffect-v2.0')
"
    ok "MOSS ready — try ./moss-sfx \"rolling thunder\" out.wav 10"
    cd "$HERE"
fi

# ── done ─────────────────────────────────────────────────────────────────
cat <<EOF

$(printf '\033[1m')━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━$(printf '\033[0m')
  ✓ Setup complete.

  Build the audio library and the soundboard:

    ./generate-library.sh --web    # 14 ambience beds  (~65s)
    ./generate-spells.sh           # 20 spell one-shots (~15s)
    ./serve.sh                     # → http://127.0.0.1:8777

$(printf '\033[1m')━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━$(printf '\033[0m')
EOF
