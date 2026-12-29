import std/[os,strutils]
import sculpt/[wardroberack,recovery,contacts]
import ../../examples/outskirts/[collection,passage,principals,arm_pass,steady,regain]

const
  buttoned=restyle oliveField:
    shirt shirts[ShirtId.ivory]
  opened=restyle buttoned:
    front CoatFront.unbuttoned
  henley=restyle opened:
    shirt shirts[ShirtId.rust]

static:
  doAssert opened==fromRack("field+ivory/unbuttoned")
  doAssert henley==fromRack("field+rust/unbuttoned")
  doAssert opened.innerShirt==buttoned.innerShirt and opened.coatFront!=buttoned.coatFront
  doAssert opened.topPiece==henley.topPiece and henley.legPiece==oliveField.legPiece
  doAssert changePieces(opened,upper=clayChore.topPiece).innerShirt==opened.innerShirt
  doAssert not compiles(block:
    const bad=restyle oliveField:
      front CoatFront.unbuttoned
    discard bad)
  doAssert not compiles(block:
    const bad=restyle bretonKnit:
      shirt shirts[ShirtId.marine]
    discard bad)
  doAssert not compiles(block:
    discard restyle opened:
      shirt shirts[ShirtId.rust]
      shirt shirts[ShirtId.ivory])

for bad in ["field+ivory","field+rust/unknown","field+bad/unbuttoned","field+ivory/buttoned+marine/unbuttoned"]:
  var rejected=false
  try:discard fromRack(bad)
  except ValueError:rejected=true
  doAssert rejected

let tracing=getEnv("LAYER_LOOK")
let who=parseEnum[Player](getEnv("LAYER_ACTOR","edrinVale"))
let actor=steadyBody(who,armPass(who,walkingIntent(manners[who])),frameCount=durationFrames)
var control:DrapeFrame
echo "look,actor,frame,free_points,touching,min_excess_mm,peak_slide_mm_s,coat_shirt_mm,neck_shirt_mm,shirt_seat_mm"
for key in (if tracing.len>0: @[tracing] else: @["field+ivory/unbuttoned","field+rust/unbuttoned","field+ivory/buttoned"]):
  let clothes=fromRack(key)
  let rig=actor.dressed(clothes)
  doAssert rig.free==actor.free
  let release=clothes.coatFront==CoatFront.unbuttoned
  let prefix="/" & $who & "/"
  let outer=prefix & (if clothes.details==GarmentDetail.field:"tunic" else:"coat")
  let shirt=prefix & "tailoring/shirtBody"
  var held:DrapeFrame
  for n in 52..79:
    if tracing.len==0 and n notin [52,63,79]:continue
    let t=Tick(n*2000)
    let f=rig.sampleDrape(t)
    let contact=f.layers
    doAssert f.shirtSurface.len==drapeCols*(drapeRows+1)
    doAssert f.garment.len==f.garmentColumns*(drapeRows+1)
    doAssert (f.garmentColumns<drapeCols)==release
    doAssert contact.samples==drapeRows*f.garmentColumns
    doAssert contact.touching>0 and contact.touching<contact.samples
    doAssert contact.minGap > -0.000002 and contact.maxSlide>0
    discard f.abdominalProfile(4)
    if n==63:
      held=f
      if tracing.len==0:
        if control==nil:control=f
        elif release:
          doAssert control.shirtSurface!=f.shirtSurface and control.garment!=f.garment
        else:
          doAssert control.shirtSurface==f.shirtSurface
    var art:Sculpture
    art.addWalker(who,t,rig)
    let gap=art.surfaceGap(outer,shirt).toFloat32
    let neck=art.surfaceGap(prefix & "cast/face",shirt).toFloat32
    let seat=art.surfaceGap(prefix & "seat",shirt).toFloat32
    echo key,",",who,",",n,",",contact.samples,",",contact.touching,",",1000*contact.minGap,",",
      1000*contact.maxSlide,",",gap*1000,",",neck*1000,",",seat*1000
    doAssert gap>0 and neck>0 and seat>0, "Rendered layers intersect at " & key & " " & $n
  let replay=rig.sampleDrape(Tick(63*2000))
  doAssert held.garment==replay.garment and held.shirtSurface==replay.shirtSurface
