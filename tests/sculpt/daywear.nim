import sculpt/[fittedcast,contacts]
import ../../examples/outskirts/[womenswear,collection]

static:
  doAssert not compiles(block:
    const bad=skirt:
      drop 478
      flare 50
      cloth Swatch()
      pleats 8)
  doAssert not compiles(block:
    const bad=skirt:
      drop 470
      drop 500
      flare 95
      cloth Swatch())
  doAssert not compiles(block:
    const bad=skirtPattern(145,110,Swatch()))
  doAssert not compiles(block:
    const bad=clayChore.skirtWith(twill))
  doAssert DayStyle.market.daytime.bottom==twill
  doAssert DayStyle.berry.daytime.bottom==dotted

proc fitting(walk:WalkingTake,style:DayStyle) =
  let fit=walk.fitOutfit(style.daytime)
  doAssert fit.legs==nil and fit.skirt!=nil
  let site=root().child("subject",identity[Local,Local]())
  var first:Mesh
  var clear=true
  for frame in [0,14,52,63,79,14]:
    var art:Sculpture
    art.addModel(site,fit,Tick(frame*2000))
    const id="/subject/skirt"
    var shell:Mesh
    for piece in art.pieces:
      doAssert piece.id.string notin ["/subject/seat","/subject/trouser0","/subject/trouser1"]
      if piece.id.string==id:shell=piece.mesh
    doAssert shell!=nil and shell.wrapU
    if first==nil and frame==14:first=shell
    elif frame==14:doAssert first.vertices==shell.vertices
    elif first!=nil:doAssert first.vertices!=shell.vertices
    for i in 0..1:
      let leg=art.surfaceGap(id,"/subject/bareLeg" & $i).toFloat32
      let hand=art.surfaceGap(id,"/subject/hand" & $i & "/flesh").toFloat32
      echo style," ",frame," ",i," leg ",leg*1000," hand ",hand*1000
      if min(leg,hand)<=0:clear=false
  echo style," clear ",clear
  doAssert clear

for who in Woman:
  let walk=who.responsiveModel(1100).walkModel(intentions[who],80)
  for style in DayStyle:
    if style.ord mod 3==who.ord:walk.fitting(style)
