# Crossing on Eighth Avenue

A 30-second widescreen chase at 24 fps. [Coverage](coverage.nim) supplies the camera positions and lens for each cut. Every shot uses one physical clock. Only the last cut skips time. [Stunt](stunt.nim) supplies both vehicles, the launch arc, contact debris and the reaching hand. [Avenue](avenue.nim) batches the facades, sidewalks, traffic signals and road markings by finish.

| Frames | Direction |
| --- | --- |
| 0–83 | Drop from above the GT's front quarter to the grille as it changes lanes. |
| 84–251 | Come around the engine. Hold through the skid, scrape and rise. |
| 252–293 | Pick up the GT from behind. Reveal the obstacle ahead. |
| 294–515 | See the launch and grab from the side. Swing in front of the descending GT while Breakwater pivots behind it. Hold through wheel contact and acceleration. |
| 516–643 | Follow Breakwater as the carriage compresses, the wheels take the load and the cab seals. |
| 644–719 | Skip ahead to road speed and crane over the rear chevrons. |

## Hold the miss

The unbroken side view, grab and moving pickup last 9.25 seconds. The edit borrows 18 frames after the cab settles and 30 frames from the pursuit. In [stunt](stunt.nim), a constant `speedRamp` turns 14–16 seconds of the earlier shot into 14–18 seconds on screen with a 0.75-second ease at each end. The existing flight already plays at 61.7% speed. The new middle plays at about 23.7% of real time. The apex is at frame 384 and the wheels land at 468.

Use `stuntTick` to sample the original clock from a shutter tick for both vehicles, the camera and loose paper. Use `editTick` for the opposite direction when scheduling cuts, wake releases and the moving engine listener. [Mix](mix.py) reads the inverse from [Profile](profile.nim) to space the finger clicks without stretching their attacks. Run `./sculpt test speed-ramp` before changing either duration. Rebuild the profile, audio and film together.

## Dress the intersection

[The curb kit](curb.nim) is included in [avenue](avenue.nim) so the arcade, cars, street trees, kiosks and canopies join the static batches by finish. The hotel sign marks the west corner. The east side keeps a corridor open for the lens. Inspect frames 148–194 for the brake, 384 for clearance above the hand, 436–468 for the lens path and 644–719 for the traffic signals. Keep the main lanes clear. The background cars are parked. Handbills at the brake and along the flight path lift on the physical clock and settle independently.

## Light the avenue

Keep the sky and sun on the same world axis throughout the orbit. In [avenueDay](avenue.nim) the warm disc throws the shadow, the high thin clouds give the red paint a broad reflection and the cool sky fills between the towers. Change `keyDirection` for both the sky halo and the disc. Check the windscreen at frame 84, the underside at 408, the landing at 468 and the pavement glare at 690. Scout those same frames before changing exposure across the entire edit.

## Direct the drivers

Run `./sculpt show road-change` and `./sculpt test road-change`. Declare a constant bank of `roadChange(start, span, deltaSpeed, lane)` cues in seconds, m/s and metres. `driveAt` adds their analytic throttle and lane-change curves to the initial forward speed. Sample on the physical clock, then drive heading, steering and wheel motion from the same result. `peakDemand` bounds acceleration for a single cue. Check the combined vector for overlapping cues. The model prescribes the path and uses bicycle steering. It does not simulate tire slip. Wheel spin uses longitudinal travel.

The 7-second aerial pass covers 3.085 physical seconds. The V8 and diesel use the lens as listener. The GT rig is staged at 1.19 times its study size. The claw uses a separate actuator clock and a two-link solve, so changing the grip does not retime the truck. Breakwater turns shoulders first and steps across while reaching. A separate closure clock lowers the carriage onto its struts and keeps the outbound brace from playing backwards. The check compares dressed surfaces of the two machines at 48 Hz from 13.5 through 18.5 seconds. It does not test every pair of internal links, solid containment or the time between samples.

### Choose a pace

Eighth Avenue opens at 98 mph and peaks at 118 mph. The GT brakes to 79 mph and travels 109.5 m horizontally during the vault. Slow motion stretches those 3.085 seconds to seven. The GT appears to move along the road at 49 mph, then 19 mph during the miss, then 49 mph again. At the [2005 GT's quoted 205 mph](https://www.roadandtrack.com/motorsports/a32880853/2005-ford-gt-cracks-200-mph-runway-test/) the same flight would cross 283 m. The powered leap, pivot and hand brake are fictional stunts. Treat the measured road speeds as direction for this sequence.

Breakwater approaches at 70 mph. The [six-wheel Striker](https://www.oshkoshairport.com/oshkosh/news/oshkosh-striker-6-x-6-featured-at-inter-airport-eu) is a reference for top speed. The sprint target comes from [Oshkosh acceleration data](https://www.oshkoshairport.com/acceleration). `powerRun(1.62,22.352,25)` starts with a 1.62 m/s² pull and follows a constant net power curve calibrated to 50 mph in 25 s. The cut at frame 644 skips 42.3 seconds of acceleration. The curve has no aerodynamic speed cap.

Set `STREET_PACE=1` on the render command for the slower 70 mph GT approach and 19.2 s time skip. [Profile](profile.nim) checks the stunt and writes a CSV with one row per frame. [Speeds](speeds.py) plots road speed separately from longitudinal playback speed using NumPy and Matplotlib. The paths include off-camera motion.

## Rebuild this take

From the repository root, use the local 7900 XTX development renderer and the same two rigid bakes. This run keeps copies in `build/crossing` named `breakwater.json`, `gt.json` and `rescue.wav`. The inputs are the original Breakwater take, the GT race take and the Breakwater pursuit stereo mix. For new bakes see [Breakwater](../breakwater/README.md) and [Corner Exit](../ford_gt/RACE.md). Use a fresh output directory when changing the edit.

```sh
bash examples/crossing/render.sh build/crossing build/crossing-retake
```

The script checks the intersection, renders and mixes the two engines with the existing hardware recordings. It verifies both videos before removing its intermediate frames. For lighting studies, rebuild the player after adjusting the avenue and use scout mode with a fresh work directory.

```sh
build/crossing/play build/crossing/breakwater.json build/crossing/gt.json build/crossing-light scout 0 180 252 384 450 468 544 719
```
