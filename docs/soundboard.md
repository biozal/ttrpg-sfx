# Soundboard

The web app at `web/index.html`. One file, no build step, no dependencies.

```bash
./serve.sh            # → http://127.0.0.1:8777
./serve.sh 9000       # different port
```

It needs a real HTTP server even though everything is local — browsers block
`fetch` and `decodeAudioData` over `file://`. Opening `index.html` directly will
fail.

---

## Using it

Three sections, different defaults:

| Section | Default | Click behavior |
|---|---|---|
| **Ambience** | `∞` looping, 1.5 s fade | click to start, click again to **stop** |
| **Music** | `∞` looping, 1.0 s fade | click to start; `∞`/`1×` picks loop vs. clean ending |
| **Spells** | `1×` one-shot, 0 s fade | click to fire, click again to **retrigger** |

| Control | Where | Does |
|---|---|---|
| **Vol** | each pad | that track's level |
| **Fade** | each pad | 0–5 s fade-in on start, fade-out on stop, that track only |
| **∞ / 1×** | each pad | flips looping ↔ one-shot, mid-play if you like |
| Master | top bar | overall level only |
| All: loop | top bar | bulk-flips every pad's own loop setting |
| Stop all | top bar | stops everything, each at its own fade |

Everything that shapes playback is **per track**. The master bar carries volume
and two shortcuts, nothing else. That's deliberate: a storm wants to swell over
4 s while a fireball wants to snap in at 0, and a single global fade can't do both.

Layering is the point. Run `storm_heavy`, drop `tavern_busy` under it, land a
`fireball` over the top.

**Settings are in-memory.** A reload returns every track to its section default.

---

## Why Web Audio, not `<audio loop>`

The `<audio>` element's `loop` attribute gaps audibly between repeats in most
browsers. Using it would throw away the crossfade work at the very last step.

The page instead fetches each file once, decodes it to an `AudioBuffer`, and sets
`source.loop = true` — the audio graph loops the buffer itself, sample-accurate.

That choice also buys layering (many buffers, one graph), per-track gain ramps
that physically can't click, and retriggering (a fresh `BufferSource` per click).

---

## How it works

### State

One entry per track:

```js
// name -> { buffer, source, gain, vol, fade, loop, startedAt }
```

`buffer` is decoded once and cached. `source` is non-null only while playing —
it doubles as the "is this playing" flag.

### The graph

```
BufferSource ──▶ GainNode (per track) ──▶ masterGain ──▶ destination
```

Per-track `GainNode` is what makes independent fades and volumes possible.

### Fades

`linearRampToValueAtTime` on the track's gain. Start:

```js
g.gain.setValueAtTime(0, now);
g.gain.linearRampToValueAtTime(s.vol, now + fade);
```

Stop is the subtle one. You can't just ramp to zero — if the fade-in is still
running, its scheduled ramp will fight you. So: cancel pending ramps, pin the
gain to *wherever it actually is right now*, then ramp down from there.

```js
g.gain.cancelScheduledValues(now);
g.gain.setValueAtTime(g.gain.value, now);   // ← the important line
g.gain.linearRampToValueAtTime(0, now + fade);
src.stop(now + fade);
```

Without that `setValueAtTime`, interrupting a fade-in jumps to full volume before
fading out. *Measured:* interrupted at gain 0.201, it now ramps 0.18 → 0.16 →
0.14 → … rather than leaping to 0.8.

The slot is freed (`s.source = null`) immediately, so a re-click can start a fresh
source while the old one is still fading. The old node stays alive via closure
until its `stop()` lands.

### One-shots

`source.loop = false`, plus a tail fade scheduled at `startedAt + duration`, plus:

```js
src.onended = () => { if (s.source === src) clear(name); };
```

The `s.source === src` guard matters. Without it, a stale source finishing after
a fast off/on would clear the *new* one's pad.

`stop()` sets `src.onended = null` before stopping, so deliberate teardown doesn't
run the auto-release path.

### Flipping loop mid-play

`source.loop` is live-assignable, so the flip applies without restarting. Turning
looping *off* mid-play needs the playhead position to know where the current pass
ends:

```js
const pos = (ctx.currentTime - s.startedAt) % dur;
scheduleTailFade(s, ctx.currentTime + (dur - pos));
```

Hence `startedAt` in the state.

### Retrigger vs toggle

```js
if (s.source) {
  if (s.loop) { stop(name); return; }        // loop: second click stops
  stop(name, { immediate: true });           // one-shot: second click retriggers
}
start(name);
```

`immediate` uses a 15 ms ramp rather than 0 — cutting gain to zero instantly
clicks, even when you're about to start something new.

---

## Music variants

Music is the one section where a track has **two** audio files: a seamless
crossfade loop (`name.ogg`) and a clean-ending version (`name_once.ogg`). The
`∞`/`1×` toggle, which everywhere else just flips `source.loop`, here also picks
which file plays:

- `∞` → loads `name.ogg`, loops it forever (background bard)
- `1×` → loads `name_once.ogg`, plays the piece through to its composed ending

A `variants: true` flag on the section drives this. The machinery:

```js
function variantKey(s) { return !s.variants ? "default" : (s.loop ? "loop" : "once"); }
function variantUrl(name, s) {
  const suffix = (s.variants && !s.loop) ? "_once" : "";
  return `${AUDIO_DIR}/${name}${suffix}.${EXT}`;
}
```

Buffers are cached per variant (`s.buffers = { loop, once }`), so after the first
play of each, flipping the toggle is instant. Set the mode **before** you click
play — the file is chosen at start time. (Flipping mid-play does the live
`source.loop` change on the current buffer, an approximation; the other file
loads on the next start.)

Adding a variant section is just another `SECTIONS` entry with `variants: true`
and a generator that emits both `name.*` and `name_once.*`.

## Adding sounds

1. Add to `SCENES` in `generate-library.sh` or `SPELLS` in `generate-spells.sh`
2. Run the generator
3. Add `["name", "Label"]` to the matching section in `web/index.html`:

```js
const SECTIONS = [
  {
    title: "Ambience",
    defaults: { loop: true, fade: 1.5 },
    items: [ ["tavern_busy", "Tavern — Busy"], ... ],
  },
  {
    title: "Spells",
    defaults: { loop: false, fade: 0 },
    items: [ ["fireball", "Fireball"], ... ],
  },
];
```

A new section is just another entry with its own `defaults`.

---

## Verified behavior

Driven in a real browser, measuring the actual gain envelope:

- opus and mp3 both decode to **exactly 117.000 s** stereo — no padding drift
- analyser tap on the master bus read **RMS −21.3 dB**, matching the −20 LUFS
  target — the normalization survives end-to-end
- fade-in is a clean linear ramp, hitting target at exactly t=2.0 s on a 2 s fade
- **fades are per-track**: storm @4 s and battle @0.5 s started together — battle
  hit full at t=0.5 s while storm sat at 0.402 (half of 0.8 at half of 4 s)
- interrupting a fade-in at 0.201 ramps **down**, never jumps
- one-shots auto-release their pad at end of buffer, no stuck state
- flipping `∞ → 1×` mid-play finishes the current pass, then releases
- clicking a playing spell **retriggers**; clicking a playing loop **stops**
- `Fade = 0` starts at full without throwing
