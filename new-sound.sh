#!/usr/bin/env bash
#
# new-sound.sh — generate ONE sound, end to end, ready for the soundboard.
#
# The batch generators (generate-library.sh, generate-spells.sh) rebuild whole
# libraries from their hardcoded lists. This is for adding a single sound without
# touching those lists — the common case when you want "one more scene".
#
# It runs the correct pipeline for the type, so you don't have to remember
# whether this one gets crossfade-looped or peak-normalized:
#
#   ambience  generate → crossfade loop → LUFS normalize (-20) → opus
#   spell     generate → trim silence → peak normalize (-1 dBFS) → edge fades → opus
#
# Usage:
#   ./new-sound.sh --type ambience --name rain_light --prompt "gentle rain on leaves, distant thunder"
#   ./new-sound.sh --type spell --name meteor_swarm --prompt "a colossal meteor impact, deep earth-shaking boom"
#   ./new-sound.sh --type spell --name web --prompt "sticky strands shooting out" --seconds 4
#
# Options:
#   --type ambience|spell   required. Picks the pipeline.
#   --name <slug>           required. Filename + soundboard id. snake_case.
#   --prompt "<text>"       required. See docs/prompting.md — physical sources, not mood.
#   --seconds N             default 120 for ambience, 6 for spell.
#   --cfg N                 prompt adherence (default: model's own).
#   --negative "<text>"     push away from things. "music" is the usual one.
#   --seed N                reproduce an exact result.
#   --no-encode             stop after WAV.
#
# After it runs, add the printed line to web/index.html to put it on the board.
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SA3="$HERE/stable-audio-3/optimized/mlx/sa3"
WEB="$HERE/web/audio-opus"

TYPE=""; NAME=""; PROMPT=""; SECONDS_ARG=""; CFG=""; NEG=""; SEED=""; ENCODE=1

while [[ $# -gt 0 ]]; do
    case "$1" in
        --type)     TYPE="$2"; shift 2 ;;
        --name)     NAME="$2"; shift 2 ;;
        --prompt)   PROMPT="$2"; shift 2 ;;
        --seconds)  SECONDS_ARG="$2"; shift 2 ;;
        --cfg)      CFG="$2"; shift 2 ;;
        --negative) NEG="$2"; shift 2 ;;
        --seed)     SEED="$2"; shift 2 ;;
        --no-encode) ENCODE=0; shift ;;
        -h|--help)  sed -n '2,/^set -euo/p' "$0" | sed -e '$d' -e 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $1" >&2; exit 1 ;;
    esac
done

die() { printf '\033[1;31merror\033[0m: %s\n' "$1" >&2; exit 1; }

[[ -n "$TYPE"   ]] || die "--type is required (ambience|spell)"
[[ -n "$NAME"   ]] || die "--name is required"
[[ -n "$PROMPT" ]] || die "--prompt is required"
[[ "$TYPE" == "ambience" || "$TYPE" == "spell" ]] || die "--type must be 'ambience' or 'spell'"
[[ "$NAME" =~ ^[a-z0-9_]+$ ]] || die "--name must be snake_case (a-z, 0-9, _): got '$NAME'"
[[ -x "$SA3" ]] || die "Stable Audio 3 not installed — run ./setup.sh"
command -v ffmpeg >/dev/null 2>&1 || die "ffmpeg not found — brew install ffmpeg"

if [[ "$TYPE" == "ambience" ]]; then
    SECONDS_ARG="${SECONDS_ARG:-120}"
    READY="$HERE/output/ready"
else
    SECONDS_ARG="${SECONDS_ARG:-6}"
    READY="$HERE/output/spells"
fi
RAW="$HERE/output/_new"
mkdir -p "$RAW" "$READY"

# Build the sa3 arg list.
ARGS=(--prompt "$PROMPT" --dit sm-sfx --decoder same-s --seconds "$SECONDS_ARG"
      --out "$RAW/$NAME.wav")
[[ -n "$CFG"  ]] && ARGS+=(--cfg "$CFG")
[[ -n "$NEG"  ]] && ARGS+=(--negative-prompt "$NEG")
[[ -n "$SEED" ]] && ARGS+=(--seed "$SEED")

printf '\n\033[1;36m→ generating\033[0m %s (%s, %ss)\n' "$NAME" "$TYPE" "$SECONDS_ARG"
printf '  prompt: %s\n' "$PROMPT"
SEED_LINE=$("$SA3" "${ARGS[@]}" 2>&1 | grep -E 'done|seed' | tail -1)
printf '  %s\n' "$SEED_LINE"

if [[ "$TYPE" == "ambience" ]]; then
    printf '\033[1;36m→ looping + normalizing\033[0m\n'
    "$HERE/make-loop.sh" "$RAW/$NAME.wav" "$RAW/${NAME}_loop.wav" 3 >/dev/null
    # normalize.sh works on directories, so stage this one file alone.
    STAGE="$RAW/_stage"; rm -rf "$STAGE"; mkdir -p "$STAGE"
    mv "$RAW/${NAME}_loop.wav" "$STAGE/$NAME.wav"
    "$HERE/normalize.sh" "$STAGE" "$READY" -20 >/dev/null
    rm -rf "$STAGE"
    printf '  ✓ 3s crossfade, -20 LUFS\n'
else
    printf '\033[1;36m→ trimming + peak normalizing + edge fades\033[0m\n'
    ffmpeg -hide_banner -loglevel error -y -i "$RAW/$NAME.wav" \
        -af "areverse,silenceremove=start_periods=1:start_threshold=-50dB:start_duration=0.05,areverse" \
        "$RAW/${NAME}_trim.wav"
    # Anchored sed, not a bare number grep — ffmpeg prefixes the line with
    # "[Parsed_volumedetect_0 @ ...]" and a loose grep returns that trailing 0.
    PEAK=$(ffmpeg -hide_banner -i "$RAW/${NAME}_trim.wav" -af volumedetect -f null - 2>&1 \
           | sed -n 's/.*max_volume: \(.*\) dB/\1/p')
    [[ -n "$PEAK" ]] || die "could not read peak for $NAME"
    GAIN=$(awk -v p="$PEAK" 'BEGIN{printf "%.2f", -1 - p}')
    DUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$RAW/${NAME}_trim.wav")
    OUTST=$(awk -v d="$DUR" 'BEGIN{printf "%.3f", (d-0.12 > 0 ? d-0.12 : 0)}')
    ffmpeg -hide_banner -loglevel error -y -i "$RAW/${NAME}_trim.wav" \
        -af "volume=${GAIN}dB,afade=t=in:st=0:d=0.005,afade=t=out:st=${OUTST}:d=0.12" \
        -c:a pcm_s16le "$READY/$NAME.wav"
    rm -f "$RAW/${NAME}_trim.wav"
    printf '  ✓ %.2fs, peak %s → -1.0 dB\n' "$DUR" "$PEAK"
fi

rm -f "$RAW/$NAME.wav"

if [[ $ENCODE -eq 1 ]]; then
    printf '\033[1;36m→ encoding\033[0m\n'
    mkdir -p "$WEB"
    ffmpeg -hide_banner -loglevel error -y -i "$READY/$NAME.wav" \
        -c:a libopus -b:a 96k -vbr on -application audio "$WEB/$NAME.ogg"
    printf '  ✓ %s → %s\n' \
        "$(stat -f%z "$READY/$NAME.wav" | awk '{printf "%.1f MB", $1/1048576}')" \
        "$(stat -f%z "$WEB/$NAME.ogg"   | awk '{printf "%.0f KB", $1/1024}')"
fi

# Suggest a display label: rain_light -> "Rain Light"
LABEL=$(echo "$NAME" | tr '_' ' ' | awk '{for(i=1;i<=NF;i++) $i=toupper(substr($i,1,1)) substr($i,2)}1')
SECTION=$([[ "$TYPE" == "ambience" ]] && echo "Ambience" || echo "Spells")

cat <<EOF

$(printf '\033[1m')━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━$(printf '\033[0m')
  ✓ $READY/$NAME.wav
  ✓ $WEB/$NAME.ogg

  Audition it:
    afplay $READY/$NAME.wav

  Put it on the board — add to the "$SECTION" section in web/index.html:
    ["$NAME", "$LABEL"],

  Happy with it? Add the prompt to $([[ "$TYPE" == "ambience" ]] && echo "SCENES in generate-library.sh" || echo "SPELLS in generate-spells.sh")
  so it survives a full rebuild.
$(printf '\033[1m')━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━$(printf '\033[0m')
EOF
