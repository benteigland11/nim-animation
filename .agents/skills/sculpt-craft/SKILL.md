---
name: sculpt-craft
description: Wayfinding atlas for procedural 3D modeling, vehicles, mecha, characters, cloth tailoring, acting, prop grips, momentum physics, mechanisms, and VFX in nim_animation. Load before authoring custom geometry, rigs, garments, kinetics, or simulations.
---

# Sculpt Craft Atlas (Geometry, Cast, Physics & VFX)

Use `./sculpt show <topic>` for live imports, signatures, and tests, or `./sculpt examples` (`docs/EXAMPLES.md`) for full worked shots.
Prefer one mathematical contract per assembly (`src/sculpt` and `cg`) over hand-placed boxes or hand-keyed physics.
If you catch yourself writing dozens of raw `art.put`/`moveBy` coordinates or duplicating geometry/motion/sound rules, load [grow-the-language](../grow-the-language/SKILL.md) and lift the pattern into a reusable grammar, template, or Nim macro DSL.

## 1. Hard-Surface, Vehicles & Mecha (`--domain geometry`)

| Craft Area | Topics (`./sculpt show`) | Core Modules & Flagships |
|---|---|---|
| **Curved bodywork & shutlines** | `surface-network`, `coach-line`, `auto-body`, `class-a-surface` | `src/sculpt/surface_network.nim`, `cg/modeling_automotive_body_nim` -> `examples/ford_gt/race_gt.nim`, `examples/switchback/body.nim` |
| **Pressed shells & mechanical kits** | `mech-kit`, `pressed-shell`, `spatial-grammar` | `src/sculpt/mech_kit.nim`, `cg/modeling_spatial_grammar_nim` -> `examples/breakwater/foundry.nim`, `examples/alpine_helipad/rescue_heli.nim` |
| **Declarative props, lathes & sockets** | `prop-assembly`, `asset-craft`, `precision-craft` | `src/sculpt/prop_assembly.nim`, `cg/modeling_moulding_profile_nim` -> `examples/environments/chronometer_macro_study.nim`, `examples/environments/arrakis_desert.nim` |
| **Transforming & grounded rigs** | `grounded-rig`, `morph-plan` | `examples/ironclad/ironclad.nim`, `examples/breakwater/foundry.nim` |

## 2. Characters, Cloth Tailoring, Acting & Prop Grips (`--domain cast`)

| Craft Area | Topics (`./sculpt show`) | Flagship Examples |
|---|---|---|
| **Cast staging, motion & dance** | `stage-cast`, `round-dance`, `casting` | `examples/outskirts/prairie.nim`, `examples/alpine_helipad/crew_actor.nim` |
| **Tailored cloth & skin finish** | `tailoring`, `skin-finish` | `cg/modeling_garment_pattern_nim`, `cg/modeling_strain_displacement_nim` -> `examples/outskirts/prairie.nim` |
| **Acting, subtext & laughter** | `laughter`, `subtext` | `examples/office/call_take.nim`, `examples/cafe/you_quit.nim` |
| **Prop affordances & hand grips** | `prop-affordance`, `grasp` | `examples/make_a_wish/make_a_wish.nim`, `examples/office/call_take.nim` |

## 3. Momentum, Catches, Kinetics & VFX (`--domain physics`, `--domain vfx`)

| Craft Area | Topics (`./sculpt show`) | Core Modules & Flagships |
|---|---|---|
| **Ballistic leaps, skids & catches** | `momentum-choreo`, `landing-gear`, `vehicle-frame` | `src/sculpt/momentum_choreo.nim`, `cg/modeling_momentum_choreo_nim` -> `examples/ford_gt/vault.nim`, `examples/no_hands/no_hands.nim` |
| **Heavy fights & giant robots** | `ragdoll`, `mocap`, `jank`, `fightcam`, `wreckage`, `road-wreck`, `sparks` | Read how film robot fights are made first -> `examples/rematch/takes.nim`, `examples/rematch/coverage.nim` |
| **Linkages, rails & fold banks** | `socket-rail`, `load-bank`, `tambour`, `fold-bank` | `examples/breakwater/banks.nim`, `examples/sympathetic/sympathetic.nim` |
| **Fracture, sand, fire & liquids** | `fracture-vfx`, `sand-wake`, `candle-fire`, `resonance` | `cg/modeling_fracture_shards_nim`, `cg/modeling_container_slosh_nim` -> `examples/sculpt/destruction_demo.nim`, `examples/not_a_drop/not_a_drop.nim` |

## 4. Check Before Scaling Up

- **Seam continuity:** Run `auditNetworkSeams` (`src/sculpt/surface_network.nim`) on compound-curved panels and cut openings.
- **Dressed clearance:** Check `./sculpt show clearance-profile` (`cg/modeling_mesh_clearance_nim`) and follow `examples/ford_gt/check_clearance.nim` before final renders.
- **Motion & mass physics:** Gate ballistic/skid/catch paths with `auditMotionPhysics` and jointed rigs with `auditMassHierarchy` (`src/sculpt/preflight.nim`), verified via `./sculpt inspect`.
