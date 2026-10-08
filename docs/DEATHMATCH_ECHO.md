# Deathmatch footstep echo calibration

## Runtime boundary

`EchoEffect` leaves the dry binaural input unchanged. Only wall taps can use
`x + amount * HP(HP(x))`, where each HP is `x - lowpass(x)` and the one-pole
low-pass cutoff is 1500 Hz. This is a causal filter of the original recording,
not a new click or sound. Two filter states are shared by every wall tap.
Closed-door filtering is separate. Physical tap geometry, integer delays, six-tap cap
and own-step volume are unchanged. Isolated-frontal presentation changes direction
and may add a measured, bounded gain above the physical floor, never reduce it
or change the requested strength. Filter state resets with the effect; `audio_clone`
copies the configuration, not the streaming state.

`Audio#step_asset` resolves the recording before `configure_echo` supplies its
coefficient. Landing uses the already-selected second recording. The table
contains both recordings of every surface bank and the two legacy fallbacks.
Unknown asset names return zero, never a guessed floor profile. Zero coefficients
bypass compensation filtering, including both Arena steps. The isolated frontal
presentation described below is separate from this spectral compensation.
No FFT, asset decoding, native calibration or disk access occurs on the audio
callback. `lib/deathmatch/echo_compensation_data.rb` is generated runtime data;
its source hashes also let tests reject stale calibration.

## Isolated frontal presentation

The nearest native HRTF can collapse the foot and a nearby frontal reflection
to the same response. Bilinear interpolation resolved that numerical difference,
but was rejected in listening: it did not make the soft-floor wall audible.
It is not used. A different HRIR or nonzero tap alone is not a perceptual test.

`EchoFront` is an explicit, authorised design exaggeration, not a physical
reflection model. For exactly one wall tap whose wall normal lies in the forward
90-degree sector, it raises apparent elevation towards -20 degrees while
preserving geometric delay and the original recording. The physical
direction naturally rejoins this floor as distance increases. Side/rear walls,
doors, multi-wall scenes (including corridors and dead ends), the dry foot and
unknown recordings retain the physical path byte for byte. The sector uses the
wall normal, not the image direction; a nearby side wall must not be mistaken
for a front wall because the foot extends forwards.

The priority is no new clipping, at least physical gain, then the raised cue.
Each recording has calibrated elevation floors every 0.25 dB from 0 to 12 dB,
including all five user settings (0/3/6/9/12). The
runtime interpolates their angles in dB, rounding down to the measured degree.
If headroom does not allow raising, physical elevation wins; strength above the
calibrated range uses the entire physical direction. Existing late-tap caps still
apply. Effective gain is never below the physical value, is at most 4 dB above
it, and is non-increasing with distance over the tested 1-12 cells.
At nine cells frontal presentation is bypassed; raising also rejoins the physical
direction naturally as the geometric elevation crosses the selected floor.

For a perpendicular approach, foot separation must not pull the wall alternately
left and right. The tap carries its wall normal in listener coordinates, separate
from the physical image direction. Within two degrees of that normal the apparent
azimuth follows the normal; the correction fades linearly to zero at five degrees.
This does not centre side walls or widen the existing one-wall gate. Both foot
offsets, physical delays and all dry audio remain unchanged. Wide-angle centring
was rejected because it worsened native mix peaks; the original calibrated
azimuth remains outside this narrow sector. Below 0.8 cells the calibrated
azimuth is retained to avoid worsening existing overloads; centring fades in
between 0.8 and one cell and is full throughout the six-to-one-cell approach.

`echo_front_balance_data.rb` contains a measured boost for every recording.
Its target is the mean echo/dry ratio in 250-8000 Hz across both Arena recordings,
both feet and distances one and two cells, at the +6 dB setting, after centring
but before any boost. A recording below that fixed reference gets its positive
gap, capped at 4 dB; a recording at or above it gets zero. This is not a list of
selected floor IDs. Gain is full through a 3.4-cell reflection-point distance
(including the one/two-cell listening poses), fades to zero at nine cells, and uses the same angular
gate. Above +6 dB the extra boost decreases linearly in dB to zero at +12 dB;
the requested strength itself is unchanged. This preserves the physical gain
floor and monotonic distance/strength response. It adds no filter, limiter or
per-ear correction. The current measured 6/36 ratios exceed Arena, so those
recordings receive centring but no arbitrary extra gain.

The former sum of independent dry/echo maxima was rejected: it ignores delay
and waveform polarity and suppressed recordings that did not clip. Calibration
now uses signed, delayed mixes of BASS-decoded assets through native nearest
Steam Audio impulse responses, including the actual spectral compensation and
ordinary own-step mixer. This convolution is checked against actual production
native renders, both physical and unbounded -20-degree controls. The pose grid
contains 29 distances (0.1-12 cells), 29 headings and both foot configurations.
Candidate floors span -20 through -90 degrees at one-degree spacing. The highest
safe floors at each setting are reduced further only if interpolation introduces
an overload on the 0.125 dB strength grid. Fine strength spacing avoids lowering
the default cue to make room for a long interpolation towards +9/+12 dB.
Safety means no newly clipped pose or
worsened existing overload; unchanged physical overloads are not fixed here.

The +6 dB listening comparison measures 0.25-1, 1-4 and 2-8 kHz approach contrast
at 6/4/3/2/1.5/1 cells. Full raised cues target contrast within 3 dB of the Arena
mean; the report separately lists deficits where the higher-priority headroom
rule reduces or removes the raise. Compare each recording to itself, not one
foot's amplitude to the other. Energy is not a guarantee of recognition.
No sample clipping, dynamic limiter, per-ear normalisation, new sound or audio
callback FFT is involved. The offline grid is not proof for every continuous
pose, overlapping game sound, different HRTF or changed source asset.

`front_echo_test.rb --native` checks direction, reset/clone and unchanged control
PCM. `front_echo_gain_test.rb` checks the complete physical-gain/late-cap path
over 1-12 cells for both feet, nine headings and all five strength settings.
`front_normal_test.rb` covers all recordings/strengths and four wall orientations.
`deathmatch_front_verify.rb --normal OUTPUT.json` renders both feet through the
native engine at normal/transition poses and seeded continuous off-grid poses.
Rebuild/check the balance separately from the older elevation calibration:

```text
ruby tools/probe-deathmatch-front-balance.rb tmp/front-balance --unboosted
python tools/generate-deathmatch-front-balance.py --directory tmp/front-balance --check
```

Omit `--check` only when intentionally regenerating the balance table. The probe
decodes real assets and strips only the added gain in its own process; dry audio,
spectral compensation and the production direction transform remain active.
The generated report lists each ratio, gap and boost, including zero values.
The offline native matrix independently checks all 46 recordings, six approach
distances, real Arena/Clocktower paths and a 3/6/9/12 dB pose sweep.
Listening remains an acceptance step: use a moving listener on each surface.

## Offline target and guards

The developer tools decode the existing Opus assets to mono float PCM at 48 kHz
without normalization. The cue proxy is wall-echo energy at 2–6 kHz divided by
full-band dry energy, expressed in dB. This band includes the roughly 4 kHz first
comb notch for a front wall one cell away. Reports retain 0.5–6 kHz measurements,
centroid and energy above 2 kHz as additional diagnostics. Energy is an objective
proxy, **not** a psychoacoustic audibility guarantee.

The target is the mean 2–6 kHz/full-band energy ratio of the two tile-12
recordings. Recordings within 1.6 dB below that floor or already brighter are
neutral; bright recordings are not attenuated. Other recordings initially target
the reference ratio. The conservative filter bound is `20*log10(1+amount) <= 30`
dB. The following guards can prevent a recording from reaching the target:

- Noise: compare a 20 ms Hann-windowed 2–6 kHz body window with a quiet 20 ms
  window after the body (5 ms search hop, final full window included). The body
  is the highest full-band-energy window. If no later independent window exists,
  use an independent quiet window elsewhere; reject recordings too short to
  measure. Limit the coefficient along the whole interval from zero so the
  filtered body remains at least 12 dB above its own filtered noise window.
  This is a measurable tail/noise proxy, not a codec-noise separator.
- Peaks: decode through the host's BASS (including its EOF tail) and run the
  actual production DSP with native Steam Audio at +12 dB and
  the ordinary own-step mixer, `0.65 * 0.48`. Measure both channels for side
  walls at 1/2/4 cells and front walls at 1/5⁄3/7⁄3/3 cells. The linear response
  to the coefficient allows a per-sample upper bound. A compensated asset must
  not exceed 1.0, or its **own** original maximum if that already exceeds 1.0.
  The generator backs off slightly for float rounding. Zero compensation
  preserves the original bytes, including existing overloads. This is not a
  limiter or new attenuation setting; it does not promise headroom for every
  possible multi-wall scene or simultaneous game sound.

The calibration report records `target reached`, `noise guard`, `peak guard` or
`30 dB cap`, the selected windows/noise margins, and per-asset peaks at +12 and
+6 dB. Guard-limited deficits must remain visible in the report, not be reported
as equal audibility. The native verification independently renders the final
coefficients. Existing clipping on bright recordings is outside this change.

## Regenerating and verifying

Dependencies: Ruby, Python 3 with NumPy, and ffmpeg on PATH. On Windows use `py`;
on other systems substitute the corresponding Python interpreter. No dependency
is installed by these tools. Native steps require `ELTEN_HOST_SOURCE` pointing
to compatible final ELTEN 3.0.4 sources and `ELTEN_ROOT` to the actual DLL
installation. The native helper selects BASS device 0; it does not play audio.

From the repository root, after changing or adding a step asset:

```
py tools/generate-deathmatch-echo.py
py tools/generate-deathmatch-echo.py --check
py tools/probe-deathmatch-echo.py --output tmp/echo-floors/identity
py tools/probe-deathmatch-echo.py --native --strength 12 --output tmp/echo-floors/native12
py tools/probe-deathmatch-echo.py --native --strength 6 --output tmp/echo-floors/native6
ruby tools/benchmark-deathmatch-echo.rb
ruby test/games/deathmatch/echo_compensation_test.rb
ruby test/games/deathmatch/echo_integration_test.rb
ruby test/tooling/deathmatch_echo_calibration_test.rb
```

Keep the same decoders and native engine when checking generated bytes. Spectral
analysis uses ffmpeg; native peak verification and listening files use BASS, which
can expose a longer EOF tail than ffmpeg. Neither path normalizes the recording. The
calibration command requires a working native engine rather than silently
skipping the peak guard. `--check` compares generated bytes without rewriting
the runtime table; it still writes diagnostic files to `tmp/`. The report is
`tmp/echo-floors/calibration.json`. The probe reads that report and verifies its
coefficients match the loaded runtime table. A limited coefficient is not
required to meet the unguarded target, but its deficit is still printed.

The benchmark uses 1000 warmup and 500 measured 20 ms frames per case, GC enabled,
six independent wall/mixed/door taps and both neutral and strongest stored
compensation, plus an active isolated frontal tap. All groups use nearest mode.
The p95 gate is 6 ms. It also checks seven native handles at most
and no remaining effects after cleanup. Missing native support is a failure,
not evidence of a successful performance test. Preserve failed runs separately.

## Listening comparison

For the isolated frontal curve (Python commands need NumPy), run:

```
ruby tools/probe-deathmatch-front.rb --mode raw --output tmp/front-raw --peaks
ruby tools/probe-deathmatch-front.rb --code PATH_TO_BASE_SOURCES --output tmp/front-before --strength-sweep
py tools/generate-deathmatch-front.py --directory tmp/front-hrir --raw tmp/front-raw --baseline tmp/front-before --check
ruby tools/support/deathmatch_front_verify.rb tmp/front-hrir/calibration.json tmp/front-native-check.json
ruby tools/probe-deathmatch-front.rb --output tmp/front-after --strength-sweep
py tools/analyze-deathmatch-front.py --before tmp/front-before --after tmp/front-after --output tmp/front-listening
```

Omit `--check` only to regenerate `echo_front_data.rb`. `--reuse-native` is an
explicit local shortcut; the default extracts fresh responses and source PCM.
Source hashes must match;
regenerate the raw native matrix too after changing recordings, geometry or DSP.
Before/after use the same current assets and native libraries, without playback.
The two 22-second WAVs (`front-wall-before.wav` and `front-wall-after.wav`) use
the primary +6 dB target and approach from 6/4/3/2/1.5/1 cells on Arena bank 12,
Clocktower bank 6, then soft bank 36 in an isolated synthetic scene, with pauses
between surfaces. Clocktower follows x=16, y=175.5+d, heading 180; every point
is checked for the real floor and one front wall. The tool also writes all 276
three-band before/after rows, control-identity checks and individual pose peaks.
Keep rejected earlier listening files and their failed verdict separate.

The older spectral-compensation-only comparison remains available:

```
py tools/render-deathmatch-echo-ab.py
```

This produces seven native stereo WAV files in `tmp/echo-floors-ab/`, for banks
6, 7, 36, 16, 9, 4 and reference 12. Each contains four original steps approaching
a front wall from 3 to 1 cells, a one-second gap, and the same four compensated
steps. Variants alternate, step spacing is one second, strength is the default
+6 dB and own-step volume is unchanged. There is no loudness normalization,
overlap or playback. Output is PCM 16-bit/48 kHz; these are developer audition
files, not new game assets. The manifest records peaks and coefficients. Arena's
before/after PCM is checked for equality. Listening judgement is still required.

Only the Ruby runtime modules/data are included by release selection. Python
analysis, native harnesses, reports, intermediate PCM and audition WAVs remain
outside installers. No asset re-encoding or package rebuild is necessary to
change the runtime coefficient table.
