# The last bell

[The machine](../examples/cafe/chime.nim) specifies a ramp, two marbles, eleven
dominoes and a gong on a fixed hinge. Gravity releases the red marble. Each
transfer of momentum comes from [nim-physics](https://github.com/benteigland11/nim-physics).
[The player](../examples/cafe/chime_player.nim) supplies the art, six camera
angles, lighting and sound cues. All angles share one six-second simulation.
The film shows the first five seconds at 60% speed.

## Run the rehearsal

From the repository root, use `./sculpt show rigid-replay` and
`./sculpt test rigid-replay` to check the authoring and replay API offline.
With the local `build/rigid/bake` executable, the physics rehearsal needs only
the regular Sculpt compiler and Python 3.

```sh
out=$(mktemp -d)
nim c -r -d:release --nimcache:"$out/plan-cache" -o:"$out/plan" \
  examples/cafe/chime.nim "$out/plan.json"
build/rigid/bake "$out/plan.json" "$out/take.json"
python3 physics/check.py "$out/plan.json" build/rigid/bake
```

For a fresh checkout build the baker first. Use a local checkout containing
the [pinned commit](revision) or clone the repository. Only the committed
src and cg trees are compiled. It builds with the same Nim 2.4.4 as Sculpt.
Set `NIM_PHYSICS_COMPILER` only to try a different compiler.

```sh
git clone https://github.com/benteigland11/nim-physics.git build/nim-physics
bash physics/build.sh build/nim-physics build/rigid
```

## Author another take

```nim
import sculpt/rigid

const scene = rigidPlan(Tick(96000), r):
  r.rigidBox("table", vec3(0,-0.025,0), vec3(2,0.05,1))
  r.rigidBall("bead", vec3(0,0.3,0), radius=0.025, mass=0.059, rebound=0.45)

scene.writePlan("plan.json")
```

- The plain API starts with `rigidScene`. The template validates a const plan
  at compile time. Give each body a unique name. Use full box dimensions,
  metres, kilograms, m/s and axis-angle rotation vectors in radians. Y is up.
  Mass zero fixes a body. A hinge joins a fixed or moving support to a dynamic load.
- Run the baker once. Open the JSON with `scene.readRigid("take.json")`.
  Keep the plan, take and pin together. Rebuild after changing any physics
  input. The reader rejects mismatched recipes, pins and incomplete poses.
  Cameras, lights and materials can change independently.
- At each shutter time, mount the mesh with `take.rigidPose("bead",t)`.
  Position is linear and rotation uses shortest-arc SLERP. The default
  step spans 200 audio ticks at 48 kHz. Raise the rate for very quick spins.
  A spin exceeding half a turn per step is ambiguous.
- Iterate `take.rigidHits` once when scoring sound. Times mark the end of
  the simulation step containing the contact. Use the same time map for
  both sound and image. Debounce repeated impulses per pair when appropriate.
- Shapes are collision proxies. In this film the circular gong uses a thin
  box. The decorative fittings and posts have no collision geometry. A hinge
  disables contact between the two connected bodies. JSON suits small
  rehearsals. The writer stores every body at every step, including static
  ones, and the plan is limited to two million body samples.

## Fighters with muscles

`build.sh` also builds `build/rigid/ragdoll`, an active ragdoll simulator on the
same pinned solver. [ragdoll.nim](../src/sculpt/ragdoll.nim) writes its plans and
runs it. Pass `ragdoll` or `bake` as the fourth argument to build only one.
`./sculpt test ragdoll` bakes takes and checks that a fighter can stand, that a limp
thirty tonnes hands back under 2% of its energy when dropped, that a tackle in the air
keeps its momentum, and that a frail knee tears while the other one holds. Without the simulator it tests the reader only.

- Bodies are boxes fitted to the dressed machine, on pins with stops. Bodies of one
  machine never collide with each other.
- Muscles are servos with a torque and speed limit. A hit from outside loosens them.
- Grips are clutches. They slip past `hold` newtons and never weld two bodies.
- A joint with a `hold` breaks past it, from 1/25 s into the take. What comes off loses its
  muscles and no longer carries or balances its owner.
- The road is a height field that sinks under load, so weight digs in and ploughs.
  The recorded gouges break the visible road.
- Armour slides at about 0.27 against 1.15 for soles. Higher values stop a thrown body dead.

## A car on real tyres

`build.sh` also builds `build/rigid/drive`: nim-physics' four-wheel vehicle, with a driver who
can only turn the wheel and press the pedals. [roadcar.nim](../src/sculpt/roadcar.nim) writes
its plans and runs it. Pass `drive` as the fourth argument to build only this one.
`./sculpt test roadcar` checks launches, stops, corners, a slide backwards, an about turn and a J-turn in reverse.

nim-physics settles a parked car with a damping force added on top of tyre friction, without a
limit. Below walking pace, spinning wheels then grip several times harder than the tyre can.
`drive.nim` turns it down with `vDamp = 0.01`.

## Render and inspect

Use the development GPU runtime, the OIDN shared libraries on the loader
path, NumPy, SoundFile and FFmpeg. Use a fresh destination for each render.

```sh
nim c --threads:on -d:release -d:sculptDevelopment -d:animWithGl \
  --nimcache:"$out/render-cache" -o:"$out/player" examples/cafe/chime_player.nim
export SCULPT_GPU="7900 XTX" SCULPT_HIP=1 SCULPT_RESIDENT=1
"$out/player" "$out/take.json" proof "$out/stills"
"$out/player" "$out/take.json" film "$out/movie"
bash examples/cafe/chime_review.sh "$out/movie"
```

Inspect frames 0, 40, 74, 98, 112, 170 and 199. The starter reaches the
first tile, the last tile releases the second marble and the gong swings
back for lighter contacts. The output is `The-last-bell.mp4`.

## Powered hinges and mirrored assemblies

[Kestrel](../examples/cafe/scout_bot.nim) opens a compact instrument pod
into a robot on a test stand, then folds it shut. Seven driven joints include
a pair of tips hinged to moving wings. Its central body stays fixed. The
[renderer](../examples/cafe/scout_bot_player.nim) measures angular speed in
each parent’s frame so a carried motor can stay quiet.

Use `./sculpt show powered-hinge`. Within a `const rigidPlan`, author the
positive-X side once. This example assumes an existing body called `core`
and a plan of at least one second.

```nim
mirroredRig(side):
  r.panel(side, "core", "wing", vec3(0.116,0.194,0), vec3(0.032,0.193,0.135),
    vec3(0.116,0.296,0), vec3(0,0,1), 0.13)
  r.driveHinge(side.sided("wing"), Tick(0), Tick(48000), 95, 2.8)
```

The template expands the declarations for each side. `panel` mirrors the
center, pivot and rotation axis across X. Supply an explicit parent name.
Use `side.sided("wing")` as the parent for a matching tip. For an asymmetric
part call `rigidBox`, `hingeAt` and `driveHinge` directly.

- Motor cues target absolute angles in degrees relative to the starting
  pose. Keep them strictly between −180 and 180. The servo holds zero
  before the first cue and the previous target between cues.
- Declare cues in time order per joint. The start and end are 48 kHz
  ticks on simulation boundaries. The torque cap is in N m and the response
  frequency in Hz. The target eases smoothly. Measure the resulting motion
  under load. Motors can lag or stall.
- Nim checks names, hinge references, cue ranges and overlap in a constant
  plan. The physics solver still runs at bake time. Collision proxies omit
  trim and the decorative stand. Check the actual rendered clearances too.

Rebuild the baker with the command above if it predates powered hinges.
Run from the repository root. The same GPU and audio requirements apply.

```sh
out=$(mktemp -d)
SCULPT_BAKER="$PWD/build/rigid/bake" ./sculpt test powered-hinge
nim c -r -d:release --nimcache:"$out/plan-cache" -o:"$out/plan" \
  examples/cafe/scout_bot.nim "$out/plan.json"
build/rigid/bake "$out/plan.json" "$out/take.json"
nim c --threads:on -d:release -d:sculptDevelopment -d:animWithGl \
  --nimcache:"$out/render-cache" -o:"$out/player" examples/cafe/scout_bot_player.nim
"$out/player" "$out/take.json" film "$out/movie"
bash examples/cafe/scout_bot_review.sh "$out/movie"
```

The test exercises plan validation offline. With the baker present it also
checks repeatability, left/right symmetry at every step, return within 2 mm
and reduced shoulder torque. Inspect frames 0, 24, 56, 72, 94, 138 and 167
of `Kestrel.mp4`. Use the unpowered Last Bell rehearsal below to check
compatibility with older plans.

## Test a different revision

Build against a local Git ref without replacing the pinned executable.
Use a checkout that contains both commits.

```sh
repo=build/nim-physics
candidate=$(git -C "$repo" rev-parse HEAD)
bash physics/build.sh "$repo" build/rigid "$candidate"
python3 physics/check.py "$out/plan.json" build/rigid/bake \
  --candidate "build/rigid/candidate-$candidate"
```

Choose a candidate distinct from the pin. The check measures median simulation
CPU time over three runs, requires byte-identical repeats per build, verifies
the ordered chain and hinge swing, and removes the starter to check for
spontaneous motion. It reports differences across builds and flags any
changed impact stream or substantial pose drift. Timing is advisory. Inspect
changes before editing `physics/revision`, rebuilding both binaries and
baking a new take. Nothing follows upstream automatically.
