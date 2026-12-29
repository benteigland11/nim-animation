## Plan a scene before building it, then shoot from the plan.
##
## A plan is a list of timed beats: what we see, why it follows, how tense it
## is and what makes the light. Editor's notes come from `story_notes_lib`.
## This module puts the same beats on the 48 kHz clock and turns their light
## into a key direction and climate, so the scene cannot drift from the plan.
##
##   const plan* = story("The last seat", want = "sit down", ...).approved
##   when isMainModule: plan.report      # or: ./sculpt story beats.nim
##
## Lighting starts from a look balanced at `level = 0.5` and `ratio = 2.0`.
import std/[json, math, os, strutils]
import ./api
import ../../cg/data_story_notes_nim/src/story_notes_lib
export story_notes_lib

# ---- Time -------------------------------------------------------------------

func storyTick*(seconds: float): Tick = Tick(int64(round(seconds * 48000)))

func at*(s: Story; beat: string; after = 0.0): Tick =
  ## A moment `after` seconds into a beat.
  storyTick(s.start(beat) + after)

func ending*(s: Story; beat: string; before = 0.0): Tick =
  ## A moment `before` seconds ahead of the end of a beat.
  storyTick(s.stop(beat) - before)

func frameAt*(s: Story; beat: string; after = 0.0; fps = 24): int =
  int(floor((s.start(beat) + after) * fps.float + 1e-6))

func frameCount*(s: Story; fps = 24): int = int(round(s.duration * fps.float))

func amount*(s: Story; beat: string; t: Tick; after = 0.0; over = 0.0): float32 =
  ## 0 before an action, 1 after it, eased between. It starts `after` seconds
  ## into the beat and takes `over` seconds, or the beat's planned `action`.
  let b = s.beats[s.find(beat)]
  let span = if over > 0: over elif b.action > 0: b.action else: b.seconds - after
  let u = clamp((float(int64(t)) / 48000 - s.start(beat) - after) / max(span, 1e-6), 0.0, 1.0)
  float32(u * u * u * (u * (u * 6 - 15) + 10))

func reviewFrames*(s: Story; fps = 24): seq[int] =
  ## Each beat after its first settle, plus the first and last frame.
  result.add 0
  for b in s.beats:
    let f = s.frameAt(b.name, b.seconds * 0.6, fps)
    if f > result[^1]: result.add f
  let last = s.frameCount(fps) - 1
  if last > result[^1]: result.add last

# ---- Light ------------------------------------------------------------------

func mixed(a, b: Light; u: float): Light =
  template m(x, y: float): float = x + (y - x) * u
  Light(source: (if u < 0.5: a.source else: b.source), side: m(a.side, b.side),
        height: m(a.height, b.height), ratio: m(a.ratio, b.ratio),
        warmth: m(a.warmth, b.warmth), level: m(a.level, b.level))

func lightAt*(s: Story; t: Tick; change = 0.8): Light =
  ## Snap on a cut. Inside a shot, take `change` seconds from the old light.
  let seconds = float(int64(t)) / 48000
  let i = s.beatAt(seconds)
  let b = s.beats[i]
  if i == 0 or b.cut or change <= 0: return b.light
  let u = clamp((seconds - s.start(b.name)) / change, 0.0, 1.0)
  mixed(s.beats[i-1].light, b.light, u * u * (3 - 2 * u))

func keyDirection*(l: Light; eye, aim: Vec3; fromLeft = false): Vec3 =
  ## Points from the subject toward the light. `side` is measured from the lens,
  ## so 90 rakes across the frame and 180 comes from behind the subject.
  var x = float(eye[0] - aim[0])
  var z = float(eye[2] - aim[2])
  let n = sqrt(x*x + z*z)
  if n < 1e-6: raise newException(ValueError, "A vertical camera has no side to light from")
  x /= n
  z /= n
  let a = degToRad(if fromLeft: -l.side else: l.side)
  let h = degToRad(l.height)
  # Screen right is (z, -x) when looking from the lens to the subject.
  vec3(float32((x * cos(a) + z * sin(a)) * cos(h)), float32(sin(h)),
       float32((z * cos(a) - x * sin(a)) * cos(h)))

func keyGain*(l: Light): float32 = float32(pow(2.0, (l.level - 0.5) * 4))
  ## Two stops either side of the middle.

func fillGain*(l: Light): float32 = l.keyGain * float32(pow(2.0, 2.0 - l.ratio))
  ## Scale sky, bounce cards and ambient by this to keep the planned contrast.

func keyTint*(l: Light): Vec3 =
  ## Linear RGB with a luminance of one.
  let w = l.warmth
  let c = if w >= 0: [1 + 0.75 * w, 1.0, 1 - 0.68 * w] else: [1 + 0.45 * w, 1.0, 1 - 0.75 * w]
  let y = 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
  vec3(float32(c[0] / y), float32(c[1] / y), float32(c[2] / y))

proc relight*[C](climate: C; l: Light; eye, aim: Vec3; fromLeft = false): C =
  ## Re-aim and rebalance an `EnvClimate`. A custom sky function needs
  ## `fillGain` applied separately.
  mixin sunDir, sunColor, ambient, skyHorizon, skyZenith
  result = climate
  let c = climate.sunColor
  let y = 0.2126'f32 * c[0] + 0.7152'f32 * c[1] + 0.0722'f32 * c[2]
  result.sunDir = l.keyDirection(eye, aim, fromLeft)
  result.sunColor = l.keyTint * (y * l.keyGain)
  result.ambient = climate.ambient * l.fillGain
  result.skyHorizon = climate.skyHorizon * l.fillGain
  result.skyZenith = climate.skyZenith * l.fillGain

# ---- Review -----------------------------------------------------------------

func approved*(s: Story; rules = defaultRules): Story =
  ## Refuse a plan with open problems. In a `const`, this stops the build.
  for n in s.notes(rules):
    if n.severity == problem:
      raise newException(ValueError, n.code & (if n.beat.len > 0: " in '" & n.beat & "'" else: "") &
        ": " & n.message & " " & n.fix)
  s

proc toJson*(s: Story; rules = defaultRules; fps = 24): JsonNode =
  result = %*{"title": s.title, "want": s.want, "obstacle": s.obstacle,
              "question": s.question, "seconds": s.duration, "fps": fps,
              "reviewFrames": s.reviewFrames(fps), "beats": [], "notes": []}
  for b in s.beats:
    result["beats"].add %*{"name": b.name, "see": b.see, "link": $b.link,
      "start": s.start(b.name), "seconds": b.seconds, "needs": b.needs(rules),
      "hold": b.hold, "mood": b.mood, "tension": b.tension, "size": $b.size,
      "cut": b.cut, "turn": b.turn, "place": b.place, "allows": b.allows,
      "tint": [b.light.keyTint[0], b.light.keyTint[1], b.light.keyTint[2]],
      "light": {"source": b.light.source, "side": b.light.side, "height": b.light.height,
                "ratio": b.light.ratio, "warmth": b.light.warmth, "level": b.light.level}}
  for n in s.notes(rules):
    result["notes"].add %*{"code": n.code, "severity": $n.severity, "beat": n.beat,
                           "message": n.message, "fix": n.fix}

proc report*(s: Story; rules = defaultRules; fps = 24) =
  ## Print the plan and its notes. `--json` prints data for `./sculpt story`.
  if "--json" in commandLineParams():
    echo s.toJson(rules, fps)
    return
  echo s.title, "  ", tenths(s.duration), " s, ", s.shots.len, " shots"
  for b in s.beats:
    echo "  ", align(tenths(s.start(b.name)), 5), "  ", alignLeft($b.link, 9), " ",
      alignLeft(b.name, 12), " ", b.see
  for n in s.notes(rules):
    echo "[", n.severity, "] ", n.code, (if n.beat.len > 0: " (" & n.beat & ")" else: ""),
      ": ", n.message, " ", n.fix
