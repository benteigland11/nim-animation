# Gossamer

A three-second insert follows the embroidered end of the scarf between the market and the ledge. It replaces frames 90 through 161 in [The Dyer’s Pass](SPINDLE.md). [Upstream](UPSTREAM.md) supplies the reaction and [Leeward](LEEWARD.md) supplies the horn catch. The camera tracks the same coarse performance in both versions of the insert.

## Rehearsal

Use the [ridge setup](../ridge/README.md#run-it) from the repository root. Search with `./sculpt show gather` and test the dynamics with `./sculpt test gather`.

```sh
nim c --path:src --hints:off --threads:on -d:release --nimcache:/tmp/gauze-cache -o:/tmp/gauze examples/market/gossamer.nim
/tmp/gauze /tmp/gauze-draft draft 90 95 104 124 145 161
```

For the finished insert and verification, pick a new output directory. For the ten-second version, also supply the original build directories with numbered PPM frames and events.json. Use one command.

```sh
bash examples/market/gossamer.sh /tmp/gossamer
bash examples/market/gossamer.sh /tmp/four-angles /tmp/spindle /tmp/upstream /tmp/leeward
```

Watch `insert/silk.mp4` and, for the longer build, `edit/silk.mp4`. Open `comparison.png` to inspect the guide and gathered surfaces under the same camera, lens, shader, shutter and light. Check the turn at 95, the fringe at 104, the shadow in the fold at 124 and the retreat at 145. The render keeps the global frame numbers for integration. Only the standalone movie starts at local frame zero.

## Starting from moving fabric

[The rig](gather.nim) samples the existing 60 × 10 sheet at 600 Hz. The new 96 × 24 sheet has 2,425 free particles. Feed the flat cutting pattern to `cloth`, then pass the posed guide surface as `initial`. Compute `drift` from two adjacent physical steps in metres per second. This keeps a bend in the starting pose from permanently shortening the rest pattern.

A grid of 125 anchors follows the inner 79% of the guide width. Each tie has 10 mm of free travel before a compliant constraint engages. The ties can extend under load. Extra material gathers between them. Start twelve frames early so the displaced sheet can settle under gravity, wind and self-contact. The original motion drives the new sheet in one direction only. Cut back to the original simulation before the animal enters the action.

## Listening and checking

[The shot](gossamer.nim) measures RMS sliding speed between nearby layers and follows the friction source in moving local coordinates. Each 80-tick physical step spans 160 samples in half-speed playback. Three extra frames on either side cover propagation and a 200 ms crossfade. Render each listener separately before combining them. The lighter mix smooths sharp changes in strain and reduces low wind pressure, leaving the high rustle audible during a fold.

[The checker](gossamer_cut.py) compares eight guide controls with Leeward, checks replay in shuffled order and measures the new surface independently. It checks the market and lens at three shutter samples per frame. It checks self-contact on the sheet triangles at those samples and at the recorded physics steps. The market check allows 52 mm for fringe. Individual threads have no self-contact solve. Narrow transient intersections between samples remain possible.

Look in `verification.json` under each movie directory for peak local strain, maximum distance to the guide, minimum sampled gaps, decoded frame errors and audio timing. The guide is an art direction constraint. This shot does not establish mechanical properties for real silk.
