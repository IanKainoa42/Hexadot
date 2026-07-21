#!/bin/bash
# Render the bundled game audio in Resources/Sounds/ from the raw Suno exports
# in AudioSource/suno/raw/. Re-runnable: always regenerates from source, so the
# shipped assets stay reproducible rather than being mystery binaries.
#
#   bash scripts/render_audio_assets.sh
#
# Measured properties of the sources (see AudioSource/suno/SOUND_TABLE.md):
#   tone-source          A4, 440.0Hz dead on concert pitch, near-pure single
#                        ring (one partial, plus an A2 sub in the long tail)
#   collapse-source      NOT a tuned note -- a cluster of low partials
#                        (E1-23c, G1-36c, G#1+16c). Left untuned deliberately:
#                        there is no single pitch to correct, and as sub-bass
#                        rumble it reads as weight rather than as a note.
#   burst-source         one bright droplet transient at t=0
#   wash                 a single 6.7s surf arc (NOT a loopable bed)
set -euo pipefail
cd "$(dirname "$0")/.."

RAW=AudioSource/suno/raw
OUT=Resources/Sounds
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

command -v ffmpeg >/dev/null || { echo "ffmpeg required" >&2; exit 1; }

# asetrate reinterprets the sample rate of the DECODED stream, so its base must
# be the source file's own rate. Hardcoding 44100 against these 48kHz exports
# detuned every tone by a flat 44100/48000 = -142.6 cents. Derive it per file.
src_rate() { ffprobe -v error -select_streams a:0 -show_entries stream=sample_rate -of csv=p=0 "$1"; }

# Peak-normalize to a target dBFS and encode to mp3.
norm_mp3() {  # <in.wav> <out.mp3> <target_dbfs>
  local peak
  peak=$(ffmpeg -hide_banner -i "$1" -af volumedetect -f null - 2>&1 \
         | sed -n 's/.*max_volume: \(-*[0-9.]*\) dB.*/\1/p' | head -1)
  peak=${peak:-0}
  local gain
  gain=$(python3 -c "print(f'{$3 - ($peak):.2f}')")
  # Force one uniform output format. SoundManager wires its player nodes with a
  # single AVAudioFormat, so a stray 48kHz asset among 44.1kHz ones would be
  # scheduled onto a node it does not match.
  ffmpeg -y -loglevel error -i "$1" -af "volume=${gain}dB" \
    -ar 44100 -ac 2 -codec:a libmp3lame -q:a 4 "$2"
}

# ---- Attack alignment: dial these by ear ----
# Milliseconds of run-up left in front of each sound's peak. Smaller is tighter
# and more percussive; larger keeps more of the natural swell.
TONE_LEAD_MS=6
COLLAPSE_LEAD_MS=12
BOOM_LEAD_MS=6
# The wash is a surf swell, but it plays against waves that fire roughly every
# 230ms, so its 461ms onset and 2.4s peak meant it never began to be audible
# before the next one interrupted it — the crash landed after the cascade was
# already over. Speed the whole arc up so it still swells and breaks, just on the
# timescale a cascade actually runs at, then put the crash near the front.
# atempo preserves pitch, so it stays surf rather than turning into a hiss.
WASH_SPEED=2.0
WASH_LEAD_MS=150
# ---------------------------------------------

# Slide a sound's transient to the front.
#
# Resampling for pitch stretches the source's attack envelope along with its
# duration, so the further a tone is pitched down the later its hit lands: the
# A2 peaked 72ms after being triggered while the C5 peaked at 15ms, all from one
# 18ms source. A cascade climbing the scale therefore got tighter with every
# step, and the root tone fired on every dot placement was 40ms late. Bursts
# never had this because they trim before resampling rather than after.
#
# Trims so the peak sits `lead` ms in, with a 3ms fade so the cut cannot click.
align_attack() {  # <in.wav> <out.wav> <lead_ms>
  local start
  start=$(python3 - "$1" "$3" <<'PY'
import array, subprocess, sys
path, lead_ms = sys.argv[1], float(sys.argv[2])
raw = subprocess.run(["ffmpeg", "-v", "quiet", "-i", path, "-ac", "1",
                      "-ar", "44100", "-f", "s16le", "-"], capture_output=True).stdout
a = array.array("h"); a.frombytes(raw)
peak = max(range(len(a)), key=lambda i: abs(a[i])) / 44100 if a else 0.0
print(f"{max(0.0, peak - lead_ms / 1000):.4f}")
PY
)
  ffmpeg -y -loglevel error -i "$1" \
    -af "atrim=start=${start},asetpts=PTS-STARTPTS,afade=t=in:st=0:d=0.003" "$2"
}

# Make low-frequency content audible on the speakers this game is actually played
# through. Measured: the raw boom put 100% of its energy under 120Hz and the wash
# 88%, but a phone speaker reproduces almost nothing below ~400Hz and a laptop
# little below ~100Hz — both were inaudible while playing perfectly.
#
# Saturating the signal generates harmonics of the fundamental, which the ear
# fuses back into the original pitch (the missing-fundamental effect), so the hit
# reads as low even on a speaker that cannot move that much air. tanh is applied
# in place rather than mixing in a pitch-shifted copy: shifting up an octave also
# halves duration, which would have pulled the boom's second kick out of time.
# The harmonic layer is high-passed so it adds presence instead of more sub.
add_harmonics() {  # <in.wav> <out.wav> <drive> <highpass_hz> <harmonic_gain>
  ffmpeg -y -loglevel error -i "$1" -filter_complex \
    "[0:a]asplit=2[dry][sat];\
     [sat]aeval='tanh($3*val(0))':c=same,highpass=f=$4,volume=$5[h];\
     [dry][h]amix=inputs=2:normalize=0[mix]" \
    -map "[mix]" "$2"
}

echo "== tones: A minor pentatonic, A2 -> C5, resampled from A4 source"
# Source sits on concert A440 exactly, so no tuning correction is applied.
# Semitone offsets from A4 for A C D E G across 2.5 octaves.
TONE_SR=$(src_rate "$RAW/tone-source.mp3")
SEMIS=(-24 -21 -19 -17 -14 -12 -9 -7 -5 -2 0 3)
NAMES=(A2 C3 D3 E3 G3 A3 C4 D4 E4 G4 A4 C5)
i=1
for idx in "${!SEMIS[@]}"; do
  s=${SEMIS[$idx]}
  # Resample-based shift: alters pitch and duration together. For a struck bell
  # that is the natural behaviour (lower = longer ring), so it beats a formant-
  # preserving stretch here, and ffmpeg has no rubberband in this install.
  rate=$(python3 -c "print(int($TONE_SR * 2**(($s)/12)))")
  n=$(printf "tone%02d" "$i")
  # Trim to 2.6s and fade: these fire many times a second in a chain, and the
  # engine reverb supplies the tail anyway.
  # Pitch first, then pull the attack forward, then cut to length — aligning
  # before the trim keeps the 2.6s duration and tail fade landing where intended.
  ffmpeg -y -loglevel error -i "$RAW/tone-source.mp3" \
    -af "asetrate=${rate},aresample=44100" "$TMP/$n.pitched.wav"
  align_attack "$TMP/$n.pitched.wav" "$TMP/$n.aligned.wav" "$TONE_LEAD_MS"
  ffmpeg -y -loglevel error -i "$TMP/$n.aligned.wav" \
    -af "atrim=0:2.6,afade=t=out:st=2.1:d=0.5" "$TMP/$n.wav"
  norm_mp3 "$TMP/$n.wav" "$OUT/$n.mp3" -6
  echo "   $n  ${NAMES[$idx]}  (${s}st)"
  i=$((i+1))
done

echo "== wash: the full surf arc as a one-shot (silence trimmed off both ends)"
# 0.95s of sustained material is far too little to loop as a bed without
# sounding mechanical, so this ships as a one-shot that layers with itself.
ffmpeg -y -loglevel error -i "$RAW/wash.mp3" \
  -af "atrim=0.30:5.40,asetpts=PTS-STARTPTS,atempo=${WASH_SPEED},afade=t=out:st=$(python3 -c "print(f'{4.4/$WASH_SPEED:.2f}')"):d=0.35" \
  "$TMP/wash.raw.wav"
align_attack "$TMP/wash.raw.wav" "$TMP/wash.aligned.wav" "$WASH_LEAD_MS"
# Gentler than the boom: the surf has real texture above the low crash, it was
# just buried under a body sitting at 60-120Hz where small speakers do nothing.
add_harmonics "$TMP/wash.aligned.wav" "$TMP/wash.wav" 3 200 0.7
norm_mp3 "$TMP/wash.wav" "$OUT/wash.mp3" -9

echo "== burst: the single droplet transient, plus a detuned second variant"
BURST_SR=$(src_rate "$RAW/burst-source.mp3")
for v in 1 2; do
  # Only one usable hit exists in the source, so variant 2 is the same
  # transient shifted a whole tone to keep repeated chain hits from sounding
  # mechanically identical.
  rate=$([ "$v" = 1 ] && echo "$BURST_SR" || python3 -c "print(int($BURST_SR*2**(-2/12)))")
  ffmpeg -y -loglevel error -i "$RAW/burst-source.mp3" \
    -af "atrim=0:0.55,asetrate=${rate},aresample=44100,afade=t=out:st=0.35:d=0.2" \
    "$TMP/burst$v.wav"
  norm_mp3 "$TMP/burst$v.wav" "$OUT/burst$v.mp3" -8
done

echo "== click: the touch tick, three variants"
# Fires on every hex you touch, so it has to be short enough not to blur when
# tapped in quick succession and dry enough to read as a tick rather than a note.
# Same droplet source as the burst — its transient is already at t=0 — pitched up
# an octave and cut to a few tens of ms. The high-pass takes the body out so it
# sits under the pentatonic tone a committed move rings rather than fighting it.
# Three variants at slightly different pitches so repeated taps do not machine-gun.
CLICK_SR=$(src_rate "$RAW/burst-source.mp3")
for v in 1 2 3; do
  semis=$([ "$v" = 1 ] && echo 12 || { [ "$v" = 2 ] && echo 13 || echo 11; })
  rate=$(python3 -c "print(int($CLICK_SR * 2**(($semis)/12)))")
  # apad is load-bearing, not cosmetic. An mp3 frame is 1152 samples (~26ms) and
  # LAME prepends its own encoder delay, so a bare ~42ms tick encoded to a file
  # that ffprobe rejects as "Invalid data" and AVAudioFile decodes to nothing —
  # click2 shipped silent, meaning one tap in three made no sound. Trailing
  # silence gives the encoder enough frames; the tick still sits at t=0.
  ffmpeg -y -loglevel error -i "$RAW/burst-source.mp3" \
    -af "atrim=0:0.09,asetrate=${rate},aresample=44100,highpass=f=700,afade=t=out:st=0.022:d=0.018,apad=whole_dur=0.15" \
    "$TMP/click$v.wav"
  norm_mp3 "$TMP/click$v.wav" "$OUT/click$v.mp3" -9
done

echo "== boom: the sub double-thump under each cascade wave"
# Source is a Suno export of two sub kicks (measured: peaks at 60ms and 145ms,
# 85ms apart, then a decaying tail). Aligning the first kick to the front puts
# the pair at roughly 6ms and 91ms, so one playback lands as boom-boom under a
# wave. Trimmed short: this fires every wave of a chain and a long sub tail would
# turn a deep cascade to mud.
BOOM_SR=$(src_rate "$RAW/boom-source.mp3")
for v in 1 2; do
  # Variant 2 down a semitone so consecutive waves are not identical.
  off=$([ "$v" = 1 ] && echo 0 || echo -1)
  rate=$(python3 -c "print(int($BOOM_SR * 2**(($off)/12)))")
  ffmpeg -y -loglevel error -i "$RAW/boom-source.mp3" \
    -af "asetrate=${rate},aresample=44100" "$TMP/boom$v.pitched.wav"
  align_attack "$TMP/boom$v.pitched.wav" "$TMP/boom$v.aligned.wav" "$BOOM_LEAD_MS"
  ffmpeg -y -loglevel error -i "$TMP/boom$v.aligned.wav" \
    -af "atrim=0:0.62,afade=t=out:st=0.42:d=0.2" "$TMP/boom$v.trimmed.wav"
  # The audible layer is built rather than extracted. This source is pure sub —
  # 100% of its energy under 120Hz — and a phone speaker moves almost nothing
  # below ~400Hz, so it played perfectly and could not be heard. Saturation only
  # got it to 90% under 120Hz; octave-shifting with atempo compensation dragged
  # the kicks to 45ms and 280ms, because atempo smears the envelope.
  #
  # So: keep the sub underneath for headphones and real speakers, and place two
  # mid-range knocks at exactly the measured kick times. Timing is explicit
  # instead of a side effect of DSP, and the knock carries the hit on any device.
  # The sub sits well under the knock, not over it. Sub-bass carries enormous raw
  # amplitude for how loud it seems, so at equal levels it sets the peak and the
  # peak-normalisation below then scales the audible layer down to nothing —
  # measured 98.9% of energy under 120Hz with the sub leading. Held at 0.3 it adds
  # weight on headphones while the knock decides what the sound actually is.
  KNOCK_SR=$(src_rate "$RAW/burst-source.mp3")
  krate=$(python3 -c "print(int($KNOCK_SR * 2**((-5 + $off)/12)))")
  ffmpeg -y -loglevel error -i "$RAW/burst-source.mp3" \
    -af "atrim=0:0.06,asetrate=${krate},aresample=44100,lowpass=f=1800,afade=t=out:st=0.045:d=0.05" \
    "$TMP/knock$v.wav"
  ffmpeg -y -loglevel error -i "$TMP/boom$v.trimmed.wav" -i "$TMP/knock$v.wav" -filter_complex \
    "[0:a]volume=0.30[sub];\
     [1:a]asplit=2[k1][k2];\
     [k1]adelay=5|5,volume=1.0[n1];\
     [k2]adelay=90|90,volume=0.85[n2];\
     [sub][n1][n2]amix=inputs=3:normalize=0[mix]" \
    -map "[mix]" "$TMP/boom$v.layered.wav"
  add_harmonics "$TMP/boom$v.layered.wav" "$TMP/boom$v.wav" 4 160 0.5
  norm_mp3 "$TMP/boom$v.wav" "$OUT/boom$v.mp3" -7
done

echo "== collapse: a hex dying, crackle rather than rumble"
# Was the untuned sub-bass swell from collapse-source. As sub rumble it read as
# weight, but a hex cracking through and dropping out should crunch, not boom —
# closer to compacting snow. Snow crackle is physically many tiny independent
# fractures, so this is built granularly: the droplet transient scattered as a
# cluster of short bright grains that thin out as the cluster decays.
#
# Offsets, gains and pitches are fixed rather than random so re-runs produce a
# byte-identical asset — same reason nothing else here is left to chance.
COLLAPSE_SR=$(src_rate "$RAW/burst-source.mp3")
GRAIN_MS=(0 11 26 38 55 71 90 112 137 166 201 243 291)
GRAIN_GAIN=(1.00 0.72 0.88 0.55 0.70 0.46 0.58 0.38 0.46 0.30 0.25 0.18 0.12)
GRAIN_SEMI=(12 15 13 17 14 18 12 19 16 20 17 21 18)
for v in 1 2; do
  # Variant 2 rides a semitone up across the whole cluster so repeated collapses
  # in one cascade do not read as a loop.
  vshift=$([ "$v" = 1 ] && echo 0 || echo 1)
  graph="[0:a]atrim=0:0.04,asetpts=PTS-STARTPTS[src];[src]asplit=${#GRAIN_MS[@]}"
  for g in "${!GRAIN_MS[@]}"; do graph+="[s$g]"; done
  graph+=";"
  for g in "${!GRAIN_MS[@]}"; do
    rate=$(python3 -c "print(int($COLLAPSE_SR * 2**((${GRAIN_SEMI[$g]} + $vshift)/12)))")
    d=${GRAIN_MS[$g]}
    graph+="[s$g]asetrate=${rate},aresample=44100,highpass=f=1100,volume=${GRAIN_GAIN[$g]},adelay=${d}|${d}[o$g];"
  done
  for g in "${!GRAIN_MS[@]}"; do graph+="[o$g]"; done
  graph+="amix=inputs=${#GRAIN_MS[@]}:normalize=0[mix]"
  ffmpeg -y -loglevel error -i "$RAW/burst-source.mp3" \
    -filter_complex "$graph" -map "[mix]" "$TMP/collapse$v.wav"
  norm_mp3 "$TMP/collapse$v.wav" "$OUT/collapse$v.mp3" -7
done

echo
echo "Rendered into $OUT:"
ls -la "$OUT"
