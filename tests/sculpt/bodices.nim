import std/os
import sculpt/[fittedcast,contacts]
import ../../examples/outskirts/[collection,womenswear]

static:
  doAssert not compiles(block:
    const bad=bodice:
      neck BodiceNeck.square
      front Fastening.wrap)
  doAssert not compiles(block:
    const bad=bodice:
      neck BodiceNeck.scoop
      neck BodiceNeck.round)
  doAssert not compiles(block:
    const bad=bodice:
      sleeveless true)
  doAssert not compiles(block:
    const bad=bodicePattern(BodiceNeck.boat,depth=4))
  doAssert not compiles(block:
    const bad=clayChore.cutTop(bodicePattern(BodiceNeck.round)))
  const scoop=bodice:
    neck BodiceNeck.scoop
    depth 0.3
    sleeveless true
  doAssert scoop==bodicePattern(BodiceNeck.scoop,true,depth=0.3)

proc part(art:Sculpture,id:string):Mesh =
  for piece in art.pieces:
    if piece.id.string=="/subject/" & id:return piece.mesh

let inMotion=getEnv("BODICE_MOTION")=="1"

proc check(walk:WalkingTake,style:SummerStyle) =
  let look=style.summerLook
  let fit=walk.fitOutfit(look)
  let bare=look.upperPattern.bareShoulders
  let wrap=style in {SummerStyle.jade,SummerStyle.merlot}
  let site=root().child("subject",identity[Local,Local]())
  var first:Mesh
  let frames=if inMotion:[52,63,79,52] else:[0,14,22,14]
  for index,n in frames:
    var art:Sculpture
    art.addModel(site,fit,Tick(n*2000))
    let binding=art.part("bodice/binding")
    doAssert binding!=nil and art.part("shoulders")!=nil
    doAssert art.part("tailoring/neckband")==nil
    doAssert (art.part("tailoring/sleeve1")==nil)==bare
    doAssert (art.part("bareArm0")==nil)==bare
    doAssert (art.part("wrapPanel")!=nil)==wrap
    doAssert (art.part("cross/overlap")!=nil)==wrap
    doAssert (art.part("bodice/pearl0")!=nil)==(style in {SummerStyle.marigold,SummerStyle.pearl,SummerStyle.chambray})
    doAssert (art.part("skirt")==nil)==(style==SummerStyle.chambray)
    if n==frames[^1] and first==nil:first=binding
    elif n==frames[^1]:doAssert first.vertices==binding.vertices
    elif first!=nil:doAssert first.vertices!=binding.vertices
    if index<frames.high and (inMotion or n==14):
      let a=art.surfaceGap("/subject/shoulders","/subject/bodice/binding").toFloat32
      let b=art.surfaceGap("/subject/shoulders","/subject/coat").toFloat32
      echo style," frame ",n," binding ",a*1000," shell ",b*1000
      doAssert min(a,b)>0
    if wrap and index<frames.high and (inMotion or n!=14):
      let a=art.surfaceGap("/subject/wrapPanel","/subject/bareLeg0")
      let b=art.surfaceGap("/subject/wrapPanel","/subject/bareLeg1")
      doAssert min(a.toFloat32,b.toFloat32)>0

for who in Woman:
  let walk=who.responsiveModel(1100).walkModel(intentions[who],if inMotion:80 else:24)
  for style in SummerStyle:
    if style.ord mod 3==who.ord:walk.check(style)
