# Full Ahead · let the simulation choose the cut

A trawler hits a pressure ridge. The engine telegraph holds at slow while the wake dies away. The lever moves, the hull surges and seen from above the pack has a new channel.

[Full Ahead](full_ahead.nim) controls a motor along a guide. Only the guide fixes the course. Thrust, drag and the changing ice determine progress. [The wheelhouse](telegraph.nim), exhaust, ship, wake, headlights and cameras all sample the same history. [Passage](PASSAGE.md) still accepts a prescribed pilot when a director needs exact blocking.

## Direct by condition

This is the shot's timing logic, with the shot functions omitted.

```nim
observe cues,motion.states,p:
  firstLoad = p.iceLoadN > 1400
  stalled = sustained(seconds(0.19),p.speedMps <= 0.03)
  full = p.throttle > 0.97
  free = p.distance > metres(14.5)

let sequence = edit(start,cues.firstLoad.cut(bow),cues.stalled.cut(lever),
                    cues.full.after(seconds(0.24)).cut(fight),cues.free.cut(wide))
```

[observe](../../src/sculpt/effects.nim) is a Nim macro. It compiles the predicates into one pass over any ordered samples with a `tick: Tick` field. The result is a named tuple of triggers. A false sample resets a pending hold. The first sample confirming the duration fires the event, with no lookahead. A missing event skips its cut and fades to zero. Check `.detected` before reading an optional `.beat` directly. Trigger names, field names, predicate types and duration units are checked at compile time.

Use `sequence.cameraAt(t)` to inspect the selected beat without building geometry. The opening owns tick zero. Present cuts must be strictly increasing after zero. If two events can occur in either order, pick the intended edit using their observed times. All shutter samples stay in the camera selected at the nominal frame tick. `--passes` includes the selected name as `cameraCue` in the frame JSON.

The same pattern works on non-marine histories. A door sensor could trigger a light after the door has stayed open for a quarter second, with a safety cut only when a second sensor detects movement.

## Change the world

In [surge.nim](../../src/sculpt/surge.nim), a guide takes signed travel in metres and returns X, Z and heading. Parameterize it by arc length and align heading with the forward tangent. Supply negative distances for preroll. A throttle function takes a 48 kHz tick and current state with the previous command. Return a fraction in [0,1]. Keep both functions deterministic.

```nim
func channel(d: Metres): Course = course(-13+d.toFloat32,0)
func slow(t: Tick, s: RunningState): float32 = 0.125'f32
let engine = motor(massKg=4600, maxThrustN=24000, dragAtOneMpsN=187.5,
                   initialMps=4, control=slow)
let trip = bay.crossIce(channel,engine,metres(7.45),metres(2.47),metres(0.35),
  worldPoint(0,0,0),metres(14),metres(25),metres(0.17),17,31,seconds(8.25),
  resistanceJm3=80000,compression=metres(1.25),mask=margin,bubbles=1.23)
```

Here `bay` and `margin` come from the example. Build the crossing before sampling water. Read `trip.motion.at(t)` for speed, thrust, contact count and cumulative work against ice. Use `trip.ship.pose(bay.at(t))` for the same hull at the waterline. Outside the recorded range the journey extrapolates backward at entry speed and holds the final sample afterward. Allow time for the shutter.

The 96 Hz solver integrates thrust minus quadratic drag and the sum of the forward ice loads. Each intact cell contributes a linear compression ramp whose integral over the band is the cell volume times the specified energy per cubic metre. Released neighbors retain 22% resistance until first direct contact. Once struck they move as floes. The controller waits for 1.04 seconds at rest, then raises the order each step, tapering after 21 metres. Changing the step size also changes that controller's slew rate.

The plume in [effects.nim](../../src/sculpt/effects.nim) queries the stack at each puff's birth tick. Position, velocity and density survive later changes in throttle. Puffs drift toward wind velocity and disperse in the bounded scattering volume. Size the volume for the distance the source travels during the entire puff lifetime plus downwind drift and diffusion. Inspect its rear edge from above.

## Measured outcomes

The standard edit begins at frame 0, then cuts on frames 24, 50, 92 and 139 at 24 fps. The last cut marks the bow breaking through the ridge. The stern is still in the ice. With zero resistance the stall and lever shots disappear. At 95,000 J/m³ the hull is still stopped at eight seconds with full thrust, so there is no breakthrough cut.

| At 8 seconds and 80,000 J/m³ | Travel | Speed | Direct contacts | Work against ice |
| --- | ---: | ---: | ---: | ---: |
| Hold 12.5% | 5.72 m | 0 m/s | 3 | 39.06 kJ |
| Respond after stopping | 33.96 m | 7.99 m/s | 27 | 87.86 kJ |

The paired view holds the camera fixed for source frames 24 through 167. The left boat holds its throttle setting and the right boat responds. Before compression to video, the two frame sequences match through frame 69. The first visible difference is frame 70.

This is an art-directed, forward-only load model. The hull cannot steer away or reverse. Approximate contacts use a hull ellipse and pre-cut cells with circular proxies. Speed and distance interpolate linearly between solver samples. A shallow-water grid carries the wake. The hull rides background swell, without feedback from the wake. The resistance settings are creative controls with no measured calibration. Use a smaller timestep for fast crossings of thin bands.

## Reproduce

From the archive root with Nim 2.2.10, a C compiler, Linux x86-64, Embree 4 (`libembree4.so.4`), Bash and FFmpeg with libx264 and ffprobe, use fresh output directories.

```sh
bash tests/sculpt/check.sh
WIDTH=1280 SPP=4 SLICES=1 WORKERS=22 bash examples/sculpt/shoot.sh examples/sculpt/full_ahead.nim /tmp/full-ahead 192
nim c -d:release --path:src -o:/tmp/engine-review examples/sculpt/engine_review.nim
/tmp/engine-review csv > /tmp/orders.csv
/tmp/engine-review hold /tmp/hold 24 168 640 2 10 1
/tmp/engine-review respond /tmp/respond 24 168 640 2 10 1
ffmpeg -v error -framerate 24 -start_number 24 -i /tmp/hold/%04d.ppm \
  -framerate 24 -start_number 24 -i /tmp/respond/%04d.ppm \
  -filter_complex '[0:v]pad=644:360:0:0:black[l];[l][1:v]hstack' \
  -frames:v 144 -c:v libx264 -preset medium -crf 14 -pix_fmt yuv420p -movflags +faststart /tmp/orders.mp4
```

The [power tests](../../tests/sculpt/power.nim) check a known stopping distance, restart, work, rejected inputs, unrelated sensor events, smoke after shutoff, replay and the four crossing outcomes.
