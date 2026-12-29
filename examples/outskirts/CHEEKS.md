# Volumetric cheek motion

[Corin, Tovin and Vale](cheek_study.nim) follow one direction function. They turn during a blink, stop, smile, then relax. Watch the cheek just below the eye when the head stops at frame 12. At frame 30 the smile has lifted the pad. By frame 59 the tissue has settled again.

## Use on another face

Import `sculpt/cheeks`. Supply a fitted `CastFace` and a direction function with the signature `func attention(role: Performer, t: Tick): ActingPose`. Bake once per actor before rendering. During exposure, pass the baked take to the head mount at each shutter sample.

```nim
let baked = actor.cheekPerformance(attention, Tick(-2000), Tick(120000))

proc shot(t: Tick): Exposure =
  result = portraitStage(t, -1, true)
  result.art.addCheeks(root(), baked, t)
```

Nim builds the tetrahedron connectivity at compile time. The template checks the interval and binds the actor to the direction function. For dynamic intervals or an existing single-argument `ActingTrack`, call `actor.bakeCheeks(track, first, last)` directly. The fit uses landmarks from each side of the face when baking.

- Include a neutral lead-in and cover the full shutter interval. The first sample starts at rest. The direction function must handle one 200-tick step before the start and the final step rounded up to the next solver sample.
- Keep head motion in the acting track. The solver sees motion relative to the shoulders. Moving only the parent mount leaves the pads unloaded.
- Adjust `cheekMaterial` for a different performance. Setting both `liftMm=0` and `skinDrive=0` isolates inertia. With deep lift alone disabled, loads from the surface can still move the pad. Disabling `addCheeks` with `enabled=false` preserves the primary face pose and removes the simulated displacement. Both passes suppress the previous cheek lag and recoil estimate.
- Read `cheekStats(t)` from the take for volume ratios and node travel. Between solver samples both offsets and reported statistics are interpolated. Use exact 200-tick steps from the start when checking volume bounds.

## What moves

Each cheek has 75 nodes and 192 tetrahedra. A deep layer follows a prescribed pull driven by the smile, eye narrowing, mouth corners and bracing. Two free layers respond to acceleration and elastic forces. The [XPBD solver](../../cg/modeling_tetra_elasticity_nim/src/tetra_elasticity_lib.nim) constrains edge lengths and signed cell volumes at 240 Hz. Skin vertices sample the exposed triangles through a mask that tapers near the eyelids, nose, mouth and jaw. The rig applies this before subdivision and strain shading.

### Coupling the face

Every call to `addCheeks` includes the lower eyelids, nasolabial folds and mouth corners by default. The same baked take can be reviewed with different output weights. For instance, keep the normal mouth and fold response but soften the lower lid.

```nim
const softRoll = facialCoupling(lids=0.65)
result.art.addCheeks(root(), baked, t, coupling=softRoll)
```

Each side has three additional mobile points. At bind time the rig measures how the actor’s muscle controls move the lower lid, the outer bank of the nasolabial fold and the mouth corner. The lower lid samples its actual margin by arc length. Only the roll below that margin receives the extra movement. The asymmetric corner pull uses the same stroke as the primary facial rig.

The 240 Hz solve combines the three points with the cheek volume. Each point is connected to two surface nodes in a 68/32 ratio. Each spring applies opposite corrections weighted by inverse mass, returning load to the nodes in the same ratio. The fold links to both the lid and corner. Each solver pass then enforces elastic edges and volume preservation. Nim computes the integration coefficients at compile time and specializes the link and displacement rules.

- The lower roll compresses below the wet margin. A blink reduces the extra lift.
- The cheek side of the nasolabial fold rises as the inner bank recedes. The fold follows the arc from the nose toward the mouth.
- A shared pull carries the outer ends of both lips. The weight falls off toward the centre of the seal.

Output gains range from 0 to 1.5 per region. Setting a gain to zero mutes that contribution on the mesh while retaining the baked reaction on the pad. To change the mechanics, rebake with a different material.

| Bake material | What it isolates |
| --- | --- |
| `naturalCheeks` | Two-way feedback, 0.25 g effective mass per region and 0.55 surface drive |
| `cheekMaterial(liftMm=0)` | Motion can enter through the skin or head acceleration |
| `cheekMaterial(skinDrive=0)` | Passive resistance from the skin with deep lift retained |
| `feedForwardCheeks` | Original one-way solve, equivalent to `cheekMaterial(skinMassGrams=0)` |

The [reverse-load test](../../tests/sculpt/feedback.nim) freezes the head, disables deep lift and activates just one side. A corner pull, a squint or a nasal lift must each move that pad. Removing the surface drive or using a one-way connection must remove the response. The physical settings are artistic estimates. This is a reduced model of tissue motion without explicit muscle fibres, skull contact, external collisions or gravity.

### Effect of the return force

At frame 12 the actor’s right cheek centre moved sideways by the distances below. The last two columns measure the largest change anywhere on the rendered skin between one-way and two-way solves, with the same pose and head transform.

| Actor | One-way centre | Two-way centre | Skin difference at stop | At smile |
| --- | ---: | ---: | ---: | ---: |
| Corin | 1.98 mm | 1.41 mm | 0.59 mm | 0.25 mm |
| Tovin | 1.23 mm | 0.85 mm | 0.39 mm | 0.26 mm |
| Vale | 1.22 mm | 0.84 mm | 0.38 mm | 0.24 mm |

## Reproduce the study

Run from the repository root. The last three required arguments are width, samples per pixel and workers. Append individual frame numbers to render a subset in any order. The complete take has 60 frames at 24 fps.

```sh
nim c -d:release --nimcache:/tmp/cheek-cache -o:/tmp/study examples/outskirts/cheek_study.nim
for who in corin tovin vale
do
  /tmp/study /tmp/film "$who" 400 12 7
  ONE_WAY=1 /tmp/study /tmp/original "$who" 400 12 7 12 30
  FEEDBACK=1 /tmp/study /tmp/difference "$who" 400 3 2
  PAD_ONLY=1 /tmp/study /tmp/pads "$who" 400 12 7 12 30
  TRANSFER=1 /tmp/study /tmp/transfer "$who" 400 3 2
  TRAVEL=1 /tmp/study /tmp/heat "$who" 400 3 2
  CONTROL=1 /tmp/study /tmp/control "$who" 400 12 7 12 30
done
./sculpt test cheeks
./sculpt test facial-coupling
./sculpt test tissue-feedback
./sculpt test surface-travel
```

The diagnostics measure the local displacement between corresponding vertices on the final head meshes. The common head turn cancels. Slate marks rest, turquoise is about 27% of full scale and amber marks full scale or higher.

| Mode | Comparison | Full scale |
| --- | --- | ---: |
| `FEEDBACK=1` | Two-way against the previous `ONE_WAY=1` solve | 0.65 mm |
| `TRANSFER=1` | Same baked pad, with and without the visible lid, fold and corner responses | 1 mm |
| `TRAVEL=1` | Coupled face against `CONTROL=1` with all cheek simulation off | 2 mm |

In the two-way `TRANSFER` pass at frame 30 these are the largest additional movements in the measured regions across both sides. Lift is vertical in the head frame. The trough value measures inward motion along local Z.

| Actor | Lower lid lift | Fold trough | Mouth corner lift |
| --- | ---: | ---: | ---: |
| Corin | 0.61 mm | 0.50 mm | 0.85 mm |
| Tovin | 0.52 mm | 0.47 mm | 0.78 mm |
| Vale | 0.48 mm | 0.40 mm | 0.76 mm |

The [coupling tests](../../tests/sculpt/coupling.nim) also exercise a one-sided hold, zero muscle traction, regional overrides and non-sequential reads. To check final mesh orientation, the central lips, eyes, lashes and tear lines on all 60 frames per actor, run

```sh
nim c -r -d:release -d:allCoupledFrames --path:src --nimcache:/tmp/coupling-cache -o:/tmp/coupling tests/sculpt/coupling.nim
```

### Cheek-only baseline

Use `PAD_ONLY=1` for the historical one-way bake with all three output gains at zero. These measurements isolate the pad against the original unsimulated control.

| Actor | Largest skin offset at frame 12 | At frame 30 | Largest whole-pad volume change over the take |
| --- | ---: | ---: | ---: |
| Corin | 2.11 mm | 1.13 mm | 0.082% |
| Tovin | 1.30 mm | 0.98 mm | 0.089% |
| Vale | 1.28 mm | 0.97 mm | 0.071% |

[Tests](../../tests/sculpt/cheeks.nim) measure skin motion at the two indicated frames and cell and pad volumes at every solver step in the film interval. Individual cells can change volume more than the pad as a whole.
