# Glance

Corin's fingers close just after the hem slips by. She blinks, lets out a breath and looks up after the cloth. This four-second variation on [Upstream](UPSTREAM.md) keeps the same gust, wrist path and chest motion. It uses a tighter lens, a second light, a rolling wrist and separate beats for the brows, lips and head. The ten-second edit replaces frames 33 through 89 in [Roving](ROVING.md).

## Rehearse

Use the [ridge setup](../ridge/README.md#run-it) and the baked Outskirts cast. From the project root, run

```sh
nim c -d:release --threads:on --path:src --hints:off --nimcache:/tmp/g-cache -o:/tmp/g examples/market/upstream.nim
/tmp/g --glance /tmp/glance-preview draft 0 33 37 45 49 54 59 65 71 86 95
```

To render a full portrait, the held-pose control, stereo mix and replay tests, use a fresh directory. The second command is optional. It takes existing full builds with their numbered PPM frames, the original cue files and the portrait's mono sigh stem.

```sh
bash examples/market/upstream.sh --glance /tmp/glance
python3 -B examples/market/loom_cut.py /tmp/roving /tmp/glance /tmp/gossamer /tmp/leeward /tmp/long-glance
```

Play each directory's `silk.mp4`. Check the reach, the blink and the corner of the mouth after the turn. Omitting `--glance` preserves the original performance and mix.

## Second look

Corin checks her empty hand, picks up the scarf again and lets one corner of her mouth lift. Compare the two performances at the same frame numbers with the renderer built above.

```sh
/tmp/g --glance /tmp/first-preview draft 37 49 54 60 64 70 78 89
/tmp/g --second-look /tmp/second-preview draft 37 49 54 60 64 70 78 89
bash examples/market/upstream.sh --second-look /tmp/second-look
python3 -B examples/market/check_upstream.py --compare /tmp/glance /tmp/second-look
```

The comparison uses the full Glance build above. The [performance score](secondlook.nim) sets nine overlapping cues in physical ticks. At this playback speed, 1,000 ticks equal one screen frame. Try `./sculpt show divert` and `./sculpt show body-accent`. Give `divert` a point on the cupped palm in the same frame as the scarf target. Let the eyes lead the chin, then fade both weights to zero to resume pursuit of the moving scarf. Watch frames 60–70 for excessive eye rotation during the return.

The coat rehearsal and the visible shoulders sample the same stance. Keep the wrist, finger closure and breath timing fixed when comparing takes. Rebuild the stereo mix from the new mouth positions. Use the new portrait directory in place of `/tmp/glance` in the edit command above.

## Hem

Here Corin goes for a thin trailing edge. Her wrist follows its sideways travel and the thumb and index close first. The middle, ring and little fingers start cupped. The scarf escapes just before the pinch. She turns back to the same empty-hand glance and smile.

```sh
./sculpt show pinchEdge
./sculpt test snatch
/tmp/g --hem /tmp/hem-preview draft 33 35 37 38 41 44 47 52 57 60
bash examples/market/upstream.sh --hem /tmp/hem
python3 -B examples/market/loom_cut.py --hem /tmp/roving /tmp/hem /tmp/gossamer /tmp/leeward /tmp/hem-cut
```

Use the same opening, insert and ending as the Glance edit. Check frames 37–38 for the first curl and the closest pass. Measure the distance from the rendered fingers to the sheet, reserving 52 mm for the fringe. A miss has no strike sound. The wrist drives the sleeve and the rise in finger closure drives the cinch.

In [Witness](witness.nim), `snatchCue(...).pinchEdge` changes the ordering and shape of the fingers. `chaseHem` offsets the wrist on the original track. The offset begins after the opening audio dissolve and ends before Corin checks her palm. Only the cuff speed may differ between camera tracks within that interval. The edit checks both the new speed and finger closure against the recorded pose samples.

## Lead the scarf

Corin leans into the flight and opens her whole hand under the broad middle of the scarf. Compare with Hem from the same side camera. Look at the shoulder at frame 40, the elbow at 45, the passing fringe at 48 and the empty hand at 60.

```sh
./sculpt show reach-span
./sculpt test reach-span
/tmp/g --hem-side /tmp/before review 33 40 45 48 53 60
/tmp/g --lead /tmp/after review 33 40 45 48 53 60
bash examples/market/upstream.sh --lead /tmp/lead
python3 -B examples/market/loom_cut.py --lead /tmp/roving /tmp/lead /tmp/gossamer /tmp/leeward /tmp/lead-cut
```

[Witness](witness.nim) samples the material midpoint at `(0.5,0.5)` every 400 physical ticks. In [Second look](secondlook.nim) the eyes follow a recent sample while the arm aims 1,650 ticks ahead, about 34 ms of simulation or 1.65 frames in this edit. A sideways follow-through carries the shoulder and hand past the loose end. The camera moves back in for the empty-hand glance.

Use `stance.reachSpan(build)` to find the posed shoulder and maximum wrist distance in collar space. Transform a distant target into that frame before calling `stance.reachToward(build, target, 0.987)`. The extension fraction sets the distance along the ray. Blend the wrist back onto its resting track as the hand closes.

The rows in `reach.json` give frame, shutter slice, screen tick, shoulder-to-wrist distance, fitted span, forward wrist position from the fixed eye-level origin, distances from the material midpoint to the closest cloth and hand points, and the cosine of the angle between the arm and the future midpoint. Distances are in metres. Check these alongside `shutter.json` for clearance, then listen for the sleeve tightening without a strike.

## Direct a missed catch

Try `./sculpt show snatch` and `./sculpt test snatch`. The cue takes six absolute times in local seconds. The index leads the opening wave. The thumb spreads from its base, opening the web between thumb and index. The little finger begins the closing wave. The thumb pad turns toward the index before its tip curls. On release the tip straightens first. Check frames 43, 49 and 54 for the changing gap between the two digits.

```nim
import sculpt/snatch

const hem = snatchCue(0.487, 0.891, 0.919, 1.216, 1.295, 1.824)
let action = hem.sample(1.08)
let hand = castHand(action.pose, 1)
```

Use `snatch` for times known at runtime. Pass `sample` the same absolute time on every seek, including shutter samples. For a prop the hand actually grips, start with `./sculpt show grasp` or `./sculpt show grip`. The empty-hand cue checks joint ranges in tests and has no collision solver for solid props.

[Witness](witness.nim) rotates around the rig's wrist at local Y = −17 mm. The sleeve follows the same track. The film plays two seconds of simulation in four seconds of screen time. [Market sound](marketsound.nim) samples the rise in closure once per simulation step for the cuff. Motion keys are spaced 160 audio samples apart. The hand stays clear of the cloth, so the cue sheet has no strike.

## Place a breath

The [sigh](../voice/sigh.nim) uses the existing 22-section Nim vocal tract, nasal branch and seeded glottal source. The chest's release curve controls a brief voiced exhalation. A quieter band of air continues around it. Render the mono source after generating `events.json` and before the stereo mix. To audition just the voice again, run

```sh
/tmp/glance/voice /tmp/glance
```

The renderer expects one outward breath and writes `sigh.wav` at 48 kHz. [Flutter](../ridge/flutter.py) spatializes this source on the moving mouth with propagation delay. Keep the mono stem when moving the portrait to another edit. Listen to the edit as well as the isolated take because the other listeners have their own gain and distance.

[Verification](check_upstream.py) compares the wrist before and after rotation, derives the cuff envelope independently from the recorded closures, checks the voiced samples against the outward breath and requires an identical replay of the dry stem. It also checks 288 shutter samples, five shuffled exposures, all decoded pictures and both audio channels. The surface checks are sampled and exclude tassels from the main cloth mesh.
