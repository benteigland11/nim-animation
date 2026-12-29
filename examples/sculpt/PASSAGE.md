# Passage · let the action change the set

A trawler crosses a sheet of ice at dawn. The camera begins alongside the wheelhouse and cuts overhead on frame 54. The last shot holds after the boat leaves, with the ice displaced and foam still moving. The boat comes from [The Answer](answer.nim). The new engine code lives in [water.nim](../../src/sculpt/water.nim) and [breakup.nim](../../src/sculpt/breakup.nim).

## Direct a different outcome

[passage.nim](passage.nim) builds the environment once per edit. The route is a function of an absolute 48 kHz tick. Position is in metres. The world is Y up, and positive heading turns the bow from +X towards −Z. A pilot must be deterministic and support negative ticks when using preroll.

```nim
let bay = basin(weather(),worldPoint(-28,0,-20),449,321,
                metres(0.125),metres(0.85),preroll=seconds(0.94))
let ship = bay.displace(pilot,metres(7.45),metres(2.47),metres(0.35),bubbles=1.23)
let ice = bay.breakIce(ship,worldPoint(0,0,0),metres(14),metres(25),
                       metres(0.17),17,31,seconds(7),mask=margin)
```

Here `weather()` defines background swells and `margin` selects the footprint of the ice. [detour.nim](detour.nim) shifts the course by 3.8 metres without changing the ice or the overhead camera.

```nim
func alternate(t: Tick): Course =
  let original = route(t)
  course(original.x, original.z-3.8'f32, original.heading)
```

[compare_passage.nim](compare_passage.nim) checks the two timelines directly. The delivered routes began with the same 288 cells. The original hull contacted 29 and the alternative contacted 24, with no directly struck cell in both sets. The normalized foam field at frame 167 also changed sides.

| Probe at X = 0 | Original | Detour |
| --- | ---: | ---: |
| Z = 0 m | 0.257 | 0.021 |
| Z = −3.8 m | 0.006 | 0.255 |

These measurements describe this scene. The regression tests use a separate small fixture where the second route misses the entire ice sheet.

## Rebuild

From the archive root on Linux with Nim 2.2.10, a C compiler, Embree 4 (libembree4.so.4), FFmpeg with libx264, ffprobe and Bash, choose a fresh output directory.

```sh
WIDTH=1280 SPP=3 SLICES=2 WORKERS=22 bash examples/sculpt/shoot.sh examples/sculpt/passage.nim /tmp/passage 168
nim c -r -d:release --path:src --nimcache:/tmp/compare-cache -o:/tmp/compare examples/sculpt/compare_passage.nim
bash tests/sculpt/check.sh
```

For the matched overhead comparison, render only frames 54 through 167 at one shutter sample per frame. The original is on the left.

```sh
for shot in passage detour; do
  nim c --path:src -d:release --nimcache:/tmp/cache-$shot -o:/tmp/$shot-render examples/sculpt/$shot.nim
  /tmp/$shot-render /tmp/$shot-top 54 168 768 3 12 1
done
ffmpeg -n -framerate 24 -start_number 54 -i /tmp/passage-top/%04d.ppm \
  -framerate 24 -start_number 54 -i /tmp/detour-top/%04d.ppm \
  -filter_complex '[0:v]pad=772:432:0:0:black[l];[l][1:v]hstack' \
  -c:v libx264 -preset slow -crf 14 -pix_fmt yuv420p -movflags +faststart /tmp/routes.mp4
```

The 168-frame main render took about 90 seconds summed over frames on a Ryzen 9 7900X while other work was running. That excludes compilation, setup and video encoding. Preview with fewer samples and one slice. Set PASSES=1 for camera cues, surface IDs and depth.

## Compose the pieces

* Register all hulls, pressure impacts and breakups before the first call to `bay.at(t)`. Keep one basin per independent render cursor. The cursor is mutable. Returned snapshots are safe to retain while another tick is sampled on that cursor.
* `ship.pose(sea)` follows the original swells. Sample `sea.afloat(x,z,length,width)` for a buoy or debris that should respond to the wake as well. Use `sea.heightAt(x,z)` for an attachment point. The water mesh is in world coordinates and belongs at the root with an identity transform.
* `sea.disturbance(x,z)` returns height perturbation, normalized foam, and two horizontal flow components. A water mesh carries foam, X velocity and Z velocity through `ShadingPoint.varying`. Any mesh can supply three finite floats per vertex. They interpolate across triangles independently of texture seams and default to zero.
* `ice.strikes` yields the first hull contact per cell with its tick, position, index and outward direction. Reuse the events for other effects. `floatSheet`, `spray` and `splinters` use the same absolute time. Ice carries its original material coordinates through the same varying channel, keeping the grain attached during rotation.
* The solver advances at 96 Hz by default. It stores up to six checkpoints, interpolates substeps, and replays from an earlier checkpoint or the initial grid on a backward seek. Ice transforms are computed separately at 48 Hz. After the configured duration, planar fragment positions hold while the water continues. Extend the breakup duration when lengthening the shot.

## What is approximated

The water uses a linearized shallow-water perturbation over prescribed waves, a moving pressure footprint and an advected foam tracer. The grid has closed edges and zero response outside. Leave space for the waves to travel before they reach an edge. The driver follows a prescribed path regardless of resistance. Neither water nor ice can slow it down.

Ice cells are convex extrusions cut in advance. Contacts release them and push neighbors apart using approximate discs. Kicks and secondary chips are art-directed. Some overlapping and abrupt tilting can occur. This is useful for directing a sequence, with no claim to predict material failure, conservation of ice mass or full fluid dynamics. Tests cover the water-volume balance, replay, mesh interpolation and causal response.
