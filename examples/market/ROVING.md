# Roving
For a market with flowers, an orchard and a second camera that pulls focus, see [Bloom and Petals](BLOOM.md).

Two ends of a scarf swing apart on a timber rack above a basket of loose wool. As the wind rises, the dyer reaches for the hem. This alternate opening uses the [Spindle set](SPINDLE.md) and the same performance clock. The ten-second cut continues with [Upstream](UPSTREAM.md), [Gossamer](GOSSAMER.md) and [Leeward](LEEWARD.md).

## Rehearse and rebuild

Use the [ridge setup](../ridge/README.md#run-it) and baked Outskirts cast. To check the opening, swing, reach, release and flight from the project root, run

```sh
nim c --threads:on --path:src -d:release --hints:off --nimcache:/tmp/loom-cache -o:/tmp/loom-cam examples/market/spindle.nim
/tmp/loom-cam --loom /tmp/wide draft 0 16 32 42 71
```

For the 72-frame master with stereo sound, replay and clearance checks, run the first command below. To include the four-angle cut, use the second command with existing build directories containing their original numbered PPMs and JSON files. Use a fresh output directory in either case.

```sh
bash examples/market/loom.sh /tmp/roving
bash examples/market/loom.sh /tmp/long /tmp/upstream /tmp/gossamer /tmp/leeward
```

Play `silk.mp4` and `edit/silk.mp4`. Inspect `comparison.png` to see the same basket and bale with and without loose fibres. The `bare` mode keeps the wound yarn on the other counter. The original Spindle command and its `plain` mode are unchanged.

## Transfer part of an existing motion

Run `./sculpt show sheet-guide`. [The rig](selvedge.nim) records a reusable sheet guide at 600 Hz. Choose an inclusive range with a whole number of steps and an extra step for shutter and subframe interpolation. Each `anchorAt(u,v)` uses the material coordinates of the original cloth. Pass the resulting path to `guideNode`. A zero span pins a node. A positive span adds a separate guide particle and a unilateral tether. Iterate over sheet nodes when comparing surfaces, since the handles follow them in the particle array.

The first 32 columns follow the original performance across the rail. Five compliant ties lead the longer end through an authored arc, then return toward the guide. Shortening the chord as it rotates leaves enough length for the fold. Gravity, wind, shear, bending and self-contact act on the free material. This gives direct control over the silhouette. The original gust alone would leave the ends nearly aligned.

The camera cuts at frame 33. The cut checker compares the original shared controls against the recorded guide. It measures the actual free hem separately on both sides of the cut, with a 60 mm limit over the surrounding two frames. The torso and hands follow the original actor clock. The alternate opening has its own listener, footfalls and cloth sound.

## Make loose wool

Run `./sculpt show fleece`. Use `cardWool` once per clump layout and call `winnow` with two angular deflections at each sample. [The basket](roving.nim) uses a long layer and a shorter fill layer. The local Cartograph widget `modeling-crimped-tuft-nim` transports the fibre tangent around a bending axis and integrates equal-length segments. The engine handles metres, seeds, clumping, curve geometry and finish. The visible strands represent small bundles. Their bends are driven by the wind field and do not include fibre-to-fibre contact.

The angular speed of the outer locks drives a brushing sound at a point on the basket. Use `mount.worldPoint(localPoint(...))` to keep a source attached to its prop. The 48 kHz mix includes range delay, panning, two overlapping listeners at each cut and the distant horn contacts. The single shot has three footfalls. The longer cut retains two of them before the change of angle.

## Check the result

The build checks 900 physics samples, 216 shutter samples, the developed and linear bytes of three shuffled replay frames and the decoded movie. The set survey reserves 52 mm for the tassels. The separate surface tests check the sheet against the rail and reaching hand. Clearances are sampled and the survey uses conservative bounds for wool. Inspect the release as well as the numerical report in `verification.json`.

```sh
./sculpt test fleece
./sculpt test sheet-guide
./sculpt test gather
bash tests/sculpt/check.sh --catalog
```
