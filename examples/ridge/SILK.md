# Silk flight

An unpinned, embroidered scarf twists above the pass. The camera follows the flower and pulls back as the cloth turns edge-on. The three-second shot runs at 24 fps with a 48 kHz stereo mix. [Daybreak](DAYBREAK.md) uses the same mountain generator and adds contact with an animal.

## Render and check

Use [The lookout’s dependencies](README.md#run-it) and a fresh output folder. From the repository root run

```sh
./sculpt test weave
bash examples/ridge/silk.sh /tmp/silkflight
```

Watch `silk.mp4` with sound. Check the opening, the passing hem around frame 20, the turn around frame 31 and the final drift in `review.png`. In `weave.png`, compare the backlit red fields on either side of the gold border. The solid control skips the yarn colors, pore coverage and extra attenuation at crossings. Both takes keep the pattern, base dye variation, stitches, camera, light, cloth simulation and shutter fixed.

For a quick pass, compile once and render only the frames of interest. The invocation with a directory alone writes the motion audits and sound controls.

```sh
nim c -d:release --threads:on --path:src --nimcache:/tmp/silk-cache -o:/tmp/silk examples/ridge/silk.nim
/tmp/silk /tmp/scout draft 0 20 31 60 71
/tmp/silk /tmp/woven film 20
/tmp/silk /tmp/plain solid 20
/tmp/silk /tmp/weathered worn 0 18 20 24 31
/tmp/silk /tmp/air
python3 -B examples/ridge/flutter.py /tmp/air
```

Use `worn` to see faded embroidery, uneven dye and small lengthwise creases. It uses the same exposure as `film`. In [brocade.nim](brocade.nim), `dressWeft` writes the posed crosswise direction and length ratio into each vertex’s varying channel. The finish samples a fixed pattern in cloth coordinates, reduces the relief where the panel stretches and fades it at distance. The shader changes the light response while retaining the simulated surface and silhouette. This setup assumes the cloth is attached at the world root. Compare the same frame in `film` and `worn` before changing the solver.

Use film for close inspection. It samples seven times across a 74-degree shutter at 1024 × 576. Draft uses one time sample at half resolution. For [regrading](../sculpt/AUTHORING.md#regrade-a-shot), the linear frames use `punchy 0 0.051 0.064 0`.

## Reuse the material

Import `sculpt/textile`. Map the full UV rectangle to the rest width and height in metres. Set warp spacing along U, weft spacing along V and each diameter as a fraction of spacing. Call `weave` in a surface shader after setting the single-layer backlight response. See [brocade.nim](brocade.nim) for the complete dye function.

```nim
const scarf = textile(metres(1.14), metres(0.194), metres(0.00138), metres(0.00163), 0.83, 0.76)
proc crimson(p: ShadingPoint, s: var SurfaceResponse) {.raises: [].} =
  s.sunScatter = 0.67
  scarf.weave(p, s, vec3(0.29, 0.005, 0.009), vec3(0.18, 0.003, 0.008))
```

The shader swaps the visible yarn at each crossing on the reverse face. It integrates coverage over an estimated square pixel footprint, so thread gaps still transmit light below pixel size. A face-on patch covering many repeats has an open fraction of `(1 - warpFill) * (1 - weftFill)`. The optional registration offset is in thread pitches. The approximation ignores directional stretch and the exact projected footprint. This matters on a grazing fold. The fringe follows the simulated edge and has no separate collision solve.

## Reuse the motion and sound

The 60 × 10 cloth grid advances at 600 Hz with a tenth of a second of preroll. Playback is half speed. [silk.nim](silk.nim) records controls every 160 audio samples independently of the shutter. Wind speed and stretch drive the center. Each end supplies normal air speed, corner velocity difference and change in velocity. [flutter.py](flutter.py) uses those six moving sources to drive flutter and snap textures with propagation delay. The sound combines filtered noise with grains from local CC0 shaker and cabasa recordings.

[check_silk.py](check_silk.py) checks all 961 simulation states and 504 shutter samples for clearance and strain. These are discrete checks. They cannot rule out contact between samples. It compares the encoded frames and both audio channels with their masters and checks four out-of-order rerenders byte for byte. See `verification.json`, `steps.json`, `shutter.json` and `mix.json` in the output folder.

## Market wind

Film the same flight from a second position above the market. Start with a new folder.

```sh
bash examples/ridge/silk.sh /tmp/marketwind --market
cmp /tmp/silkflight/steps.json /tmp/marketwind/steps.json
```

The wide take uses a 34 mm lens and three samples across a 108-degree shutter. The first view uses a 39 mm lens and omits the market. Both use the same physical cloth, wind, initial conditions, preroll, duration and shutter centers. Each view has its own listener path. To cut on the motion, take wide frames 0–15, close frames 16–35 and wide frames 36–71. Keep the wide soundtrack across both cuts. The `steps.json` comparison checks the recorded diagnostics. In `events.json` the tick and drive for each control should match. The pan and distance change with the camera.

[The market set](../market/lane.nim) uses [the fruit stall](../market/produce.nim) and the [bell shot’s tower](../bell/bell.nim). Pass the same `Mount` to `dress` and `sprigs` to keep the flowers on the table. Cache the static pieces in `prepareLane`, then place them before adding the cloth. The distant tower uses an additive color to approximate haze.

The last two fields of each wide `shutter.json` row bound camera and cloth clearance from below in metres. Each rigid piece has a world-space bounding box. The audit allows 20 mm for flower sway and 52 mm for fringe length. Where boxes come close, it checks distances to the triangle mesh. These checks cover the 216 sampled instants. They exclude the camera’s lens barrel and do not test collisions between static props.
