#!/usr/bin/env bash
#
# generate-music.sh — short instrumental tavern/bard music with Stable Audio 3.
#
# Uses the sm-music model (not sm-sfx). Everything is instrumental — the prompts
# name specific small ensembles and a strong negative prompt keeps singing out.
#
# Each song is produced in TWO forms, because you asked to choose per-song at the
# table:
#
#   output/music/<name>.wav        clean end — plays once with a graceful fade-out
#   output/music-loops/<name>.wav  seamless — tail crossfaded over head, loops forever
#
# ...and both are encoded to opus for the soundboard:
#   web/audio-opus/<name>.ogg       (the loop version — soundboard default)
#   web/audio-opus/<name>_once.ogg  (the clean-end version)
#
# Usage:
#   ./generate-music.sh          # generate everything + encode
#   ./generate-music.sh --wav    # stop after WAV (skip opus)
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SA3="$HERE/stable-audio-3/optimized/mlx/sa3"
WEB="$HERE/web/audio-opus"
MUSIC="$HERE/output/music"          # clean-end masters
LOOPS="$HERE/output/music-loops"    # seamless loops
RAW="$HERE/output/_music-raw"
SECS=48                 # generate a little long; trimming eats a second or two
LUFS=-18                # music sits a touch louder than -20 ambience beds
XFADE=3                 # loop crossfade

# Two negative prompts. sm-music trends slow and mellow, so fast dances need
# "slow, ballad" actively pushed away; ballads obviously must not.
NEG_COMMON="vocals, singing, voice, choir, lyrics, rap, drum machine, synthesizer, electronic"
NEG_FAST="$NEG_COMMON, slow, ballad, mournful, ambient, sparse"
NEG_SLOW="$NEG_COMMON, fast, frantic"
CFG_FAST=5              # push hard toward the up-tempo cue
CFG_SLOW=4

WAV_ONLY=0
[[ "${1:-}" == "--wav" ]] && WAV_ONLY=1
command -v ffmpeg >/dev/null 2>&1 || { echo "error: ffmpeg not found" >&2; exit 1; }
[[ -x "$SA3" ]] || { echo "error: Stable Audio 3 not installed — run ./setup.sh" >&2; exit 1; }

# name|tempo|prompt
# tempo is "fast" or "slow" and selects the negative prompt + cfg above.
# Weighted 20 fast : 10 slow — this is a tavern, people are dancing. Fast prompts
# carry an explicit BPM and foot-stomping/driving language, because sm-music will
# drift mellow otherwise. Instruments span the requested palette (plucked, keys,
# bowed/wind, folksy), 1–3 each, always named so the arrangement stays small.
SONGS=(
# ── FAST — dancing, foot-stomping (20) ───────────────────────────────────
"lute_jig|fast|fast lively solo lute jig, brisk 140 BPM, driving plucked rhythm, foot-stomping tavern dance, energetic and merry"
"fiddle_reel|fast|blazing fast solo fiddle reel, 160 BPM, frenetic bowing, foot-stomping barn dance, wild raucous and driving"
"mandolin_reel|fast|fast solo mandolin reel, rapid tremolo picking, 150 BPM, lively bouncing folk dance, joyful and driving"
"gittern_saltarello|fast|fast medieval gittern saltarello, leaping 150 BPM dance rhythm, energetic plucking, spirited court romp"
"harp_reel|fast|fast celtic harp reel, rapid driving arpeggios, 145 BPM, lively dancing energy, bright and rollicking"
"lute_galliard|fast|brisk solo lute galliard, lively 140 BPM court dance, springing plucked rhythm, energetic and bright"
"harpsichord_gigue|fast|fast baroque harpsichord gigue, brisk 145 BPM, bouncing ornamented runs, lively and spirited"
"recorder_galliard|fast|fast renaissance recorder galliard, brisk 140 BPM, sprightly leaping woodwind, bouncy and merry"
"fiddle_hoedown|fast|raucous solo fiddle hoedown, blazing 165 BPM, foot-stomping and hand-clapping, wild country dance, frenzied"
"concertina_hornpipe|fast|lively concertina hornpipe, bouncy dotted 130 BPM rhythm, sailors dancing, spirited and jaunty"
"accordion_polka|fast|fast lively accordion polka, bouncy 150 BPM oom-pah, festive village dancing, boisterous and energetic"
"accordion_tarantella|fast|fast accordion tarantella, whirling frantic 160 BPM, breathless italian dance, driving and wild"
"hurdygurdy_branle|fast|driving solo hurdy-gurdy branle, earthy 140 BPM drone, stomping medieval dance, rhythmic and raucous"
"dulcimer_reel|fast|fast hammered dulcimer reel, rapid hammering 150 BPM, bright cascading notes, lively dancing"
"pipe_tabor_dance|fast|fast pipe and tabor village dance, driving 150 BPM drum, festive peasant reel, energetic and rhythmic"
"bagpipe_jig|fast|lively solo bagpipes jig, rousing 130 BPM drone, brisk skirling melody, festive and driving"
"whistle_bodhran_jig|fast|fast tin whistle and bodhran drum jig, driving 150 BPM percussion, foot-stomping celtic dance, rollicking"
"fiddle_flute_jig|fast|fast fiddle and wooden flute jig, spirited 145 BPM interplay, bright driving tavern dance, lively"
"lute_fiddle_reel|fast|fast lute and fiddle reel, energetic 155 BPM strumming and bowing, boisterous foot-stomping dance"
"mandolin_fiddle_bodhran_trio|fast|fast mandolin fiddle and bodhran trio, driving 155 BPM, raucous foot-stomping tavern reel, festive and wild"
# ── SLOW — ballads, airs, laments (10) ───────────────────────────────────
"lute_lament|slow|slow mournful solo lute, sad medieval ballad, gentle plucked strings, wistful and tender"
"harp_ballad|slow|solo celtic harp, tender slow ballad, flowing gentle arpeggios, bittersweet and warm"
"harp_lullaby|slow|solo harp lullaby, delicate slow melody, calm soothing and peaceful"
"piano_ballad|slow|slow melancholic solo piano, old upright piano, gentle sad sparse melody, reflective"
"piano_reverie|slow|solo piano reverie, slow dreamy melody, soft reflective and spacious"
"cello_lament|slow|solo cello, deep mournful lament, slow bowed melody, sorrowful and rich"
"viol_elegy|slow|solo viola da gamba, slow elegy, warm bowed strings, melancholic and old-world"
"flute_pastoral|slow|solo wooden flute, gentle slow pastoral air, airy calm and tender, meadow at dawn"
"tinwhistle_air|slow|solo tin whistle, gentle slow celtic air, wistful breathy melody, longing"
"lute_recorder_cello_trio|slow|lute recorder and cello trio, slow rich ballad, warm medieval and tender"
)

mkdir -p "$RAW" "$MUSIC" "$LOOPS"
echo "Generating ${#SONGS[@]} instrumental pieces at ~${SECS}s → clean-end + looped"
echo

for entry in "${SONGS[@]}"; do
    name="${entry%%|*}"
    rest="${entry#*|}"
    tempo="${rest%%|*}"
    prompt="${rest#*|}"
    if [[ "$tempo" == "fast" ]]; then NEG="$NEG_FAST"; CFG="$CFG_FAST"
    else                              NEG="$NEG_SLOW"; CFG="$CFG_SLOW"; fi
    printf '  %-30s %-4s ' "$name" "$tempo"

    "$SA3" --prompt "$prompt" --dit sm-music --decoder same-s \
           --seconds "$SECS" --cfg "$CFG" --negative-prompt "$NEG" \
           --out "$RAW/$name.wav" 2>&1 | grep -oE '[0-9.]+s wall' | tr -d '\n'

    # ── clean-end master: trim tail silence, then a graceful 2s fade-out ──
    ffmpeg -hide_banner -loglevel error -y -i "$RAW/$name.wav" \
        -af "areverse,silenceremove=start_periods=1:start_threshold=-50dB:start_duration=0.1,areverse" \
        "$RAW/${name}_trim.wav"
    DUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$RAW/${name}_trim.wav")
    FOUT=$(awk -v d="$DUR" 'BEGIN{printf "%.3f", (d-2 > 0 ? d-2 : 0)}')
    ffmpeg -hide_banner -loglevel error -y -i "$RAW/${name}_trim.wav" \
        -af "afade=t=in:st=0:d=0.03,afade=t=out:st=${FOUT}:d=2,loudnorm=I=${LUFS}:TP=-1.5:LRA=11" \
        -ar 44100 -ac 2 -c:a pcm_s16le "$MUSIC/$name.wav"

    # ── seamless loop: crossfade tail over head, then normalize ──────────
    "$HERE/make-loop.sh" "$RAW/${name}_trim.wav" "$RAW/${name}_looped.wav" "$XFADE" >/dev/null 2>&1
    ffmpeg -hide_banner -loglevel error -y -i "$RAW/${name}_looped.wav" \
        -af "loudnorm=I=${LUFS}:TP=-1.5:LRA=11" \
        -ar 44100 -ac 2 -c:a pcm_s16le "$LOOPS/$name.wav"

    rm -f "$RAW/$name.wav" "$RAW/${name}_trim.wav" "$RAW/${name}_looped.wav"
    printf '  →  %4.1fs\n' "$DUR"
done

if [[ $WAV_ONLY -eq 0 ]]; then
    echo
    echo "Encoding to opus..."
    mkdir -p "$WEB"
    enc() { ffmpeg -hide_banner -loglevel error -y -i "$1" -c:a libopus -b:a 96k -vbr on -application audio "$2"; }
    for entry in "${SONGS[@]}"; do
        name="${entry%%|*}"
        enc "$LOOPS/$name.wav"  "$WEB/$name.ogg"        # loop → soundboard default
        enc "$MUSIC/$name.wav"  "$WEB/${name}_once.ogg" # clean end → 1× toggle
    done
    TOTAL=$(du -ch "$WEB"/*.ogg 2>/dev/null | tail -1 | cut -f1)
    printf '  ✓ %d songs × 2 versions encoded (web/audio-opus now %s total)\n' "${#SONGS[@]}" "$TOTAL"
fi

rmdir "$RAW" 2>/dev/null || true
echo
echo "✓ Clean-end masters in $MUSIC"
echo "  Seamless loops in    $LOOPS"
[[ $WAV_ONLY -eq 0 ]] && echo "  Encoded for the soundboard — reload it."
