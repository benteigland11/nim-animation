# Bloom and Petals

Two views of the same market. Bloom looks over the wool basket toward the dyer. Petals starts at the flower heads and pulls focus to the lifting hem. Both run for three seconds at 24 fps. Each can replace the first 33 frames in [Roving](ROVING.md), followed by [Glance](GLANCE.md), [Gossamer](GOSSAMER.md) and [Leeward](LEEWARD.md).

## Rehearse

Use the [ridge setup](../ridge/README.md#run-it) and baked Outskirts cast. From the project root, run

```sh
nim c -d:release --threads:on --path:src --hints:off --nimcache:/tmp/bloom-cache -o:/tmp/bloom-camera examples/market/spindle.nim
/tmp/bloom-camera --bloom /tmp/market-view draft 0 17 32 47 71
/tmp/bloom-camera --petals /tmp/flower-view draft 0 17 32 47 71
```

For the full shots, use fresh output directories. The final command checks both camera paths and writes a comparison.

```sh
bash examples/market/loom.sh --bloom /tmp/bloom
bash examples/market/loom.sh --petals /tmp/petals
python3 -B examples/market/loom_cut.py /tmp/bloom /tmp/petals /tmp/angles
```

Play each `silk.mp4` and inspect `comparison.png` for a control with the same lens, lighting and props, omitting the bouquet above the tie. The original `--loom` control omits the loose wool. Build the complete edits with existing full render directories including numbered PPM files, JSON records and the Glance voice stem.

```sh
python3 -B examples/market/loom_cut.py /tmp/bloom /tmp/glance /tmp/gossamer /tmp/leeward /tmp/wide-film
python3 -B examples/market/loom_cut.py --petals /tmp/petals /tmp/glance /tmp/gossamer /tmp/leeward /tmp/close-film
```

## Reuse the flowers

Run `./sculpt show bouquet` and `./sculpt test bouquet`. Keep the baked geometry outside the frame callback. At each exposure, apply the wind at the vase. For example,

```nim
import sculpt/bouquet

let flowers = bunch(metres(0.32), vec3(0.95, 0.46, 0.04), seed=44, stems=30)
let neck = root().child("vase", moveBy(0, 1.12, 0))
var scene: Sculpture
let wind = radians(0.21)
scene.arrange(neck, flowers, wind, radians(-0.07))
let heads = flowers.tips(wind, radians(-0.07))
let source = neck.worldPoint(heads[0])
```

The tie is the pivot. Local +Y is up. Positive sway angles lean the stems toward +X and +Z. Each stem carries one main head, two side branches and ten folded leaves. The `rays` and `florets` arguments are checked at compile time. The local Cartograph widget `modeling-phyllotactic-cap-nim` spaces sites on a disk or spherical cap using equal-area bands and a golden-angle turn. [The shot](tansy.nim) uses it for the spread of 63 stems and the florets on 189 flower heads.

The stems pivot as rigid sprays with different amounts of give. Their bases stay inside a bound bundle. Wind comes from the cloth scene. Petal collisions, independent leaf flutter and airflow through the flowers are outside this model.

## Follow the subject

[Spindle](spindle.nim) computes a point near the front of the bunch from the average main head position. Project both this point and the moving silk onto the optical axis. Pass the resulting distances to `pullFocus`, which interpolates reciprocal metres. The rack runs from 0.504 s to 1.294 s on the playback clock. The camera continues to slide as the cloth rises. Check clearance against the wool on the left as well as the flowers.

Sample `tips` on the 300 Hz sound clock using the same two angles. Keep the positions in world space until the listener conversion. The speed of the centroid drives a granular rustle with a damped jar resonance. The source follows the bunch. The camera determines pan and propagation delay.

[Verification](loom_cut.py) compares the two sets of 12,600 motion keys, three footfalls and 1,728 camera-independent gap values. It checks focus at 216 shutter samples per view, recomputes source speed and distance, compares shuffled frames byte for byte, and decodes each film for picture and sound checks. The gap survey uses conservative bounds for curves. It cannot rule out contact between samples.
