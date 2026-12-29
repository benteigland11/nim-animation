# Leeward

One unpinned scarf, one camera and one listener follow a gust from a market rail down to an animal on a lower shelf. The ten-second film plays at half speed. The opening uses the [First light](FIRSTLIGHT.md) display and the catch uses the [Passage](../ridge/PASSAGE.md) animal rig. The cloth starts folded and runs on the same solver through both contacts. The wind field, camera moves and animal performance are authored.

## Rebuild

Use the [ridge setup](../ridge/README.md#run-it) and the baked Outskirts cast. From the checkout root, choose a fresh directory and run

```sh
bash examples/market/leeward.sh /tmp/leeward
```

Watch `silk.mp4` with sound. Review the release in `sequence.png`, the encounter in `contact.png` and the fixed-camera control in `control.png`. The linear frames can be regraded. For a rehearsal, compile only the shot and pick frames.

```sh
nim c -d:release --threads:on --path:src --nimcache:/tmp/lee-cache -o:/tmp/lee examples/market/leeward.nim
/tmp/lee /tmp/marks draft 0 40 48 96 135 157 188 196 203 211 222 239
/tmp/lee /tmp/tracks
python3 -B examples/ridge/flutter.py /tmp/tracks
```

## Stage the flight

- [launch.nim](launch.nim) builds a 60 × 10 sheet with 61 overlapping spherical guards across the round rail. [descent.nim](descent.nim) keeps the opening wind, blends in a downdraft and adds an updraft near the shelf. Run that file as a program with three metre coordinates to rehearse a different perch. A trial prints the active contact steps for each horn and the other guards, strain and end position.
- [leeward.nim](leeward.nim) samples the moving sheet to frame the curl, then settles the camera on the ledge. Objects outside the shot leave the renderer to save work. All collision shapes remain in the model. The mesh, worn finish, tassels and sound controls use [brocade.nim](../ridge/brocade.nim).
- The physical step spans 80 ticks at 48 kHz. Each step plays for 160 output samples. Walking cues use the first planted sample. For each horn, the first projection reported by `faceSteps` starts the strike. Continued rubbing follows `faceHits` on the settled surface. Sound takes time to reach the moving camera. See [the dynamics guide](../sculpt/DYNAMICS.md#sound-for-brief-contacts).
- [check_leeward.py](check_leeward.py) compares every cloth node to a second run without animal guards, retaining wind and rail. It requires identical flight until the first strike, a matching control render before contact, and visible divergence afterward. The control intentionally allows the fabric to pass through the animal.

The clearance audit measures the triangle sheet and seven animal surfaces at the rendered samples. The proxies provide a small physical gap. The test excludes individual hairs and tassels at the horns and cannot rule out events between samples. The framing test covers the cloth panel through the last horn correction. The camera lets it exit through the top of the frame while the goat exhales.

## Thermal

Extend the [Lead the scarf](GLANCE.md#lead-the-scarf) edit to 15 seconds. Keep its numbered frames, stereo WAV and JSON reports. From the repository root, run

```sh
./sculpt show banked-flight
./sculpt test banked-flight
bash examples/market/thermal.sh /tmp/lead-cut /tmp/thermal
```

Watch `/tmp/thermal/edit/silk.mp4`. The goat blinks, flicks an ear and lifts his head. At frame 264 the view cuts back to the same scarf. The raptor crosses in front of the mountain, banks away and levels out. The path, camera and performances are authored. The cloth keeps the original wind, guard contacts and simulation clock.

[The flight](thermal.nim) uses `bankedFlight(position,velocity,acceleration)` with metre and second units in Y-up space. Supply derivatives on the physical clock. The mount points local −Z along the path and rolls toward the lateral acceleration. Body incidence is in radians. The stroke moves the wings independently. Measure sound drive in body space and transform each source to world space on the same beat.

[The edit](thermal_cut.py) requires a matching frame 239, keeps the first 240 source images and overlaps the sound from 9.5 seconds to replace the earlier fade. The two new listeners hear the same 300 Hz silk controls. Their paths overlap across the picture cut. The audit checks cloth strain, shutter framing, separation from the bird using its transformed vertices, a one-metre bound at the goat and a 52 mm fringe allowance. These are sampled checks. The edit compares seven shuffled replays, checks every decoded image and measures stereo timing against the master.

## Continuous motion

The first Thermal edit has a pause where the camera finishes its push before the goat starts to look up. In the continuous take the camera starts turning while the scarf is still unfolding. The goat starts inhaling as its ears move, and the chin is still rising at the cut. In the last shot the lens keeps following the bird as it levels out.

Keep the first Thermal build and the opening, portrait and silk builds used for [Lead](GLANCE.md#lead-the-scarf). Run from the project root.

```sh
./sculpt show carry-through
./sculpt test carry-through
bash examples/market/continuous.sh /tmp/roving /tmp/lead /tmp/gossamer /tmp/thermal/edit /tmp/continuous
```

Watch `/tmp/continuous/edit/silk.mp4`. The script reuses the unaffected source pictures and rebuilds the listeners. The shot uses `carryThrough(t, start, ramp, velocity)` from `sculpt/motion` on the 48 kHz screen clock. The displacement starts at zero and integrates an eased speed ramp into constant motion. Set velocity in metres per screen second. Offset the camera eye and aim separately, then recompute focus and listener direction.

Check motion near 7.6, 10 and 10.9 seconds and during the final glide. Screen the two edits with the same FFmpeg settings. The detector measures changes across the frame. Watch a flagged section to distinguish a small moving subject against a steady background from an actual duplicate.

```sh
for cut in /tmp/thermal/edit /tmp/continuous/edit; do
  ffmpeg -hide_banner -nostdin -i "$cut/silk.mp4" -vf 'freezedetect=n=-46dB:d=0.125' -an -f null -
done
```

## The Dyer’s Pass

The 18-second social edit uses the continuous take above and its three upstream listener directories. Keep all the numbered PPM frames and cue sheets. From the checkout root, run

```sh
bash examples/market/social.sh /tmp/roving /tmp/lead /tmp/gossamer /tmp/continuous /tmp/social
```

Watch `The-Dyers-Pass-Feed.mp4` for a square view and `The-Dyers-Pass-Wide.mp4` for the landscape. Both are 24 fps. The square follows Corin’s face after the reach. The print sizes are 1080 × 1080 and 1920 × 1080, scaled from 1024 × 576 exposures.

The first two angles use 32 fps capture played at 24 fps. In [pacing.nim](pacing.nim), `speedRamp(sourceDuration, screenDuration, easeDuration)` maps the horn encounter from 36 to 60 frames and the final glide from 48 to 66. Each ease lasts 12 screen frames. Pass local elapsed ticks to `sourceTime` and add the source start afterward. The speed returns to real time at each boundary. Use `expose(..., timeMap=storyTime)` to evaluate each shutter slice at its own scene time. Keep cuts outside a ramp or map the nominal cut clock too.

[The mix](social_mix.py) resamples the listener controls at 300 Hz on the same clock. Retiming each emission before propagation preserves its acoustic travel delay. The sigh is synthesized again from the new chest envelope. [The encoder](social_cut.py) checks every decoded frame, channel correlations and individual impacts. Inspect the transitions for apparent pauses even when the hashes are unique.

### Native 1080p

To keep the approved 18-second mix and trace every view at 1920 × 1080, run

```sh
bash examples/market/social_native.sh /tmp/social /tmp/native
```

The script checks the clock against the earlier edit, then compiles the four shots with `-d:marketWidth=1920`. It needs the audio and clock files under `/tmp/social/.build`. Allow about 14 GB for intermediates. The encoder checks all 432 linear and display frame dimensions before writing `The-Dyers-Pass-Native-1080p.mp4`. Compare the fringe, hair and horn texture at the same frame and display size.
