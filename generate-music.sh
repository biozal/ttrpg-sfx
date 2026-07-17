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

# Quality: sa3 defaults to 8 diffusion steps, which is fine for short noisy SFX
# but leaves sustained music full of intermittent artifacts between the notes —
# the model hasn't had enough passes to resolve clean tones. 25 steps clears it.
STEPS=25

# CFG is where the pain was. Anything above ~3.0 with a prominent drum in the mix
# oversaturates into audible distortion ("the EQ is screwed up") — isolated with a
# same-seed cfg ladder, 3.0 was the last clean rung. So fast tunes generate at 3.0
# and get their low-end from the PROMPT (a deep drum), not from cranked guidance.
# Ballads have no heavy drum to distort and hold together fine at 3.5.
#
# The drum-vs-melody BALANCE is also a prompt job, not a mix job — you can't turn
# down a stem after the fact. So fast prompts lead with the melodic instrument and
# place the drum "soft / gently / underneath", or it buries everything. No post EQ:
# the un-EQ'd drum tone at cfg 3.0 sounded best; boosting only made it boomy.
CFG_FAST=3.0
CFG_SLOW=3.5

# The anti-modern terms are load-bearing, not optional. Asking for a "bass drum"
# or "deep drum" makes sm-music reach for a modern kick — you get rap/rock beats
# under your medieval tune. The fix is twofold: name PERIOD percussion in the
# prompt (frame drum, bodhran — tabor tested unreliable, it often didn't render)
# and actively negate every modern-kit/beat term here. Frequency-shaping words
# ("thin, tinny") are still kept OUT — they coloured the sound badly.
MODERN="drum kit, kick drum, bass drum, drum machine, electronic, rap, hip hop, rock, pop, modern beat"
NEG_FAST="vocals, singing, voice, choir, lyrics, slow, ballad, $MODERN"
NEG_SLOW="vocals, singing, voice, choir, lyrics, fast, frantic, $MODERN"

WAV_ONLY=0; ONLY_TEMPO=""
for a in "$@"; do case "$a" in
    --wav)  WAV_ONLY=1 ;;
    --fast) ONLY_TEMPO=fast ;;   # regenerate only the dances, leave ballads alone
    --slow) ONLY_TEMPO=slow ;;
esac; done
command -v ffmpeg >/dev/null 2>&1 || { echo "error: ffmpeg not found" >&2; exit 1; }
[[ -x "$SA3" ]] || { echo "error: Stable Audio 3 not installed — run ./setup.sh" >&2; exit 1; }

# name|tempo|prompt
# tempo is "fast" or "slow" and selects the negative prompt + cfg above.
# Weighted 20 fast : 10 slow — this is a tavern, people are dancing. Fast prompts
# carry an explicit BPM and foot-stomping/driving language, because sm-music will
# drift mellow otherwise. Instruments span the requested palette (plucked, keys,
# bowed/wind, folksy), 1–3 each, always named so the arrangement stays small.
SONGS=(
# ── FAST — dancing (20) ──────────────────────────────────────────────────
# Structure: [lead instrument] leading up front, a soft PERIOD drum (frame drum or
# bodhran only — never "bass drum", which the model renders as a modern kick) on
# the beat underneath. Melody prominent, drum supporting. 4th field pins a seed:
# these four were auditioned and approved, so they're locked to their exact roll.
"lute_jig|fast|fast lively lute jig, 140 BPM, bright lute leading the melody up front, a soft bodhran drum keeping time gently underneath, merry rustic medieval tavern dance|202"
"fiddle_reel|fast|fast fiddle reel, 155 BPM, energetic fiddle leading front and center, a soft deep frame drum thumping gently under the tune, driving rustic medieval tavern|201"
"harp_reel|fast|fast folk harp dance, 145 BPM, cascading harp melody up front, a gentle deep frame drum below, warm and driving medieval tavern|103"
"hurdygurdy_branle|fast|lively hurdy-gurdy dance, 135 BPM, bright hurdy-gurdy melody leading over its drone, a soft low frame drum gently on the beat, medieval village|102"
"mandolin_reel|fast|fast mandolin reel, 150 BPM, bright mandolin melody up front, a gentle frame drum on the beat underneath, lively medieval tavern dance|210"
"gittern_saltarello|fast|fast gittern saltarello, 150 BPM, plucked gittern leading the dance, a soft bodhran drum tapping quietly on the beat underneath, spirited medieval tavern|211"
"lute_galliard|fast|fast lute galliard, 140 BPM, bright lute melody up front, a gentle frame drum on the downbeat underneath, spirited medieval court dance|212"
"harpsichord_gigue|fast|fast harpsichord gigue, 145 BPM, ornate harpsichord leading, a soft bodhran drum keeping time gently beneath, lively baroque tavern|213"
"recorder_galliard|fast|fast recorder galliard, 140 BPM, bright wooden recorder melody front and center, a soft frame drum tapping gently on the beat underneath, sprightly medieval dance|214"
"fiddle_hoedown|fast|fast fiddle hoedown, 160 BPM, wild fiddle leading the dance, a soft frame drum driving gently underneath, rowdy rustic medieval tavern|215"
"concertina_hornpipe|fast|lively concertina hornpipe, 130 BPM, concertina leading up front, a gentle bodhran drum on the bouncy beat underneath, jaunty medieval tavern|216"
"accordion_polka|fast|fast accordion polka, 150 BPM, accordion leading the melody, a soft frame drum keeping the oom-pah beat gently underneath, festive medieval village tavern|217"
"accordion_tarantella|fast|fast accordion tarantella, 160 BPM, whirling accordion up front, a soft bodhran drum pulsing under the frantic dance, lively medieval tavern|218"
"dulcimer_reel|fast|fast hammered dulcimer reel, 150 BPM, bright dulcimer melody up front, a gentle frame drum tapping under the tune, lively medieval tavern|219"
"pipe_tabor_dance|fast|fast pipe dance, 150 BPM, wooden pipe leading the melody, a soft frame drum keeping time gently beneath, festive medieval village tavern|220"
"bagpipe_jig|fast|lively bagpipe jig, 130 BPM, skirling bagpipes leading up front, a soft frame drum thumping gently on the beat underneath, rousing medieval tavern|221"
"whistle_bodhran_jig|fast|fast tin whistle jig, 150 BPM, bright whistle leading the dance, a soft bodhran drum pulsing gently underneath on the beat, rollicking medieval tavern|222"
"fiddle_flute_jig|fast|fast fiddle and wooden flute jig, 145 BPM, fiddle and flute leading the melody together, a soft frame drum on the beat underneath, bright driving medieval tavern|223"
"lute_fiddle_reel|fast|fast lute and fiddle reel, 155 BPM, lute and fiddle leading up front, a soft bodhran drum driving gently beneath, boisterous medieval tavern|224"
"mandolin_fiddle_bodhran_trio|fast|fast mandolin and fiddle reel, 155 BPM, mandolin and fiddle leading the dance, a soft bodhran drum keeping the beat gently underneath, festive rustic medieval tavern|225"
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
    # name|tempo|prompt|seed  — seed optional. Pinning a seed makes an approved
    # tune reproducible across rebuilds; omit it to re-roll randomly.
    IFS='|' read -r name tempo prompt seed <<< "$entry"
    [[ -n "$ONLY_TEMPO" && "$tempo" != "$ONLY_TEMPO" ]] && continue
    if [[ "$tempo" == "fast" ]]; then NEG="$NEG_FAST"; CFG="$CFG_FAST"
    else                              NEG="$NEG_SLOW"; CFG="$CFG_SLOW"; fi
    SEED_ARG=(); [[ -n "$seed" ]] && SEED_ARG=(--seed "$seed")
    printf '  %-30s %-4s ' "$name" "$tempo"

    "$SA3" --prompt "$prompt" --dit sm-music --decoder same-s \
           --seconds "$SECS" --steps "$STEPS" --cfg "$CFG" --negative-prompt "$NEG" \
           "${SEED_ARG[@]}" \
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
