# Passage

Follow a loose scarf from a fruit stall to a goat on a lower ledge. The goat flinches, raises its head and exhales. One simulation drives the five-second shot from preroll to release. The camera moves continuously. The opening starts with the cloth already airborne.

## Run it

Use [the ridge dependencies](README.md#run-it) and a fresh folder. From the checkout root run

```sh
bash examples/ridge/passage.sh /tmp/passage
```

Watch `silk.mp4` with sound. Inspect `sequence.png` for the flight and `review.png` for the transition past the pottery, the horn tips around frames 84–98 and the final breath. The take renders 120 frames at 1024 × 576 and 24 fps. Each frame integrates three shutter times over 108 degrees. For [regrading](../sculpt/AUTHORING.md#regrade-a-shot) use `punchy 0 0.051 0.064 0` on the linear frames.

For a rehearsal without rendering the full take, compile the same source with `-d:passage`. Running it without arguments prints sampled positions, contacts, fold clearance and peak structural extension at two-frame intervals around the catch.

```sh
nim c -d:release -d:passage --threads:on --path:src --nimcache:/tmp/passage-cache -o:/tmp/fly examples/ridge/silk.nim
/tmp/fly
/tmp/fly /tmp/marks draft 0 31 60 74 84 88 92 98 113 119
/tmp/fly /tmp/tracks
/tmp/fly /tmp/tracks control
python3 -B examples/ridge/flutter.py /tmp/tracks
```

## Direct the catch

Start in [silk.nim](silk.nim) with the cut, initial pose and wind from [Market wind](SILK.md#market-wind). The camera first follows the cloth and then settles on the animal. Change the ledge position or the head motion in [passage.nim](passage.nim). The horns, contact guards and sound emitters use the same local pose and translation. The camera leaves the animal out of the render until frame 60, while it is below the shot. The collision shapes participate from the first step.

The fixed step is 80 ticks at 48 kHz, or 600 Hz. Half-speed playback puts 160 audio samples between steps. Leave the sound controls on this clock if you change the shutter. At first contact with each horn, the relative approach of the cloth against the moving horn drives the catch. Tangential slip drives scraping. The two nostril controls share their timing with vapor emission. The audio uses [flutter.py](flutter.py) and sound sources from the earlier ridge studies.

## Check the physical cause

The `control` command solves the same wind and initial conditions a second time with the animal’s collision shapes removed. Each row in `control.json` contains the playback tick, largest displacement and root mean square displacement in metres over all 671 nodes. [The verifier](check_passage.py) requires the first changed point to occur on the first contact tick. A pose switch or an earlier wind change would invalidate this comparison.

- `steps.json` records the clock, fold clearance capped at 5 mm, maximum structural edge extension and speed at all 1,561 states including preroll.
- `touches.json` records horn and body contacts on the solver clock. `shutter.json` checks all 360 shutter samples against the market and cloth. `surfaces.json` checks seven rendered skin and horn meshes at the 180 animal samples. The guards leave a small separation from the horn surfaces.
- `verification.json` includes two sound arrivals with travel time, channel timing against the master, and the out-of-order replay checks. The nine replay frames include both sides of the camera move.

The animal’s performance is authored. The cloth reacts to it in one direction. Fringe strands and the combed pelt are outside the triangle clearance test. The sampled checks cannot exclude contact between samples. At the catch a local structural edge extends about 17.5 percent. The free flight stays under 10 percent. The result is an animation study, with no calibration to a measured silk sample.
