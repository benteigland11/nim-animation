# Sculpt · procedural motion studies

[The outskirts](../outskirts/README.md) follows the ridge train through Act I, Vale’s red pen, the verified signal, the office celebration, and a static fire at dusk. It also includes the final cup shot and lighting study.

[Meridian](MERIDIAN.md) moves the drive, cloth and camera systems into a solar vault and compares two different mechanical loads.

[Full Ahead](POWER.md) lets ice stop a powered hull and uses measured events to time the edit.

[Passage](PASSAGE.md) turns one course into waves, foam, ice breakup and debris, with a matched alternative route.

[The Answer](STORY.md) uses an editable score to drive a flare, a searchlight and two camera angles through one continuous world.

**[Author a new shot](AUTHORING.md)** with a single import, an independent driver and pixel inspection. See [Pelagia](pelagia.nim) and [Switchyard](switchyard.nim) for complete examples. The original three studies below retain the compatibility launcher.

Each shot is a function of a 48 kHz engine tick. The camera, geometry, surface patterns and lights can be sampled in any order, including during the shutter interval. No baked meshes, footage or external scene files are needed.

| Study | Where to direct the shot | Delivery at 24 fps | Samples per pixel × shutter slices |
| --- | --- | --- | --- |
| [Heliotrope](heliotrope.nim) | Change `leafAt` to reshape the blade, spine and trim together. Each whorl has its own opening interval. The camera rises as the flower opens. | 192 frames, 1920 × 1080 | 12 × 3 |
| [Vermilion](vermilion.nim) | `silkPoint` drives both the pleats and the gold threads. The near layer crosses the lens in front of the sphere. Adjust `tilt` for the fold, `jacquard` for the weave. | 144 frames, 1920 × 1080 | 8 × 3 |
| [Confluence](confluence.nim) | A polynomial torus field is transformed into three planes and blended before meshing. Change the blend width to direct the junctions. The field parameter varies the gauge. | 144 frames, 1280 × 720 | 12 × 1 |

## Dynamics

The [dynamics guide](DYNAMICS.md) describes simulated cloth and cables, wind, moving colliders, replay and diagnostics. [Contact](contact.nim) exercises them together. Vermilion retains its authored surface motion.

## Reproduce

Tested with Nim 2.2.10, Linux x86-64, the Embree 4 runtime (`libembree4.so.4`), Bash, FFmpeg with libx264, and ffprobe. Run from the project root. Each command creates a fresh directory with a binary, cache, PPM sequence and silent MP4. Allow about 2.5 GiB for all three sets of raw frames.

```sh
bash examples/sculpt/make.sh flower heliotrope
bash examples/sculpt/make.sh silk vermilion
bash examples/sculpt/make.sh alloy confluence
```

Use `WIDTH=640 SPP=2 SLICES=1 WORKERS=8` before a command to make a draft. Choose a width divisible by 32 for 16:9 H.264. The script compares the extra frame at one full period to frame zero before encoding, then excludes that duplicate. Check the transition through the seam in motion as well.

For a single frame, the arguments are scene, directory, first frame, exclusive end, width, samples per slice, workers and shutter slices. Use a fresh directory for unrelated takes.

```sh
nim c -d:release -o:/tmp/sculpt-render examples/sculpt/render.nim
/tmp/sculpt-render flower /tmp/sculpt-still 62 63 1920 12 12 3
```

## Extend a shot

Import `src/sculpt/studio` for rendering or just `src/sculpt/api` for geometry and composition. This fragment assumes a sculpture called `art` and a sampled `tick`.

```nim
let gold = enamel(vec3(0.92, 0.49, 0.145), metal = 0.94, roughness = 0.19)
let bead = ball(0.025)
let turnAngle = radians(Turn * phase(tick, Tick(288000)))
assembly art, root():
  group "orbit", yaw(turnAngle):
    radial "hour", 24, i:
      part "marker", bead, gold, moveBy(1.2, 0, 0)
```

- Use `mount(snapshot, "head")` in place of `root()` to inherit a sampled instance transform. The mount does not import the rest of the scene. Use the same tick and camera as the snapshot.
- The macro expands to ordinary typed Nim. Literal sibling conflicts and invalid directives fail during compilation. Generated names, singular transforms and mesh data are checked at runtime. A piece carries its path and authoring span. Share meshes as read-only values while rendering.
- Use `patch`, `loft`, `sweep`, `extrude` for convex profiles, or `revolve` for explicit surfaces. A pigment function can vary dye and emission per sample. The CPU renderer supplies UVs and the current tick.
- Import `src/sculpt/implicit` for `field`, `volume`, `placed`, `combine` and `contour`. Mesh a bounded negative-inside field on a uniform grid. Check thin features and topology changes at higher resolutions. Samples on the domain boundary must stay outside. Gradients on the extracted mesh are interpolated from samples.
- The optional `src/sculpt/bridge` accepts a G5 FieldGraph with forward or symbolic gradients. Undefined derivatives anywhere on its sample grid are rejected. It also converts validated TriangleMesh geometry in both directions. Export splits periodic UV seams and builds tangents. A piece has one finish. Split multi-material inputs before import to retain material assignments.
- The renderer uses [Embree 4 scalar ray queries](https://github.com/RenderKit/embree/blob/v4.5.0/include/embree4/rtcore_ray.h) for CPU intersections and occlusion. Lighting, lens sampling, one approximate specular bounce, bloom and tone mapping are Nim code. `render(linear = true)` leaves RGB in linear light. Labels and camera depth come from the central ray of the first spatial sample. The shot driver averages color over a 144° shutter when using multiple slices.

## Verification and limits

```sh
nim c -r -d:release -o:/tmp/sculpt-tests tests/sculpt/run.nim
nim c -r -d:release -o:/tmp/sculpt-bridge tests/sculpt/bridge.nim
```

The tests cover invalid inputs, typed placements, a mount on the transfer shot, geometry, field derivatives, winding, edge incidence on a sphere, UV seams, mesh round trips and a one-versus-four-worker image comparison. The field bridge test constructs a graph directly. It makes no claims about the G5 syntax frontend or GPU execution.

This is a separate example driver using the existing math, clock, kernel and image contracts. It rebuilds a flat triangle acceleration structure per exposure. The cloth motion is art-directed deformation without collision simulation. The light model is stylized and lacks diffuse global illumination, measured cloth scattering and participating media. The reference PPM output is display-referred. Preserve linear samples for compositing work.
