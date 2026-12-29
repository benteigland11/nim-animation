# Spindle

A gust lifts a scarf off a rail while the camera passes a dyer's workbench. The three-second take starts on wound wool, shifts focus to the scarf and follows Corin's attempted catch. The ten-second edit adds [Upstream](UPSTREAM.md) and [Leeward](LEEWARD.md).

## Render

Use the [ridge setup](../ridge/README.md#run-it) and the baked Outskirts cast. Choose fresh output directories. Rehearse just the opening, focus pull, reach and exit with

```sh
nim c -d:release --threads:on --path:src --nimcache:/tmp/spin-cache -o:/tmp/spin examples/market/spindle.nim
/tmp/spin /tmp/bench draft 0 12 23 29 36 49 71
```

For the whole market take, stereo mix, three smooth controls, replay checks and review sheets, run

```sh
bash examples/market/spindle.sh /tmp/spindle
```

Watch `silk.mp4` with sound. Inspect `comparison.png` for the difference at fixed camera positions. Inspect `sequence.png` for framing and `verification.json` for exposure times, clearance bounds, audio timing and replay. The wool test compares horizontal changes in brightness in a fixed crop. It checks that extra detail is visible in focus and recedes during defocus. It does not measure realism.

## Wound wool

Use `./sculpt show yarn` and `./sculpt test yarn`. The example in [spindle.nim](spindle.nim) calls [yarnBall](../../src/sculpt/yarn.nim) at the centre of each sphere in a close-packed stack. Provide a different child mount for each ball.

```nim
import sculpt/yarn
var art:Sculpture
let site=root().child("moss",moveBy(0,0.065,0))
art.yarnBall(site,metres(0.065),vec3(0.139,0.204,0.118),seed=453,turns=6)
```

A spherical spiral covers the core under several differently oriented bands. Two plies wind together along each band. Short, tapered fibres break up the silhouette. The radius is nominal. Loose fibres can extend beyond it. Fewer turns mean thicker yarn. The compressed bands can overlap and are intended for static props. For a moving free end, simulate a separate strand.

## Edit and sound

Pass the build directories containing each take's numbered PPM frames and `events.json`. The script can also run separately after a standalone build.

```sh
bash examples/market/upstream.sh /tmp/upstream
bash examples/market/leeward.sh /tmp/leeward
python3 -B examples/market/spindle_cut.py /tmp/spindle /tmp/upstream /tmp/leeward /tmp/spindle/edit
```

[The edit](spindle_cut.py) uses frames 0–23 of the wide, 24–89 of the portrait and 90–239 of the flight. Each camera follows the same physical clock. [marketsound.nim](marketsound.nim) records the cloth and actor at the same sample times for the two market views. The shopper walks farther to the right in the wide. The portrait excludes the background cast. Inspect both sides of each cut in `edit/review.png`.

The mixer checks common source motions over each pair's entire overlap. Each listener gets a separate propagation pass using its own pan and distance. The stereo signals blend for 200 ms around each cut before a shared wind bed, short outdoor reflections and one mastering pass. The edit retains one step and two horn contacts. Listen for the intake and fabric movement between them. Air and breath are synthesized. The friction and impact layers also use the local sound department's foley samples.
