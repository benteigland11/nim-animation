# Daybreak

This version of [Crosswind](CROSSWIND.md) looks across the animal toward an alpine valley. A gust lifts the embroidered silk, and two plumes of vapor follow the animal's breath. The camera, landscape, light, pelt, cloth colors and mix differ from the original. The cloth simulation, wind and head motion are identical.

## Render and verify

Use [The lookout's dependencies](README.md#run-it) and a new directory. From the checkout root run

```sh
bash examples/ridge/crosswind.sh /tmp/daybreak --daybreak
./sculpt test valley
```

Play `crosswind.mp4` with sound. Check the contact, release and final pose in `sequence.png`. Inspect `clear.png` for the effect of altitude-dependent haze, and `dry.png` for the breath. Those comparisons hold the camera, lighting, weather and animation fixed while changing just the indicated effect. The full check also renders a low-friction drape, a take without the animal's contact shapes, and a take without cloth self-contact. The linear frames use the grade `punchy 0 0.022 0.046 0`.

For quick tests, build the binary once. A draft reduces groom density and landscape resolution. Use film for final comparisons.

```sh
nim c --path:src -d:release -d:daybreak --nimcache:/tmp/dawn-cache -o:/tmp/dawn examples/ridge/crosswind.nim
/tmp/dawn /tmp/preview draft 0 12 31 49 55 59
/tmp/dawn /tmp/sun film 31
/tmp/dawn /tmp/clear clear 31
/tmp/dawn /tmp/air
python3 -B examples/ridge/rustle.py /tmp/air
```

## Reuse the landscape

See [daybreak.nim](daybreak.nim) and `./sculpt show valley`. Define one sun direction for the subject, terrain and cloud grids. Cache the carved terrain and baked volumes across shutter samples. Set `AlpineLight.extinction` to zero to avoid applying uniform haze twice. Supply a ground-cover callback to `slopeLight` to adjust the exposed rock using position and slope before snow and lighting are applied.

```nim
let air = valleyAir(-60,483,vec3(0.000062,0.000080,0.000095),vec3(0.69,0.812,0.92))
let surface = land.slopeLight(hit,key,scrub)
let color = air.throughValley(surface,eye.y,hit.pos[1],hit.dist)
```

The first two numbers are the base elevation and density scale height in metres. The first vector sets channel extinction per metre, and the second sets the limiting linear radiance of the haze. Density is constant up to the base and decreases exponentially above it. The closed-form path integral works uphill, downhill and horizontally. This approximation assumes a uniform source color. It does not simulate multiple scattering between clouds, haze and terrain.

## Reuse the performance

`makeBilly(russet=true)` selects the fuller muzzle, shoulder, cheek locks and beard in [billy.nim](billy.nim). The animated head and neck still use the original poses. The camera listener follows the new camera path. `snort` is sampled at birth time by each vapor plume and on the fixed clock by two moving sound emitters. Their distances affect the arrival of the shared throat and individual nasal textures. The audio test mutes those emitters to verify their contribution independently of the wind.
