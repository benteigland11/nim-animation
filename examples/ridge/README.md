# The lookout

A mountain goat hears loose stones, turns toward the sound and snorts in the cold air. This is an original three-second Nim shot with 72 frames at 24 fps, a 1024 × 576 picture and a 48 kHz stereo mix. The horns, muzzle, eyes, ears and coat are procedural. The background reuses [Over the pass](../pass/README.md).

## Run it

Use Nim 2, Embree 4, Open Image Denoise 2, FFmpeg with libx264, ffprobe and Python with NumPy, SciPy, SoundFile, Pillow, pyloudnorm and pedalboard. Audio uses the local sound-design department under `.cartograph/departments` and its CC0 recordings. Run from the project root with a new directory.

```sh
bash examples/ridge/render.sh /tmp/lookout
./sculpt test pelt
```

Play `lookout.mp4`. Inspect the opening, ear flick, blink, turn, exhalation and final pose in `review.png`. Compare hair coverage at identical moments in `fur.png`. The bare pass keeps the skin shaders, nose, horns, eyelids and lashes. It omits the pelt, beard fibers and whiskers.

For a smaller review or an audio-only pass, try these commands.

```sh
nim c --path:src -d:release --nimcache:/tmp/ridge-cache -o:/tmp/ridge examples/ridge/lookout.nim
/tmp/ridge /tmp/goat
python3 -B examples/ridge/sound.py /tmp/goat
/tmp/ridge /tmp/covered 704 4 0 14 24 43 52 71
BARE=1 /tmp/ridge /tmp/bare 704 4 0 43 52
```

## Reuse the coat

See [billy.nim](billy.nim) for comb directions, density masks and color patterns. Import `sculpt/pelt` and call `bindPelt` once on the rest mesh. The field gets the sample position, interpolated normal and a deterministic variation. Return an empty `Lock` to leave skin bare. Specify strand length and root radius in metres and keep the radius smaller than the length.

```nim
import sculpt/pelt

func nap(q,n:Vec3,v:Variation):Lock =
  Lock(flow:vec3(1,-1,0),size:metres(v.draw(0,0.021,0.054)),
       radius:metres(0.00015),lift:0.48,crimp:0.17,shade:v.draw(1))

let hide=patch(8,8,proc(u,v:float32):Point[Local]=localPoint(u,v,0))
let fur=bindPelt(hide,4000,57,nap)
let strands=fur.combPelt(hide,bend=vec3(0.24,0,0),steps=4)
strands.validate()
```

Each hair keeps its triangle, barycentric coordinates and comb direction in a local surface frame. Pass the posed mesh with unchanged topology to `combPelt`. The dimensionless bend vector acts most strongly at long tips. The optional drape vector pulls the beard down. Both are expressed in mesh coordinates. Fiber shading gets the dye coordinate, fractional length and random phase in the three varying channels.

## Checks and limits

- [lookout.nim](lookout.nim) samples the ears, muzzle and airflow independently of camera samples. The offscreen scree is an authored cue. The moving nose emits two streams of vapor and two audio sources using the same envelope. Sound arrives after travel time. Previously emitted vapor continues moving independently.
- [verify.py](verify.py) decodes every frame, checks the stone times against the stereo master and checks the breath envelope. It compares the linear and display frames at 71, 0, 43 and 52 against a second render in that order. Regrade saved linear frames with [grade](../sculpt/AUTHORING.md#regrade-a-shot), starting at `agx 0 0.038 0.041 0`.
- The body is built for this neck-up composition. Fiber direction follows the surface with an authored wind and gravity response. Individual hairs have no inertia or strand collisions. The eye uses an aperture and a glossy cap. Neither the shape nor the synthesized breath is a measured reconstruction of a particular animal.
