# Write a new shot

Browse the [task catalog](../../docs/SCULPT.md) before building a new effect. From the repository root, try `./sculpt find feet sliding` then `./sculpt show walk` to see the import, a working example and the test command.

For a development screenplay, start with [One More Morning](../film/SCREENPLAY.md) and `./sculpt show feature`. Use `screenplay` to sequence named scenes under acts, inherit cast styles and cut a shorter review while preserving the original shot clocks.

For a development scene, start with [the director’s script](../cafe/YOU_QUIT.md#direct-the-scene) and `./sculpt show filmmaking`. Use `scene` to combine roles, dialogue, camera changes, synchronized reactions and exact overrides in story order.

For the underlying dialogue tracks, start with [You Quit in story order](../cafe/YOU_QUIT.md#read-the-scene-in-order) and `./sculpt show screenplay`. Use `recordedScene` to let dialogue time the looks, reactions and cuts. Pin a direction to a word, second or frame when needed. See the [short two-person example](../../tests/sculpt/screenplay.nim).

For cameras and effects triggered by the simulation, see [Full Ahead](POWER.md).

For persistent water response, collision events and ice breakup, see [Passage](PASSAGE.md).

For a moving microphone, impact sound, cloth backlighting and adaptive shutter sampling, see [Evening wind](../bell/README.md).

For woven props, rolling collisions, event-time mesh clearance and stereo contact sounds, see [The last orange](../market/README.md).

For a five-finger grasp and a sound that begins between frames, see [First pick](../market/LIFT.md). Find the onset with `contactTick` and position the emitter with `closestSurfaces`.

For large-scale terrain, moving clouds, articulated wings and Doppler shifts from moving emitters, see [Over the pass](../pass/README.md).

For an animal coat, a moving ear and visible breath, see [The lookout](../ridge/README.md). Use `./sculpt show pelt` to find the rest-mesh binding and the comb controls.
For cloth colliding with a thin moving part, run `./sculpt show snag` and see [Crosswind](../ridge/CROSSWIND.md). A second step, `./sculpt show brush`, bends the fur under the cloth.

See [Directing a story beat](STORY.md) for named cues, camera cuts, volumetric lighting, particles and a shared wave field.

Begin with a copy of [starter.nim](starter.nim). Give it a new filename and keep `import sculpt`. No scene registration, project edits or example imports are needed. Use Nim 2.4.4 on Linux with libembree4.so.4, FFmpeg with libx264, ffprobe and Bash. Nim 2.4 rejects a closure that captures the variable of `for s in [-1, 1]` ("cannot be captured as it would violate memory safety"). Start the loop body with `let s = s`.

From the checkout or extracted source archive root, run these commands with a fresh output path.

```sh
cp examples/sculpt/starter.nim /tmp/myshot.nim
WIDTH=640 SPP=3 PASSES=1 bash examples/sculpt/shoot.sh /tmp/myshot.nim /tmp/take01 48 --loop
nim c -r --hints:off -o:/tmp/pick examples/sculpt/pick.nim /tmp/take01/frames/0000 320 180
```

The last argument to the script before `--loop` is the number of frames at 24 fps. Omit `--loop` for a shot with a distinct end. With it, the script renders an extra frame, compares it to frame zero and excludes it from the MP4. The directory holds the executable, PPMs and `shot.mp4`. Adjust `WIDTH` (multiple of 32), `SPP`, `SLICES` and `WORKERS`. Leave passes off for long sequences unless needed.

For an edit, recompile and inspect just the frames around the change. This example re-renders frames 21 through 23 with three shutter slices.

```sh
nim c -d:release --path:src -o:/tmp/review /tmp/myshot.nim
/tmp/review /tmp/revision 21 24 960 4 8 3 --passes
/tmp/pick /tmp/revision/0022 480 270
```

## Watch the movement in clay

```sh
./sculpt clay scene.nim --start 0 --end 96
./sculpt clay examples/underdog/animatic.nim -d:busy -- TRUCK.json GT.json DIR clay 338 492
```

This compiles with the fast compiler and draws the real shapes in grey through the film's cameras, on the processor. The clip is `build/FOLDER_SCENE_clay/clay.mp4`, or `DIR/clay.mp4` for *Underdog*. The [working-mode](../../.agents/skills/working-mode/SKILL.md) skill says when to move on from it.

On a 24-thread desktop, changing *Underdog* and watching its 6.4-second fifth shot again takes about 7 seconds: 2 to compile, 5 to load and draw. The whole 34-second film takes 15. A change that needs a new simulation adds the time that takes.

People take no longer. Changing the walk in `--template character` and watching all 108 frames again takes about 8 seconds, where it used to take 75. Clay leaves out cloth and muscle simulation, face lamps, focus and surface wear, so clothes hang on the posed body without folds. Judge how cloth moves in a playblast or a draft, which still simulate it.

If a film is slow to start, run `gdb` or `perf` on it and look for work that is done one piece at a time, or that the preview never shows. [spread](../../src/sculpt/spread.nim) does independent pieces side by side, and [quickread](../../src/sculpt/quickread.nim) keeps a packed copy of big takes. Together with a faster outline search they took *Underdog* from 17.7 seconds to 2.5 before its first frame, with every frame the same.

## Keep builds fast

Nim reads the whole engine again on one core for every build, about 7 seconds for a scene, even when nothing changed. A fresh `--nimcache` folder also sends every module through the C compiler.

| What you are doing | Use | After an edit to the scene |
| --- | --- | --- |
| Checking and looking | `./sculpt clay`, `inspect`, `scout`, `turntable` | About 2 seconds. They share one incremental build, so the second of them compiles nothing |
| Building a film | `./sculpt build film.nim -o build/film -d:sculptDevelopment -d:animWithGl` | An ordinary build with a kept cache. With nothing changed it takes 0.1 seconds |
| Running a linked test | `./sculpt test <topic>` | The same. The test itself always runs |

- **The incremental compiler** is Nim's own `nim ic`, which is experimental. It cannot build the GPU tracer, so films do not use it. If it breaks on good code, the ordinary compiler takes over for an hour. A Mac always uses the ordinary one, about 8 seconds after an edit on an M1, because Apple's C compiler rejects what `nim ic` writes.
- **Find slow modules.** Time `nim check` on a file that only imports the one you suspect. Import the narrow module, not one that pulls in the cast or the audits.
- **What did not help:** a Nim compiler rebuilt for the processor (9% faster), and one cache shared by all the tests in `check.sh`.
- **Files that C includes.** Nim does not see changes to them. Put a hash of them in the flags of `{.compile.}`, as [gpu_trace.nim](../../src/sculpt/gpu_trace.nim) does.

The caches are in `build/nimcache`. Delete that folder at any time. [test_sculpt_build.py](../../tests/sculpt/test_sculpt_build.py) checks that a build never hands back an old program.

## Block and perform a scene

For a multi-camera scene with persistent objects, start with [Vale’s office](../office/README.md), `./sculpt show staging` and `./sculpt show stage-cast`. Write blocking, gaze, prop ownership and cuts together in `directScene`. Rehearse changes with `./sculpt test staging` before binding the cast. The office example follows one cup between two performers, including a cut away to a moving vehicle. Use `reading` to attach actor dialogue and `contact` to lock a pickup to a recorded word.

Pass `actorProfile(61,Temperament.stern)` as the third argument to `castAt` to give the face and body a common temperament. Use `feels` for a temporary change and `manner` for one lift. See `./sculpt show body-acting` and [the same walk in three temperaments](../office/README.md#rehearse-the-same-walk-in-character).

For a moving pickup, use `Vale.takesAlong broth, glass` to walk to the window and take the mug on the way. Both `walkTo` and `takesAlong` use the actor’s dynamic gait by default. The [reach](../office/README.md#reach-while-walking) adapts to the cup height, arm span and foot support. Use `cutOnGrip broth, fingers, -0.37` after the action to put a close-up just before contact. See `./sculpt show scene-walk` and the [office route](../office/README.md#walking-to-a-mark) for the limits, replay options and a side view.

For a table corner, declare `const aisle = roundPast(deskEnd, along=south)` and use `Vale.takesAlong broth, windowCentre, around=aisle`. Use the same `around=aisle` on a return `walkTo`. The chest leads the turn while the shoes keep their individual contact headings. See [Round the end of a desk](../office/README.md#round-the-end-of-a-desk) for the required space and clearance checks.

Dynamic routes derive hip shift and shoulder rotation from each step. Set an actor's usual response with `style.withStepResponse(stepResponse(counter=0.7))`. In `directScene`, try `Vale.walkTo glass, response=(counter:0.55, lagMs:85)` to quiet the shoulders for one walk. See [Direct weight transfer](../office/README.md#direct-weight-transfer) and `./sculpt test step-response`.

Use the [character system](../../src/sculpt/actorplan.nim) as the design example. A line plus an acting note coordinates many channels. For physical action, the director should be able to specify a destination, a relationship to another actor or prop, a cue and a manner of moving. The set supplies the marks and obstacles. The performer supplies proportions, reach, gait and temperament. The engine resolves the movement between beats.

### What works today

Run `./sculpt show TOPIC` for the import, channel and example, then `./sculpt test TOPIC` for the relevant checks.

| Direction | Start here | What the author still supplies |
| --- | --- | --- |
| Time a glance or response to dialogue | [Story cut](../cafe/you_quit_story.nim), `feature`, `actor-plan`, `ensemble` | Roles, recordings, eye marks and cues |
| Walk with a particular gait | [Crossing](../outskirts/crossing.nim), `walking-intent`, `stride-entry` | The route through the set and the desired arrival |
| Transfer weight, sidestep or settle | [In place](../outskirts/actions.nim), `planted-action` | Foot marks, support changes and timing |
| Reach, take a load, turn and release | [Three views](../outskirts/unified_study.nim), `body-action`, `touch-time` | Planted stance, wrist goals relative to the shoulder, load and phase intervals |
| Walk around a chair and take a cup on a recorded word | [Coffee on cue](../cafe/pickup.nim), `blocking` | Floor route, obstacles, facing, prop centre, casting and cue |

### Coffee on cue

Start with `./sculpt show blocking`. The [acting score](../cafe/pickup.nim) and [player](../cafe/pickup_player.nim) share a single development take. Corin comes around a chair, meets Solt’s eyes, looks down, closes her hand on “warm” and lifts the cup. Vale speaks off camera. Solt follows Corin across the cut. The clip ends with the cup raised. The [retake test](../../tests/sculpt/route_pickup.nim) continues through the set-down and release.

```nim
# line is a RecordedLine with its start on the scene clock.
let grab = styles[who].withGait(manners[who]).planPickup(
  builds[who], aisle, cup, 0, Tick(line.cueSample(onWord("warm"))), [chair])
func motion(t: Tick): WalkBeat = grab.pickupBeat(t)
```

- **Set** — Give the start and intermediate marks in floor metres, Y = 0. Facing is yaw in radians from +Z. `planApproach` accepts a fixed stop. `planPickup` fits the stop from the world centre of a round prop. Author the side to pass on. For named environment marks, see `./sculpt show set-marks`. The camera and performer can share the same `keepOuts`. A blocked route reports the obstacle and a cue too early for the steps fails before dressing.
- **Performer** — Pair the motion with an acting track in `prepareActor`. Use the same fitted style, build and gait. The pickup uses a neutral collar at grip and set-down. Settle breath and lean there, or verify the actual socket against the mark before shooting. The example uses the kinematic track. `pickupLoad` exposes the timed hand force for a separate motor study.
- **Prop** — Draw the hand with `grab.pickupGrip(t)`. Use `grab.propCenter(t, rig.actor.handAnchors(t))` for the prop. The table owns it through finger closure and takes it back before release. The hand uses a 36 mm round socket in actor space. Check the silhouette of a custom vessel and its rim. Arbitrary handles, liquid motion and collisions with the tabletop require separate work.
- **Timing** — `cueSample` uses recorded 48 kHz windows. Use `occurrence=2` for a repeated word and `offset=0.25` to delay it a quarter second. Emit `landing(i)` at `footfall(i)` for steps 1 through `stepCount` and one cup sound at `contact`. Keep sound outside the shutter loop.
- **Checks** — `./sculpt test blocking` changes the mark, performer and timing. It measures both ends of each planted shoe, checks grip and release and resamples across cuts. `KeepOut` checks sampled horizontal discs for hips and shoes. It does not find a route or test a full mesh. Run the garment check before the GPU pass.

For the [prepared You Quit recordings](../cafe/YOU_QUIT.md#gpu-render), point `work` to the folder containing `timing.json` and `voices/`. Use a new output folder for a new take. Set up the same OIDN library path and discrete device as for the café GPU player.

```sh
nim c -d:release --threads:on -d:sculptDevelopment -d:animWithGl -o:/tmp/pickup examples/cafe/pickup.nim
/tmp/pickup "$work/timing.json" "$out" check
/tmp/pickup "$work/timing.json" "$out" proof
/tmp/pickup "$work/timing.json" "$out" film
python3 -B examples/cafe/pickup_sound.py "$work" "$out"
ffmpeg -framerate 24 -i "$out/film/%04d.ppm" -i "$out/rehearsal.wav" \
  -vf 'scale=iw:ih:out_color_matrix=bt709:out_range=tv,setsar=1' \
  -c:v libx264 -crf 16 -pix_fmt yuv420p -colorspace bt709 -color_primaries bt709 \
  -color_trc bt709 -c:a aac -b:a 160k -movflags +faststart "$out/Coffee-on-cue.mp4"
```

The next extension is a handoff between moving performers. Keep the prop on one clock, check both hands through the transfer and use the same contact events across every camera.

## Retime an action without moving its cues

Start with `./sculpt show ramp-score` and `./sculpt test ramp-score`. In a development shot import `sculpt/actionscore`. Give the edit its output frame rate and each beat its duration in frames. A ramp takes the screen duration, source advance and easing length at each end, in that order.

```nim
import sculpt/actionscore
type Lens = enum wide, close
const
  take = actionScore(24):
    shot wide:
      beat approach, 42
      ramp miss, 96, 48, 18
      beat landing, 84
    shot close:
      beat reaction, 36
  plan = take.plan
static:
  doAssert take.miss.frame == 138
  doAssert plan.shotRanges[0].past.frame == 222
```

Here the camera stays wide for all three beats. Change 96 to 120 to add a second at the miss. The landing keeps its source pose and the reaction begins 24 frames later. The ease must be positive, fit twice in the screen span and be shorter than the source span. Both tracks advance by the same amount during a ramp, preserving any earlier offset. Use an ordinary `beat` for independent linear advances or holds.

* At every shutter sample, use `plan.actionAt(t)` for the angle and source and auxiliary ticks. Use `plan.sourceSeconds(t)` for an existing seconds-based trajectory.
* For sound and particle triggers use `plan.actionCue(sourceTick)` once per event. This returns the first 48 kHz output sample that reaches the cue, including a repeated or skipped source tick. Use `screenSeconds` for cues authored in seconds. An out-of-take cue raises an error.
* Use `plan.shotRanges` for half-open render jobs with a new history only when the angle changes. Export `plan.actionManifest` for the encoder and verifier. The manifest describes shot boundaries. For motion between them, sample the plan itself.

See [Eighth Avenue's score](../crossing/sequence.nim) and [rehearsal commands](../crossing/README.md#hold-the-miss). The score changes presentation timing. Keep vehicle dynamics, load transfer and camera paths on the underlying performance clock.

## Direct a chase and its surroundings

Use the [Eighth Avenue stunt](../crossing/stunt.nim) as a development example. Give each system the right clock. A slow-motion edit stretches the audience's view of the action. It should not reduce the load that bends a spring or lifts a leaf.

* **Overlapping mechanisms** — `./sculpt show drive-bank`. Import `sculpt/socketrail`. A constant `driveBank(1, 1.4, 0.5, [1'f32, 2, 1])` schedules three drives between one and 1.4 seconds. Each releases halfway through its predecessor's travel. The middle drive takes twice as long. Sample `bank.cascadeAt(seconds(t), 0, 90)` to drive three local angles. Each entry has a release and seat time for sound. Use the latest seat for the final lock, since a fast follower can finish first.
* **Chassis and wheels** — `./sculpt show suspension`. Import `sculpt/suspension`. Feed `rideAt` a pure function from physical seconds to a `DriveState`. Attach `body` under the vehicle root. Place `axle` immediately underneath it on each wheel branch, before steering and spin. Apply touchdown compression once, in rig metres. Check the dressed tread and splitter against the road.
* **Street debris** — `./sculpt show pass-wake`. Import `sculpt/passwake`. Record world positions with `tracePass` in strictly increasing physical seconds. Start a fresh trail after a time skip. Use `wakeAt` for one item or `scatterStrip` with a constant `wakePatch` for a street. Sample `tumbleAt` at each shutter time. Compare a high pass, a close pass and a stationary control.

## Batch set dressing by finish

Use `./sculpt show finish-batch` and `./sculpt test finish-batch`. Import `sculpt/finishbatch` alongside `sculpt/compose`. Supply an enum-indexed finish array so the compiler checks each material name. The two builder names are local to the block.

```nim
type Stock = enum post, cap
let paint: array[Stock, Finish] = [brushedAluminum(), agedBrass()]
let street = staticSet(art):
  art = batchSet(paint, "rail", box, mountShape):
    let knob = ball(1, 12, 6)
    for i in 0..11:
      box(post, i.float32, 0.5, 0, 0.08, 1, 0.08)
      mountShape(cap, knob, moveBy(i.float32, 1, 0), 0.08, 0.05, 0.08)
```

This emits two meshes for 24 objects. Use `ex.art.placeSet(street)` in the live layer. Pass a rigid pose and three positive sizes separately so normals follow the inverse scale. Grouping preserves UVs and changes local coordinates to the set frame. Keep independently moving or selectable parts, curve geometry, varying data, strain attributes and part-local shaders separate. See [the avenue](../crossing/avenue.nim) for the larger example.

## Choose a render channel

**Use fused Vulkan tracing for GPU renders on Linux.** Build with
`-d:sculptDevelopment -d:animWithGl` and the [Vulkan dependencies](#vulkan-ray-queries).
Call `movie.renderGpuFinal(dir, first, past, device)` for the cinematic 2×
sensor, temporal sampling, HIP denoising and overlapping scene preparation.
A native preset keeps its resolution. Use the production CPU preset for sign-off.
The GPU paths share the same material approximations. Check a matching production frame before signing off on skin, hair or lighting.

On an Apple Silicon Mac the same call and flags use Metal. See [Render on a Mac](#render-on-a-mac).

| What you need to see | Café runner | Engine call for an edit | Channel |
| --- | --- | --- | --- |
| [Default GPU delivery](#vulkan-ray-queries) | No mode on a prepared folder, `--gpu` or `--ray-query` | `renderGpuFinal(...)` | Development |
| Timing, framing, gestures and cuts | `--pipeline` | `renderGpuFinal(..., pipeline=true)` | Development |
| [Adaptive detail](#adaptive-detail-on-the-gpu) with café portrait focus | `--adaptive` | `renderGpuFinal(..., adaptive=true)` | Development |
| [Temporal sampling](#temporal-sampling) with the same focus and sensor | `--uncertainty` | `renderGpuFinal(..., uncertainty=true)` | Development |
| Uniform reference with the same café portrait focus | `--detail` | `renderGpuFinal(..., hero=true)` | Development |
| Hair edges, brows, stubble, eyelids and teeth | `--hero` | `renderGpuFinal(..., hero=true)` | Development |
| Production reference or finished film | `--final` | `renderFinal(..., finalRender())` | Production |

The explicit café comparison modes from `--pipeline` through `--uncertainty`
retain their OpenGL backend. Use `-d:sculptGlOnly` with the corresponding
Nim calls to reproduce them. The older hybrid preview is `--gpu-preview`.

See the [matched close-up comparison](#check-detail-before-a-long-render), [GPU setup](#keep-denoising-and-film-on-the-gpu) and [café commands](../cafe/YOU_QUIT.md#gpu-render).

For a new film shot, use `import sculpt/production`. Compile with `-d:sculptProduction`. The [café runner](../cafe/YOU_QUIT.md#final-render) sets this for `--final`. Run these commands to see the available interfaces and test the boundary.

```sh
./sculpt list --channel production
./sculpt find speech --channel production --json
./sculpt list --channel development
./sculpt test production
```

Production exposes an explicit set of shot controls, including the standard facial reaction, speech, listener and gaze controls. Development covers everything outside that interface, including specialist modules that may have their own tests. Use `import sculpt/development` with `-d:sculptDevelopment` for native sampling, subject refinement or the volumetric cheek study. Other studies can add the specific imports shown by `./sculpt show`. A development build stays in that channel even with full-quality sampling. Give it a separate frame directory.

The [production list](../../src/sculpt/production.api) drives a Nim macro that exports only the named symbols. Each row starts with a catalog topic followed by its public names and any supporting types or functions. To promote a technique, check its linked test and representative moving frames, import its implementation under an alias in [production.nim](../../src/sculpt/production.nim), then add the reviewed names to the list. Update any development-only guards and the boundary test. Run `bash tests/sculpt/check.sh --catalog` and `./sculpt test production`. New topics default to development.

This boundary controls the shot API. Direct low-level imports and edits inside existing functions still need review. Freeze a player and its inputs for long jobs. `renderFinal` records channel, sensor, filter, history and capture settings in `final.json` and rejects mismatched resumes. For a pre-channel snapshot, use the original player or a fresh directory.

## Choose a CPU or GPU renderer

Use `import sculpt/development` for device selection. Build with `-d:sculptDevelopment -d:animWithGl` for a discrete GPU. A single binary can also render the CPU reference. Keep production deliveries on CPU while facial lighting and hair differ.

| Selection | Behavior |
| --- | --- |
| `openRenderer(RenderDevice.cpu)` | Render with Embree. Omitting `usingRenderer` also gives this default. |
| `openRenderer(RenderDevice.gpu, "7900 XTX")` | Trace on the selected hardware. Reject known unsupported effects before tracing. This check does not guarantee matching pixels. |
| `openRenderer(RenderDevice.gpuPreview, "7900 XTX")` | Allow approximations and report them. Older material callbacks run on CPU at pixel centers with vertex samples for secondary rays. |
| `openRenderer(RenderDevice.gpuResident, "7900 XTX")` | Keep the acceleration tree and fitted skin samples on the card. Update geometry and shade projected eyes and paired fibres on the GPU. Skip the CPU centre-ray pass. |
| `openRenderer(RenderDevice.gpuPipeline, "7900 XTX")` | Add shared HIP denoising, temporal stabilization and film on the GPU. Shutter slices are added up on the card. Add `.cinematic` for a 2× sensor. |

Keep the renderer open across the take. The same `usingRenderer` works on `finalRender()` and on `take(...)`. Both share the shot clock, shutter, linear processing and film controls. Use separate directories for each backend. A missing card or software GL device raises an error.

```nim
import sculpt/development

material striations:
  base:
    roughness = 0.45
  paired:
    let bands = 0.5 + 0.5 * sin(42 * u)
    red = 0.1 + 0.3 * bands
    roughness = roughness + 0.1 * noise(5*x, 5*y, z)

proc preview(shot: Composition, directory: string) =
  let renderer = openRenderer(RenderDevice.gpuPreview, "7900 XTX")
  defer: renderer.close()
  let cfg = take(400, 4, 12, height=432).usingRenderer(renderer, hip=true)
  let history = stabilizer()
  for i in 0..<12:
    shot.expose(i, cfg, history=history).writeFrame(directory & "/" & $i)
  echo renderer.deviceName, " ", renderer.lastTiming
```

Use `striations()` as the finish of a mesh. The `paired` block compiles once into native Nim and GLSL for evaluation at each hit. To attach the same program to several finishes, use `dualSurface name:` and `base.withSurface(name)`. Start with an opaque base without sheen or additional callbacks. Use normalized UVs. The GPU packs each coordinate into 16 bits. See [the card test](../../tests/sculpt/dual_surface.nim) and [the tongue material](../../src/sculpt/oral.nim).

The shared subset accepts scalar `let` bindings, arithmetic, `abs`, `sin`, `cos`, `exp`, `sqrt`, `min`, `max`, `clamp`, `ease` and `noise(x,y,z)`. Read local `x,y,z`, world metres `worldX,worldY,worldZ`, `u,v`, `facing` and `pixelSpan`. Write `red,green,blue`, `emitRed,emitGreen,emitBlue`, `roughness`, `metal`, `coat` and `coatRoughness`. Unsupported expressions fail during Nim compilation.

Use local coordinates for patterns that travel with a prop, such as the grain on a moving table. Use world coordinates to carry wear across fixed instances. In [the interior finishes](../../src/sculpt/interior.nim), `rubbedHide` uses `u` to protect the seam of each cushion and world coordinates to vary the wear across the row. A world pattern will slide over a moving mesh.

### Stream animated geometry

Build fixed scenery once outside the exposure callback. In [the café](../cafe/counter.nim), the room, cups and furniture stay put while the cast and steam change every exposure.

```nim
import sculpt/director

let furniture = staticSet(room):
  room.put(root(), "seat", ball(0.35), enamel(vec3(0.3, 0.2, 0.1)))

proc stage(t: Tick): Exposure =
  result = composeShot(t, worldPoint(0, 0, 2), worldPoint(0, 0, 0))
  result.art.placeSet(furniture)
  # Add the actors here.
```

The block uses fixed world transforms and cannot capture local frame state. Treat the shared meshes as read-only. Each placement keeps the original part IDs and rejects name conflicts before adding anything. Keep simulations outside the block. The cast binds the neutral face's UV seams and triangle indices once per detail level. For a custom performer, save `let prepared = role.bindFaceLayout(levels)` and call `role.perform(pose, levels, layout=prepared.layout)` with the same performer and detail.

For a resident take, use `RenderDevice.gpuResident` with `usingRenderer(renderer, hip=true)` in the example above. For incremental uploads use `RenderDevice.gpuPipeline`, or pass `pipeline=true` to `renderGpuFinal` for an edit. Use a fresh directory. The first exposure builds the tree from primitive bounds on the CPU, uploads triangle and strand indices, and bakes fitted skin into a triangular grid in rest coordinates. The GPU builds the world geometry. With hardware rays, pieces that come, go or change connectivity send only themselves and whatever moves along behind them. Changes to sensor height rebuild the whole plan, and so does any change of connectivity with `-d:sculptGlOnly`. Split jobs at cuts and keep one renderer alive across each shot.

On compatible frames the renderer compares geometry with independent snapshots, including in-place edits. It keeps stationary geometry, refreshes view-dependent materials when the eye moves and updates changed pieces. Movement still triggers a refit of the whole tree. Shared film buffers allow partial geometry uploads. With separate readback, camera guides reuse the staging slots and a refit needs a full upload.

Compare `lastTiming.geometryUploadBytes` to `geometryBytes` for positions, normals, curve data and packed attributes. These counters exclude material samples, transforms, the tree and film. Of `streamedPrimitives`, `updatedPrimitives` get rebuilt and `facingPrimitives` need only camera-facing updates. See the [GPU1 benchmark](../cafe/YOU_QUIT.md#persistent-geometry).

The GPU transforms vertices and normals, updates tapered strand bounds and refits the tree bottom up. It interpolates skin at the ray hit, including local bump, coat and scatter. Fitted skin uses neutral strain and a fixed face footprint at the chosen height. Dynamic expression wrinkles, extreme close-ups and strongly shadowed eye metering can differ from the CPU. The eye probe samples light without an occlusion ray. Other legacy callbacks run per vertex. The CPU still poses actors, prepares light and environment data, transfers the image and guides, stabilizes, grades and writes frames.

Use `import sculpt/hit_program` and `hairProgram=fibreProgram(tint)` in `bindCast` for a shader like the one below. The CPU calls the same Nim function. The hardware build lowers its typed expressions and interpolates shaft data at each hit. Use parameters named `p` and `s`, float or Vec3 locals, constant component indices and supported arithmetic, `ease` and `lerp`. See [the principal cast](../outskirts/principals.nim) and [vellus hair](../../src/sculpt/groom.nim). The `fibre tint` material directive accepts a base and one strand shader.

```nim
func tint(p: ShadingPoint, s: var SurfaceResponse) {.raises: [].} =
  let grey = ease(0.37, 0.88, p.varying[0])
  s.dye = s.dye * (0.32 + grey * 1.55)
  s.roughness = 0.53 + 0.13 * p.varying[0]
```

Check `lastTiming` after capture. `primaryMs` should be zero. `callbackVertices` counts remaining host shader work, while `materialVertices` also includes streamed inputs like eyelid clearance. `bakedSamples` drops to zero when `atlasSamples` are reused. `bvhBuildMs` includes host preparation and any new bake. `gpuRefitMs` and `gpuExecMs` are device timers. `totalMs` covers the tracer only. The diction study prints pose and full frame times separately. Shader compilation and the first bake can dominate a short take.

### Match skin, enamel and light

Inside `paired` or `dualSurface`, use `opacity` for straight-through coverage and `sunScatter` for sunlight through a thin sheet. Use `sss` to send a fraction of diffuse energy into a closed mesh. The deep and shallow path lengths are in metres. The shallow fractions are in [0, 1] and split existing energy between the two profiles. Always provide positive deep and shallow lengths for a channel with a nonzero shallow fraction.

```nim
dualSurface layeredWax:
  sss = 0.7
  deepRed = 0.003
  deepGreen = 0.002
  deepBlue = 0.001
  shallowRed = 0.00035
  shallowGreen = 0.00028
  shallowBlue = 0.0002
  shareRed = 0.25
  shareGreen = 0.4
  shareBlue = 0.6
```

Apply the program with `enamel(vec3(0.55, 0.32, 0.19)).withSurface(layeredWax)`. For a working example, see [enamel at the cutting edge](../../src/sculpt/oral.nim) and the [backlit slab comparison](../../tests/sculpt/dual_surface.nim). The hardware checks compare the deep, shallow and mixed profiles against the CPU before denoising.

Call `gpuLimitations(scene.art, scene.light)` for a preflight or read `renderer.approximations` after capture. The renderer supports solar discs, mesh light sampling, thin lenses, layered opacity, RGB scattering and the skin shader’s local reflectance. Older callbacks still use one center sample, with vertex colors and roughness on secondary hits. Watch for differences in hair, defocused edges, layered callback opacity and position-dependent environments. Spectral rendering and multi-element lenses still need the CPU.

For hybrid previews, keep the renderer open across consecutive poses. The CPU updates geometry, attributes and lights for each exposure. It refits the bounds of the existing BVH when possible and rebuilds when the primitive count changes or the estimated traversal cost grows too far. `renderer.lastTiming.refitted` reports which path ran. Timings cover the latest trace, excluding denoising and writing. Use a new directory for the updated GPU transport. Earlier GPU manifests are incompatible.

For the hybrid and resident modes, use `finalRender().usingRenderer(renderer, hip=true)`. The denoiser follows the selected card and is recorded in `final.json`. A per-call `finish` passed to `expose` takes precedence. Omitting `hip` preserves the original sensor filter.

### Keep denoising and film on the GPU

Use the development build on Linux with a discrete Radeon, ROCm HIP, the OIDN HIP module and a driver supporting shared DMA-BUF allocations through GL_EXT_memory_object_fd. The pipeline checks that the selected model has a matching HIP device and verifies all four images before tracing. It stops on a failed import. Use the resident mode in a different folder if sharing is unavailable.

A Linux distribution's OIDN package may lack the HIP module. Put the release in `build/oidn-2.5.1.x86_64.linux/lib` first in `LD_LIBRARY_PATH`. Do not switch to `hip=false, pipeline=false` to get past that error. That denoises on the CPU and took about 3.5 times as long on [Make a Wish](../make_a_wish/README.md). If the shell sets `HIP_VISIBLE_DEVICES=0`, reach the second card with `ROCR_VISIBLE_DEVICES=1 HIP_VISIBLE_DEVICES=0`.

```nim
proc proof(shot: Composition) =
  let renderer = openRenderer(RenderDevice.gpuPipeline, "7900 XT")
  defer: renderer.close()
  let sensor = take(2304, 4, 12, height=960).usingRenderer(renderer)
  let history = stabilizer()
  for n in 0..<4:
    discard shot.expose(n, sensor, history=history)
    echo renderer.lastTiming
```

For an edit use `movie.renderGpuFinal(dir, first, past, "7900 XT", preset, pipeline=true)`. This selects native delivery, includes HIP and records `gpuPipeline/ray-query-v2` on Linux or `gpuPipeline/transport-v5` with `-d:sculptGlOnly`. Shutter slices are added up on the card and `withOverlay` draws before bloom. Custom finish callbacks are rejected. Keep one stabilizer per shot. A cut, gap, reset, changed image size or different history owner starts fresh.

**Frame export.** The built-in GPU pipeline automatically packs display-only
PPM frames on the device during `renderFinal` and `renderGpuFinal`. Denoising,
temporal history, the 2× resolve and the film grade still use floating point.
The final conversion uses byte thresholds generated from the CPU sRGB writer.
`imageReadbackBytes` counts the pixel planes transferred to the host. For
2304×960 output this is 6,635,520 bytes per frame instead of 53,084,160.
The PPM format and resume manifest stay the same.

For a manual frame loop, use `shot.expose(n, sensor, history=history,
displayOnly=true).writeFrame(stem)` only when the file is the sole output.
The packed frame carries dimensions but has no CPU color, label or depth
arrays. Keep the default `expose` for inspection or `passes=true`. Linear
export and regrading retain full precision. A custom pipeline may ignore
the optional destination and return its ordinary image.

All development GPU paths now use an eight-bin surface area heuristic
throughout the geometry tree. This costs more on the first frame but can
reduce the number of boxes and primitives a ray visits on every frame.
The renderer reuses the split decisions while refitting bounds for
animation. Compare `bvhBuildMs` at each cut, then `gpuExecMs` and
whole-frame time over the shot. The order of equal-distance hits can
change, so start a new take for v5. See the
[café comparison](../cafe/YOU_QUIT.md#full-depth-geometry-splits).

#### Vulkan ray queries

For a scene player, select `let preset = gpuDeliveryPreset(preview)` once, with `preview` false unless the author requests `--preview`. Bind the cast with that preset and pass it unchanged to `renderGpuFinal` for every frame range. The default follows `finalRender()` and enables the cinematic sensor and temporal sampling on the default Linux GPU build. Preview uses 960 × 400 native at four samples. For individual stills, start a one-frame edit at the desired tick. The separate `renderGpuSurvey` path always selects native sampling. See the [office player](../office/README.md#rehearse-and-render).

Linux builds with `-d:sculptDevelopment -d:animWithGl` use Vulkan by
default for resident and pipeline tracing. `-d:sculptRayQuery` remains
available as an explicit selection. To build without Vulkan or shaderc,
use `-d:sculptGlOnly` instead. The two flags are mutually exclusive. The scene, generated materials,
camera and sampling policy stay in Nim. Ordinary GL previews and CPU
delivery stay on their existing paths. Use a fresh output and check for
`gpuPipeline/ray-query-v2` or `gpuResident/ray-query-v2` in the manifest.
Existing frozen players keep their own transport and history.

Add `-d:sculptGpuDeform` to try `gpuPipeline/ray-query-v3` in a fresh
folder. Run `bash tests/sculpt/check.sh --gpu-deform "7900 XT" --hip`
to test attachment and release. Pipeline v3 binds stubble once per cast face. At every pose the GPU reads
the three supporting vertices and normals to construct each tapered curve.
Nim lowers the same `shapeStrand` procedure used by the CPU. Check
`residentStrands` in GPU timing for attached follicles and
`geometryUploadBytes` for actual transfer volume. A face without a matching
neutral binding uses CPU curves. CPU film, direct resident previews and
custom tracers still receive fully expanded curves.

The cast also caches subdivision connectivity and neutral coat panel
coordinates. For a custom cage, call `bindSubdivision(cage, levels)` once,
then `plan.refinePositions(cage.vertices)` and `plan.posedMesh(points)`
per pose. Apply tissue offsets between the two calls. Rebind if
`plan.matchesSubdivision(cage)` fails after changes to winding, creases,
UVs or rest attributes. The GPU still receives posed head vertices and
normals. This path does not move tissue simulation onto the device.

See the [café test](../cafe/YOU_QUIT.md#hardware-ray-queries).

The build needs a C++17 compiler, Vulkan headers and loader, and shaderc
headers and `libshaderc_shared`. The selected EGL device needs external
memory objects and FD import. Its UUID must match a discrete Vulkan 1.2
device with buffer addresses, acceleration structures, deferred host
operations, external memory FD export, DMA-BUF import and ray queries.
Pipeline delivery needs the existing HIP and OIDN setup. A missing
device or failed handoff stops the render.
Run `bash tests/sculpt/check.sh --gpu "7900 XT" --hip` to exercise the
default. Use `--ray-query` for explicit Vulkan or `--gl-only` for GL.

GL updates the pose and shading buffers. Vulkan reuses unchanged groups
of triangles or hair bounds and rebuilds groups with moving geometry.
Hair still uses the analytic strand intersection inside each candidate
bound. Opaque shadow rays can stop at the first blocker. Transmissive
surfaces retain ordered visibility tests.

GL writes into Vulkan allocations for geometry, camera, materials and
other trace inputs. Vulkan writes colour, albedo and normals directly to
the three OIDN images through DMA-BUF. GL reads the same guides and
updates the shared history map. These handoffs still synchronize.
Display-only PPM exports return packed RGB. Ordinary exposures also
return depth and IDs.

With adaptive lens sampling, a first pass traces the centre rays and
queues each 4×8 tile once. The shading pass starts with the two higher
sample tiers. `priorityTiles` plus `standardTiles` must cover the sensor,
including partial tiles. The queue reuses the acceleration build scratch
for vertex packing. Pixel coordinates determine the random sequence.
The default keeps individual bounces on the same invocation.

For profiling, add `-d:sculptWavefront` to the development ray-query
build with CPU-expanded strands. Use a separate output folder. The
`wavefront-v1` identity isolates the entire build, including exposures
that use fused shading. With adaptive or temporal sampling, a stratified
pupil and a four-sample cap, each sample uses three GPU passes.

| Timing inside `rayShadeMs` | Work |
| --- | --- |
| `rayPrimaryMs` | Intersect the jittered camera ray with the first surface. |
| `rayLightingMs` | Evaluate that material, shadow rays, direct light and the first scattering event. |
| `rayContinueMs` | Trace remaining bounces and coverage layers, accumulate guides and resolve the sample. |

Shadow rays run with the lighting calculation at each hit. The experiment
does not compact active rays into a separate shadow queue. Timings include
the barrier before each pass. Other sample caps and unqueued exposures
retain fused shading and report zero for these three fields.
Run `bash tests/sculpt/check.sh --wavefront "7900 XT" --hip` on the selected
device. See the [café comparison](../cafe/YOU_QUIT.md#split-ray-experiment)
before choosing a path for a render.

Add `-d:sculptCompactRays` to that wavefront build for the experimental
`wavefront-v2` path. The lighting pass resolves finished samples immediately.
It appends the original lane index for each path with another bounce or
another visible camera layer. A Vulkan indirect dispatch consumes the list
without reading its length back to the CPU. The queue is rebuilt for every
sample round in every band. Later bounces stay together in that dispatch.

Compare `continuationRays` with `colourSamples` to see how many samples
survived the first hit. `continuationGroups * 32` counts launched lanes,
including padding. Compare `rayContinueMs` and overall `gpuExecMs` too.
Skipped samples in the old shader already returned early. Both queue
counters are zero on the fused fallback. Test with
`bash tests/sculpt/check.sh --compact-rays "7900 XT" --hip`.

With temporal sampling, the tracer also measures within-pixel variance
of direct sun and emitter contributions across lens samples. The finish
pass averages this over valid history pairs. On moving geometric edges,
low spread allows a larger temporal error before giving up rays, while
high spread keeps more edges at full quality. A single sample gives no
variance estimate. Hair, skin and settled surfaces keep their existing
rules. Check `lightProtectedPixels` and `lightDonorPixels` for the changes
relative to temporal sampling alone. The controller exempts up to 1%
of the current frame's sample count from pressure increases when noisy
edges retain rays. This allowance does not change the per-pixel cap.

Compare `rebuiltGroups` with `rayGroups`. Check `rayBuildMs` for GPU
packing and acceleration builds. The Vulkan compiler optimizes the
generated SPIR-V before driver compilation. Rebuild the player to pick up
the optimization. The `gpuExecMs` total has two parts.

- `rayClassifyMs` measures centre rays, sample selection and tile queue
  construction. It is zero for a single-pass trace.
- `rayShadeMs` covers the remaining trace dispatches and image handoff.
  This includes material evaluation, shadow rays and scattering.

The two times come from the same GPU submission. Compare them with the
[café measurements](../cafe/YOU_QUIT.md#ray-tracing-profile).
Also check `hostWorkMs` for time spent preparing the next pose.
Compare elapsed render times too, especially on short shots with a cold
shader cache.

#### Shader cache and denoising

New Vulkan players reuse optimized SPIR-V across processes. The cache
stores generated shader source and bytecode in a private
`sculpt-spirv-v1` directory under `$XDG_CACHE_HOME` or `~/.cache`.
Set `SCULPT_SHADER_CACHE` to an absolute directory to isolate a project,
or to `off` to disable disk reuse. A missing or unwritable cache falls
back to compilation. Each shader can use either of two slots in a pair.
The cache still has 256 slots. It prefers an empty slot, then replaces
the older entry atomically. A hit
requires the complete source, stage defines, compiler settings and
compiler library stamp to match. Damaged entries are rebuilt.

Look at the first frame of each shot. `shaderCacheHits` counts disk
hits, `shaderCompiles` counts shaderc invocations and `shaderSetupMs`
includes creating the Vulkan pipelines. All three are zero when the
same pipelines remain live. A different set of materials can generate
different shaders even with the same camera. Driver caching is separate.

For shared HIP denoising, the Vulkan renderer checks the selected
device's local memory budget when opening or resizing the filter.
For a sensor estimated to need 2–3 GiB of filter memory, it requests
3072 MB if at least 9 GiB is available. This allows the 4608×1920 café
sensor to run in one tile. The HDR input, albedo and normal guides,
filter quality and processing order stay the same.

If the budget is unavailable or too small, or the larger filter runs
out of memory at commit, the renderer uses OIDN's own budget. Set
`SCULPT_HIP_MEMORY=default` to force that behavior. `hipBudgetMB` is
the request (zero for the default), not an allocation measurement.
Use `OIDN_VERBOSE=3` to inspect actual tiling and memory. See the
[paired GPU1 runs](../cafe/YOU_QUIT.md#shader-cache-and-denoising).

#### Overlap animation and single-GPU tracing

Fresh GPU pipeline and Hero edits overlap work by default. During the last trace bands of frame N the host writes the preceding image and composes frame N+1. The GL context stays on its original thread. HIP denoising, history and film still finish in order, with at most one future pose and one pending image. The queue drains at each cut. A resumed shot replays from its cut and writes only missing or damaged frames.

Keep the shot callback self-contained. It may run before the preceding image is on disk. For a callback that needs that file or uses the same GL context, pass `overlap=false` to `renderGpuFinal`. Use separate outputs for timing. Single-frame renders and individual `expose` calls have no lookahead. The CPU production preset remains synchronous.

`hostWorkMs` counts host work inside the GPU submission interval. It can overlap `gpuExecMs`. Compare wall time over an entire range, including startup and the final write. The [single-card café measurements](../cafe/YOU_QUIT.md#ray-workgroups) cover workgroup size, traversal and scheduling. New GPU builds use 4×8 groups for tracing automatically. Each invocation still processes a full sensor pixel. The film and denoising passes still see the whole image. For a fair comparison, keep the costume fixed and verify the uncompressed frames before encoding.

Mesh-bound `groomEyebrows` now indexes the current posed surface for each actor on both render paths. It preserves triangle order, the exact intersection test and the SDF fallback. Use `indexed=false` on a direct groom call for an exhaustive reference.

For close-ups, use `take(2304, 4, 12, height=960).cinematic.usingRenderer(renderer)` or `movie.renderGpuFinal(dir, first, past, "7900 XT", finalRender(), hero=true)`. The latter selects the pipeline automatically. Supply a cinematic preset and a fresh folder. A native preset is rejected. Four samples on the 4608 × 1920 sensor give 16 colour samples per 2304 × 960 delivery pixel. This is a development path with the resident material approximations.

Tracing runs in bounded bands using absolute pixel coordinates and the same per-pixel seeds. The image stays whole through HIP filtering and temporal stabilization. The GPU averages each 2 × 2 footprint in linear light, then applies glow, tone mapping and grain at delivery resolution. IDs use majority coverage with ties broken by nearest foreground depth, then scan order. Linear files and depth/ID passes retain delivery dimensions. The larger sensor uses four times the image and history storage. The usual limit of 16,777,216 sensor pixels applies before resolve.

The tracer and HIP denoiser share colour, albedo, normal and filtered images. Motion reprojection, clipping, detail recovery, glow and grading run on the card. The CPU still composes the scene, poses actors, evaluates legacy vertex shaders, matches piece transforms, and receives the finished image, depth and IDs. A requested `.lin` also transfers the stabilized linear result before film. Resident material approximations still apply.

Use elapsed frame time to compare modes. `gpuExecMs` measures tracing alone. `hipMs` and `finishMs` describe the integrated filter and finishing passes. `historyReused` indicates a continuous stream. Each pixel still has to pass visibility and colour checks. Allow for the initial tree build, network and shader setup.

### Render on a Mac

Run `tools/setup_mac.sh` once. It checks each download and keeps everything in `build/mac`. Then build with the usual `-d:sculptDevelopment -d:animWithGl`. Leave off `-d:sculptRayQuery`, `-d:sculptGlOnly` and `-d:sculptGpuDeform`, which choose between Linux paths.

- **Which GPU.** A Mac has one, so a film that names a Radeon uses the Mac's instead. The denoiser runs on it too, where Linux uses HIP.
- **First run.** Each shader is translated to Metal once and kept in `~/Library/Caches/nim-animation/metal`.
- **The picture.** Noise is drawn from the same numbers, so frames match Linux closely but not byte for byte. Finish a film on the machine that started it.
- **Speed.** An M1 takes about 15 seconds for a 1680 × 720 frame of *Switchback* at 12 samples. `SCULPT_METAL_LOG=1` prints the time of each GPU job.
- **Checking a change.** Run [gpu_film.nim](../../tests/sculpt/gpu_film.nim) on both machines with a folder to keep the frames, then compare the folders with [gpu_film_same.py](../../tests/sculpt/gpu_film_same.py).

Tested on an M1 with macOS 26.

### Cache stationary set materials

For a static triangle mesh with expensive procedural shading, add `stationary` to the material as in [the café finishes](../../src/sculpt/interior.nim).

```nim
material brushedPanel:
  stationary
  base:
    roughness = 0.4
  surface:
    roughness = 0.4 + 0.08 * sin(local[0] * 90)
```

This opts into the shared pipeline's vertex cache. Nim requires a side-effect-free shader and rejects time, tick, facing, glow, layers and custom finish hooks. Use only immutable spatial inputs. Sheen, emission, extra pigment or dermis callbacks and oversized allocations use live sampling. The first frame bakes both sides. Each subsequent refit selects the side facing the camera on the GPU. Changes to the geometry, normals, UVs, varying data, transform or finish bypass that piece's cache. Check `stationaryVertices` for reuse and `callbackVertices` for remaining work.

### Run the hardware checks

The optional HIP filter needs an [Open Image Denoise](https://www.openimagedenoise.org/downloads.html) build with the HIP module. The commands below use the extracted Linux 2.5.1 archive under `build/`. Omit `--hip` to keep CPU denoising in the diction study. The study uses a prepared You Quit work directory with timing and voice files.

```sh
./sculpt test dual-surface
./sculpt test render-device
(
  export LD_LIBRARY_PATH="$PWD/build/oidn-2.5.1.x86_64.linux/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
  bash tests/sculpt/check.sh --gpu "7900 XTX" --hip
  nim c --threads:on -d:release -d:sculptDevelopment -d:animWithGl --path:src \
    -o:/tmp/device-study examples/cafe/diction_study.nim
  /tmp/device-study "$WORK" /tmp/corin-cpu 4 677 689 1 --linear
  /tmp/device-study "$WORK" /tmp/corin-gpu 4 677 689 1 --linear "--gpu=7900 XT" --hip
  /tmp/device-study "$WORK" /tmp/corin-resident 4 677 689 1 --linear "--gpu=7900 XT" --hip --resident
)
```

## Deliver a final render

Start with the [preset picker](#choose-a-render-channel). If a rehearsal looks soft, [check the same frames in Hero](#check-detail-before-a-long-render) before changing the actor, lens or materials.

For a mesh-lit `Composition` or a multi-camera `Edit`, use the same preset for the cast and for the render. Install Open Image Denoise 2. Run `./sculpt show final-render` for the [café example](../cafe/YOU_QUIT.md#final-render).

```nim
import sculpt/production

const preset = finalRender()
let faces = preset.prepareCast(principals) # once, before building shots with faces
# Build movie from those shots. Omit prepareCast for scenes without actors.
movie.renderFinal("delivery/frames", 0, 48, preset, resume=true)
```

The default delivers 2304 × 960 at 24 fps. To keep a different aspect ratio, frame rate, shutter or slice count, use `const preset = take(960, height=540).finalRender`. It doubles each delivery dimension, uses at least four samples per sensor pixel and applies `cinematic` at twice the delivery dimensions before linear resolve. The sensor must fit the limits below. Lens, focus, lighting and grade remain in the shot. `prepareCast` returns level-two actors with matching eyelids, tissue, hair and stubble, leaving the preview cast intact.

Pass a half-open frame range. Declare camera changes with `cut` so history resets. The renderer skips finished shots on resume and replays earlier frames of a partial shot from its cut to rebuild temporal history. Use one writer per directory. Only resume an unchanged scene. The settings in `final.json` guard against incompatible capture settings but cannot identify changes to scene code or assets. Start a new directory after edits. Worker count can change.

### Hold portrait focus through a push

In development shots, call `holdFocus` in place of `photograph`. Pass the current
eye depth, opening eye depth and closest planned depth along the camera axis,
all in metres. Use the delivery height even when the sensor is supersampled.

```nim
import sculpt/development

const detail = focusBand(metres(0.12), eyePx=0.40, rearPx=1.20)
var shot = composeShot(Tick(0), worldPoint(0,0,1.34), worldPoint(0,0,0))
shot.holdFocus(lens(75,18,8), metres(1.34), metres(1.34), metres(1.19), 960, detail)
```

The default `portraitBand` uses those same geometric blur diameters. The
engine holds the opening projection, chooses one pupil for the planned move
and shifts focus only when needed to cover the band. A closer approach
can shrink the pupil further. These limits describe thin-lens defocus.
Sampling, denoising and encoding still affect visible detail. Use
`photograph` for deliberate focus breathing or a rack. See the
[café comparison](../cafe/YOU_QUIT.md#keep-hair-readable-in-motion).

### Adaptive detail on the GPU

Compile with `-d:sculptDevelopment -d:animWithGl`. With the HIP denoiser
configured, an edit can opt in with one flag. The shot still owns focus.

```nim
import sculpt/finalrender
movie.renderGpuFinal(dir, first, past, "7900 XT", adaptive=true)
```

This keeps the full 2× sensor, denoising, temporal history and film resolve.
Each 4×8 sensor tile reuses the centre rays already traced for depth and IDs.
At the default four samples, smooth tiles trace one colour ray per site,
skin and scattering materials get at least two, and detected fibres,
partial coverage, per-hit materials and depth, normal or piece boundaries
get four. That gives 4, 8 or 16 colour samples per delivered pixel. In the
cheapest tier the four sites share a rotation and cover different quadrants
of the lens. Pinhole and unstratified shots keep uniform sampling.

The classifier can miss subpixel details between probes and fine texture
on flat surfaces. Compare moving highlights and background noise with
`hero=true` in a separate directory, starting at the same cut. The manifest
records `adaptive-detail-v1` and the maximum sample count. GPU timing logs
report sensor sites per tier in `samplePixels` and actual colour rays in
`colourSamples`, excluding centre probes and secondary bounces. See
`./sculpt show adaptive-detail` and the [café commands](../cafe/YOU_QUIT.md#keep-hair-readable-in-motion).

### Temporal sampling

For moving shots with shimmering reflections, opt in with
`movie.renderGpuFinal(dir, first, past, "7900 XT", uncertainty=true)`.
Use the same development build and HIP setup as adaptive detail. No
material tags or shot-specific masks are needed.

The GPU measures relative RGB changes between each reconstructed sensor
sample and its motion-compensated history before clipping, sharpening
and film grain. It stores the RMS change and valid coverage per 4×8 tile
on the card. A decaying peak keeps the response from switching off
immediately. The next frame checks surface ID and depth at the tile
origin before using the estimate. This is a one-frame prediction at the
same screen tile. Fast movement can outrun it.

Smooth tiles with strong errors can borrow rays. Moving geometric edges
with low error and good history can drop to the middle tier. Settled
pixels sit out the vote unless their radiance changes enough to matter.
This avoids introducing shimmer by changing the ray count on a still
surface. Skin keeps at least its
middle tier and identified fibres, partial coverage and per-hit materials
keep full sampling. Variable tiers share a nested lens sequence. This can
change pixel values even with equal sample counts. A cut, seek, reset or
resize clears feedback. Render in sequence from the cut to judge motion.

Compare `addedSamples` and `savedSamples` with `colourSamples` in GPU
timings. `budgetPressure` raises the next frame's thresholds when more
rays were spent than saved. The target is the spatial sampler's ray count.
Actual time depends on the materials hit and can vary by frame.
`temporal-uncertainty-v1` identifies this mode in the manifest. See
`./sculpt show temporal-sampling` and the motion comparison below.

### Stabilize background detail

Both the default Vulkan and OpenGL pipelines use the lens, focus
distance and axial depth for every shot. No object tags or extra setting
are needed. With a stratified thin lens, the GPU estimates each surface's
blur radius in delivery pixels. It pools nearby linear samples with similar
defocus, adjusts history clipping to the projected pupil, and fades detail
recovery outside focus. A focus change of 0.75 pixel in signed blur radius
rejects that pixel's history. The normal depth and object checks still apply.

For glossy triangles the tracer also estimates how far normals turn within
the lens footprint. It broadens unresolved reflections on the base and
clear coat using the same roughness for lighting and ray sampling. This
approximation can soften small highlights. Focused surfaces, flat normals
and curve primitives skip this adjustment. Native, Hero and adaptive GPU
pipeline deliveries share the fix. CPU production is unchanged.

Use [flicker.py](../../benchmarks/photoreal/flicker.py) with NumPy and
OpenCV to compare two PPM folders or two MP4s. Pick a textured, rigid
region at roughly one depth. Use frame numbers local to each input and
stay inside a single shot. For the café machine in matching film folders:

```sh
python3 benchmarks/photoreal/flicker.py before/film after/film 1312 1409 --rect 8 315 432 315
python3 benchmarks/photoreal/flicker.py before/film after/film 1191 1248 --rect 5 0 572 435 --translation
```

The tool estimates camera motion on the reference and applies the same
transforms to both clips. For a repetitive pattern like the café awning,
use `--translation` only if there is negligible zoom or rotation. The
tool reports the median RMS difference from the
motion-aligned neighbouring frames' midpoint, gradient strength and mean
brightness. Inspect all three and watch the clip. Blur can reduce the
first number, and genuine reflections can move independently of geometry.
See `./sculpt show lens-stability`.

### Faster delivery for dialogue

This is a development option. Compile with `-d:sculptDevelopment` and import `sculpt/development`.

Use `finalRender().nativeDelivery()` for the same output dimensions, cast detail and history at a lower sampling cost. This mode traces one ray per output pixel, runs the guided denoiser at output size and skips the 2× sensor. It can soften individual hair strands and add noise in defocused backgrounds. Check actual moving frames against the standard preset at the same frame numbers.

With a thin lens, set `photograph(..., samplePupilOnce=true)` for depth of field. After setting the lens, call `shot.refineSubject(eyeMark, metres(0.126))` for each visible head. Each call projects a camera-facing disc. The one-sample renderer traces a 2×2 subpixel grid in the union of the discs. The first ray supplies IDs and depth. Multisample takes and multi-element lenses ignore these marks. Keep the edge outside important features and use a fresh output directory after changing marks. See [You Quit](../cafe/YOU_QUIT.md#faster-render).

For a custom linear filter, `cfg.nativeFiltered(myFilter)` and `cfg.supersampled(myFilter)` replace one another. Both run once per frame before temporal history.

## Preserve fine detail in a close-up

### Check detail before a long render

Start at a camera cut. Render the same short range with the native pipeline and Hero, keeping the camera, focus, lighting, cast and grade fixed. Inspect the source PPMs at 100% through a blink or head turn. Compare the hairline, eyelids and stubble, then check the decoded MP4 against the same source frame. If only the export loses detail, review the encoder settings first.

In the café test, Hero preserved more individual curls and stubble than raising native sampling to 16. Both spent 16 colour samples per output pixel. Hero spread those samples over a 2 × 2 grid, denoised and stabilized at the larger size, then averaged in linear light. All three runs delivered 2304 × 960.

| GPU preset | Sensor | Samples per sensor pixel | Samples per output pixel | Median seconds per warm frame |
| --- | --- | ---: | ---: | ---: |
| Pipeline | 2304 × 960 | 4 | 4 | 1.72 |
| Pipeline with `SCULPT_SPP=16` | 2304 × 960 | 16 | 16 | 6.54 |
| Hero | 4608 × 1920 | 4 | 16 | 4.89 |

These are measured frame times for Tovin’s close-up on one Radeon RX 7900 XTX. Each run covered frames 121–126. The median excludes startup at frame 121 and includes posing and writing the frame. Hero took about 25% less time than native 16 on this shot. The default four-sample pipeline remained fastest. Use a short test on your own shot to estimate render time.

Open the three crops at full size · [Run the same comparison](../cafe/YOU_QUIT.md#gpu-render)

### Set up a cinematic take

For mesh-lit shots and edits, import `sculpt/denoise` on a machine with Open Image Denoise 2. Add `.cinematic` to the take. Use a constant to check the dimensions at compile time.

```nim
import sculpt/[director, denoise]

const closeup = take(544, 24, 20, height=652).cinematic
expose(shot, 0, closeup, linearPath="0000.lin").writeFrame("0000", passes=true)
```

The shutter integrates at 1088 × 1304 and the denoiser runs once per frame at that size. Each group of four pixels contributes its mean linear radiance to one output pixel. The cache, bloom, halation, grain and display transform use 544 × 652. For picking, each block uses the most frequent middle-slice ID and the nearest depth for that ID. Ties prefer the nearest hit over background. A plate may match either size. At delivery size its pixels cover whole blocks.

Budget four times the camera samples at fixed samples per pixel. The internal capture must fit the renderer's 16,777,216-pixel limit, with neither axis over 16,384. This allows 1920 × 1080 delivery. The spatial filter has no frame history. Inspect moving highlights at playback speed.

For a custom high-resolution filter, use `cfg.supersampled(myFinish)`. An explicit `finish=` on `expose` replaces the preset filter. Call `image.denoise(guides)` inside that callback if needed. See the [salon comparison](../outskirts/SALON.md#render-the-comparisons) and run `./sculpt test cinematic` to compare against a separate full-size exposure.

## Stabilize fine detail in motion

Keep one `stabilizer()` per independent sequence. Render frames in increasing order. The same code accepts a composition or a multi-camera `Edit`.

```nim
import sculpt/[effects, denoise]

const closeup = take(544, 24, 20, height=652).cinematic
let history = stabilizer()
for f in 0..<48:
  expose(shot, f, closeup, history=history).writeFrame("take-" & $f)
```

Each exposure snapshots the camera and named mounts at the middle shutter sample. After the spatial filter, the engine projects hits into the preceding frame and checks individual subpixel taps against surface identity, expected depth, normal direction and albedo. It limits reuse when the colour changes quickly. The history holds linear sensor pixels before downsampling and film. Untracked background pixels come from the current frame.

Edits start fresh at each cut. A seek, repeated frame or change of capture dimensions also starts fresh. Call `history.reset()` when changing an actor, shot or look independently of an edit. For a matching mid-shot restart, replay the preceding frames from the cut. Parallel jobs need independent histories. The default `maxHistory=5` caps the effective averaging weight. This is a recursive filter, so five frames of warm-up can still differ from a continuous render.

Keep piece names stable across frames. The motion estimate follows each piece's transform. Local strand bending and facial deformation rely on rejection of mismatched history. Check eyelids, highlights and flyaways in motion. For a raw, noisy signal before OIDN, the separate low-level `accumulateTemporal` API keeps its own history. Use one temporal pass per exposure.

## Regrade a shot

Set `KEEP_LINEAR=1` when running `shoot.sh` or pass `--linear` to a compiled `film()` shot or edit. This saves RGB after the shutter and any custom finish, before bloom and film. To use the same path in a custom renderer, call `expose(shot, frame, cfg, linearPath = "0000.lin")` as in [Over the pass](../pass/summit.nim). Each LIN1 file stores three 32-bit floats per pixel plus a 12-byte header. Alpha is discarded. Use `--passes` alongside `--linear` for depth, IDs and source metadata.

For example, after running the [weather comparison](../pass/README.md), develop those cached frames into a fresh directory.

```sh
nim c --path:src -d:release --nimcache:/tmp/grade-cache -o:/tmp/grade examples/sculpt/grade.nim
/tmp/grade /tmp/fresh-look punchy 0 0.035 0 0 /tmp/pass-weather/cloud/*.lin
```

After the output directory, supply the film (`aces`, `agx` or `punchy`), relative exposure in stops, bloom, halation and grain. Use numeric frame names for repeatable grain. Keep the original settings to reproduce the render with the same renderer version. A different lens, focus, light direction, animation or material needs a fresh render.

## Authoring contract

Write one procedure of type `proc(t: Tick): Exposure`. Initialize its camera with `result = composeShot(t, eye, target, degrees(35))`. Assemble pieces under `result.art`, set `result.light` and call `when isMainModule: film(myShot)`. Use the supplied tick for every moving attribute. Sampling can run out of order, including negative times at the beginning of an exposure. The clock runs at 48,000 ticks per second.

| Need | Starting point | Details |
|---|---|---|
| Camera, lens and shutter | [director](../../src/sculpt/director.nim) | `take` supports an explicit height, rational frame rate and shutter angle. `expose(shot, frame, cfg, linearOutput = true)` retains floating point HDR for a custom post pass. |
| Named reusable parts | [assembly](../../src/sculpt/api.nim) | A component can receive `var Sculpture` and a parent `Mount`. Use `child` to scope it. Reuse the same immutable mesh with different finishes and placements. |
| Timed changes | [motion](../../src/sculpt/motion.nim) | A `const track(cue(...), ...)` checks order at compile time. Use seconds and a common value type, such as Degrees or Point[World]. Interpolation belongs to the outgoing cue. Values clamp outside the range. |
| Path motion | [Switchyard](switchyard.nim) | `rail` samples Catmull-Rom curves. `travel` takes a fraction of approximate arc length. Closed paths wrap. `follow` aligns local +Z to the tangent and applies bank. Choose an up direction away from the tangent. |
| Procedural repetition | [Pelagia](pelagia.nim) | `scatter` and `draw` use a seed, index and channel. Adding one channel leaves the others unchanged. Use `tile` to address signed grid cells in shaders. |
| Filaments and ribbons | [forms](../../src/sculpt/forms.nim) | `trail` samples the position history of a moving point. Feed it to `sweep` for a tube, or to `skin` for an arbitrary changing section. Use an explicit reference axis for stable animation. Avoid stationary or reversing segments. |
| Cloth, cables and contact | [Dynamics guide](DYNAMICS.md) | Build one system, pin or connect points, sample the shot tick and inspect per-frame strain. |
| Mesh area lights and multi-lobe GI | [Programmatic naturalism](NATURALISM.md) | Use `meshLights(bounces = 2)` for MIS area lighting, glossy/clearcoat reflections and diffuse GI bounces. |
| Declarative physical materials | [surface](../../src/sculpt/surface.nim) | Use the `material` macro (`base`, `field`, `surface`, auto-synthesized `relief`, and physical `layer` modes `blend`/`wet`/`wear`/`dust`/`patina`/`emission`) for compile-time-checked zero-allocation shaders. See [Wetstone](wetstone.nim). |
| Custom material response | [studio](../../src/sculpt/studio.nim) | `enamel(...).coated(shader = myShader)` reads world position, material-space `local` position, normal, view direction, `worldToLocal`, facing, UV and tick. Mutate `dye`, `emission`, `opacity`, `roughness`, `metal`, `coat`, `coatRoughness` and `normal`. |
| Implicit geometry | [Confluence](confluence.nim) | Compose differentiable volumes and extract a bounded surface. [Bridge](../../src/sculpt/bridge.nim) supports the additional field graph and indexed mesh types. |

### Check contact before rendering

Import [sculpt/contacts](../../src/sculpt/contacts.nim) in a test or review driver.
Use exact part paths from the frame inventory. The second frame bound is exclusive.
This example checks that the pen stays on the page while writing and lifts away.

```nim
import std/json
import sculpt/contacts
import ../outskirts/essay

let checks = macroLens.auditContacts([
  touches("/pen/iridium", "/essay", 18, 60, metres(0.00001)),
  clears("/pen/iridium", "/essay", 64, 96, metres(0.001))
], take(slices=4))
for check in checks:
  doAssert check.passed, $check.toJson
```

Run the [complete example](../outskirts/contacts_check.nim) from the repository root.
It emits one JSON record per rule and exits nonzero on failure. The test suite
also injects a two-millimetre lift at a single shutter sample.

```sh
build=$(mktemp -d)
nim c -d:release --path:src --nimcache:"$build/cache" -o:"$build/check" examples/outskirts/contacts_check.nim
"$build/check" > "$build/contacts.jsonl"
bash tests/sculpt/check.sh --contacts
```

Pass a `Composition` or an `Edit` and the same `Take` used to render. A
`proc(frame: int): Take` can supply a varying shutter schedule. Rules sharing
a sample evaluate the shot once. Camera selection follows the nominal frame
time for an `Edit`. A composition that branches on time internally remains
responsible for its own cuts. Missing parts, curve geometry, bad time stamps
and invalid rules raise `ValueError`.

On failure, inspect `firstFailure` and `worst`. Each gives the frame, zero-based
shutter slice, 48 kHz tick, surface gap in metres, closest points in world space,
triangle indices and source spans where available. `touches` limits the largest
gap and `clears` requires a positive minimum gap.

Distance is unsigned. Crossing surfaces have zero gap and count as touching.
Use a dedicated constraint for penetration depth, solid containment, or contact
at a specific point. Motion between sampled times is unchecked. Keep visual
review for staging, hidden contacts and the appearance of weight.

### Inspect and repair

With `--passes`, each PPM has three adjacent files. The JSON manifest maps labels to stable part paths, source spans and visible pixel counts. The .ids and .depth planes are row-major little-endian uint32 and float32. The pick tool reads top-left pixel coordinates and reports view depth in metres. Label zero indicates background. The label denotes the first nonzero-coverage surface on the central spatial ray of the middle shutter slice (later middle for even counts). A translucent shell can hide other labels. Match part paths across frames because numerical labels follow insertion order. Use `assembly` for source spans, or pass an explicit span to `put`.

Inspect the opening, fastest action and ending as rendered. Check silhouettes, clipping, contacts, reflections and temporal continuity. Semantic passes diagnose a shot but cannot judge its quality. Perturb timing or a control point and verify that dependent geometry follows.

### Reproduce the two independent studies

```sh
WIDTH=1920 SPP=9 SLICES=3 bash examples/sculpt/shoot.sh examples/sculpt/pelagia.nim sea 144 --loop
WIDTH=1280 SPP=6 SLICES=3 bash examples/sculpt/shoot.sh examples/sculpt/switchyard.nim city 96 --loop
nim c -r -d:release -o:/tmp/direction tests/sculpt/direction.nim
```

Pelagia uses a cyclic contraction curve, a moving camera, transported sections, a directional water background and distance attenuation. The filaments are procedural. Switchyard uses one closed route for guide rails, stations, vehicles, visible trails and building clearance. The camera and vehicle trajectories are authored. Both share a CPU studio. Layered opacity is straight-through coverage with a default cap of 12 intersections. Shadow and reflection rays approximate partially transparent surfaces as opaque. Haze blends toward the directional background, with no multiple scattering or refractive light transport.
