# First pick

A customer reaches across a mountain fruit stall, closes their hand around an orange and lifts it into the light. This is a 72-frame insert at 24 fps, 1152 × 648 with 48 kHz stereo sound. It shares the set in [produce.nim](produce.nim) with [The last orange](README.md) and uses the shirt and sweater geometry from [Records](../outskirts/RECORDS.md).

## Render

Use the same [dependencies](README.md#rebuild) as the earlier stall shot and a fresh output directory.

```sh
bash examples/market/render.sh /tmp/first-pick lift
./sculpt test grasp
./sculpt test touch-time
```

Play `lift.mp4` with sound. Examine `review.png` and the full-size frames in the same directory. The 72 linear RGB and 8-bit display frames together take about 769 MiB. To make another print from the linear buffers, start with [grade](../sculpt/AUTHORING.md#regrade-a-shot) and `agx 0 0.039 0.04 0`.

For a preflight or matched comparison, run only the following commands.

```sh
nim c --path:src -d:release --nimcache:/tmp/lift-cache -o:/tmp/lift examples/market/lift.nim
/tmp/lift /tmp/hand --inspect
python3 -B examples/market/lift_sound.py /tmp/hand
/tmp/lift /tmp/hand 1152 10 0 23 24 31 47 71
PLAIN_MARKET=1 /tmp/lift /tmp/plain 1152 10 31 71
```

The plain pass keeps the light, camera, motion and main meshes fixed. It uses the base cast skin, plain cloth and the earlier oak. The finished pass adds worn skin, nail edges, stitches, wool fibers, cuts in the counter and tiny bits of debris. Inspect the wrist silhouette and finger joints at frames 31 and 71. At small sizes denoising can soften the individual strands.

## Reuse the grip

See [lift.nim](lift.nim) for the full mounts and the example below for the grip alone. Both the fruit and socket are poses under the same parent. The socket origin aims for the center of the sphere. The hand extends along +Y and bends toward +Z. Reflect X for the opposite hand. Keep the socket orthonormal apart from this reflection.

```nim
import sculpt/grasp

proc hold(art:var Sculpture, socket,fruit:Pose, closure:float32) =
  let offset=apply(inverse(socket).value,Point[Local](fruit.translationPart))
  let r=metres(0.036)
  let hand=ballGrip(closure,r,offset=offset.rawVec3)
  art.addHand(root().child("buyer",socket*ballSocket(r)),hand,wornSkin())
```

- Use a radius of 34–38 mm. Start with an open hand and pass the current center offset during approach. Increase closure from 0 to 1 as the palm settles. Move the hand and fruit together after closing. The preset staggers the fingers and adjusts pinky rotation for larger spheres. It rejects poses requiring more than 5 mm of soft pad displacement.
- The grip uses a fitted hand, a spherical collision proxy and an authored trajectory. There is no weight transfer solver, deforming fruit or automatic release under load. Projection acts on skin vertices. Triangles can locally overlap the uneven peel. The cuff follows the wrist and has no independent cloth dynamics.
- Use `contactTick` with a bracket containing one approach from separation to contact. It bisects the gap on the 48 kHz clock. A cut, bounce or brief release inside the bracket invalidates this assumption. `closestSurfaces` gives both points in world coordinates for a positional emitter. Record the event once, outside the shutter loop.
- `--inspect` uses the full 1152-pixel take. It records the preceding tick, contact tick and every shutter sample. After the fingers close, it follows fixed skin vertices within 10 µm of the nominal sphere in the fruit's rotating frame. This detects sliding even if the unsigned triangle gap stays zero.
- The sound starts with a damped contact on fruit resting on wood. The cuff's speed drives a rustle and the finger closure rate drives friction after contact. The effective pad mass is an estimate. The [verifier](verify.py) checks source and encoded frames, the motion log, mesh contact, relative slip, sound travel and the encoded waveform against the stereo master.
