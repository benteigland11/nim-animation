## Make a Wish. One face, one candle, one breath too many.
##   make_a_wish DIR WIDTH SAMPLES look 0,43,118     stills, each on its own cut
##   make_a_wish DIR WIDTH SAMPLES film FIRST PAST   a run of frames
##   make_a_wish sound OUT.wav
import std/[os, strutils, math]
import sculpt/[cinema, casting, tailoring, subtext, laughter, finalrender, candle, candlesound, voicetake, effects, story]
import ../outskirts/[holds, principals, mira]
import ./beats, ./kitchen

const fps = 24
let
  length = plan.frameCount(fps).float32/fps
  leanAt = plan.start("lean").float32
  wishAt = plan.start("wish").float32
  blowAt = plan.start("blow").float32
  smokeAt = plan.start("smoke").float32
  smileAt = plan.start("smile").float32
  sparkAt = plan.start("spark").float32
  stareAt = plan.start("stare").float32
  againAt = plan.start("again").float32
  popAt = plan.start("pop").float32
  giveAt = plan.start("give").float32
  # The physical events. Picture and sound both read these.
  softBlow: float32 = blowAt+0.42
  hardBlow: float32 = againAt+1.02
  firstLight: float32 = sparkAt+0.42
  secondLight: float32 = popAt+0.92
  sighAt: float32 = giveAt+0.75

func swell(a, b, t: float32): float32 = ease(a, b, t)

proc leanIn(t: float32): float32 =
  ## 0 sits back in the dark, 1 is over the cake.
  result = swell(leanAt+0.1, leanAt+1.9, t)
  result -= 0.16'f32*beat(wishAt+2.7, wishAt+3.6, blowAt+0.25, blowAt+0.62, t)
  result -= 0.10'f32*beat(smokeAt+0.4, smokeAt+2, stareAt+0.9, stareAt+1.7, t)
  result -= 0.42'f32*beat(againAt+0.02, againAt+0.78, againAt+0.90, againAt+1.18, t)
  result += 0.10'f32*beat(againAt+0.90, againAt+1.2, giveAt+0.2, giveAt+1.0, t)
  result -= 0.16'f32*swell(giveAt+0.5, giveAt+1.6, t)

proc seat(t: float32): Mount =
  let a = leanIn(t)
  root().child("wisher", moveBy(0.0, 0.075'f32*(1-a), -0.34'f32*(1-a))*pitch(radians(0.055'f32*a)))

proc reading(name: string): VoiceClip = openVoice(currentSourcePath().parentDir/"voices"/name & ".wav")
let
  snicker = reading("laugh_d")
  # The recordings lead. The mouth and the shoulders follow them.
  whisper = reading("wish_b").cue(wishAt+0.95, 0.36)
  # The laugh, with a little of its longest pause taken out.
  giggle = [snicker.cue(giveAt+1.85, 0.62, past = 1.95), snicker.cue(giveAt+1.85+1.95, 0.62, first = 2.40)]
  voices = [
    whisper,
    reading("in_b").cue(wishAt+2.80, 0.20, past = 0.75),        # A breath to blow with.
    reading("soft_a").cue(softBlow-0.05, 0.27),
    reading("smile_a").cue(smileAt+0.80, 0.22),
    reading("stare_c").cue(stareAt+1.45, 0.26),
    reading("hard_b").cue(againAt+0.04, 0.95, first = 0.05, past = 1.00), # The same lungs, meaning it.
    reading("hard_a").cue(hardBlow-0.08, 0.56, first = 0.74, past = 2.10),
    reading("sigh_a").cue(sighAt-0.10, 0.42),
    giggle[0], giggle[1]]
  puffs = giggle.puffs(least = 0.10, strength = 0.48)
let glee = chuckle(puffs)

proc inhale(t: float32): float32 =
  0.6'f32*beat(wishAt+2.75, wishAt+3.7, softBlow, softBlow+0.8, t)+
  beat(againAt+0.05, againAt+0.92, hardBlow, hardBlow+0.75, t)+
  0.4'f32*beat(giveAt+0.25, giveAt+0.7, sighAt, sighAt+0.9, t)

proc face(t: float32): Expression =
  template on(amount: float32, controls: varargs[tuple[unit: Muscle, weight: float32]]) =
    result = result.accent(clamp(amount, 0'f32, 1'f32), controls)
  # Curious, a little pleased.
  on beat(leanAt+0.3, leanAt+1.6, wishAt+2.4, wishAt+3, t), (corners, 0.26'f32), (innerL, 0.12'f32), (innerR, 0.16'f32)
  # The wish. Both eyes shut, one checks, both shut harder.
  let shut = beat(wishAt+0.35, wishAt+0.75, blowAt+0.05, blowAt+0.40, t)
  let peek = beat(wishAt+1.72, wishAt+1.88, wishAt+2.18, wishAt+2.32, t)
  let tight = beat(wishAt+2.2, wishAt+2.45, wishAt+3.3, wishAt+3.8, t)
  on shut, (closeL, 1'f32-0.62'f32*peek), (closeR, 1'f32), (corners, 0.10'f32)
  on peek, (outerL, 0.45'f32), (browL, 0.25'f32), (narrowR, 0.2'f32)
  on tight, (narrowL, 0.5'f32), (narrowR, 0.5'f32), (wrinkleL, 0.25'f32), (wrinkleR, 0.25'f32), (corners, 0.22'f32)
  # Three pleases. The lips meet for each P and part on the air after it.
  on 0.9'f32*whisper.level(t), (partLips, 0.15'f32), (corners, 0.12'f32)
  for m in [0.10'f32, 0.58, 0.83]:
    on beat(whisper.start+m-0.09, whisper.start+m-0.03, whisper.start+m, whisper.start+m+0.05, t), (seal, 0.40'f32), (roundLips, 0.12'f32)
  # Breaths in and out.
  let air = inhale(t)
  on air*0.8'f32, (breatheL, 0.6'f32), (breatheR, 0.6'f32), (partLips, 0.12'f32), (innerL, 0.15'f32), (innerR, 0.15'f32)
  let puff = beat(softBlow-0.22, softBlow, softBlow+0.62, softBlow+1.05, t)
  on puff, (roundLips, 0.95'f32), (protrude, 0.40'f32), (partLips, 0.02'f32), (corners, -0.4'f32), (narrowL, 0.25'f32), (narrowR, 0.25'f32)
  # A private smile in the dark. It is still there when the light comes back.
  let smile = beat(smileAt+0.25, smileAt+1.05, stareAt+0.75, stareAt+1.65, t)
  on smile, (corners, 0.58'f32), (narrowL, 0.32'f32), (narrowR, 0.34'f32), (outerL, 0.12'f32)
  # Then it leaves.
  let cold = beat(stareAt+0.95, stareAt+1.75, giveAt+0.35, giveAt+0.9, t)
  on cold, (seal, 0.34'f32), (downL, 0.30'f32), (downR, 0.42'f32), (narrowL, 0.24'f32), (narrowR, 0.30'f32), (corners, -0.1'f32)
  # The second breath is personal, and the mouth stays set for it.
  let glare = beat(againAt+0.05, againAt+0.6, giveAt+0.2, giveAt+0.8, t)
  on glare, (downL, 0.45'f32), (downR, 0.42'f32), (wrinkleL, 0.30'f32), (wrinkleR, 0.34'f32), (breatheL, 0.3'f32), (breatheR, 0.3'f32)
  let blast = beat(hardBlow-0.16, hardBlow, giveAt+0.15, giveAt+0.55, t)
  on blast, (roundLips, 1'f32), (protrude, 0.58'f32), (partLips, 0.04'f32), (seal, -0.4'f32)
  on beat(popAt+1.28, popAt+1.34, popAt+1.38, popAt+1.5, t), (narrowL, 0.5'f32), (wrinkleL, 0.2'f32)
  # A sigh, lower lip out, straight up through the fringe.
  let sigh = beat(sighAt-0.18, sighAt+0.05, sighAt+0.75, sighAt+1.1, t)
  on sigh, (roundLips, 0.80'f32), (protrude, 0.45'f32), (lipRollOut, 0.2'f32), (partLips, 0.03'f32), (innerL, 0.35'f32), (innerR, 0.35'f32)
  on beat(giveAt+0.35, giveAt+0.65, sighAt+0.8, sighAt+1.15, t), (closeL, 0.9'f32), (closeR, 0.9'f32)
  # The corners go first. Then all of it.
  let amused = swell(giveAt+1.75, giveAt+2.5, t)
  on amused, (corners, 0.70'f32), (narrowL, 0.42'f32), (narrowR, 0.38'f32), (partLips, 0.02'f32), (upperLipUp, 0.30'f32), (innerL, 0.22'f32), (innerR, 0.26'f32)
  result = result.laughing(glee.laughAt(Tick(int64(t*48000))))
  for at in [leanAt+1.35'f32, leanAt+2.7, blowAt+0.62, smileAt+1.35, stareAt+1.5, stareAt+1.76, giveAt+2.05, giveAt+3.9]:
    let b = blinkAt(t, at)
    if b > 0:
      result[closeL] = max(result[closeL], b)
      result[closeR] = max(result[closeR], b)

type Look = tuple[at: float32, mark: Vec3]
let looksAt: seq[Look] = @[
  (0'f32, wick+vec3(0, 0.012, 0)),
  (smokeAt+0.5, vec3(0.05, 0.12, 0.75)),        # Up with the smoke.
  (smileAt+0.9, vec3(0.16, 0.02, 0.95)),        # Somewhere pleasant.
  (stareAt+0.42, wick+vec3(0, 0.012, 0)),       # And back.
  (sighAt+0.95, vec3(0.16, 0.03, 0.95)),
  (giveAt+3.0, wick+vec3(0, 0.012, 0))]

proc note(actor: CastFace, t: float32): tuple[site: Mount, pose: ActingPose] =
  let site = seat(t)
  var k = 0
  while k < looksAt.high and t >= looksAt[k+1].at: inc k
  let a = Point[Local](site.localize(worldPoint(looksAt[max(0, k-1)].mark[0], looksAt[max(0, k-1)].mark[1], looksAt[max(0, k-1)].mark[2])).rawVec3)
  let b = Point[Local](site.localize(worldPoint(looksAt[k].mark[0], looksAt[k].mark[1], looksAt[k].mark[2])).rawVec3)
  let laugh = glee.laughAt(Tick(int64(t*48000)))
  let r = Reaction(breath: clamp(inhale(t)+0.10'f32+0.08'f32*sin(1.9'f32*t), 0'f32, 1'f32),
                   brace: 0.5'f32*beat(againAt+0.3, againAt+0.9, hardBlow+0.6, hardBlow+1.1, t))
  # Small things that never quite stop.
  let drift = 0.010'f32*sin(1.31'f32*t)+0.006'f32*sin(2.9'f32*t+1)
  let nodAt = 0.05'f32*beat(wishAt+0.4, wishAt+1.0, wishAt+2.6, wishAt+3.2, t)-
              0.10'f32*beat(wishAt+2.75, wishAt+3.6, softBlow-0.1, softBlow+0.2, t)-
              0.16'f32*beat(againAt+0.05, againAt+0.85, hardBlow-0.12, hardBlow+0.1, t)+
              0.05'f32*beat(hardBlow, hardBlow+0.2, giveAt+0.2, giveAt+0.6, t)+
              0.10'f32*beat(giveAt+2.4, giveAt+2.9, giveAt+3.5, giveAt+4.4, t)-0.045'f32*laugh.bounce
  let bank = 0.045'f32*beat(wishAt+0.5, wishAt+1.3, wishAt+2.6, wishAt+3.3, t)-
             0.06'f32*beat(smileAt+0.3, smileAt+1.3, stareAt+0.9, stareAt+1.6, t)+
             0.07'f32*swell(giveAt+2.3, giveAt+3.2, t)+0.4'f32*drift
  var pose = shiftFocus(Point[World](a.rawVec3), Point[World](b.rawVec3), looksAt[k].at, follow = 0.58)
    .directLook(actor.role, Tick(int64(t*48000)), face(t), r, pitchOffset = nodAt+0.4'f32*drift, bank = bank,
                yawOffset = drift, lean = 0.018'f32*laugh.bounce, pitchShare = 0.72)
  pose.mark = site.worldPoint(Point[Local](pose.mark.rawVec3))
  (site, pose)

proc mouthAt(actor: CastFace, t: float32): Vec3 =
  let n = note(actor, t)
  n.site.child("cast", n.pose.body.head).worldPoint(Point[Local](actor.role.anatomy.mouth+vec3(0, 0, 0.012))).rawVec3

let fringe = hairPlan(chinBob, fringe = 0.90, layers = 0.30, frizz = 0.14, flyaways = 0.05, seed = 731)
let wisher = (if getEnv("ACTOR", "corin") == "mira": miraSen else: castList[corinDace]).withHair(fringe, 22000)

let
  lips = [wisher.mouthAt(softBlow+0.3), wisher.mouthAt(hardBlow+0.3)]
  target = wick+vec3(0, 0.004, 0)
  breaths = [breath(softBlow, 0.85, 5.0, lips[0], target-lips[0]), breath(hardBlow, 0.95, 13, lips[1], target-lips[1])]
  fire = flameTake(wick, float32(length+0.5), breaths, relight = [firstLight, secondLight], draught = 0.10, seed = 5,
                   spec = flameSpec(coolTime = 8, calmHeight = 0.05, curl = 0.10, smokeRise = 0.17, smokeLife = 2.6))
  wax = block:
    var run = newWaxRun(waxSpec(length = 0.075, along = 256), seed = 11)
    for (a, v) in [(-0.9, 5.5e-9), (-2.2, 4e-9), (0.5, 5e-9)]:
      run.spill(a, v)
      run.advance(4)
    run.waxTake(float32(length+0.5), [(0.55, -0.55, 7e-9), (stareAt.float+0.2, -1.2, 6e-9), (giveAt.float+1.0, -0.7, 6e-9)],
                proc(t: float32): float32 = (if fire.at(t).power > 0.1: 1'f32 else: fire.at(t).heat), stripes = 2)

proc fringeLift(t: float32): float32 =
  ## The sigh goes up the face and into the fringe, which drops back and settles.
  let up = beat(sighAt+0.04, sighAt+0.17, sighAt+0.60, sighAt+0.92, t)
  let after = t-(sighAt+0.92)
  1.15'f32*up+(if after > 0: 0.10'f32*exp(-5*after)*abs(sin(13*after)) else: 0'f32)

proc wishShot(actor: CastFace, beatName: string, tick: Tick): Exposure =
  let t = int64(tick).float32/48000
  let since = t-plan.start(beatName).float32
  var eye, aim: Vec3
  var glass = lens(60, 24, 4)
  var focus = 0'f32 # Zero follows the eyes.
  case beatName
  of "candle", "smoke", "spark":
    let creep = 0.006'f32*since
    eye = vec3(0.255, -0.090, 0.425)
    aim = vec3(0, -0.134, 0.293)
    if beatName == "smoke":
      eye = vec3(0.36, -0.105, 0.475)
      aim = vec3(0, -0.062, 0.290)
    eye = eye+unit(aim-eye)*creep
    glass = lens(58, 24, 5.6)
    focus = dot(wick-eye, unit(aim-eye))
  of "lean", "blow", "again":
    eye = vec3(0.60, -0.045, 0.60)
    aim = vec3(0.0, -0.075, 0.135)
    glass = lens(45, 24, 4)
  else:
    let push = (if beatName in ["pop", "give"]: 0.010'f32 else: 0.014'f32)*(if beatName == "give": t-popAt else: since)
    eye = vec3(0.115, -0.075, 0.87-push)
    aim = vec3(0.008, -0.043, 0.09)
    glass = lens(72, 24, 4)
  result = composeShot(tick, Point[World](eye), Point[World](aim))
  let (site, pose) = actor.note(t)
  let subject = site.eyeMark(actor.role, pose).rawVec3
  result.light = meshLights(4)
  result.photograph(glass, metres(if focus > 0: focus else: dot(subject-eye, unit(aim-eye))))
  result.light.film = fmAgX
  # Eyes and film open up a little in the dark, and stop down when the light is back.
  var dark = 0'f32
  for (gone, back) in [(softBlow+0.35'f32, firstLight), (hardBlow+0.25'f32, secondLight)]:
    dark += beat(gone, gone+0.9'f32, back, back+0.35'f32, t)
  result.light.exposure = 1+0.7'f32*dark
  result.light.bloom = 0.006
  result.light.grain = 0.004
  result.art.addKitchen()
  result.art.addTable()
  result.art.addCandle(wax, fire, t)
  result.light.airSamples = fire.flameSamples(t, smokeLight = vec3(0.30, 0.46, 0.74))
  let laugh = glee.laughAt(tick)
  let guard = pose.body.shoulderGuard()
  proc head(at: Tick): Mount =
    let n = actor.note(max(0'f32, int64(at).float32/48000))
    n.site.child("cast", n.pose.body.head)
  let load = hairResponse(tick, head, nil, guard).liftFringe(fringeLift(t), t)
  let first = result.art.pieces.len
  result.art.dressTorso(site, pullover, pose.body.response.breath, pose.body.response.brace, pose.body.collar, true,
                        stance = Stance(incline: 0.10'f32*leanIn(t)).laughing(laugh))
  result.art.addReaction(site, actor, pose.body, pose.mark, pose.crown, load)
  result.art.settleHair(actor, first, load)

proc sound(path: string) =
  var track = quietRoom(length, level = 0.014)
  track.addTicks()
  track.addFlame(fire, level = 0.6)
  for cue in voices: track.addVoice(cue, fade = (if cue == voices[^1]: 0.16 else: 0.05))
  track.settle()
  track.saveWav(path)

when isMainModule:
  if paramStr(1) == "sound":
    sound(paramStr(2))
    quit()
  let dir = paramStr(1)
  createDir(dir)
  let w = paramStr(2).parseInt
  let preset = take(w, paramStr(3).parseInt, 12, height = w*9 div 16).finalRender
  let actor = preset.prepareCast([wisher])[0]
  proc view(name: string): Composition = (proc(t: Tick): Exposure = actor.wishShot(name, t))
  proc nameAt(f: int): string =
    for b in plan.beats:
      if f.float/fps >= plan.start(b.name)-1e-6: result = b.name
  proc go(cuts: seq[Cut], opening: Composition, first, past: int) =
    discard edit(opening, cuts).renderGpuFinal(dir, first, past, getEnv("SCULPT_GPU", "7900 XTX"), preset,
      extraMaterialGlsl = flameGlsl, pipeline = true)
  if paramStr(4) == "look":
    for part in paramStr(5).split(','):
      let f = part.parseInt
      let v = view(nameAt(f))
      go(if f > 0: @[cut(effects.Beat(tick: Tick(int64(f)*48000 div fps), name: "look"), v)] else: @[], v, f, f+1)
  else:
    var cuts: seq[Cut]
    for b in plan.beats:
      if b.cut and plan.start(b.name) > 0:
        cuts.add cut(effects.Beat(tick: Tick(int64(round(plan.start(b.name)*fps))*48000 div fps), name: b.name), view(b.name))
    go(cuts, view("candle"), paramStr(5).parseInt, paramStr(6).parseInt)
