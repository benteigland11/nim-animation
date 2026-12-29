# The last orange

A 3.5-second study of a dropped orange on an oak table. Motion is sampled at 48 kHz. A single take drives rolling, rebounds, a glancing collision and stereo foley. The shot reuses the mountain light from [Over the pass](../pass/README.md).

See [First pick](LIFT.md) for a hand reaching into the same set and lifting an orange.

## Rebuild

Run from the project root on Linux. Use Nim 2, Embree 4, Open Image Denoise 2, FFmpeg with libx264 and ffprobe, and Python with NumPy, SciPy, Pillow, SoundFile, pyloudnorm and pedalboard. The soundtrack needs the Cartograph Sound Design department linked under `.cartograph/departments/sound-design` with its local foley samples.

```sh
bash examples/market/render.sh /tmp/orange-take
./sculpt test wicker
./sculpt test rolling
./sculpt test gap
```

Use a fresh output directory. Play `stall.mp4` and inspect `review.png` from the decoded stream. The 84 frames are 960 × 540 at 24 fps. Retaining the linear RGB and display frames takes about 623 MiB. Use the [grading tool](../sculpt/AUTHORING.md#regrade-a-shot) with `punchy 0 0.032 0.038 0` for this finish.

For a quick preflight without rendering, compile the shot and inspect the contacts. The second command after compilation renders four individual frames.

```sh
nim c --path:src -d:release --nimcache:/tmp/stall-cache -o:/tmp/stall examples/market/stall.nim
/tmp/stall /tmp/stall-audit --inspect
/tmp/stall /tmp/stall-check 960 7 2 0 11 31 83
FIXED_SHUTTER=1 /tmp/stall /tmp/stall-fixed 960 12 2 11
FIXED_SHUTTER=1 /tmp/stall /tmp/stall-reference 960 1 48 11
```

With this camera, frame 11 uses 12 shutter slices at 2 samples per slice. The fixed example uses 2 slices at 12 samples each. Both take 24 camera samples per pixel. The simulation and cues are unaffected by that choice.

To measure ghosting during the drop, crop each `0011.ppm` to the same 187 × 172 pixels starting at (162, 300). Compare each 24-sample crop against the 48-slice reference using root mean square error across all 8-bit RGB values. The reference is a higher temporal sampling of this shot. This comparison measures a single moving region and does not score overall realism.

## Reuse and limits

- `basket` builds stakes, flattened alternating courses, a solid base and a bound lip in metres. Supply an even stake count. The weave is modeled for rendering. Flexible reed contact and load bearing are omitted.
- `closePack` produces supported triangular layers for the display. These piles are static. The loose fruit use `recordRoll`, `bodyAt` and `rollPose` for rigid solid spheres moving over a horizontal plane. The plane approximates the boards. Their bevels, the displaced peel and stems do not participate in the solver. Choose a time step short compared with the time to travel a radius. The solver handles isolated impacts and plane support.
- Record impacts once outside the shutter loop. The sound uses decaying resonances, local foley, velocity-dependent rolling texture and the moving listener. The flower stems respond to a wind curve and the recorded board impulses.
- `surfaceGap` measures actual triangle separation at an event tick. Intersections report zero, so `contacts.json` also records the first peel's signed minimum height relative to the boards. The regression checks a 0.5 mm tolerance for this setup. The expected sequence is four table strikes and one fruit contact.
- `verification.json` compares all decoded pictures against their source, analyzes four linear buffers and checks timing against the uncompressed stereo master around each arrival. These checks verify geometry and encoding. Judge the appearance and the character of the sound by watching and listening.
