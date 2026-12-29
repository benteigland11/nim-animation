## Exercise one collar pattern on all the walking builds.
import std/os
import sculpt/[wardroberack,recovery,contacts]
import ../../examples/outskirts/[collection,passage,principals,arm_pass,steady,regain]

static:
  doAssert not compiles(block:
    const bad=garment(pullover,patterns[pullover].withTurnDown(39,60))
    discard bad)
  doAssert not compiles(block:
    const bad=patterns[flight].withTurnDown(0,60)
    discard bad)
  doAssert not compiles(block:
    const bad=patterns[uniform].withTurnDown(39,180)
    discard bad)
  let base=patterns[flight]
  doAssert base.withTurnDown(39,60).withFitProfile(workFit)==
    base.withFitProfile(workFit).withTurnDown(39,60)
  doAssert base.withTurnDown(39,60).withFitProfile(workFit)!=base.withFitProfile(workFit)

const parts=["shirtFold","lining","inset","stand","turnDown","bound0","bound1",
             "point0","point1","opening0","opening1"]
stdout.write "actor,frame"
for name in parts:stdout.write ",",name,"_mm"
echo ""
for who in Player:
  if getEnv("WARDROBE_ACTOR")!="" and $who!=getEnv("WARDROBE_ACTOR"):continue
  let rig=steadyBody(who,armPass(who,walkingIntent(manners[who])),
    frameCount=durationFrames).dressed(oliveField)
  let prefix="/" & $who & "/"
  for n in 52..79:
    if getEnv("WARDROBE_TRACE")!="1" and n notin [52,63,79]:continue
    var art:Sculpture
    art.addWalker(who,Tick(2000*n),rig)
    stdout.write who,",",n
    for name in parts:
      let gap=1000*art.surfaceGap(prefix & "cast/face",prefix & "tailoring/" & name).toFloat32
      stdout.write ",",gap
      doAssert gap>0 and gap<150, $who & " " & $n & " " & name & " " & $gap
    echo ""
