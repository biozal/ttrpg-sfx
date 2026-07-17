#!/usr/bin/env bash
#
# generate-spells.sh — short one-shot spell effects for the soundboard.
#
# Different pipeline from generate-library.sh on purpose:
#
#   - 6s, not 120s. These are hits, not beds.
#   - NOT crossfade-looped. A fireball that loops is a fireball that's wrong.
#   - PEAK normalized (-1 dBFS), not LUFS. Loudness-normalizing a 6s explosion
#     squashes the transient that makes it land. Peak keeps the punch and just
#     lines the clips up so one spell isn't twice as loud as the next.
#   - Trailing silence trimmed, then a 5ms fade-in / 120ms fade-out baked into
#     the file itself — so the app can fire them at Fade=0 for an instant attack
#     without a click at either end.
#
# Usage:
#   ./generate-spells.sh          # generate + encode to opus
#   ./generate-spells.sh --wav    # stop after WAV (skip the opus encode)
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SA3="$HERE/stable-audio-3/optimized/mlx/sa3"
RAW="$HERE/output/spells-raw"
READY="$HERE/output/spells"
WEB="$HERE/web/audio-opus"
SECS=6
PEAK_TARGET=-1     # dBFS

WAV_ONLY=0
[[ "${1:-}" == "--wav" ]] && WAV_ONLY=1

command -v ffmpeg >/dev/null 2>&1 || { echo "error: ffmpeg not found" >&2; exit 1; }

# name|prompt
# Ordered roughly by how often they get cast at a real table. Prompts describe
# physical sound sources, not vibes — the model has no idea what "arcane" sounds
# like but knows what an explosion or a shattering pane does.
SPELLS=(
"fireball|a huge explosion, roaring fireball igniting, deep booming blast and crackling flames"
"lightning_bolt|a massive lightning strike, sharp electric crack, rolling thunder boom"
"magic_missile|three quick darts of energy firing in sequence, whooshing bolts, soft bright impacts"
"eldritch_blast|a crackling beam of otherworldly energy firing, low hum, forceful impact"
"thunderwave|a concussive wave of thunder bursting outward, deep percussive boom, air shoving"
"fire_bolt|a small bolt of fire launching with a whoosh and igniting on impact"
"ray_of_frost|a beam of freezing air, ice crystals forming and cracking, frigid whoosh"
"healing_word|a warm gentle magical chime, soft shimmering bells, glowing and fading"
"cure_wounds|soft warm shimmer of restorative magic, gentle rising hum, calm glow"
"counterspell|a sharp magical negation, energy collapsing inward and dissipating with a snap"
"misty_step|a soft teleportation whoosh, air rushing to fill empty space, light shimmer"
"shatter|a violent burst of shattering glass, ringing concussive crack, falling shards"
"guiding_bolt|a radiant bolt of divine light launching, bright holy impact, ringing tone"
"sacred_flame|a column of divine fire descending from above, holy roaring flame"
"shield_spell|a magical barrier snapping into place, shimmering force, resonant ring"
"chain_lightning|electricity arcing and jumping between targets, crackling chain of sparks"
"cone_of_cold|a blast of freezing wind and ice, howling frost, sharp crystalline crackle"
"scorching_ray|three searing rays of fire streaking through air, hot whoosh, burning impacts"
"dispel_magic|magic unravelling, energy dissipating into nothing, soft descending collapse"
"revivify|a powerful surge of divine life energy, warm holy swell, breath returning"
)

mkdir -p "$RAW" "$READY"
echo "Generating ${#SPELLS[@]} spells at ${SECS}s → $READY"
echo

for entry in "${SPELLS[@]}"; do
    name="${entry%%|*}"
    prompt="${entry#*|}"
    printf '  %-16s ' "$name"

    "$SA3" --prompt "$prompt" \
           --dit sm-sfx --decoder same-s \
           --seconds "$SECS" \
           --out "$RAW/$name.wav" 2>&1 | grep -oE '[0-9.]+s wall' | tr -d '\n'

    # 1. Trim trailing silence so the pad releases as soon as the sound is done.
    ffmpeg -hide_banner -loglevel error -y -i "$RAW/$name.wav" \
        -af "areverse,silenceremove=start_periods=1:start_threshold=-50dB:start_duration=0.05,areverse" \
        "$RAW/${name}_trim.wav"

    # 2. Peak normalize: measure the true peak, then apply the gap to target.
    # Parse with an anchored sed, NOT a bare number grep — ffmpeg prefixes the
    # line with "[Parsed_volumedetect_0 @ ...]" and a loose grep happily returns
    # that trailing 0 as the peak, silently flattening every file to the same gain.
    PEAK=$(ffmpeg -hide_banner -i "$RAW/${name}_trim.wav" -af volumedetect -f null - 2>&1 \
           | sed -n 's/.*max_volume: \(.*\) dB/\1/p')
    [[ -n "$PEAK" ]] || { echo "error: could not read peak for $name" >&2; exit 1; }
    GAIN=$(awk -v p="$PEAK" -v t="$PEAK_TARGET" 'BEGIN{printf "%.2f", t - p}')
    DUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$RAW/${name}_trim.wav")
    OUTST=$(awk -v d="$DUR" 'BEGIN{printf "%.3f", (d-0.12 > 0 ? d-0.12 : 0)}')

    # 3. Bake edge fades so the file can be fired at Fade=0 without clicking.
    ffmpeg -hide_banner -loglevel error -y -i "$RAW/${name}_trim.wav" \
        -af "volume=${GAIN}dB,afade=t=in:st=0:d=0.005,afade=t=out:st=${OUTST}:d=0.12" \
        -c:a pcm_s16le "$READY/$name.wav"

    rm -f "$RAW/${name}_trim.wav"
    printf '  →  %5.2fs  peak %+.1f→%s dB\n' "$DUR" "$PEAK" "$PEAK_TARGET"
done

if [[ $WAV_ONLY -eq 0 ]]; then
    echo
    mkdir -p "$WEB"
    "$HERE/web-encode.sh" "$READY" "$WEB" opus | tail -1
fi

echo
echo "✓ Spells in $READY"
[[ $WAV_ONLY -eq 0 ]] && echo "  Encoded into $WEB — reload the soundboard."
