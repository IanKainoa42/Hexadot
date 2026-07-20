# Hexadot sound table — Suno generation spec

Drop raw Suno exports in `AudioSource/suno/raw/` using the **Save as** filename in each row.
Long/messy is fine — I trim, tune, loop and normalize them into `Resources/Sounds/`. Don't edit
them yourself; I need the untouched exports so the processing is reproducible.

Key for everything: **A minor pentatonic** (A C D E G). No key metadata exists for the six
music beds, so pentatonic is the safe blind choice — it has no semitones and stays consonant
against all of them.

---

## What Suno is good for here, and what it isn't

Suno cannot reliably hit an exact pitch or render a single isolated note — it drifts off-pitch
and adds arrangement. So **do not try to generate twelve separate scale tones.** Generate one
clean sustained source note (row 1) and I pitch-shift it into all twelve scale degrees offline.
Same timbre, exact tuning.

Rows marked **ESSENTIAL** are the ones the feature needs. The rest are upgrades — skip any and
I'll fall back to what's already bundled.

---

## The table

### 1. Tonal source — **ESSENTIAL**
| | |
|---|---|
| Save as | `tone-source.mp3` |
| Length | 10–20s is plenty |
| Prompt | `solo glass bell, one sustained note, no drums, no percussion, no melody, no chord changes, clean single tone, soft attack, long natural decay, dry recording, ambient` |

**Wanted:** one note held, allowed to ring out. Soft bloom on the attack, long tail. Nothing
rhythmic, no second instrument entering.
**What I do with it:** isolate the cleanest single ring, pitch-shift to 12 degrees of A minor
pentatonic (A2→C5), render `tone01`–`tone12`. These play on every move and step up the scale
as a cascade deepens.
**Pick the take where:** the note is steady and doesn't wobble in pitch, and the tail decays
smoothly to silence. Pitch itself doesn't matter — I retune it. Purity matters.

### 2. Cascade wash — **ESSENTIAL**
| | |
|---|---|
| Save as | `wash.mp3` |
| Length | 60s+ (I need interior material to build a seamless loop) |
| Prompt | `ocean wave washing over sand after it crashes, continuous surf texture, no music, no melody, no drums, no beat, soft white noise wash, distant and wide, ambient field recording` |

**Wanted:** the *after* part of a wave — the spread and hiss, not the crash impact. Continuous
and even, no obvious one-off events to loop around.
**What I do with it:** cut a seamless loop, drive its gain + a lowpass filter from cascade size
so it swells as the chain grows and recedes like surf pulling back.
**Pick the take where:** the texture is even with no sudden peaks or recognizable moments — an
obvious landmark makes the loop audible as a loop.

### 3. Burst — upgrade
| | |
|---|---|
| Save as | `burst-source.mp3` |
| Length | 20–30s |
| Prompt | `single soft water droplet impact into a still pool, no music, no drums, close mic, short bright attack, quick decay, dry` |

**Wanted:** a few isolated hits with silence between them. Percussive but soft — this fires many
times per second in a big chain, so anything harsh becomes fatiguing fast.
**What I do with it:** slice 2–3 usable hits into `burst1`/`burst2` variants.
**Skip if:** the current bursts sound fine to you — they're not the problem. The problem was one
sound per wave instead of per cell, which is a code fix.

### 4. Collapse — upgrade
| | |
|---|---|
| Save as | `collapse-source.mp3` |
| Length | 20–30s |
| Prompt | `low soft sub bass swell resolving downward, no drums, no melody, muted, dark, short, hollow, ambient` |

**Wanted:** a downward, settling gesture. Low and rounded, not a bright hit. This is terrain
falling away permanently, so it should read as finality rather than impact.
**What I do with it:** tune to the pentatonic root (A) so it resolves musically under the
ascending chain tones, slice into `collapse1`/`collapse2`.

---

## Generation notes

- **Instrumental only** on every row. If Suno adds vocals, regenerate — I can't strip them.
- **No drums / no beat**, stated in every prompt above. A pulse will fight the game's own timing.
- **Two or three takes per row** is worth it. Suno varies a lot run to run, and picking the
  cleanest take matters more here than the prompt wording.
- **Don't normalize, trim, or master anything.** Raw exports. I handle levels so all the assets
  sit correctly against each other and against the music beds.
- MP3 export is fine — everything gets re-encoded on the way into `Resources/Sounds/`.

## Minimum viable

If you only make two things: **`tone-source.mp3`** and **`wash.mp3`**. Those cover the pitched
move/cascade tones and the swelling surf. Burst and collapse fall back to the existing clips,
which already work.
