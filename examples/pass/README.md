# Over the pass

An original six-second flight study at 1152 × 648 and 24 fps. The camera travels 42 m east, 6 m up and 78 m forward. A raptor crosses the frame, beats its wings, glides and climbs away.

## Render

From the project root, use fresh output directories. The build needs Linux, Nim 2, Embree 4, Open Image Denoise 2, Python 3 with Pillow, NumPy, SciPy and SoundFile, and FFmpeg with libx264 and ffprobe. For film sound, install the Cartograph Sound Design department with its local foley library, pyloudnorm and pedalboard. The weather check needs no audio assets.

```sh
bash examples/pass/render.sh film /tmp/pass-film
bash examples/pass/render.sh weather /tmp/pass-weather
./sculpt test alpine
./sculpt test flight
bash tests/sculpt/check.sh --foley
```

Play `pass.mp4` and inspect `review.png` from the decoded stream. The verification report checks every frame against its source. It sends test pulses through each recorded wing path at the six dominant strokes to check travel time and stereo direction. It also compares the encoded mix with the WAV at those arrivals to measure codec drift. The cloud comparison uses identical shot times, exposure and camera settings, writes linear RGB and reports nonfinite pixels and display differences in `verification.json`.

## Try another finish

Set `KEEP_LINEAR=1` on the first film render to retain an extra 1.20 GiB of RGB data. Each new [grade](../sculpt/AUTHORING.md#regrade-a-shot) copies the encoded audio stream, develops the cached frames and runs the same checks. Use the original cache directory as the source of each grade.

```sh
KEEP_LINEAR=1 bash examples/pass/render.sh film /tmp/pass-master
bash examples/pass/render.sh grade /tmp/pass-master /tmp/pass-print punchy -0.31 0.068 0.055 0.007
```

To reproduce the default settings use `punchy 0 0.035 0 0` with the same renderer version. The five controls select film, relative exposure in stops, bloom, halation and grain.

## Relight a second set

[Morning on the terrace](terrace.nim) combines the existing [bell and silk](../bell/README.md) with the mountain range. Call `preparePass` once before rendering. Apply `mountainLight` to each exposure to use the same sun for the set, reflected light and distant slopes. This example renders individual frames.

```sh
nim c --path:src -d:release --nimcache:/tmp/terrace-cache -o:/tmp/terrace examples/pass/terrace.nim
/tmp/terrace /tmp/morning 0 82 143
```

## Build another shot

1. In [summit.nim](summit.nim), replace `peaks` to define your uplift field in metres. [carveRange](../../src/sculpt/alpine.nim) routes drainage downhill before building an indexed mesh and a separate Embree scene. Keep that scene alive and read-only while rendering. This lets the camera and near geometry move without rebuilding the 3.73 million terrain triangles at every shutter sample. The landscape is visible to camera and environment rays. It has its own shadow queries and does not write near-field picking IDs.
2. Use `mist` to bake a density field. Call [lightFromSun](../../src/sculpt/atmosphere.nim) once per directional source. It integrates extinction from each occupied grid node to the edge of the field. Translate the sampling origin with the wind, then stop the valley integration at the terrain hit. The upper cloud lies behind the mountains. The two layers translate without internally evolving. Shadows within a cloud are simulated, while shadows cast by clouds onto the land are omitted.
3. Drive [addRaptor](../../src/sculpt/flight.nim) with a phase, stroke effort and dihedral. A local mount sets heading, bank and scale. The three wing segments maintain their lengths through recovery. The flight path and stroke envelopes are authored. This is a kinematic rig with layered feather surfaces and no aerodynamic lift solver.
4. The two `wingtip` marks and body centre feed `adaptShutter`. At 240 Hz the same wingtip motion controls separate stereo rush and rustle sources. [Stage.texture](../../src/sculpt/foley.py) with `travel=True` applies pan and gain at emission, then resamples by the changing path length at 343 m/s. This models subsonic radial motion using interpolated range and a straight path. It ignores wind refraction and echoes. Existing texture tracks keep their original timing by default.

For a quick check after changing the rig, use the compiled program with an output folder, grid width, image width, samples per slice and selected frame numbers. The following uses the film build above.

```sh
/tmp/pass-film/pass /tmp/pass-preview 768 704 2 0 43 76 143
```
