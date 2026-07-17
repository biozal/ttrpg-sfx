#!/usr/bin/env bash
#
# make-loop.sh — turn a generated clip into a seamless looping ambience bed.
#
# Generated ambience starts and ends at arbitrary points, so a naive repeat
# clicks audibly at the seam. This crossfades the tail back over the head, so
# the end flows into the start and the file can loop forever unnoticed.
#
# Usage:
#   ./make-loop.sh input.wav output.wav [crossfade_seconds]
#
set -euo pipefail

if [[ $# -lt 2 ]]; then
    echo "usage: $0 <input.wav> <output.wav> [crossfade_seconds]" >&2
    exit 1
fi

IN="$1"
OUT="$2"
XF="${3:-3}"

command -v ffmpeg >/dev/null 2>&1 || { echo "error: ffmpeg not found (brew install ffmpeg)" >&2; exit 1; }
[[ -f "$IN" ]] || { echo "error: no such file: $IN" >&2; exit 1; }

DUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$IN")
BODY=$(echo "$DUR - $XF" | bc -l)

if (( $(echo "$BODY <= $XF" | bc -l) )); then
    echo "error: clip ($DUR s) is too short for a ${XF}s crossfade." >&2
    exit 1
fi

# acrossfade consumes the tail of stream 1 and the head of stream 2. Feeding it
# the same clip split at $BODY makes the outgoing tail blend into the incoming
# head, which is exactly the seam a loop player will hit.
ffmpeg -hide_banner -loglevel error -y \
    -i "$IN" -i "$IN" \
    -filter_complex "[0:a]atrim=0:${BODY},asetpts=N/SR/TB[a];\
                     [1:a]atrim=${BODY},asetpts=N/SR/TB[b];\
                     [b][a]acrossfade=d=${XF}:c1=tri:c2=tri[out]" \
    -map "[out]" "$OUT"

NEWDUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$OUT")
printf '✓ %s → %s  (%.1fs → %.1fs, %ss crossfade, loops seamlessly)\n' "$IN" "$OUT" "$DUR" "$NEWDUR" "$XF"
