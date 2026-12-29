# Crosswind

A gust blows an embroidered streamer onto a mountain goat. The cloth catches on one horn, wraps around the other and slides off as the animal lifts its head. Wind and the motion of the goat drive the loose cloth. No corner is pinned and there is no timed detach.

For the crimson silk, sunrise and visible breath version, see [Daybreak](DAYBREAK.md).

## Watch or rebuild

Use the [same dependencies as The lookout](README.md#run-it) and a fresh output directory. Run from the checkout root.

```sh
bash examples/ridge/crosswind.sh /tmp/crosswind
./sculpt test snag
./sculpt test folds
./sculpt test brush
```

Play `crosswind.mp4` with sound. The edit is 60 frames at 24 fps, 1024 × 576 with 48 kHz stereo. Check the opening, contact, lift, release and end in `sequence.png`. Inspect `review.png` for 18 decoded frames and `contact.png` for a comparison with all goat collisions disabled. Compare `folds.png` for the same shot with self-contact off and on. Both columns use the same horn grip and shape. The grade for the saved linear files is `agx 0 0.032 0.048 0`.

For a quick audition use the following commands. Running the binary without arguments prints the trajectory at 50 ms intervals. Passing just a directory writes the sound cues and measures the surfaces at every production shutter sample.

```sh
nim c --path:src -d:release --nimcache:/tmp/wind-cache -o:/tmp/wind examples/ridge/crosswind.nim
/tmp/wind
/tmp/wind /tmp/wind-review
python3 -B examples/ridge/rustle.py /tmp/wind-review
/tmp/wind /tmp/draft draft 0 12 19 31 40 46 59
/tmp/wind /tmp/contact film 24
/tmp/wind /tmp/unimpeded free 24
/tmp/wind /tmp/unchecked legacy 28
/tmp/wind /tmp/low-grip brush 23
```

## Reuse the interaction

1. Use `./sculpt show snag`. In [rigging](crosswind.nim), a 50 × 8 grid of cells forms a 12 g streamer. Moving spheres follow the axis of each horn and the animal's head, ears and neck. Use `faceSphere` for a thin tip that could pass through the middle of a large triangle. Check the [solver assumptions](../sculpt/DYNAMICS.md#narrow-moving-obstacles).
2. Simulate on a fixed clock. This shot uses 960 physical steps per second with 18 constraint passes. Slow motion maps five physical ticks to eight playback ticks, yielding 600 steps per second on screen. Each audible event and camera sample uses this mapping.
3. Use `./sculpt show folds` and see [layers of cloth](../sculpt/DYNAMICS.md#layers-of-cloth). The shot targets 2.5 mm separation. Query `foldContacts` on the physical clock. For pairs within 8% of the target or closer, use the RMS tangential speed to drive the dry silk texture. The source follows a smoothed centre weighted by slip speed. `motion.json` stores playback tick, nearest gap capped at 4 mm, active pair count and speed adjusted for slow motion. `gaps.json` compares the rendered sheet against itself at each shutter time, with and without self-contact.
4. Use `./sculpt show brush`. The tighter grip in this take can hold the fabric clear of the coat. The separate `brush` control repeats the earlier low-grip drape at frame 23 to test strand deflection. Call `deflectPelt` on freshly combed strands with the sheet transformed into the local coordinates of the coat. It bends crossing segments while preserving roots and lengths. Keep the original binding for the next pose.
5. Sample `faceHits` once per solver step. The triangle weights locate the contacting point and interpolate its velocity relative to the horn. [Sound design](rustle.py) uses the first contact on each horn for a soft strike. Sliding, hem motion, cloth extension and ear and coat motion each drive separate textures. The mix uses local CC0 grains, damped modes and propagation to the moving camera.
6. Check [the finished take](check_wind.py). It compares every decoded picture against its render, verifies four shuffled rerenders, measures sound timing against the stereo master, and requires clearance against seven body surfaces at every shutter sample. Keep the dry run and full render on the same binary and settings when comparing changes.

## Limits

The animated head pushes the cloth. The cloth bends the hair and exerts no force on the animal. The proxy shapes include a small clearance margin. The self-contact check excludes triangles with shared vertices and cannot certify motion between samples. Its fringe and hem are decorative. Hair deflection tests strand centre lines, with a limited number of corrections per segment. The surface check covers the main sheet against the two horns, face, nose, ears and neck. It excludes individual fibres, trim, eyes, whiskers and beard. The cloth is a distance-constraint model with approximate bending. The contact sound estimates effective mass and does not measure an impulse with a force sensor.
