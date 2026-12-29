# Portlight

Tovin checks the console, blinks, and looks toward the horizon. A gap in the window shade moves down as he turns. The light reaches his eyes as he settles on the horizon. This is an alternate lighting study for the original two-second performance.

## How it works

The original flight deck already has an emissive oval port. For the two window studies the set omits that oval so it cannot block light from behind it. Both keep the instrument display, cool rim, environment, lens, facial performance, linear exposure and film settings.

- **original** renders the existing shot.
- **diffuse** places a 34 by 44 cm area light at the window.
- **shutter** uses a cooler 85 cm square sky panel behind a warm 71 by 27 mm emitter. Two black flags halfway to the emitter create a 30 mm gap and move 44 mm. The 27 mm emitter height gives the shadow edge its penumbra.

The last setup approximates a sunlit opening with a finite local source. The light levels are artistic choices in scene-linear RGB. There is no tracked facial mask. The shadows and eye reflections are ray traced.

For a different scene import `sculpt/cinema` and enable `meshLights` or `illuminate`. Place a mount at the subject, aim its local +Z toward the light, and roll it to set the shadow angle. Pass distances in metres to `slitLight`. Use `offset` for motion along the mount’s Y axis. The flags have finite dimensions and cast real shadows, so check for spill and intersections. A standalone `lightPanel` is two-sided and centered on local XY.

## Rebuild

See TOVIN.md for dependencies. Run these commands from the repository or extracted source root. Each frame has a display PPM and a linear, denoised LIN1 buffer saved before film mapping.

```sh
nim c -d:release --path:src -o:portlight examples/outskirts/portlight.nim
./portlight shade 704 24 22 shutter $(seq 0 47)
ffmpeg -framerate 24 -i shade/%04d.ppm -frames:v 48 -c:v libx264 -crf 12 -pix_fmt yuv420p -movflags +faststart Portlight.mp4
./portlight deck 704 24 14 original 0 11 19 40 47
./portlight broad 704 24 14 diffuse 0 11 19 40 47
./portlight still 1280 64 12 shutter 40
nim c -r -d:release --path:src tests/sculpt/portlight.nim
```

In the matched 704 by 396 frame 40, median linear luminance in the eye area was 0.0303 for the original, 0.0384 for the broad window and 0.0591 for the moving shade. The lower face measured 0.0331, 0.0482 and 0.0267 respectively. Measurements use Rec. 709 luminance weights on the linear buffers. Eye regions span x 260–305 and 344–389, y 169–193. The lower patch spans x 288–355, y 266–290. Pixel coordinates start at the upper left. These measurements describe the light distribution in this shot.
