# Recognition

Tovin looks up at a signal, draws a short breath, holds it and tries to hide his fear. The film cast, target marks, camera, grade and moving light come from Portlight. This alternate performance leaves the original take available for comparison.

## Direction

```nim
import sculpt/embodiment

let signal = recognize(Tick(22400)).holdBreath(0.52).suppressFear(0.78)
```

The tick starts the response on the 48 kHz clock. A hold is in seconds and restraint runs from 0 to 1. The shot supplies the object of attention and the gaze choreography. The cue starts an authored reaction to that event. Evaluate `signal.respond(t)` at any tick. Pass that result, a base expression, head pose and eye midpoint to `directBody`. Mount the jacket at the returned collar pose. Pass the body pose and world target to `addReaction`. See recognition.nim for the complete example.

## Model and limits

- The head transform acts as the rigid skull frame. A second hinge adds a small opening on top of the base lip action. The chin, lower dental arch and tongue follow it. The upper teeth stay fixed in the skull frame.
- Five passes spread muscle pulls through the welded control cage. An upper and lower lobe approximate cheek pad redistribution. A separate three-pass relaxation softens the outer cheek contour. This is a surface approximation and does not enforce conservation of tissue volume.
- A radial correction guides lid points over the rotating corneal cap. A full blink has a clearance check. This is a soft constraint, so inspect grazing angles and extreme gaze separately.
- The base of the neck blends toward the moving collar. The throat and side tendons have local displacement. The jacket follows a rigid shoulder transform. There is no rib cage or fabric simulation in this shot.
- CPU ray hits carry compression and stretch separately from neutral skin coordinates. Motion changes the tint, roughness and wrinkle contrast through the existing strain model. The solver is calibrated to the adult film rig. Other proportions need visual checks.

## Rebuild

Use the dependencies in TOVIN.md. From the repository or extracted source root run the following.

```sh
nim c -d:release --path:src -o:recognition examples/outskirts/recognition.nim
./recognition live 704 24 22 $(seq 0 47)
./recognition close 1280 64 15 40
ffmpeg -framerate 24 -i live/%04d.ppm -frames:v 48 -c:v libx264 -crf 11 -pix_fmt yuv420p -movflags +faststart Recognition.mp4
nim c -d:release --path:src -o:portlight examples/outskirts/portlight.nim
./portlight baseline 704 24 22 shutter $(seq 0 47)
ffmpeg -framerate 24 -i baseline/%04d.ppm -framerate 24 -i live/%04d.ppm -filter_complex "[0:v]crop=480:396:52:0[a];[1:v]crop=480:396:52:0[b];[a][b]hstack=shortest=1" -frames:v 48 -c:v libx264 -crf 11 -pix_fmt yuv420p -movflags +faststart Recognition-comparison.mp4
nim c -r -d:release --path:src tests/sculpt/embodiment.nim
nim c -r -d:release --path:src examples/outskirts/measure_reaction.nim
```

Read the comparison from left to right. Check frames 0, 11, 16, 27, 40 and 47 for the initial glance, blink, intake, hold, release and settling. The measurement script selects regions once on the original opening frame, follows the same vertex IDs and reports the median of each vertex's largest distance from that take's opening position. It excludes rigid head motion. These numbers measure movement, not perceived realism.
