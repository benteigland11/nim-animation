# Upstream

For a closer performance with staggered finger motion and a voiced exhale, see [Glance](GLANCE.md).

A trader tries to catch a scarf as it lifts off the market rail. The four-second portrait follows Corin. The optional ten-second edit follows her look back to the same moving scarf in [Leeward](LEEWARD.md). Both cameras play two seconds of simulation in four seconds of film.

## Try the gesture

Use the [ridge setup](../ridge/README.md#run-it) and the baked Outskirts cast. For a quick rehearsal from the project root, run

```sh
nim c -d:release --threads:on --path:src --nimcache:/tmp/up-cache -o:/tmp/up examples/market/upstream.nim
/tmp/up /tmp/up-marks draft 0 20 33 37 42 59 71 95
```

For the full portrait, sound mix, held-pose comparison, shuffled replay and media checks, choose a fresh directory.

```sh
bash examples/market/upstream.sh /tmp/upstream
```

Watch `silk.mp4` and inspect `comparison.png` and `review.png`. The `still` control freezes the entire performance at its opening pose, keeping camera, lighting, scene time and scarf motion unchanged. Use the cached linear frames to [try another grade](../sculpt/AUTHORING.md#regrade-a-shot).

## Follow a moving target

Run `./sculpt show pursue` and `./sculpt test pursuit`. In [witness.nim](witness.nim), sample the cloth centre line at 120 Hz, subtract the actor's eye-level origin, then interpolate both samples on the physical clock. For example, with a track called `marks` and a shoulder-space starting mark called `read`,

```nim
let recent = Point[World](marks.aim(Tick(int64(t)-1350)))
let older = Point[World](marks.aim(Tick(int64(t)-4230)))
let change = shiftFocus(read,recent,0.386,follow=0.768,
  lag=0.073,turn=0.364,saccade=0.089).pursue(older)
let pose = change.directLook(role,t,expression())
```

The initial shift delays the head by 73 ms. Once that turn finishes, the head continues to follow a sample 60 ms older than the eyes' sample. Each evaluation uses explicit marks so it can run in any order. Both targets must stay in front of the actor in the same coordinates. Convert the eye mark back to world space before passing it to `addReaction`. Rotate the working frame with the actor if tracking through a turn that would place the target behind them.

The sleeve follows a two-link arm solve. Reach, finger flexion, breath and expression are authored. The hand misses the scarf by design. The shot does not feed finger forces into the fabric solver. [The audit](check_upstream.py) measures the triangle gap to the main sheet, bounds the hanging fringe separately and checks the actor, camera and scenery at three shutter times per frame. These are discrete checks.

## Sound and the cut

[upstream.nim](upstream.nim) records keys every 80 physical ticks, or 160 stereo samples at playback speed. Chest expansion and contraction drive separate noise resonances at the mouth. Wrist speed drives wool friction at the cuff. [flutter.py](../ridge/flutter.py) moves the sound sources relative to the lens and delays them by distance. There is no grasp impact.

To add the second angle, use a completed Leeward build with its original numbered frames, WAV and JSON files.

```sh
bash examples/market/leeward.sh /tmp/leeward
python3 -B examples/market/cut_upstream.py /tmp/upstream /tmp/leeward /tmp/upstream/cut
```

[The edit](cut_upstream.py) checks all nine common motion tracks for the entire overlap, cuts after frame 89 and blends the stereo recordings from 3.65 to 3.80 seconds. Only the two later horn strikes carry through. The cast is staged separately in each take. The flight angle begins once the other market actors are out of view. Watch `cut/silk.mp4` and check the two adjacent frames in `cut/sequence.png`.
