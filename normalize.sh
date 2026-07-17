#!/usr/bin/env bash
#
# normalize.sh — even out loudness across a folder of ambience beds.
#
# Raw generations land anywhere from roughly -13 to -55 dB mean, because a
# quiet campfire and a battle are genuinely different loudnesses. That's honest
# audio but painful live, where you'd be riding the volume knob between scenes.
# This normalizes to a consistent EBU R128 target so every bed sits at the same
# perceived level and you set volume once.
#
# -23 LUFS is broadcast standard; -20 is a reasonable background-bed level that
# leaves headroom for you to talk over it.
#
# Usage:
#   ./normalize.sh <input_dir> <output_dir> [LUFS_target]
#
set -euo pipefail

IN_DIR="${1:-}"
OUT_DIR="${2:-}"
TARGET="${3:--20}"

if [[ -z "$IN_DIR" || -z "$OUT_DIR" ]]; then
    echo "usage: $0 <input_dir> <output_dir> [LUFS_target, default -20]" >&2
    exit 1
fi

command -v ffmpeg >/dev/null 2>&1 || { echo "error: ffmpeg not found (brew install ffmpeg)" >&2; exit 1; }
[[ -d "$IN_DIR" ]] || { echo "error: no such directory: $IN_DIR" >&2; exit 1; }

mkdir -p "$OUT_DIR"
shopt -s nullglob
FILES=("$IN_DIR"/*.wav)
if [[ ${#FILES[@]} -eq 0 ]]; then
    echo "error: no .wav files in $IN_DIR" >&2
    exit 1
fi

echo "Normalizing ${#FILES[@]} file(s) to ${TARGET} LUFS → $OUT_DIR"
for f in "${FILES[@]}"; do
    n=$(basename "$f")
    # loudnorm internally resamples to 192kHz and will happily write that out,
    # quadrupling file size for no audible gain — so pin rate/depth to the source.
    read -r SR CH < <(ffprobe -v error -select_streams a:0 \
        -show_entries stream=sample_rate,channels -of csv=p=0 "$f" | tr ',' ' ')
    ffmpeg -hide_banner -loglevel error -y -i "$f" \
        -af "loudnorm=I=${TARGET}:TP=-1.5:LRA=11" \
        -ar "$SR" -ac "$CH" -c:a pcm_s16le \
        "$OUT_DIR/$n"
    db=$(ffmpeg -hide_banner -i "$OUT_DIR/$n" -af volumedetect -f null - 2>&1 \
         | grep mean_volume | grep -oE '[-0-9.]+ dB')
    printf '  %-20s → %s\n' "$n" "$db"
done
echo "✓ Done."
