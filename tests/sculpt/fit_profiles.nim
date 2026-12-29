import std/strutils
import sculpt/[costume,recovery]
import ../../examples/outskirts/[principals,ensemble,gestures,passage,arm_pass,steady,regain]

static:
  const transfer=dress edrinVale:
    wear ValeSuit
    fit businessSuit
    fabric midnightSerge
  doAssert transfer==costumeFor(edrinVale,ValeSuit,businessSuit,midnightSerge)
  doAssert transfer.garment.pattern==streetClothes[avenSolt].garment.pattern
  doAssert transfer.wearer==edrinVale
  doAssert blueSolt.refit(businessSuit)==streetClothes[avenSolt]
  for who in Player:
    let old=panelStudy[who].garment
    let new=streetClothes[who].garment
    doAssert new.cut==old.cut and new.cloth==old.cloth and new.support==old.support
    doAssert new.pattern.collarEase==old.pattern.collarEase
    doAssert new.pattern.underarm<old.pattern.underarm
  doAssert not compiles(blueSolt.refit(FitProfile()))
  doAssert not compiles(block:
    const bad=fitProfile(18,14,19,17,15,8,2,2.9,5.4,0.6,6)
    discard bad)
  doAssert not compiles(block:
    const bad=fitProfile(18,14,19,17,15,8,6,2.9,5.4,0.3,6)
    discard bad)

for who in Player:
  let take=armPass(who,walkingIntent(manners[who]))
  let free=steadyBody(who,take,frameCount=durationFrames)
  let rig=free.dressed(streetClothes)
  var peak:float32
  for n in [52,63,77]:
    var art:Sculpture
    art.addWalker(who,Tick(n*2000),rig)
    var count=0
    for piece in art.pieces:
      if piece.id.string.endsWith("/tailoring/sleeve1") or
          piece.id.string.endsWith("/tailoring/sleeve-1"):
        inc count
        for turn in piece.mesh.capTurns:
          doAssert turn in 0'f32..40'f32
          peak=max(peak,turn)
    doAssert count==2
  doAssert peak>1
  echo "PASS ",who," both rendered sleeve caps, peak warp turn ",peak," degrees"
