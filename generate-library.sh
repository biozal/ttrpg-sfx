#!/usr/bin/env bash
#
# generate-library.sh — batch-build a D&D ambience library with Stable Audio 3.
#
# Edit the SCENES list below, then run. Each scene becomes a 120s stereo bed in
# output/, and (with --loop) a seamless looping version in output/loops/.
#
# Usage:
#   ./generate-library.sh            # generate beds only
#   ./generate-library.sh --loop     # generate beds + seamless loops
#   ./generate-library.sh --web      # full pipeline: generate → loop → normalize
#                                    #   → opus, ready to serve. What you want.
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SA3="$HERE/stable-audio-3/optimized/mlx/sa3"
OUT="$HERE/output"
LOOPDIR="$OUT/loops"
SECS=120

MAKE_LOOPS=0
FULL_WEB=0
case "${1:-}" in
    --loop) MAKE_LOOPS=1 ;;
    --web)  MAKE_LOOPS=1; FULL_WEB=1 ;;
    "")     ;;
    *)      echo "usage: $0 [--loop|--web]" >&2; exit 1 ;;
esac

# name|prompt
# Keep prompts concrete and physical: name the sources, the space, and the
# materials. "crowd" is vague; "crowd in a stone hall, mugs clinking" is not.
SCENES=(
"tavern_busy|busy medieval tavern interior, crowd of people talking and laughing, mugs clinking, crackling fireplace, wooden room"
"tavern_quiet|quiet tavern at late night, low murmur of a few voices, fire crackling softly, occasional creaking wood"
"storm_heavy|heavy thunderstorm, torrential rain, close cracking thunder, howling wind"
"storm_distant|light rain on leaves, distant rolling thunder, gentle wind, calm"
"crowd_market|bustling medieval market square, many voices haggling, footsteps on cobblestone, distant animals"
"crowd_angry|large crowd of angry people shouting and jeering, riot, distant war drums"
"cave_deep|deep cave ambience, water dripping into still pools, low echoing rumble, distant wind"
"dungeon_stone|dark stone dungeon corridor, distant chains rattling, faint dripping, oppressive low drone"
"forest_night|night forest ambience, crickets chirping, owls hooting, gentle wind in leaves"
"forest_day|daytime forest, birdsong, rustling leaves, small stream nearby"
"battle_melee|medieval battle, clashing swords and shields, men shouting, chaos"
"ship_sea|wooden sailing ship at sea, creaking timbers, waves against hull, wind in rigging, gulls"
"campfire|small campfire crackling and popping at night, quiet wind, distant crickets"
"temple_holy|vast stone cathedral interior, long reverb, distant echoing footsteps, faint choral hum"
)

mkdir -p "$OUT"
[[ $MAKE_LOOPS -eq 1 ]] && mkdir -p "$LOOPDIR"

echo "Generating ${#SCENES[@]} scenes at ${SECS}s each → $OUT"
echo

for entry in "${SCENES[@]}"; do
    name="${entry%%|*}"
    prompt="${entry#*|}"
    printf '  %-16s ' "$name"
    "$SA3" --prompt "$prompt" \
           --dit sm-sfx --decoder same-s \
           --seconds "$SECS" \
           --out "$OUT/$name.wav" 2>&1 | grep -oE '[0-9.]+s wall' | head -1 || echo "FAILED"

    if [[ $MAKE_LOOPS -eq 1 ]]; then
        "$HERE/make-loop.sh" "$OUT/$name.wav" "$LOOPDIR/$name.wav" 3 >/dev/null 2>&1 \
            && printf '                   ↳ loop → loops/%s.wav\n' "$name"
    fi
done

echo
echo "✓ Beds in $OUT"
[[ $MAKE_LOOPS -eq 1 ]] && echo "  Seamless loops in $LOOPDIR"

if [[ $FULL_WEB -eq 1 ]]; then
    echo
    "$HERE/normalize.sh" "$LOOPDIR" "$OUT/ready" -20 | tail -1
    echo
    "$HERE/web-encode.sh" "$OUT/ready" "$HERE/web/audio-opus" opus | tail -1
    echo
    echo "✓ Ready to serve:  ./serve.sh  →  http://127.0.0.1:8777"
fi
