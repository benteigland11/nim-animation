# Particle dynamics in a shot

Build a system once, outside the shot callback. The solver takes local points and offsets in metres, masses in kilograms, and times on the 48,000 tick clock. The same system can hold multiple panels, cables and hand-built linkages. The camera, renderer, frame rate and material callbacks do not advance it.

## A suspended cable

Save this as a standalone Nim file and render with [shoot.sh](shoot.sh). Set up the anchors once. Each shutter sample gets the state at its own tick.

```nim
import sculpt

var model: System
let cable = model.strand(28, proc(u: float32): Point[Local] =
  localPoint(3*u-1.5, 0.37-1.6*u*(1-u), 0))
model.pin(cable.node(0))
model.pin(cable.node(28))
model.setMass(cable.node(14), 0.06)
let physics = model.simulate(settings(stepTicks=100, iterations=15))

proc shot(t: Tick): Exposure =
  result = composeShot(t, worldPoint(0,0,4), worldPoint(0,0,0))
  let frame = result.art.solve("cable", physics)
  let wire = sweep(cable.curveAt(frame), 0.012, 84, 8)
  let location = frame.position(cable.node(14))
  let brass = enamel(vec3(0.9,0.52,0.15), metal=0.88)
  assembly result.art, root():
    part "wire", wire, brass
    part "weight", ball(0.085), brass, translation[Local,Local](location.rawVec3)

when isMainModule: film(shot)
```

## Building a system

| Tool | Use |
|---|---|
| `particle`, `connect`, `limitSpan` | Add a particle with initial velocity, link a pair by rest distance, or keep two points within a maximum separation. A tether can go slack. |
| `strand` | Sample a local curve at equal parameter intervals. `curveAt` interpolates the solved points. Use `sweep` or `skin` to give the result a cross-section. |
| `cloth` | Sample a parametric surface. Cell counts C and R produce (C+1) × (R+1) nodes. The model creates warp, weft, diagonal and two-hop links. `meshAt` keeps UVs. `pointAt` follows a location on the actual mesh triangles. |
| `fabric` | Simulate an indexed mesh, for example a patch or a mesh from [the interchange adapter](../../src/sculpt/bridge.nim). Mass follows triangle area. Indices define connectivity. Split UV seams can open unless explicitly joined. Duplicate triangles and edges shared by more than two triangles are rejected. |
| `drapeOver` | Start a fitted fabric at posed positions, retaining the rest pattern. Supply a moving contact surface in matching vertex order. |
| `pin`, `setMass` | Fix an anchor to the rest position, supply a time-dependent local point, or change the mass of a free particle. An anchor always wins over a collider. |
| `airflow` | Return an air velocity in metres per second from a local point and a tick. Pressure uses the triangle's area, normal and velocity relative to the air. Cables have no aerodynamic area. |
| `ground`, `sphereCollider` | Add an infinite plane or a static or animated sphere. For cloth use a collision radius slightly larger than the visible radius to leave room for the triangles between nodes. |
| `simulate`, `sample`, `diagnose` | Freeze the model and evaluate positions and velocities at arbitrary ticks. A model edit needs a fresh simulation. Keep handles with the system that created them. |
| `art.solve` | Sample the sculpture tick and add named diagnostics to the middle shutter slice in the JSON manifest when rendering with `--passes`. Direct `sim.sample(t)` is available for headless work. |

See [contact.nim](contact.nim) for a single system with pleated cloth, two connected cords, weighted tips, moving contact and wind. Its sphere follows an authored path. The sphere pushes the fabric, and the cloth, stitching and hanging cords move in response.

To start midway through a performance, pass the rest pattern as the third argument to `model.cloth(cols, rows, pattern, initial=pose, drift=velocity)`. The optional callbacks take the same normalized UVs as the pattern. Return a local point for the pose and a local direction in metres per second for the velocity. The links retain their original lengths. See [Gossamer](../market/GOSSAMER.md) for a finer second pass tethered to a moving guide.

## Moving body contact

Build the undeformed garment with `fabric`. Supply one starting point for each material vertex and call `system.drapeOver(cloth, body, initial)` before freezing the simulation. The pure `SurfaceTrack` callback must return one body point for every cloth vertex at any requested tick. Use the same local frame and outward winding as the pattern. Include actor travel in the track and in the pins for it to affect inertia. Give the disk cache a new motion revision when changing the body callback.

Each step derives area-weighted normals from the moving body. Free nodes can slide along the corresponding tangent plane, with a minimum normal clearance and a maximum distance to the support point. Friction opposes motion relative to the moving surface. Pins take priority. Fractional shutter samples reproject against the exact pose at the requested tick. Penetration diagnostics measure the local planes at the sampled nodes. A coarse grid can miss collisions between samples or with remote parts of the body.

For a second layer, pass `lining` to `drapeOver` with one particle ID from the underlying cloth per outer vertex. Build and register the inner fabric first. The outside layer slides on the current positions of the inner layer and inherits its relative motion through friction. The supplied body track still defines the local normal. This is one-way contact. The outside layer cannot compress the lining into the body. See [the two collar bands](../../src/sculpt/collars.nim) for an open outer pattern covering a subset of a closed inner pattern.

See [the coat solver](../../src/sculpt/tailoring.nim), [the turn study](../outskirts/drape.nim) and `./sculpt test cloth-body`.

## Two-way contact

Use `responseNode(mass, stiffness, damping)` to add a gravity-balanced displacement to a prescribed target. Use kg, N/m and N·s/m. Positions start at zero in the parent frame. The spring returns to zero with backward Euler integration. World obstacles ignore these relative coordinates.

`reactiveSphere(cloth, centre, radius, driver)` adds the driver's displacement to the supplied path and only tests triangles in that fabric. A zero path lets an ordinary particle on a different panel drive the sphere directly. For a fingertip, add a second particle with `tip` and a `leverage` from 0 to 1. The inverse masses of the triangle corners, driver and weighted tip determine how the normal and friction corrections split. Pinned corners remain fixed.

For a moving support, call `followPanel(cloth, driver, weights, limits)` after `drapeOver`. Supply one displacement weight and travel limit in metres per material vertex. Use a constant weight around each ring. Links across different weights measure their reference length on the moving guide, so a bent elbow can change its inner and outer spans. Links within a ring keep the cut's rest lengths. The support receives the reaction from the panel through the same weights. This is a guided approximation to a fitted garment. Strain is relative to the transported reference.

See [Solt's reach](../outskirts/reach.nim) and run `./sculpt test spring-contact` for an isolated momentum check, moving support, release and rewind.

## Joint torque

Use `hingeNode(hingeDrive(inertia, stiffness, damping, lower, upper), target)` for a bounded angular drive. All values are SI, with angles relative to bind in radians. Supply proximal-to-distal `HingeAxis` records to `hingedSphere` with a moving, length-preserving base transform, a pad centre in bind space, a radius and a wrist particle. Each record has a unit axis, a pivot and a shared hinge particle. Rigidly reflect the base for the opposite hand.

The [portable actuator](../../cg/modeling_hinge_drive_nim/src/hinge_drive_lib.nim) integrates a damped restoring torque with backward Euler. Each contacting pad moves through the chain's finite rotations. The derivative of its position with respect to each angle is the axis crossed with the moment arm, transformed through the ancestors. The contact solve includes the square of each normal lever divided by its inertia in the inverse mass. It applies signed moments from the normal and friction corrections, then enforces anatomical stops. Axes have separate effective inertias. Contacts couple the joints to each other and the cloth.

`hingeSample` reports radians, radians per second, the current motor torque and the effective contact torque over the last step in N m. Sample on solver ticks for contact history. Fractional samples interpolate that history. The contact estimate accounts for angular correction remaining after the stops. Include every target and mount callback change in the cache motion revision. See [the hand rig](../../src/sculpt/fingerdrive.nim) and `./sculpt test hinge`.

For fitted fabric, the optional `reserve` map in `followPanel` preserves a fraction of shortening on links across support rings. The local allowance is bounded at 18% of guide span before weighting. A positive `stretchLimit` makes structural constraints tighten beyond that relative extension. The finite iteration solve can leave residual stretch. Verify the result with `diagnose` and with a same-grid control.

## Narrow moving obstacles

Use `model.faceSphere(path, metres(radius), friction)` when the tip of an object can fit between cloth particles. Each active triangle gets a closest point and three barycentric weights. The solver distributes displacement by weight and inverse mass, preserving pinned vertices. Friction limits tangential slip relative to the moving obstacle. The existing `sphereCollider` uses a swept vertex test and remains useful for ropes and fast particle impacts.

Face contact is discrete. Keep relative travel per solver step much smaller than the radius. Test the resulting geometry through the exposure using `closestSurfaces`, especially for a chain of spheres or a tightly folded sheet. A proxy can miss the actual silhouette. Check `sim.faceHits(frame)` for the obstacle index, triangle, point, normal, barycentric weights, particles and signed gap in metres. Use one pass over solver ticks for sound. [Crosswind](../ridge/CROSSWIND.md) shows the full process.

### Sound for brief contacts

A constraint can move a triangle away from an obstacle before the solver finishes the step. The final pose alone can miss the strike. To collect these events, run one forward pass from the origin to an inclusive step boundary.

```nim
for frame, corrections in sim.faceSteps(lastTick):
  for hit in corrections:
    echo int64(frame.time), " ", hit.obstacle, " ", hit.point.rawVec3
```

The origin has an empty list. Each subsequent list contains the first active projection for each sphere that applied a correction during that step, in solver order. The contact point lies on the sphere. The negative gap describes the trial position immediately before projection. It is a solver diagnostic and does not measure penetration of the rendered surface.

A sustained contact can appear on many steps. Group collision spheres by physical object and emit one cue at onset. Use `faceHits` to measure continued sliding on the settled surface. The iterator reruns fixed steps without moving the sampling cursor or replacing checkpoints. Work counters include the replay. Avoid calling it per frame or from the shutter callback. See [Leeward](../market/LEEWARD.md) for a comparison against the flight without the animal.

## Layers of cloth

Use `./sculpt show folds` to find the working example. Call `model.selfContact(metres(0.0025), friction=0.18)` before `simulate`. The first argument requests 2.5 mm between the middle surfaces of different layers. Choose a distance smaller than the local mesh spacing and start with separated faces. The setting applies to all cloth in this system, including separate panels. It defaults to off.

A spatial tree finds nearby triangle pairs that share no vertex. Each step tracks the previous closest points in material coordinates, preserves their order along the separating normal and caps the tangential correction by friction times normal correction. Fully pinned faces also support individual corners of a moving triangle. The solver redistributes corrections by inverse mass.

Use `sim.foldContacts(frame,metres(0.004))` to query the posed geometry within 4 mm. It returns the two face indices, midpoint, measured gap in metres and tangential speed in metres per second. A disabled system returns no pairs. A proximity query can include separated layers. [Crosswind](../ridge/crosswind.nim) applies a tighter threshold before using speed for sound. Query both simulation steps and shutter times for clearance. Reduce the step and recheck if folds move quickly or a layer collapses. The requested gap is a solver target. Discrete contact can miss crossings between samples, and faces sharing a vertex are excluded.

## Replaying and diagnosing

The distance solver uses the accumulated multiplier update in [Macklin, Müller and Chentanez, XPBD, equation 18](https://mmacklin.com/xpbd.pdf). Each step starts with fresh multipliers. Increasing compliance softens a link. Constraint order alternates forward and backward by iteration. Damping is exponential per second. Friction removes a fraction of tangential relative velocity per contact step.

Sampling a time between fixed steps linearly interpolates position and velocity, samples kinematic targets at the requested time and reprojects penetrations. The interpolated state never feeds back. Samples before the start hold the initial pose. Use a negative start for pre-roll. A cursor can seek backward, restoring the latest retained earlier checkpoint. The origin is always retained. Use a separate simulation per concurrent worker.

`sim.enableCache(directory, motionRevision)` opts into disk checkpoints before the first sample. It uses the existing engine cache store with integrity verification and atomic writes. Its key includes ordered geometry, mass, link parameters, obstacles, solver source, settings, start, Nim version, build profile and target. **Include every change to callback code, captured parameters, external driver data and nonstandard build options in the revision.** The example embeds its source as a conservative revision. Keep callback inputs immutable. Corrupt entries are discarded and replayed. Memory retention is bounded by `maxCheckpoints`, including the origin. Disk entries persist. A seek checks up to four previous checkpoint boundaries on disk, then integrates from the best available state. Bitwise reproducibility applies to the same executable, settings and inputs.

Use `sim.stats` for replay costs. The JSON `dynamics` array records per-system settings, node and contact counts, speed, pin error, penetration, worst link and peak strain grouped by link kind. Strain is a fraction of rest length. Compression of a bending link is expected when a section folds. Contacts count particle–collider and face–sphere pairs within 10 micrometres. The renderer option `light.shadeReflections = true` samples procedural pigments at secondary hits so patterns follow the material in reflections.

## Reproduction

From the project root with a fresh output directory, run

```sh
bash tests/sculpt/check.sh --physics
bash tests/sculpt/check.sh
SCULPT_CACHE=/tmp/contact-cache WIDTH=1920 SPP=9 WORKERS=16 SLICES=3 \
  bash examples/sculpt/shoot.sh examples/sculpt/contact.nim proof 96
SCULPT_CACHE=/tmp/contact-cache proof/render proof/passes 37 38 1920 9 16 3 --passes
```

The first command requires Nim and a C compiler. The full suite also uses the Embree 4 runtime. Movie creation uses FFmpeg and ffprobe. The contact test is a four-second take with a distinct ending. For numeric results and cache timing, run `nim c -d:release -r -o:/tmp/replay tests/sculpt/replay.nim`.

## Limits

- Distance links approximate bending. There is no calibrated material or angular shell model. Substep size, mass, resolution and iterations affect residual stretch.
- A sweep tests a sphere's relative linear motion during prediction. Constraint projection, interpolation and triangles between particles can still pass through thin obstacles. Rigid-body reaction, tearing and remeshing are unsupported.
- Stay in one local coordinate frame per simulation. Model transforms applied at render time do not create inertial forces. This solver runs serially on CPU. It has no GPU dependency.
