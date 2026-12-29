# The Unasked · Records room

A silent 6.5-second study of Corin freeing the jammed file drawer in scene 4. The source is the midday library scene in `story/15_the_unasked_final.fountain`. The edit compresses her repair and Vale’s reaction. It leaves the broadcast, dialogue, breath performance, standing and broth service for later coverage.

| Frames at 24 fps | Action | Camera |
| --- | --- | --- |
| 0–59 | Vale sorts index cards and glances toward Corin. She leans into a first attempt. | 30 mm at f/1.68, moving focus from the counter toward the catalogue |
| 60–97 | A small turn gives way to a harder effort. | 42 mm at f/6.3, with the driver tip and label near focus |
| 98–128 | The drawer jumps, settles and sheds dust. Corin withdraws the tool. | Same lens, moving closer |
| 129–155 | Her left hand pushes the brass pull, then releases and falls away. | Hold on the closed drawer |

## Rebuild

Run these from the project or extracted kit root with separate new output directories. The test path skips the denoiser and encoder.

```sh
bash examples/outskirts/records.sh test check-repair
bash examples/outskirts/records.sh proof key-frames
bash examples/outskirts/records.sh render full-take
```

Tested on Linux x86-64 with Nim 2.2.10, a C compiler, Embree 4, Cairo 2 ABI, Liberation Serif, Open Image Denoise 2 CPU, Bash, FFmpeg with libx264 and ffprobe. The full take defaults to 1152 × 480, 28 samples per pixel and 21 workers. The rapid movements in frames 98–112, 118–128 and 147–155 use five time samples across a 120° shutter, rounding the total up to 30 samples per pixel. The other frames use one instant. Allow 247 MiB for raw frames plus build and movie space. For a small preview use `WIDTH=576 SPP=6 WORKERS=8` before the render command. Width must be divisible by 24.

## Use the hand elsewhere

[Handrig](../../src/sculpt/handrig.nim) exports the HumanHand skeleton and two ways to build skin. The existing `handModel` uses an implicit surface and separate nail plates. For these shots, `castHand` and `powerGrip` use a weighted hand mesh with nail beds in the skin. Both accept the same joint conventions. Cache static poses. Rebuild from the current pressure when a grip changes.

```nim
import sculpt
proc attach(art: var Sculpture, tool: Pose, pressure: float32) =
  let holding = powerGrip(radius=0.016'f32, squeeze=pressure)
  let where = handOnHandle(tool, 0.144, radians(-0.417))
  art.addHand(root().child("workingHand", where), holding)
```

The cylinder points along local +Z. The hand stays 144 mm from its tip while the parent moves. Set `rightHand=false` on the mount to change sides. An unmounted hand has fingers along +Y and its palm toward +Z. Use `castHand(pose,levels=2)` for an open hand or a new gesture. A reflection in X makes this local left hand a right hand.

The grip supports 14–18 mm radii and pressure from zero to one. Joint angles change with pressure and clearance. The solver then flattens penetrating pad vertices against the cylinder. This is an authored grip with a geometric correction. Noncylindrical handles need their own targets. It does not simulate tissue mechanics, friction or finger-to-finger collision.

[Hand skinning](../../src/sculpt/handcage.nim) fits 15 finger segments, blends bone weights, adds relief along the extensor tendons and subdivides 1,698 control faces. For custom shaders the rest position in metres is `vec3(p.u,p.v,p.varying[1])`. The first varying channel carries proximity to joints and the third carries the nail mask. The shader follows the skin through motion. The cuff and cardigan run on the same mount as the wrist.

[Tests](../../tests/sculpt/records.nim) measure both joint and skin clearance at three pressures and radii, verify the orientation of the grip, track nail masks and quad boundaries, and check the palm against the drawer pull. They also check release timing, tool alignment and rendering with one and six workers.

## Stage and limits

[Reading room](readingroom.nim) reuses the ridge cast meshes and garment profiles, adds the eye and gaze systems and dresses the shelves, desk and windows. The desk lamps, sun and off-camera bars light the wide. [Catalogue](catalogue.nim) owns the moving drawer, driver, typed labels and hand placements. [Records](records.nim) switches cameras at frame 60. The insert omits off-camera bodies and set geometry, extends the sleeves and stages the free hand just outside the crop. It retains the same tool transform and action clock. Lighting and focus are set per shot.

The heads are fitted shells with articulated eyes. The cast still needs facial performance, dynamic cloth and whole-body contact before dialogue close-ups. Vale’s card turns and Corin’s release are choreographed. The drawer travel and flecks are timed functions of the release cue. The scene does not simulate fracture, solve full-body balance or track every finger against every card.

The four embedded head and hair meshes derive from the CC0 MakeHuman HM08 base, macro targets and short04 and short01 assets installed with MPFB2. The base and hair credit Data Collection AB, Joel Palmius and Jonas Hauquier. The optional [asset baker](bake_cast.py) uses the settings in [cast.json](cast.json). Rendering the supplied kit needs neither Blender nor Python.


## Hand asset

The embedded [hand cage](../../src/sculpt/hand.cage) derives from the CC0 MakeHuman HM08 body, female age targets and default bone weights distributed with MPFB. The original body credits Data Collection AB, Joel Palmius and Jonas Hauquier. The optional [converter](../../src/sculpt/bake_hand.py) reads these files locally, crops one wrist and hand, and stores bind coordinates, influences and the fingernail mask. To regenerate it with Python 3 and NumPy, run the following from the source root.

```sh
python3 src/sculpt/bake_hand.py /path/to/mpfb/data
```

The render embeds this data at compile time. Animation, skinning, subdivision, contact and shading run in Nim.
