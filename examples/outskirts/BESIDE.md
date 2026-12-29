# Beside · Act III

Six seconds from the last evening on the ridge. Corin is already walking toward the university. Vale, in the longer gray coat, starts 0.535 m behind, catches up over four seconds and stays alongside. Both characters have empty hands in pockets. The satchel and pen are absent. The work jacket and coat, hair cuts and statures are provisional visual choices.

## Watch the action

- **Beside** follows the two walkers down the path on a 32 mm lens. Look at the changing gap between their heels and the light reaching the gray coat under the first lamp.
- **Overlook** moves between their sightlines with a 40 mm lens at f/3.2. The train passes between the walkers and the launch gantry. As the camera moves left, the edge of the tree opens up the basin.
- **In-step** plays both views in sync, wide above and the shoulder view below. All three movies are silent. They cover one beat after the conversation, leaving out Corin pushing off the rail, the dialogue and music.

The city, college, elevated railway and test stand use the same builders as the earlier shots. The college is restaged and scaled for the path. The stand retains its position from the engine test. This is a shared set across both cameras, with the college and path placed for this scene. The path and verge are only dressed inside the current field of view.

## Rebuild

From the source root use Nim 2.2.10, Embree 4, Open Image Denoise 2 with its CPU backend, Bash and FFmpeg with libx264 and ffprobe. Use a fresh directory for each call. Allow about 456 MiB for the 288 raw PPM frames plus the build cache and encoded movies. The test path does not load the denoiser.

```sh
bash examples/outskirts/beside.sh test check-walk
bash examples/outskirts/beside.sh both pair
WIDTH=576 SPP=6 WORKERS=8 bash examples/outskirts/beside.sh wide draft
pair/beside marks 67 68 1152 16 12
OVERLOOK=1 pair/beside reverse 67 68 1152 16 12
```

The driver takes an output folder, first frame, exclusive end frame, width, samples and workers. Both 1152 × 480, 24 fps takes use 16 samples per pixel, one shutter time and two indirect bounces. The two nearest lanterns have point lights inside the luminous glass. The distant lanterns use visible emission. The thin lens, exposure cap, per-frame denoising and bloom are common to both views.

## Direct another walk

```nim
import sculpt/stride

let distance = 2.1'f32
let pose = walking(distance, step=0.574, offset=0.16)
let rootPose = moveBy(0, 0, -distance)
let leftKnee = pose.legs[0].knee
```

[Stride](../../src/sculpt/stride.nim) solves the knee from the two segment lengths, ankle trajectory and pole direction. One step advances 0.30 to 0.60 m. Offset is measured in steps. For a straight path, put the performer at minus distance along Z, then use the local joints. Pelvis sway and torso rotation already belong to this pose. Apply orientation to the whole lane. The stance foot stays planted as long as the root uses the same distance. To change pace, animate distance over time. For uneven terrain, stairs or curved paths this solver needs world-space foot targets and contact normals. It does not solve balance or foot roll on uneven ground.

[Walkers](walkers.nim) fits a trouser surface over each leg and builds the back, collar and bent sleeves from changing cross sections. The pleat, belt and yoke follow vertices on the garment. The current garments have authored folds and a driven hem. They still need cloth collision, more independent shoulder motion and hand rigs for other poses. The heads are suitable for these rear views. Their cropped necks, simplified hair shells and absence of eyes and facial performance preclude a reverse dialogue close-up.

[Beside](beside.nim) owns pacing, eye lines, lamps, planting, wind cues, train timing and cameras. The test compares geometry and transforms across cameras, projects both characters into the wide frame, checks deterministic rendering with one and four workers, and sweeps planted soles, limb lengths and contact over several step sizes.

## Asset provenance

The four text mesh files are embedded at compile time. They contain only cropped head geometry and fitted hair. They derive from the CC0 MakeHuman HM08 base, macro targets and short04 and short01 assets installed with MPFB2. The base and hair files credit Data Collection AB, Joel Palmius and Jonas Hauquier. The provisional blends in [cast.json](cast.json) control anatomy, head size and hair selection. They do not establish character gender.

To regenerate those four files from an installed MPFB2 asset tree, run the following optional step with Python 3. The tree must contain extension/mpfb/data and user_data/hair. Normal builds use the embedded meshes directly. All animation, wardrobe, set construction and lighting execute in Nim.

```sh
python3 examples/outskirts/bake_cast.py /path/to/mpfb2
```
