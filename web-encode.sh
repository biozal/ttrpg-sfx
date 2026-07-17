#!/usr/bin/env bash
#
# web-encode.sh — compress ambience beds for playback in a web browser.
#
# WAV beds are ~20 MB each (~276 MB for the library), which is fine locally but
# painful over a network. This encodes a folder to a browser-playable format.
#
# Formats (measured on a 117s stereo bed, 20 MB source):
#
#   opus   883 KB  DEFAULT. Half the size of mp3 at equal quality, no encoder
#                  padding. Written to .ogg — Opus-in-MP4 does NOT play in
#                  Safari. Needs Safari 18.4+ (2024); Chrome/Firefox/Edge fine.
#   mp3   1.8 MB   Fallback for players on older/unknown devices. Plays anywhere.
#   m4a   1.8 MB   The audio-only MP4. Avoid for loops: AAC adds ~5 ms of encoder
#                  padding, which puts an audible click at the seam.
#
# On bitrate: 96k is plenty. Measured against the source on storm_heavy (the
# hardest case — broadband noise), opus holds >15 kHz energy at -44.4 dB vs the
# source's -45.2 dB, and that stays true all the way down to 64k. Raising the
# bitrate buys size, not bandwidth.
#
# Usage:
#   ./web-encode.sh <input_dir> <output_dir> [format] [bitrate]
#
#   ./web-encode.sh output/ready web/audio-opus            # opus @ 96k (default)
#   ./web-encode.sh output/ready web/audio-mp3  mp3        # mp3 fallback
#   ./web-encode.sh output/ready web/audio-opus opus 128k  # if you want headroom
#
set -euo pipefail

IN_DIR="${1:-}"
OUT_DIR="${2:-}"
FORMAT="${3:-opus}"
BITRATE="${4:-}"

if [[ -z "$IN_DIR" || -z "$OUT_DIR" ]]; then
    sed -n '2,/^set -euo/p' "$0" | sed -e '$d' -e 's/^# \{0,1\}//' >&2
    exit 1
fi

command -v ffmpeg >/dev/null 2>&1 || { echo "error: ffmpeg not found (brew install ffmpeg)" >&2; exit 1; }
[[ -d "$IN_DIR" ]] || { echo "error: no such directory: $IN_DIR" >&2; exit 1; }

# Per-format encoder settings. Opus is VBR and needs a lower nominal bitrate
# than MP3/AAC for the same perceived quality, hence 96k vs 128k.
case "$FORMAT" in
    mp3)
        EXT="mp3"; BITRATE="${BITRATE:-128k}"
        ENC=(-c:a libmp3lame -b:a "$BITRATE")
        ;;
    opus)
        EXT="ogg"; BITRATE="${BITRATE:-96k}"
        # -vbr on and application audio: tuned for music/ambience, not speech.
        ENC=(-c:a libopus -b:a "$BITRATE" -vbr on -application audio)
        ;;
    m4a|mp4|aac)
        EXT="m4a"; BITRATE="${BITRATE:-128k}"
        ENC=(-c:a aac -b:a "$BITRATE" -movflags +faststart)
        ;;
    *)
        echo "error: unknown format '$FORMAT' (choose: mp3, opus, m4a)" >&2
        exit 1
        ;;
esac

mkdir -p "$OUT_DIR"
shopt -s nullglob
FILES=("$IN_DIR"/*.wav)
if [[ ${#FILES[@]} -eq 0 ]]; then
    echo "error: no .wav files in $IN_DIR" >&2
    exit 1
fi

echo "Encoding ${#FILES[@]} file(s) → $FORMAT @ $BITRATE → $OUT_DIR"
echo

IN_BYTES=0
OUT_BYTES=0
for f in "${FILES[@]}"; do
    n=$(basename "$f" .wav)
    out="$OUT_DIR/$n.$EXT"
    ffmpeg -hide_banner -loglevel error -y -i "$f" "${ENC[@]}" "$out"

    ib=$(stat -f%z "$f"); ob=$(stat -f%z "$out")
    IN_BYTES=$((IN_BYTES + ib)); OUT_BYTES=$((OUT_BYTES + ob))
    printf '  %-20s %6s → %-8s (%d%% smaller)\n' \
        "$n.$EXT" \
        "$(echo "$ib" | awk '{printf "%.1fM", $1/1048576}')" \
        "$(echo "$ob" | awk '{printf "%.1fM", $1/1048576}')" \
        "$(( 100 - (ob * 100 / ib) ))"
done

echo
printf '✓ %s → %s total (%d%% smaller)\n' \
    "$(echo "$IN_BYTES" | awk '{printf "%.0f MB", $1/1048576}')" \
    "$(echo "$OUT_BYTES" | awk '{printf "%.0f MB", $1/1048576}')" \
    "$(( 100 - (OUT_BYTES * 100 / IN_BYTES) ))"

if [[ "$FORMAT" == "m4a" ]]; then
    echo
    echo "note: AAC adds ~5ms encoder padding — expect a click at loop seams."
    echo "      Use mp3 or opus for looping ambience."
fi
