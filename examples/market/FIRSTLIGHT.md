# First light

A visitor crosses a mountain market as wind lifts a folded scarf off a display rail. The camera leaves the square with the cloth. [Passage](../ridge/PASSAGE.md) is a separate flight of the same garment, starting in midair.

## Rebuild and review

Use the [ridge setup](../ridge/README.md#run-it) and the [Outskirts cast](../outskirts/walkers.nim). From the repository root, run

```sh
bash examples/market/firstlight.sh /tmp/first-light
```

Choose a fresh directory. Watch `silk.mp4` with sound. Check the initial drape, the slip around frames 38–48, both hems in the turn around frame 67 and the final curl. Compare `actors.png` for the same framing with and without the people. The four-second shot runs at 24 fps with 1024 × 576 frames. The master is a 48 kHz stereo WAV. The audit compares every decoded frame to its render, checks the heel strikes against the decoded mix and repeats four frames out of order.

To experiment without a full render, compile once and choose individual frames or write just the physical diagnostics.

```sh
nim c -d:release --threads:on --path:src --nimcache:/tmp/light-cache -o:/tmp/light examples/market/firstlight.nim
/tmp/light /tmp/light-test draft 0 24 38 47 54 72 95
/tmp/light /tmp/light-test
python3 -B examples/ridge/flutter.py /tmp/light-test
```

## Direct the motion

- Edit the initial wrap, friction or wind in [launch.nim](launch.nim). The 60 × 10 cloth has no pins. A row of overlapping collision spheres supports its faces over the wooden rail. The solver runs at 600 Hz with a quarter second of preroll. At half speed each step spans 160 output samples. The last time the sheet is within 10 micrometres of a collision sphere sets the end of the scrape. There is no scheduled release.
- The [square](square.nim) uses the stall, baskets and the same actors as the ridge walk. The animated head mount carries the hat. Set pace, step length and starting phase together. Footsteps occur on the first planted sample of each stride. They use the approach speed, camera pan and acoustic path length. The distant bird calls are ambience.
- [Firstlight](firstlight.nim) keeps those cues independent of exposure. Each shutter sample checks the rendered cloth against the actual rail mesh and nearby folds. The set survey measures camera and cloth clearance against the other pieces, including the posed actors. It allows 52 mm around the sheet for tassels. The rail test covers the sheet itself. Contacts between samples can still be missed.
- [Brocade](../ridge/brocade.nim) owns the textile, tassels and shared two-ended flutter controls. The rail adds mean tangential speed from barycentric contact velocities. [Flutter](../ridge/flutter.py) renders the same controls used in the flight shots, plus those rail and step tracks when present.

The [verification script](check_firstlight.py) checks the timing of this specific take. Rehearse and inspect a changed motion before updating its expected release interval or stride count.
