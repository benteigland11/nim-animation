# Last orders

Use a prop rehearsal to isolate physical action from the character rig. In
[brake.nim](brake.nim), change only the time it takes the tray to brake.
Both speed tracks have the same peak speeds and the same stopping positions.
The camera follows the tray. Watch the handles against the passing plates
to see the difference in braking.

```nim
import sculpt/sliding

const drive = track(cue(seconds(0),0.9'f32),cue(seconds(0.12),0'f32))
let motion = recordSlide([
  Slider(x: -0.10,radius:0.04,mass:0.35,hold:0.30,drag:0.16)],
  halfLength=0.20,drive=drive,duration=Tick(48000),sloshHz=3.35)
let t=Tick(12000)
let x=motion.deckAt(t)+motion.slideAt(0,t).offset
```

- Use SI units. Give the solver loads from left to right. The radius is
  the half-width at the contact height. Keep handles out of the collision
  path. Each load starts with the support's velocity plus its relative speed.
- The deck travels on one horizontal axis. Static friction holds a resting
  load until the acceleration exceeds `hold * 9.81`. Sliding friction uses
  `drag`. Mass and restitution affect the collision impulses.
- Add the deck displacement once. Use `slideAt` inside the tray mount.
  Drive scrape noise from relative speed. Emit `slideImpacts` once per
  recording, outside camera and shutter sampling. A negative index marks a rail.
- Coffee slope is a damped response to the cup's change in world velocity.
  Set `sloshHz` to zero for dry cargo. Check the highest point against the rim.
  This approximation excludes spilling, tipping and feedback into the tray.
  The friction values in this scene are illustrative.

## Rebuild

From the repository root with Nim, the development GPU runtime, NumPy,
SoundFile and FFmpeg with drawtext available, use a fresh output directory.
The local HIP build also requires the OIDN libraries on the loader path.

```sh
./sculpt show sliding-loads
./sculpt test sliding-loads
out=$(mktemp -d)
nim c --threads:on -d:release -d:sculptDevelopment -d:animWithGl \
  --nimcache:"$out/cache" -o:"$out/brake" examples/cafe/brake.nim
export SCULPT_GPU="7900 XTX" SCULPT_HIP=1 SCULPT_RESIDENT=1 SCULPT_SPP=8
"$out/brake" film "$out/brisk"
"$out/brake" soft "$out/gentle"
bash examples/cafe/brake_review.sh "$out"
```

Compare frames 0, 39, 91 and 115 at 24 fps. In the lower panel the mugs
collide on the outward stop and the teal mug strikes the brass rail on
the return. The upper panel keeps its original spacing. The comparison
uses the lower panel's sound. The [test](../../tests/sculpt/sliding_loads.nim)
checks all 48,000 samples per second for separation and rail clearance.
