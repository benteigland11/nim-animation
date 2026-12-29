# Meridian

Two brass rings turn against each other. A twelve-leaf iris opens in a stone chamber. The first shaft of light catches two silk standards and a dark disc crosses the sun.

The experiment asks whether the engine shipped with *Full Ahead* can support a new subject without editing its source. The [main scene](meridian.nim) imports only `std/math` and `sculpt`. A [second camera](meridian_review.nim) holds the framing fixed to compare the same sequence under two different mechanical loads.

## Reuse audit

| Job | Shipped with the previous engine | New direction for this scene |
| --- | --- | --- |
| Mechanical motion | `motor`, `initDrive`, `integrate`, `Journey.at` | A 520 kg rack moves the blades sideways through a 1.09 linkage. Friction and a brake oppose the drive. |
| Cues and cameras | `score`, `observe`, `sustained`, `fade`, `cut`, `edit`, `composeShot` | Cut from the lock to the hall when rack speed exceeds 0.065 m/s. Start the gust after 0.27 m of travel for 40 ms. Attenuate the light after 2.68 m. |
| Fabric | Cloth constraints, pins, span limits, airflow, plane contacts, checkpoints and `meshAt` | Two 16 × 39 grids hang from separate rods. An authored pressure pulse varies across the cloth. Their hems and gold trim follow the solved positions. |
| Construction | `assembly`, `group`, `repeatAlong`, `radial`, `blockMesh`, `ball`, `torus`, `revolve`, `extrude`, `sweep` | Twelve shutter sectors, lock housings, inset wheels, stairs, columns, fabric edges and the occulting disc. |
| Material and light | `enamel`, `coated`, `noise3`, `scatter`, bounded mist, shadowed lamps, depth of field, reflections and bloom | Four local shaders define patinated metal, basalt, embroidered silk and the solar corona. The moon is a separate solid in front of the emissive sky. |
| Output and review | CPU ray tracing, shutter sampling, semantic passes, deterministic seeking and film CLI | Three shutter slices in the fast close-up. A slower single-slice dolly follows. FFmpeg assembles the rendered frames. |

The test inventories the frame at 1.5 seconds. Its 49 placement sites produce 1,518 named parts from 35 mesh objects, including 743 gate pieces, 327 architectural pieces, 26 banner pieces, two celestial bodies and 420 dust motes. The frame has 165,648 triangles. The mesh count measures sharing at authoring time. The renderer still flattens each placement into the acceleration structure.

## What changed when resistance changed

The right half of the comparison increases rack resistance from 190 N to 800 N. Both halves use the same seed, lens, clock, lighting functions and cloth setup. They cover source frames 24–167. These are the trigger times from the simulation, in seconds.

| Cue | 190 N | 800 N | 1,200 N test |
| --- | ---: | ---: | --- |
| Rack begins to move | 1.438 | 1.500 | absent |
| Aperture holds open | 2.021 | 2.427 | absent |
| Rack clears threshold | 4.177 | 6.094 | absent |

At 190 N the larger measured forward excursion of the two central hem points is 2.80 m. Across the 180 output times the peak structural extension is 7.06%. The [regression test](../../tests/sculpt/vault.nim) checks anchor positions, contact bounds, replay, named parts, image and depth differences, timeline selection and a jammed drive. The blocked version is a numerical test.

These mechanisms are art directed. The shutters and gears have prescribed ratios. The cloth solver receives a gust tied to the opening, with no fluid pressure solve or feedback to the rack. The light curve and eclipse path are cues. The one-dimensional motor still exposes marine names like `iceLoadN` and `waterDragN`. In this study those represent applied rack resistance and quadratic damping.

## Run with the earlier engine

Use Linux x86-64 with Nim 2.2.10, a C compiler, Embree 4 (`libembree4.so.4`), Bash and FFmpeg with libx264 and ffprobe. From a folder containing both archives, extract only the earlier engine and dependencies. Leave all previous examples out.

```sh
mkdir meridian-test
unzip -q Sculpt-ahead.zip 'src/*' 'contracts/*' 'cg/*' -d meridian-test
unzip -q Meridian-scene.zip -d meridian-test
cd meridian-test
bash examples/sculpt/meridian.sh test checks
WORKERS=22 bash examples/sculpt/meridian.sh film movie
WORKERS=10 bash examples/sculpt/meridian.sh compare witness
```

The combined archive already contains the required directories. Start at the three Bash commands in its root. Use new output directories each time. The script names the two silent videos `movie/film.mp4` and `witness/compare.mp4`.

The baseline archive used for this experiment has SHA-256 `e7f682cca14ee757bb6850b0b546c0f25a4b6c156dc72665d29b81b74b9116e7`.
